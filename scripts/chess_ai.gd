class_name ChessAI
extends RefCounted

# the computer opponent: alpha-beta search over ChessRules.
#
# it never uses threads, so the web export runs anywhere. instead it searches one
# move at a time and hands control back to godot in between.

enum Level { EASY, MEDIUM, HARD }

const HARD_THINK_MSEC := 2500
const HARD_MAX_DEPTH := 12
const YIELD_MSEC := 25 # how long to search before letting a frame draw

const INFINITE := 1000000
const MATE := 100000
const EXACT := 0
const AT_LEAST := 1
const AT_MOST := 2

var vary_openings := true
var nodes := 0
var depth_reached := 0

var _rules: ChessRules
var _tree: SceneTree
var _deadline := 0
var _out_of_time := false
var _look_at_captures := true
var _last_yield := 0
var _seen := {} # position hash -> [depth, score, bound, best move]
var _killers := PackedInt32Array()


# rules is used as scratch paper, so pass in a copy. use with await.
func choose_move(rules: ChessRules, level: Level, tree: SceneTree) -> int:
	_rules = rules
	_tree = tree
	_seen.clear()
	_killers.resize(256)
	_killers.fill(0)
	nodes = 0
	_out_of_time = false
	_last_yield = Time.get_ticks_msec()
	_deadline = _last_yield + HARD_THINK_MSEC

	var moves := Array(rules.legal_moves())
	if moves.is_empty(): return -1
	moves.shuffle()
	if moves.size() == 1: return moves[0]

	match level:
		Level.EASY:
			# looks one move ahead and misjudges things
			return await _pick_with_mistakes(moves, 1, 90, false)
		Level.MEDIUM:
			return await _pick_with_mistakes(moves, 2, 25, true)
	if vary_openings && rules.moves_played.size() < 4:
		# keeps the openings different from game to game
		return await _pick_with_mistakes(moves, 2, 15, true)
	return await _pick_best(moves)


# scores every move, then nudges each score randomly by up to `sloppiness`
func _pick_with_mistakes(moves: Array, depth: int, sloppiness: int, look_at_captures: bool) -> int:
	_look_at_captures = look_at_captures
	_deadline += 5000
	var best: int = moves[0]
	var best_score := -INFINITE
	for move: int in moves:
		_rules.make(move)
		var move_score := -_search(depth - 1, -INFINITE, INFINITE, 1)
		_rules.unmake()
		if move_score < MATE - 1000: move_score += randi_range(-sloppiness, sloppiness)
		if move_score > best_score:
			best_score = move_score
			best = move
		await _maybe_yield()
	return best


# looks one move deeper each time around until the time runs out
func _pick_best(moves: Array) -> int:
	_look_at_captures = true
	var best: int = moves[0]
	for depth in range(1, HARD_MAX_DEPTH + 1):
		var best_score := -INFINITE
		var best_this_depth := -1
		for move: int in moves:
			_rules.make(move)
			var move_score := -_search(depth - 1, -INFINITE, -best_score, 1)
			_rules.unmake()
			if _out_of_time: break
			if move_score > best_score:
				best_score = move_score
				best_this_depth = move
			await _maybe_yield()
		# the old best move is searched first, so even an unfinished depth can be trusted
		if best_this_depth >= 0:
			best = best_this_depth
			moves.erase(best)
			moves.push_front(best)
		if _out_of_time: break
		depth_reached = depth
		if absi(best_score) > MATE - 1000: break
	return best


func _maybe_yield() -> void:
	if Time.get_ticks_msec() - _last_yield >= YIELD_MSEC:
		await _tree.process_frame
		_last_yield = Time.get_ticks_msec()


# how good the position is for the side to move
func _search(depth: int, alpha: int, beta: int, ply: int) -> int:
	nodes += 1
	if nodes & 127 == 0 && Time.get_ticks_msec() > _deadline: _out_of_time = true
	if _out_of_time: return 0

	if _rules.halfmove >= 100 || _rules.times_repeated() > 0: return 0

	var checked := _rules.in_check()
	if checked && ply < 20: depth += 1
	if depth <= 0:
		if _look_at_captures: return _search_captures(alpha, beta)
		return _evaluate()

	var first_move := 0
	var seen = _seen.get(_rules.position_hash)
	if seen != null:
		first_move = seen[3]
		if seen[0] >= depth:
			var seen_score: int = seen[1]
			# mate scores depend on how far away they are, so only the bounds are reused
			if absi(seen_score) < MATE - 1000:
				if seen[2] == EXACT: return seen_score
				if seen[2] == AT_LEAST && seen_score >= beta: return seen_score
				if seen[2] == AT_MOST && seen_score <= alpha: return seen_score

	var original_alpha := alpha
	var best_score := -INFINITE
	var best_move := 0
	for move in _sorted(_rules.pseudo_moves(), first_move, ply):
		_rules.make(move)
		if _rules.left_king_in_check():
			_rules.unmake()
			continue
		var move_score := -_search(depth - 1, -beta, -alpha, ply + 1)
		_rules.unmake()
		if _out_of_time: return 0
		if move_score > best_score:
			best_score = move_score
			best_move = move
			if move_score > alpha: alpha = move_score
			if alpha >= beta:
				if _rules.board[move >> 6 & 63] == 0: _killers[ply] = move
				break

	if best_score == -INFINITE:
		return ply - MATE if checked else 0 # checkmate (sooner is worse) or stalemate

	var bound := EXACT
	if best_score <= original_alpha: bound = AT_MOST
	elif best_score >= beta: bound = AT_LEAST
	_seen[_rules.position_hash] = [depth, best_score, bound, best_move]
	return best_score


# keeps going through captures so it doesn't stop halfway through a trade
func _search_captures(alpha: int, beta: int) -> int:
	nodes += 1
	if nodes & 127 == 0 && Time.get_ticks_msec() > _deadline: _out_of_time = true
	if _out_of_time: return 0

	var best_score := _evaluate()
	if best_score >= beta: return best_score
	if best_score > alpha: alpha = best_score
	for move in _sorted(_rules.pseudo_moves(true), 0, 0):
		_rules.make(move)
		if _rules.left_king_in_check():
			_rules.unmake()
			continue
		var move_score := -_search_captures(-beta, -alpha)
		_rules.unmake()
		if _out_of_time: return 0
		if move_score > best_score:
			best_score = move_score
			if move_score > alpha: alpha = move_score
			if alpha >= beta: break
	return best_score


# trying the best looking moves first lets the search skip most of the others
func _sorted(moves: PackedInt32Array, first_move: int, ply: int) -> PackedInt64Array:
	var keyed := PackedInt64Array()
	var squares := _rules.board
	var killer := _killers[ply]
	for move in moves:
		var priority := 0
		if move == first_move:
			priority = 100000
		else:
			var captured := absi(squares[move >> 6 & 63])
			if captured != 0: priority = 1000 + captured * 100 - absi(squares[move & 63])
			elif move == killer: priority = 900
			priority += (move >> 12) * 100
		keyed.append(-priority << 16 | move)
	keyed.sort()
	for i in keyed.size(): keyed[i] &= 0xffff
	return keyed


func _evaluate() -> int:
	var total := _rules.score
	var white_king := _rules.white_king_pos
	var black_king := _rules.black_king_pos
	if _rules.white_material + _rules.black_material <= 2600:
		# endgame: the king should walk to the middle instead of hiding
		total -= ChessRules.KING_SQUARES[white_king ^ 56] - ChessRules.KING_SQUARES[black_king]
		total += 10 * (_edge_distance(white_king) - _edge_distance(black_king))
		# when clearly winning, bring the kings together to help give mate
		if absi(total) > 400:
			var apart := maxi(absi((white_king >> 3) - (black_king >> 3)), absi((white_king & 7) - (black_king & 7)))
			total += (7 - apart) * 5 * signi(total)
	return total if _rules.white else -total


func _edge_distance(square: int) -> int:
	var row := square >> 3
	var column := square & 7
	return mini(row, 7 - row) + mini(column, 7 - column)

class_name ChessRules
extends RefCounted

# all the rules of chess, with no nodes or graphics.
# the board, the computer opponent and online play all use this one class.
#
# board is 64 ints: index = row * 8 + column, so 0 = a1, 7 = h1, 63 = h8
# positive = white, negative = black, 0 = empty
# 1 pawn, 2 knight, 3 bishop, 4 rook, 5 queen, 6 king
#
# a move is one int: from | to << 6 | promotion piece << 12

const START_FEN := "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"
const PIECE_LETTERS := " pnbrqk"

const WHITE_KINGSIDE := 1
const WHITE_QUEENSIDE := 2
const BLACK_KINGSIDE := 4
const BLACK_QUEENSIDE := 8

const PIECE_VALUES: Array[int] = [0, 100, 320, 330, 500, 900, 0]

# how much each piece likes each square, written from white's side with row 8 on top
const PAWN_SQUARES: Array[int] = [
	0, 0, 0, 0, 0, 0, 0, 0,
	50, 50, 50, 50, 50, 50, 50, 50,
	10, 10, 20, 30, 30, 20, 10, 10,
	5, 5, 10, 25, 25, 10, 5, 5,
	0, 0, 0, 20, 20, 0, 0, 0,
	5, -5, -10, 0, 0, -10, -5, 5,
	5, 10, 10, -20, -20, 10, 10, 5,
	0, 0, 0, 0, 0, 0, 0, 0]
const KNIGHT_SQUARES: Array[int] = [
	-50, -40, -30, -30, -30, -30, -40, -50,
	-40, -20, 0, 0, 0, 0, -20, -40,
	-30, 0, 10, 15, 15, 10, 0, -30,
	-30, 5, 15, 20, 20, 15, 5, -30,
	-30, 0, 15, 20, 20, 15, 0, -30,
	-30, 5, 10, 15, 15, 10, 5, -30,
	-40, -20, 0, 5, 5, 0, -20, -40,
	-50, -40, -30, -30, -30, -30, -40, -50]
const BISHOP_SQUARES: Array[int] = [
	-20, -10, -10, -10, -10, -10, -10, -20,
	-10, 0, 0, 0, 0, 0, 0, -10,
	-10, 0, 5, 10, 10, 5, 0, -10,
	-10, 5, 5, 10, 10, 5, 5, -10,
	-10, 0, 10, 10, 10, 10, 0, -10,
	-10, 10, 10, 10, 10, 10, 10, -10,
	-10, 5, 0, 0, 0, 0, 5, -10,
	-20, -10, -10, -10, -10, -10, -10, -20]
const ROOK_SQUARES: Array[int] = [
	0, 0, 0, 0, 0, 0, 0, 0,
	5, 10, 10, 10, 10, 10, 10, 5,
	-5, 0, 0, 0, 0, 0, 0, -5,
	-5, 0, 0, 0, 0, 0, 0, -5,
	-5, 0, 0, 0, 0, 0, 0, -5,
	-5, 0, 0, 0, 0, 0, 0, -5,
	-5, 0, 0, 0, 0, 0, 0, -5,
	0, 0, 0, 5, 5, 0, 0, 0]
const QUEEN_SQUARES: Array[int] = [
	-20, -10, -10, -5, -5, -10, -10, -20,
	-10, 0, 0, 0, 0, 0, 0, -10,
	-10, 0, 5, 5, 5, 5, 0, -10,
	-5, 0, 5, 5, 5, 5, 0, -5,
	0, 0, 5, 5, 5, 5, 0, -5,
	-10, 5, 5, 5, 5, 5, 0, -10,
	-10, 0, 5, 0, 0, 0, 0, -10,
	-20, -10, -10, -5, -5, -10, -10, -20]
const KING_SQUARES: Array[int] = [
	-30, -40, -40, -50, -50, -40, -40, -30,
	-30, -40, -40, -50, -50, -40, -40, -30,
	-30, -40, -40, -50, -50, -40, -40, -30,
	-30, -40, -40, -50, -50, -40, -40, -30,
	-20, -30, -30, -40, -40, -30, -30, -20,
	-10, -20, -20, -20, -20, -20, -20, -10,
	20, 20, 0, 0, 0, 0, 20, 20,
	20, 30, 10, 0, 0, 10, 30, 20]

# lookup tables, built once and shared by every instance
static var _tables_ready := false
static var _knight_table: Array[PackedInt32Array] = []
static var _king_table: Array[PackedInt32Array] = []
static var _ray_table: Array[Array] = [] # [square][direction], 0-3 straight, 4-7 diagonal
static var _white_pawn_table: Array[PackedInt32Array] = []
static var _black_pawn_table: Array[PackedInt32Array] = []
static var _castle_table := PackedInt32Array()
static var _score_table := PackedInt32Array() # index = (piece + 6) << 6 | square
static var _hash_table := PackedInt64Array() # same index
static var _castle_hash := PackedInt64Array()
static var _ep_hash := PackedInt64Array()
static var _turn_hash := 0

var board := PackedInt32Array()
var white := true # whose turn it is
var castling := 0
var ep_square := -1 # the empty square behind a pawn that just moved two
var halfmove := 0 # half moves since the last capture or pawn move
var white_king_pos := 4
var black_king_pos := 60
var score := 0 # material + square bonuses, positive is good for white
var white_material := 0 # knights, bishops, rooks and queens only
var black_material := 0
var position_hash := 0
var moves_played := PackedInt32Array()

var _hashes := PackedInt64Array() # every position before this one
var _undo: Array = []


func _init(fen := START_FEN) -> void:
	_build_tables()
	load_fen(fen)


func copy() -> ChessRules:
	var other := ChessRules.new()
	other.board = board.duplicate()
	other.white = white
	other.castling = castling
	other.ep_square = ep_square
	other.halfmove = halfmove
	other.white_king_pos = white_king_pos
	other.black_king_pos = black_king_pos
	other.score = score
	other.white_material = white_material
	other.black_material = black_material
	other.position_hash = position_hash
	other.moves_played = moves_played.duplicate()
	other._hashes = _hashes.duplicate()
	other._undo = _undo.duplicate()
	return other


func load_fen(fen: String) -> void:
	var parts := fen.split(" ")
	board.resize(64)
	board.fill(0)
	score = 0
	white_material = 0
	black_material = 0
	position_hash = 0
	_hashes.clear()
	_undo.clear()
	moves_played.clear()

	var row := 7
	var column := 0
	for letter in parts[0]:
		if letter == "/":
			row -= 1
			column = 0
		elif letter.is_valid_int():
			column += int(letter)
		else:
			var piece := PIECE_LETTERS.find(letter.to_lower())
			if letter == letter.to_lower():
				piece = -piece
			_add_piece(piece, row * 8 + column)
			column += 1

	white = parts[1] == "w"
	castling = 0
	if parts[2].contains("K"): castling |= WHITE_KINGSIDE
	if parts[2].contains("Q"): castling |= WHITE_QUEENSIDE
	if parts[2].contains("k"): castling |= BLACK_KINGSIDE
	if parts[2].contains("q"): castling |= BLACK_QUEENSIDE
	ep_square = -1 if parts[3] == "-" else square_from_name(parts[3])
	halfmove = int(parts[4]) if parts.size() > 4 else 0

	position_hash ^= _castle_hash[castling]
	if ep_square >= 0: position_hash ^= _ep_hash[ep_square]
	if !white: position_hash ^= _turn_hash


func _add_piece(piece: int, square: int) -> void:
	board[square] = piece
	var index := (piece + 6) << 6 | square
	score += _score_table[index]
	position_hash ^= _hash_table[index]
	if piece == 6: white_king_pos = square
	elif piece == -6: black_king_pos = square
	elif piece > 1: white_material += PIECE_VALUES[piece]
	elif piece < -1: black_material += PIECE_VALUES[-piece]


# ---------------------------------------------------------------- moves

func legal_moves() -> PackedInt32Array:
	var legal := PackedInt32Array()
	for move in pseudo_moves():
		make(move)
		if !left_king_in_check():
			legal.append(move)
		unmake()
	return legal


func legal_moves_from(square: int) -> PackedInt32Array:
	var found := PackedInt32Array()
	for move in legal_moves():
		if move & 63 == square:
			found.append(move)
	return found


func has_legal_move() -> bool:
	for move in pseudo_moves():
		make(move)
		var ok := !left_king_in_check()
		unmake()
		if ok: return true
	return false


# moves that follow how the pieces move but might leave the king in check
func pseudo_moves(captures_only := false) -> PackedInt32Array:
	var out := PackedInt32Array()
	var squares := board
	var side := 1 if white else -1

	for from in 64:
		var piece := squares[from] * side
		if piece <= 0: continue

		if piece == 1:
			var to := from + 8 * side
			var last_row := to < 8 || to > 55
			if squares[to] == 0:
				if last_row:
					_add_promotions(out, from, to)
				elif !captures_only:
					out.append(from | to << 6)
					var row := from >> 3
					if (row == 1 && white || row == 6 && !white) && squares[to + 8 * side] == 0:
						out.append(from | (to + 8 * side) << 6)
			for target in (_white_pawn_table[from] if white else _black_pawn_table[from]):
				if squares[target] * side < 0:
					if last_row: _add_promotions(out, from, target)
					else: out.append(from | target << 6)
				elif target == ep_square:
					out.append(from | target << 6)

		elif piece == 2 || piece == 6:
			for to in (_knight_table[from] if piece == 2 else _king_table[from]):
				var there := squares[to] * side
				if there < 0 || there == 0 && !captures_only:
					out.append(from | to << 6)
			if piece == 6 && !captures_only && castling != 0:
				_add_castling(out)

		else:
			var rays: Array = _ray_table[from]
			var first := 4 if piece == 3 else 0
			var last := 4 if piece == 4 else 8
			for direction in range(first, last):
				for to: int in rays[direction]:
					var there := squares[to] * side
					if there == 0:
						if !captures_only: out.append(from | to << 6)
					else:
						if there < 0: out.append(from | to << 6)
						break
	return out


func _add_promotions(out: PackedInt32Array, from: int, to: int) -> void:
	for piece in [5, 4, 3, 2]:
		out.append(from | to << 6 | piece << 12)


func _add_castling(out: PackedInt32Array) -> void:
	var home := 4 if white else 60
	var kingside := castling & (WHITE_KINGSIDE if white else BLACK_KINGSIDE)
	var queenside := castling & (WHITE_QUEENSIDE if white else BLACK_QUEENSIDE)
	if !kingside && !queenside || is_attacked(home, !white): return
	if kingside && board[home + 1] == 0 && board[home + 2] == 0 && !is_attacked(home + 1, !white):
		out.append(home | (home + 2) << 6)
	if queenside && board[home - 1] == 0 && board[home - 2] == 0 && board[home - 3] == 0 && !is_attacked(home - 1, !white):
		out.append(home | (home - 2) << 6)


func is_attacked(square: int, by_white: bool) -> bool:
	var side := 1 if by_white else -1
	var squares := board
	for from in _knight_table[square]:
		if squares[from] * side == 2: return true
	# a pawn attacks this square if we would attack it moving the other way
	for from in (_black_pawn_table[square] if by_white else _white_pawn_table[square]):
		if squares[from] * side == 1: return true
	for from in _king_table[square]:
		if squares[from] * side == 6: return true
	var rays: Array = _ray_table[square]
	for direction in 8:
		for from: int in rays[direction]:
			var piece := squares[from] * side
			if piece != 0:
				if piece == 5 || piece == (4 if direction < 4 else 3): return true
				break
	return false


func in_check() -> bool:
	return is_attacked(white_king_pos if white else black_king_pos, !white)


# call right after make(): did the side that moved leave its king hanging?
func left_king_in_check() -> bool:
	return is_attacked(black_king_pos if white else white_king_pos, white)


func make(move: int) -> void:
	var from := move & 63
	var to := move >> 6 & 63
	var promotion := move >> 12
	var piece := board[from]
	var side := 1 if piece > 0 else -1
	var captured_square := to
	if to == ep_square && piece == side:
		captured_square = to - 8 * side
	var captured := board[captured_square]

	_undo.append([captured, castling, ep_square, halfmove, score, white_material, black_material, position_hash])
	_hashes.append(position_hash)
	moves_played.append(move)

	var new_hash := position_hash ^ _castle_hash[castling] ^ _turn_hash
	if ep_square >= 0: new_hash ^= _ep_hash[ep_square]
	ep_square = -1
	halfmove += 1

	if captured != 0:
		var index := (captured + 6) << 6 | captured_square
		score -= _score_table[index]
		new_hash ^= _hash_table[index]
		board[captured_square] = 0
		halfmove = 0
		if captured > 1: white_material -= PIECE_VALUES[captured]
		elif captured < -1: black_material -= PIECE_VALUES[-captured]

	var old_index := (piece + 6) << 6 | from
	var placed := piece if promotion == 0 else promotion * side
	var new_index := (placed + 6) << 6 | to
	score += _score_table[new_index] - _score_table[old_index]
	new_hash ^= _hash_table[old_index] ^ _hash_table[new_index]
	board[from] = 0
	board[to] = placed

	if piece == side:
		halfmove = 0
		if promotion != 0:
			if side > 0: white_material += PIECE_VALUES[promotion]
			else: black_material += PIECE_VALUES[promotion]
		elif to - from == 16 * side:
			# only remember it if a pawn could really take, so that
			# threefold repetition compares positions correctly
			for beside in _king_table[to]:
				if beside >> 3 == to >> 3 && board[beside] == -side:
					ep_square = from + 8 * side
					new_hash ^= _ep_hash[ep_square]
					break
	elif piece == 6 * side:
		if side > 0: white_king_pos = to
		else: black_king_pos = to
		if to - from == 2: new_hash ^= _slide_rook(from + 3, from + 1)
		elif from - to == 2: new_hash ^= _slide_rook(from - 4, from - 1)

	castling &= _castle_table[from] & _castle_table[to]
	position_hash = new_hash ^ _castle_hash[castling]
	white = !white


func _slide_rook(from: int, to: int) -> int:
	var rook := board[from]
	var old_index := (rook + 6) << 6 | from
	var new_index := (rook + 6) << 6 | to
	board[from] = 0
	board[to] = rook
	score += _score_table[new_index] - _score_table[old_index]
	return _hash_table[old_index] ^ _hash_table[new_index]


func unmake() -> void:
	var move := moves_played[-1]
	moves_played.resize(moves_played.size() - 1)
	_hashes.resize(_hashes.size() - 1)
	var saved: Array = _undo.pop_back()
	white = !white
	var side := 1 if white else -1
	var from := move & 63
	var to := move >> 6 & 63
	var piece := side if move >> 12 != 0 else board[to]

	board[from] = piece
	board[to] = 0
	ep_square = saved[2]
	if to == ep_square && piece == side: board[to - 8 * side] = saved[0]
	else: board[to] = saved[0]

	if piece == 6 * side:
		if white: white_king_pos = from
		else: black_king_pos = from
		if to - from == 2:
			board[from + 3] = board[from + 1]
			board[from + 1] = 0
		elif from - to == 2:
			board[from - 4] = board[from - 1]
			board[from - 1] = 0

	castling = saved[1]
	halfmove = saved[3]
	score = saved[4]
	white_material = saved[5]
	black_material = saved[6]
	position_hash = saved[7]


# ---------------------------------------------------------------- end of the game

# empty string while the game is still going
func outcome() -> String:
	if !has_legal_move():
		if !in_check(): return "DRAW: STALEMATE"
		return "CHECKMATE: BLACK WINS" if white else "CHECKMATE: WHITE WINS"
	if insufficient_material(): return "DRAW: INSUFFICIENT MATERIAL"
	if halfmove >= 100: return "DRAW: FIFTY MOVE RULE"
	if times_repeated() >= 2: return "DRAW: THREEFOLD"
	return ""


# how many earlier times this exact position was on the board
func times_repeated() -> int:
	var count := 0
	var index := _hashes.size() - 2
	var oldest := maxi(0, _hashes.size() - halfmove)
	while index >= oldest:
		if _hashes[index] == position_hash: count += 1
		index -= 2
	return count


func insufficient_material() -> bool:
	var white_minors := 0
	var black_minors := 0
	for piece in board:
		match piece:
			0, 6, -6: pass
			2, 3: white_minors += 1
			-2, -3: black_minors += 1
			_: return false
	return white_minors <= 1 && black_minors <= 1


# ---------------------------------------------------------------- move names, like "e2e4" or "e7e8q"

static func square_from_name(text: String) -> int:
	return (text.unicode_at(1) - 49) * 8 + text.unicode_at(0) - 97


static func square_name(square: int) -> String:
	return char(97 + (square & 7)) + char(49 + (square >> 3))


static func move_name(move: int) -> String:
	var text := square_name(move & 63) + square_name(move >> 6 & 63)
	if move >> 12: text += PIECE_LETTERS[move >> 12]
	return text


# returns -1 if the named move is not legal right now
func find_legal_move(text: String) -> int:
	for move in legal_moves():
		if move_name(move) == text: return move
	return -1


# ---------------------------------------------------------------- tables

static func _build_tables() -> void:
	if _tables_ready: return
	_tables_ready = true

	const STRAIGHT_THEN_DIAGONAL := [[1, 0], [-1, 0], [0, 1], [0, -1], [1, 1], [1, -1], [-1, 1], [-1, -1]]
	const KNIGHT_JUMPS := [[2, 1], [2, -1], [-2, 1], [-2, -1], [1, 2], [1, -2], [-1, 2], [-1, -2]]
	for square in 64:
		_knight_table.append(_steps(square, KNIGHT_JUMPS))
		_king_table.append(_steps(square, STRAIGHT_THEN_DIAGONAL))
		_white_pawn_table.append(_steps(square, [[1, -1], [1, 1]]))
		_black_pawn_table.append(_steps(square, [[-1, -1], [-1, 1]]))
		var rays := []
		for step: Array in STRAIGHT_THEN_DIAGONAL:
			var ray := PackedInt32Array()
			var row: int = (square >> 3) + step[0]
			var column: int = (square & 7) + step[1]
			while row >= 0 && row < 8 && column >= 0 && column < 8:
				ray.append(row * 8 + column)
				row += step[0]
				column += step[1]
			rays.append(ray)
		_ray_table.append(rays)

	# moving from or capturing on these squares ends castling rights
	_castle_table.resize(64)
	_castle_table.fill(15)
	_castle_table[0] = 15 & ~WHITE_QUEENSIDE
	_castle_table[7] = 15 & ~WHITE_KINGSIDE
	_castle_table[4] = 15 & ~(WHITE_KINGSIDE | WHITE_QUEENSIDE)
	_castle_table[56] = 15 & ~BLACK_QUEENSIDE
	_castle_table[63] = 15 & ~BLACK_KINGSIDE
	_castle_table[60] = 15 & ~(BLACK_KINGSIDE | BLACK_QUEENSIDE)

	var square_scores := [[], PAWN_SQUARES, KNIGHT_SQUARES, BISHOP_SQUARES, ROOK_SQUARES, QUEEN_SQUARES, KING_SQUARES]
	_score_table.resize(13 * 64)
	for piece in range(1, 7):
		for square in 64:
			# flipping the row (^ 56) turns the tables above into board indexes
			_score_table[(6 + piece) << 6 | square] = PIECE_VALUES[piece] + square_scores[piece][square ^ 56]
			_score_table[(6 - piece) << 6 | square] = -(PIECE_VALUES[piece] + square_scores[piece][square])

	var rng := RandomNumberGenerator.new()
	rng.seed = 64
	for i in 13 * 64: _hash_table.append(rng.randi() << 32 | rng.randi())
	for i in 16: _castle_hash.append(rng.randi() << 32 | rng.randi())
	for i in 64: _ep_hash.append(rng.randi() << 32 | rng.randi())
	_turn_hash = rng.randi() << 32 | rng.randi()


static func _steps(square: int, offsets: Array) -> PackedInt32Array:
	var found := PackedInt32Array()
	for offset: Array in offsets:
		var row: int = (square >> 3) + offset[0]
		var column: int = (square & 7) + offset[1]
		if row >= 0 && row < 8 && column >= 0 && column < 8:
			found.append(row * 8 + column)
	return found

extends SceneTree

# godot --headless --path . --script tests/test_chess.gd
# add "-- rules" or "-- ai" to run just one half
# perft counts every line of play to a depth. the right answers are well known,
# so if these match, move generation is correct.

const PERFT := [
	["start", ChessRules.START_FEN, [20, 400, 8902, 197281]],
	["kiwipete", "r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1", [48, 2039, 97862]],
	["en passant pins", "8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1", [14, 191, 2812, 43238]],
	["promotions", "r3k2r/Pppp1ppp/1b3nbN/nP6/BBP1P3/q4N2/Pp1P2PP/R2Q1RK1 w kq - 0 1", [6, 264, 9467]],
	["castling", "rnbq1k1r/pp1Pbppp/2p5/8/2B5/8/PPP1NnPP/RNBQK2R w KQ - 1 8", [44, 1486, 62379]],
]

var failures := 0


func _initialize() -> void:
	var wanted := OS.get_cmdline_user_args()
	if wanted.is_empty() || "rules" in wanted:
		test_perft()
		test_hash_and_score()
		test_outcomes()
	if wanted.is_empty() || "ai" in wanted:
		await test_ai()
	print("FAILED: %d" % failures if failures else "all tests passed")
	quit(1 if failures else 0)


func test_perft() -> void:
	for test in PERFT:
		var rules := ChessRules.new(test[1])
		var fresh := ChessRules.new(test[1])
		for depth in test[2].size():
			check("perft %s %d" % [test[0], depth + 1], perft(rules, depth + 1), test[2][depth])
		check("%s is unchanged after" % test[0], [rules.board, rules.score, rules.position_hash],
			[fresh.board, fresh.score, fresh.position_hash])


func check(what: String, got: Variant, wanted: Variant) -> void:
	if got == wanted:
		print("ok    ", what)
	else:
		failures += 1
		print("FAIL  ", what, "\n  got    ", got, "\n  wanted ", wanted)


func perft(rules: ChessRules, depth: int) -> int:
	var count := 0
	for move in rules.pseudo_moves():
		rules.make(move)
		if !rules.left_king_in_check():
			count += 1 if depth == 1 else perft(rules, depth - 1)
		rules.unmake()
	return count


func fen_of(rules: ChessRules) -> String:
	var rows := []
	for row in range(7, -1, -1):
		var text := ""
		for column in 8:
			var piece := rules.board[row * 8 + column]
			var letter := "1" if piece == 0 else ChessRules.PIECE_LETTERS[absi(piece)]
			text += letter.to_upper() if piece > 0 else letter
		rows.append(text)
	var rights := ""
	for i in 4:
		if rules.castling & 1 << i: rights += "KQkq"[i]
	var ep := "-" if rules.ep_square < 0 else ChessRules.square_name(rules.ep_square)
	return "%s %s %s %s %d 1" % ["/".join(rows), "w" if rules.white else "b", rights if rights else "-", ep, rules.halfmove]


# random games: the running hash, score and material must match a fresh count
func test_hash_and_score() -> void:
	seed(7)
	var bad := 0
	for game in 60:
		var rules := ChessRules.new()
		for turn in 120:
			var moves := rules.legal_moves()
			if moves.is_empty(): break
			rules.make(moves[randi() % moves.size()])
			var fresh := ChessRules.new(fen_of(rules))
			if [fresh.board, fresh.score, fresh.position_hash, fresh.white_material, fresh.black_material, fresh.white_king_pos, fresh.black_king_pos] \
				!= [rules.board, rules.score, rules.position_hash, rules.white_material, rules.black_material, rules.white_king_pos, rules.black_king_pos]:
				bad += 1
	check("running totals match in random games", bad, 0)


func play(moves: String, fen := ChessRules.START_FEN) -> ChessRules:
	var rules := ChessRules.new(fen)
	for text in moves.split(" ", false):
		var move := rules.find_legal_move(text)
		if move < 0:
			check("%s is legal" % text, false, true)
			return rules
		rules.make(move)
	return rules


func test_outcomes() -> void:
	check("fool's mate", play("f2f3 e7e5 g2g4 d8h4").outcome(), "CHECKMATE: BLACK WINS")
	check("promoting into mate", play("a7a8q", "6k1/P4ppp/8/8/8/8/8/6K1 w - - 0 1").outcome(), "CHECKMATE: WHITE WINS")
	check("stalemate", ChessRules.new("7k/5Q2/6K1/8/8/8/8/8 b - - 0 1").outcome(), "DRAW: STALEMATE")
	check("bare kings", ChessRules.new("7k/8/6K1/8/8/8/8/8 b - - 0 1").outcome(), "DRAW: INSUFFICIENT MATERIAL")
	check("threefold", play("g1f3 g8f6 f3g1 f6g8 g1f3 g8f6 f3g1 f6g8").outcome(), "DRAW: THREEFOLD")
	check("not threefold yet", play("g1f3 g8f6 f3g1 f6g8 g1f3 g8f6 f3g1").outcome(), "")
	check("99 half moves", ChessRules.new("7k/8/6K1/8/8/8/8/R7 b - - 99 80").outcome(), "")
	check("100 half moves", ChessRules.new("7k/8/6K1/8/8/8/8/R7 b - - 100 80").outcome(), "DRAW: FIFTY MOVE RULE")
	check("no castling with a captured rook",
		play("b2g7 a7a6 g7h8 a6a5", "r3k2r/p7/8/8/8/8/1B6/4K3 w kq - 0 1").find_legal_move("e1g1"), -1)
	check("no castling right after rook is taken",
		play("b2h8", "r3k2r/p7/8/8/8/8/1B6/4K3 w kq - 0 1").find_legal_move("e8g8"), -1)
	check("a move the rules don't allow", ChessRules.new().find_legal_move("e2e5"), -1)


func test_ai() -> void:
	var ai := ChessAI.new()
	ai.vary_openings = false
	var mate_in_one := "6k1/5ppp/8/8/8/8/8/R5K1 w - - 0 1"
	for level in 3:
		var move: int = await ai.choose_move(ChessRules.new(mate_in_one), level, self)
		check("level %d finds mate in one" % level, ChessRules.move_name(move), "a1a8")

	var rules := ChessRules.new("kbK5/pp6/1P6/8/8/8/8/R7 w - - 0 1")
	var first: int = await ai.choose_move(rules, ChessAI.Level.HARD, self)
	check("hard finds mate in two", ChessRules.move_name(first), "a1a6")

	rules = ChessRules.new("4k3/8/8/3q4/8/4N3/8/4K3 w - - 0 1")
	for level in [ChessAI.Level.MEDIUM, ChessAI.Level.HARD]:
		var move: int = await ai.choose_move(rules.copy(), level, self)
		check("level %d takes a free queen" % level, ChessRules.move_name(move), "e3d5")

	for fen in [PERFT[1][1], "r1bqkbnr/pppp1ppp/2n5/4p3/2B1P3/5N2/PPPP1PPP/RNBQK2R b KQkq - 3 3"]:
		var started := Time.get_ticks_msec()
		await ai.choose_move(ChessRules.new(fen), ChessAI.Level.HARD, self)
		print("      hard: depth %d, %d nodes, %d ms" % [ai.depth_reached, ai.nodes, Time.get_ticks_msec() - started])

	ai.vary_openings = true
	var results := {}
	for game in 6:
		var result := await ai_game(ai, [ChessAI.Level.EASY, ChessAI.Level.MEDIUM], game % 2 == 0)
		results[result] = results.get(result, 0) + 1
	print("      medium vs easy: ", results)


func ai_game(ai: ChessAI, levels: Array, medium_is_white: bool) -> String:
	var rules := ChessRules.new()
	while rules.outcome() == "" && rules.moves_played.size() < 300:
		var level: int = levels[1] if rules.white == medium_is_white else levels[0]
		var move: int = await ai.choose_move(rules.copy(), level, self)
		if rules.find_legal_move(ChessRules.move_name(move)) != move: return "ILLEGAL MOVE"
		rules.make(move)
	var text := rules.outcome()
	if text.begins_with("CHECKMATE"): return "medium won" if text.contains("WHITE") == medium_is_white else "easy won"
	return text if text else "unfinished"

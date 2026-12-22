extends Node2D

# runs the match: connects the board to a friend on the same screen,
# the computer, or someone online

enum Mode { NONE, TWO_PLAYERS, COMPUTER, ONLINE }

@onready var board = $Board
@onready var menu = $Menu
@onready var online: Online = $Online
@onready var hud: Control = $CanvasLayer/Hud
@onready var status: Label = $CanvasLayer/Hud/Status
@onready var menu_button: Button = $CanvasLayer/Hud/Buttons/MenuButton
@onready var again_button: Button = $CanvasLayer/Hud/Buttons/AgainButton

var ai := ChessAI.new()
var mode := Mode.NONE
var match_id := 0 # goes up every game, so a slow computer move can't land in the next one
var ai_level := ChessAI.Level.MEDIUM
var player_is_white := true

# online only
var opponent_online := true
var opponent_gone := false
var reconnecting := false
var rematch_sent := false
var rematch_wanted := false

var _armed_button: Button = null # was clicked once and wants a second click


func _ready() -> void:
	board.move_made.connect(_on_move_made)
	menu.two_players_chosen.connect(_start_two_players)
	menu.computer_chosen.connect(_start_computer)
	menu.quick_match_chosen.connect(online.quick_match)
	menu.create_room_chosen.connect(online.create_room)
	menu.join_room_chosen.connect(online.join_room)
	menu.online_cancelled.connect(online.leave)

	online.waiting.connect(menu.show_waiting)
	online.started.connect(_on_online_started)
	online.move_received.connect(_on_online_move)
	online.resigned.connect(_on_online_resigned)
	online.opponent_connection.connect(_on_opponent_connection)
	online.opponent_left.connect(_on_opponent_left)
	online.rematch_offered.connect(_on_rematch_offered)
	online.connection_lost.connect(_on_connection_lost)
	online.failed.connect(_on_online_failed)

	menu_button.pressed.connect(_on_menu_pressed)
	again_button.pressed.connect(_on_again_pressed)
	_show_menu()


func _show_menu() -> void:
	mode = Mode.NONE
	match_id += 1
	board.new_game(false, false)
	hud.visible = false
	menu.open()


func _start(new_mode: Mode, play_white: bool, play_black: bool, moves: Array = []) -> void:
	mode = new_mode
	match_id += 1
	player_is_white = play_white
	rematch_sent = false
	rematch_wanted = false
	opponent_gone = false
	menu.close()
	hud.visible = true
	board.new_game(play_white, play_black, moves)
	_refresh()


func _start_two_players() -> void:
	_start(Mode.TWO_PLAYERS, true, true)


func _start_computer(level: ChessAI.Level, play_white: bool) -> void:
	ai_level = level
	_start(Mode.COMPUTER, play_white, !play_white)
	_computer_turn()


func _on_move_made(move: int, by_player: bool) -> void:
	if mode == Mode.ONLINE && by_player:
		online.send_move(ChessRules.move_name(move), board.rules.moves_played.size() - 1)
	_refresh()
	if mode == Mode.COMPUTER && by_player: _computer_turn()


func _computer_turn() -> void:
	if board.finished || board.is_players_turn(): return
	var this_match := match_id
	# a short pause so easy moves don't feel instant
	await get_tree().create_timer(0.35).timeout
	if this_match != match_id: return
	# its own searcher, because an abandoned one may still be finishing up
	ai = ChessAI.new()
	var move: int = await ai.choose_move(board.rules.copy(), ai_level, get_tree())
	if this_match != match_id || board.finished: return
	board.play_move(move)


# ---------------------------------------------------------------- online

func _on_online_started(playing_white: bool, moves: Array, opponent_here: bool) -> void:
	var was_reconnecting := reconnecting
	reconnecting = false
	opponent_online = opponent_here
	if mode == Mode.ONLINE && was_reconnecting:
		# if the connection died while sending our last move, send it again
		var played: PackedInt32Array = board.rules.moves_played
		if played.size() == moves.size() + 1 && (moves.size() % 2 == 0) == playing_white:
			var last := ChessRules.move_name(played[-1])
			online.send_move(last, moves.size())
			moves = moves + [last]
	_start(Mode.ONLINE, playing_white, !playing_white, moves)


func _on_online_move(move_name: String, number: int) -> void:
	if mode != Mode.ONLINE || board.finished || number != board.rules.moves_played.size(): return
	var move: int = board.rules.find_legal_move(move_name)
	if move < 0 || board.is_players_turn():
		online.leave()
		opponent_gone = true
		board.end_game("ILLEGAL MOVE: GAME STOPPED")
		_refresh()
		return
	board.play_move(move)


func _on_online_resigned(white_resigned: bool) -> void:
	if !board.finished:
		board.end_game("YOU RESIGNED" if white_resigned == player_is_white else "OPPONENT RESIGNED: YOU WIN")
	_refresh()


func _on_opponent_connection(is_online: bool) -> void:
	opponent_online = is_online
	_refresh()


func _on_opponent_left() -> void:
	opponent_gone = true
	if !board.finished: board.end_game("OPPONENT LEFT: YOU WIN")
	_refresh()


func _on_rematch_offered() -> void:
	rematch_wanted = true
	_refresh()


func _on_connection_lost() -> void:
	if mode == Mode.ONLINE:
		reconnecting = true
		board.deselect()
		_refresh()
	else:
		menu.show_connecting()


func _on_online_failed(message: String) -> void:
	reconnecting = false
	if mode == Mode.ONLINE:
		opponent_gone = true
		if !board.finished: board.end_game("CONNECTION LOST")
		_refresh()
	else:
		menu.show_online_error(message)


# ---------------------------------------------------------------- buttons and status text

func _on_menu_pressed() -> void:
	if !_confirmed(menu_button): return
	online.leave()
	reconnecting = false
	_show_menu()


func _on_again_pressed() -> void:
	match mode:
		Mode.TWO_PLAYERS:
			if _confirmed(again_button): _start_two_players()
		Mode.COMPUTER:
			if board.finished:
				_start_computer(ai_level, !player_is_white)
			elif _confirmed(again_button):
				match_id += 1
				board.end_game("YOU RESIGNED")
				_refresh()
		Mode.ONLINE:
			if board.finished:
				rematch_sent = true
				online.rematch()
				_refresh()
			elif _confirmed(again_button):
				online.resign()


# the first click during a game only asks, the second one does it
func _confirmed(button: Button) -> bool:
	if board.finished || board.rules.moves_played.is_empty() && mode != Mode.ONLINE || _armed_button == button:
		_armed_button = null
		return true
	_refresh()
	_armed_button = button
	button.text = "SURE?"
	await_disarm(button)
	return false


func await_disarm(button: Button) -> void:
	await get_tree().create_timer(3.0).timeout
	if _armed_button == button: _refresh()


func _refresh() -> void:
	_armed_button = null
	# the board can't be used while we are cut off
	board.set_process_unhandled_input(!reconnecting)

	menu_button.text = "MENU" if mode != Mode.ONLINE || board.finished else "LEAVE"
	again_button.disabled = false
	if mode == Mode.TWO_PLAYERS: again_button.text = "NEW GAME"
	elif !board.finished:
		again_button.text = "RESIGN"
		again_button.disabled = reconnecting
	elif mode == Mode.COMPUTER: again_button.text = "PLAY AGAIN"
	else:
		again_button.text = "ACCEPT REMATCH" if rematch_wanted else "REMATCH"
		again_button.disabled = rematch_sent || opponent_gone || reconnecting

	status.text = _status_text()


func _status_text() -> String:
	if mode == Mode.ONLINE:
		if reconnecting: return "CONNECTION LOST, RECONNECTING..."
		if opponent_gone: return "OPPONENT LEFT" if online.is_active() else ""
		if !opponent_online: return "OPPONENT LOST CONNECTION, WAITING..."
		if board.finished:
			if rematch_sent: return "WAITING FOR OPPONENT..."
			return "OPPONENT WANTS A REMATCH" if rematch_wanted else ""
	if board.finished: return ""

	var check := "CHECK! " if board.rules.in_check() else ""
	if mode == Mode.TWO_PLAYERS:
		return check + ("WHITE TO MOVE" if board.rules.white else "BLACK TO MOVE")
	if board.is_players_turn(): return check + "YOUR TURN"
	return check + ("COMPUTER IS THINKING..." if mode == Mode.COMPUTER else "OPPONENT TO MOVE")

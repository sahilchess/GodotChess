extends Sprite2D

# the board you see and click on. the rules live in chess_rules.gd,
# and who gets to move is decided by main.gd

signal move_made(move: int, by_player: bool)

const BOARD_SIZE = 8
const CELL_WIDTH = 18

const TEXTURE_HOLDER = preload("res://scenes/texture_holder.tscn")

# pieces

const BLACK_BISHOP = preload("res://assets/black_bishop.png")
const BLACK_KING = preload("res://assets/black_king.png")
const BLACK_KNIGHT = preload("res://assets/black_knight.png")
const BLACK_PAWN = preload("res://assets/black_pawn.png")
const BLACK_QUEEN = preload("res://assets/black_queen.png")
const BLACK_ROOK = preload("res://assets/black_rook.png")
const WHITE_BISHOP = preload("res://assets/white_bishop.png")
const WHITE_KNIGHT = preload("res://assets/white_knight.png")
const WHITE_PAWN = preload("res://assets/white_pawn.png")
const WHITE_QUEEN = preload("res://assets/white_queen.png")
const WHITE_ROOK = preload("res://assets/white_rook.png")
const WHITE_KING = preload("res://assets/white_king.png")

const TEXTURES = {
	-6: BLACK_KING, -5: BLACK_QUEEN, -4: BLACK_ROOK, -3: BLACK_BISHOP, -2: BLACK_KNIGHT, -1: BLACK_PAWN,
	6: WHITE_KING, 5: WHITE_QUEEN, 4: WHITE_ROOK, 3: WHITE_BISHOP, 2: WHITE_KNIGHT, 1: WHITE_PAWN,
}

# turn

const TURN_BLACK = preload("res://assets/turn-black.png")
const TURN_WHITE = preload("res://assets/turn-white.png")
const PIECE_MOVE = preload("res://assets/Piece_move.png")

const LAST_MOVE_COLOR = Color(0.95, 0.85, 0.3, 0.3)

# ref the nodes

@onready var pieces = $Pieces
@onready var dots = $Dots
@onready var turn = $Turn
@onready var highlights = $Highlights
@onready var outcome: Label = $"../outcome"

@onready var white_pieces: Control = $"../CanvasLayer/white_pieces"
@onready var black_pieces: Control = $"../CanvasLayer/black_pieces"

var rules := ChessRules.new()
var finished := false
var flipped := false # black at the bottom

# which sides the person at this screen can move
var can_move_white := true
var can_move_black := true

var selected_square := -1
var moves := PackedInt32Array() # legal moves for the selected piece
var promotion_moves := PackedInt32Array() # waiting for a promotion piece to be picked


func _ready() -> void:
	outcome.visible = false
	for button in get_tree().get_nodes_in_group("white_pieces") + get_tree().get_nodes_in_group("black_pieces"):
		button.pressed.connect(_on_button_pressed.bind(button))
	display_board()


func new_game(play_white: bool, play_black: bool, move_names: Array = []) -> void:
	rules = ChessRules.new()
	for text in move_names:
		var move := rules.find_legal_move(str(text))
		if move < 0: break
		rules.make(move)
	can_move_white = play_white
	can_move_black = play_black
	flipped = play_black && !play_white
	finished = false
	outcome.visible = false
	deselect()
	display_board()
	check_outcome()


func is_players_turn() -> bool:
	return !finished && (can_move_white if rules.white else can_move_black)


func play_move(move: int, by_player := false) -> void:
	deselect()
	rules.make(move)
	display_board()
	check_outcome()
	move_made.emit(move, by_player)


func check_outcome() -> void:
	var text := rules.outcome()
	if text != "": end_game(text)


func end_game(text: String) -> void:
	deselect()
	finished = true
	outcome.text = text
	outcome.visible = true


# ---------------------------------------------------------------- clicking

# unhandled, so clicks on buttons and menus never reach the board
func _unhandled_input(event: InputEvent) -> void:
	if !(event is InputEventMouseButton && event.pressed && event.button_index == MOUSE_BUTTON_LEFT): return
	if !is_players_turn(): return

	if !promotion_moves.is_empty():
		deselect() # clicked away from the promotion choices
		return

	var square := square_at(get_global_mouse_position())
	if square < 0:
		deselect()
		return

	var chosen := PackedInt32Array()
	for move in moves:
		if move >> 6 & 63 == square: chosen.append(move)

	if chosen.size() == 1:
		play_move(chosen[0], true)
	elif chosen.size() > 1:
		promotion_moves = chosen
		delete_dots()
		white_pieces.visible = rules.white
		black_pieces.visible = !rules.white
	else:
		var same := square == selected_square
		deselect()
		if !same: select(square)


func select(square: int) -> void:
	moves = rules.legal_moves_from(square)
	if moves.is_empty(): return
	selected_square = square
	show_dots()


func deselect() -> void:
	selected_square = -1
	moves = PackedInt32Array()
	promotion_moves = PackedInt32Array()
	white_pieces.visible = false
	black_pieces.visible = false
	delete_dots()


# the promotion buttons are named after the piece they give: 2, 3, 4 or 5
func _on_button_pressed(button: Button) -> void:
	for move in promotion_moves:
		if move >> 12 == int(button.name.substr(0, 1)):
			play_move(move, true)
			return


# ---------------------------------------------------------------- drawing

func square_at(point: Vector2) -> int:
	var column := floori(point.x / CELL_WIDTH)
	var row := floori(-point.y / CELL_WIDTH)
	if row < 0 || row >= BOARD_SIZE || column < 0 || column >= BOARD_SIZE: return -1
	if flipped: return (7 - row) * 8 + 7 - column
	return row * 8 + column


func square_center(square: int) -> Vector2:
	var row := square >> 3
	var column := square & 7
	if flipped:
		row = 7 - row
		column = 7 - column
	return Vector2((column + 0.5) * CELL_WIDTH, -(row + 0.5) * CELL_WIDTH)


func display_board() -> void:
	for child in pieces.get_children():
		child.queue_free()
	for square in 64:
		if rules.board[square] != 0:
			add_sprite(pieces, TEXTURES[rules.board[square]], square)

	for child in highlights.get_children():
		child.queue_free()
	if !rules.moves_played.is_empty():
		var last := rules.moves_played[-1]
		for square in [last & 63, last >> 6 & 63]:
			var mark := ColorRect.new()
			mark.color = LAST_MOVE_COLOR
			mark.size = Vector2(CELL_WIDTH, CELL_WIDTH)
			mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
			highlights.add_child(mark)
			mark.global_position = square_center(square) - mark.size / 2

	turn.texture = TURN_WHITE if rules.white else TURN_BLACK
	turn.flip_v = flipped


func show_dots() -> void:
	var shown := {}
	for move in moves:
		var square := move >> 6 & 63
		if !shown.has(square): add_sprite(dots, PIECE_MOVE, square)
		shown[square] = true


func delete_dots() -> void:
	for child in dots.get_children():
		child.queue_free()


func add_sprite(parent: Node, texture: Texture2D, square: int) -> void:
	var holder = TEXTURE_HOLDER.instantiate()
	parent.add_child(holder)
	holder.texture = texture
	holder.global_position = square_center(square)

extends CanvasLayer

signal two_players_chosen
signal computer_chosen(level: ChessAI.Level, play_white: bool)
signal quick_match_chosen
signal create_room_chosen
signal join_room_chosen(code: String)
signal online_cancelled

@onready var pages := {
	"home": %Home,
	"computer": %Computer,
	"online": %Online,
	"waiting": %Waiting,
}
@onready var code_input: LineEdit = %CodeInput
@onready var online_error: Label = %OnlineError
@onready var waiting_text: Label = %WaitingText
@onready var room_code: Label = %RoomCode
@onready var waiting_hint: Label = %WaitingHint

var level := ChessAI.Level.MEDIUM
var side := 0 # 0 white, 1 black, 2 random
var in_quick_match := false


func _ready() -> void:
	%ComputerButton.pressed.connect(_show_page.bind("computer"))
	%OnlineButton.pressed.connect(_open_online)
	%TwoPlayersButton.pressed.connect(two_players_chosen.emit)

	for i in 3:
		%Levels.get_child(i).pressed.connect(func(): level = i as ChessAI.Level)
		%Sides.get_child(i).pressed.connect(func(): side = i)
	%StartButton.pressed.connect(func(): computer_chosen.emit(level, side == 0 || side == 2 && randi() % 2 == 0))
	%ComputerBack.pressed.connect(_show_page.bind("home"))

	%QuickButton.pressed.connect(func(): _connect_with(quick_match_chosen, true))
	%CreateButton.pressed.connect(func(): _connect_with(create_room_chosen, false))
	%JoinButton.pressed.connect(_join)
	code_input.text_submitted.connect(func(_text): _join())
	code_input.text_changed.connect(_on_code_changed)
	%OnlineBack.pressed.connect(_show_page.bind("home"))
	%CancelButton.pressed.connect(_cancel_online)


func open() -> void:
	visible = true
	_show_page("home")


func close() -> void:
	visible = false


func show_connecting() -> void:
	waiting_text.text = "CONNECTING..."
	room_code.text = ""
	waiting_hint.text = "THE SERVER CAN TAKE A MINUTE TO WAKE UP"
	_show_page("waiting")


func show_waiting(code: String) -> void:
	waiting_text.text = "LOOKING FOR AN OPPONENT..." if in_quick_match else "WAITING FOR YOUR FRIEND..."
	room_code.text = code
	waiting_hint.text = "OR GIVE A FRIEND THIS CODE" if in_quick_match else "GIVE THEM THIS CODE"
	_show_page("waiting")


func show_online_error(message: String) -> void:
	online_error.text = message
	_show_page("online")


func _show_page(page_name: String) -> void:
	for key in pages: pages[key].visible = key == page_name


func _open_online() -> void:
	online_error.text = ""
	_show_page("online")


func _connect_with(chosen: Signal, quick: bool) -> void:
	in_quick_match = quick
	show_connecting()
	chosen.emit()


func _join() -> void:
	if code_input.text.length() != 4:
		online_error.text = "CODES ARE 4 LETTERS"
		return
	show_connecting()
	join_room_chosen.emit(code_input.text)


func _on_code_changed(text: String) -> void:
	var caret := code_input.caret_column
	code_input.text = text.to_upper()
	code_input.caret_column = caret


func _cancel_online() -> void:
	online_cancelled.emit()
	_open_online()

class_name Online
extends Node

# talks to the room server in server/. the address is in
# project settings > online > server url (the .debug one is used when running from the editor)

signal waiting(code: String) # we have a room and need an opponent
signal started(playing_white: bool, moves: Array, opponent_here: bool)
signal move_received(move_name: String, number: int)
signal resigned(white_resigned: bool)
signal opponent_connection(online: bool)
signal opponent_left
signal rematch_offered
signal connection_lost # still trying to get back in
signal failed(message: String) # gave up, back to the menu

const PING_EVERY := 25.0
const RETRY_EVERY := 2.0
const CONNECT_TIMEOUT := 90.0 # a free server can take about a minute to wake up
const RECONNECT_TIMEOUT := 55.0 # the server holds a seat for 60 seconds

const ERRORS := {
	"no_such_room": "NO ROOM WITH THAT CODE",
	"room_full": "THAT GAME ALREADY STARTED",
	"server_full": "THE SERVER IS FULL, TRY LATER",
	"game_gone": "THAT GAME IS OVER",
}

var _socket: WebSocketPeer = null
var _greeting := {} # sent as soon as the socket opens
var _greeted := false
var _code := ""
var _token := ""
var _give_up_in := 0.0
var _retry_in := 0.0
var _ping_in := PING_EVERY


func _ready() -> void:
	set_process(false)


func quick_match() -> void:
	_begin({"t": "quick"})


func create_room() -> void:
	_begin({"t": "create"})


func join_room(code: String) -> void:
	_begin({"t": "join", "code": code})


func send_move(move_name: String, number: int) -> void:
	_send({"t": "move", "m": move_name, "n": number})


func resign() -> void:
	_send({"t": "resign"})


func rematch() -> void:
	_send({"t": "rematch"})


func leave() -> void:
	if _socket != null:
		_send({"t": "leave"})
		_socket.close()
	_stop()


func is_active() -> bool:
	return is_processing()


func _begin(greeting: Dictionary) -> void:
	leave()
	_greeting = greeting
	_give_up_in = CONNECT_TIMEOUT
	set_process(true)
	_open()


func _open() -> void:
	_greeted = false
	_retry_in = RETRY_EVERY
	_ping_in = PING_EVERY
	_socket = WebSocketPeer.new()
	if _socket.connect_to_url(ProjectSettings.get_setting_with_override("online/server_url")) != OK:
		_socket = null


func _stop() -> void:
	_socket = null
	_code = ""
	_token = ""
	set_process(false)


func _send(message: Dictionary) -> void:
	if _socket != null && _socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_socket.send_text(JSON.stringify(message))


func _process(delta: float) -> void:
	if !_greeted:
		_give_up_in -= delta
		if _give_up_in <= 0.0:
			_fail("COULDN'T REACH THE SERVER")
			return

	if _socket == null:
		_retry_in -= delta
		if _retry_in <= 0.0: _open()
		return

	_socket.poll()
	match _socket.get_ready_state():
		WebSocketPeer.STATE_OPEN:
			if !_greeted:
				_greeted = true
				_send(_greeting)
			_ping_in -= delta
			if _ping_in <= 0.0:
				_ping_in = PING_EVERY
				_send({"t": "ping"})
			_read_messages()
		WebSocketPeer.STATE_CLOSED:
			_read_messages()
			if is_processing(): _dropped()


func _read_messages() -> void:
	# a handler may leave the game and clear the socket halfway through
	while _socket != null && _socket.get_available_packet_count() > 0:
		var message = JSON.parse_string(_socket.get_packet().get_string_from_utf8())
		if message is Dictionary: _handle(message)


func _dropped() -> void:
	_socket = null
	_retry_in = RETRY_EVERY
	if _greeted:
		# we were in, so try to get the same seat back
		_greeted = false
		_give_up_in = RECONNECT_TIMEOUT
		if _token != "": _greeting = {"t": "rejoin", "code": _code, "token": _token}
		connection_lost.emit()


func _fail(message: String) -> void:
	leave()
	failed.emit(message)


func _handle(message: Dictionary) -> void:
	match message.get("t"):
		"waiting":
			_code = message.code
			_token = message.token
			waiting.emit(_code)
		"start":
			_code = message.code
			_token = message.token
			started.emit(message.color == "w", message.moves, message.opponent)
			if message.resigned != null: resigned.emit(message.resigned == "w")
		"move":
			move_received.emit(str(message.m), int(message.n))
		"resigned":
			resigned.emit(message.color == "w")
		"opponent":
			opponent_connection.emit(message.online)
		"opponent_left":
			opponent_left.emit()
		"rematch_offer":
			rematch_offered.emit()
		"error":
			_fail(ERRORS.get(message.reason, "SOMETHING WENT WRONG"))

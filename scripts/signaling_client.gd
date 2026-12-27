extends Node

signal connected
signal room_created(code: String, url: String)
signal room_joined(code: String, url: String)
signal host_ready(peer_id: int)
signal room_closed
signal leave_confirmed
signal error_message(text: String)
signal disconnected

var socket: WebSocketPeer = null
var pending_message: Dictionary = {}
var was_open := false
var closing := false


func connect_relay(url: String) -> Error:
	close()
	closing = false
	socket = WebSocketPeer.new()
	var err := socket.connect_to_url(url)
	if err != OK:
		socket = null
		error_message.emit("Could not connect to the relay.")
	return err


func create_room() -> void:
	pending_message = {"type": "create_room"}
	_send_pending()


func join_room(code: String) -> void:
	pending_message = {"type": "join_room", "code": code}
	_send_pending()


func send_message(message: Dictionary) -> bool:
	if socket == null or socket.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return false
	socket.send_text(JSON.stringify(message))
	return true


func close() -> void:
	closing = true
	pending_message.clear()
	was_open = false
	if socket != null:
		socket.close()
		socket = null


func _process(_delta: float) -> void:
	if socket == null:
		return
	socket.poll()
	while socket.get_available_packet_count() > 0:
		_on_packet(socket.get_packet())
	var state := socket.get_ready_state()
	if state == WebSocketPeer.STATE_OPEN:
		if not was_open:
			was_open = true
			connected.emit()
			_send_pending()
	elif state == WebSocketPeer.STATE_CLOSED:
		socket = null
		was_open = false
		if not closing:
			disconnected.emit()


func _send_pending() -> void:
	if pending_message.is_empty():
		return
	if send_message(pending_message):
		pending_message.clear()


func _on_packet(packet: PackedByteArray) -> void:
	var message = JSON.parse_string(packet.get_string_from_utf8())
	if not message is Dictionary:
		error_message.emit("The relay sent an invalid message.")
		return
	match message.get("type", ""):
		"room_created":
			room_created.emit(message.get("code", ""), message.get("url", ""))
		"room_joined":
			room_joined.emit(message.get("code", ""), message.get("url", ""))
		"host_ready":
			host_ready.emit(int(message.get("peer_id", 0)))
		"room_closed":
			room_closed.emit()
		"leave_ack":
			leave_confirmed.emit()
		"error":
			error_message.emit(message.get("message", "Relay error."))

extends Node

const MAX_CONTROL_PACKET := 16384
const MAX_GAME_PACKET := 1048576
const MAX_ROOMS := 100
const MAX_PLAYERS := 4
const CODE_ALPHABET := "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
const NETWORK_COMMAND_SYS := 7
const SYS_COMMAND_ADD_PEER := 1
const SYS_COMMAND_DEL_PEER := 2
const SYS_COMMAND_RELAY := 3
const SYS_CMD_SIZE := 6
const COMMAND_MASK := 7

var bind_address := "127.0.0.1"
var control_port := 9080
var public_host := "127.0.0.1"
var public_scheme := "ws"
var room_port_start := 9100
var next_room_port := 9100
var free_ports: Array = []
var leave_queue: Array = []
var server: TCPServer = null
var clients: Dictionary = {}
var rooms: Dictionary = {}
var next_client_key := 1
var rng := RandomNumberGenerator.new()


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--bind="):
			bind_address = arg.trim_prefix("--bind=")
		elif arg.begins_with("--port="):
			control_port = arg.trim_prefix("--port=").to_int()
		elif arg.begins_with("--public-host="):
			public_host = arg.trim_prefix("--public-host=")
		elif arg.begins_with("--public-scheme="):
			public_scheme = arg.trim_prefix("--public-scheme=")
		elif arg.begins_with("--room-port-start="):
			room_port_start = arg.trim_prefix("--room-port-start=").to_int()
	next_room_port = room_port_start
	rng.randomize()
	server = TCPServer.new()
	var err := server.listen(control_port, bind_address)
	if err != OK:
		push_error("Relay could not listen on %s:%d (error %d)." % [bind_address, control_port, err])
		get_tree().quit(1)
		return
	print("RELAY_READY port=", control_port, " bind=", bind_address)


func _process(_delta: float) -> void:
	_accept_clients()
	for key in clients.keys():
		_poll_client(key)
	for code in rooms.keys():
		if rooms.has(code):
			_poll_room(code)
	_process_leave_queue()
	for key in clients.keys():
		_retry_pending_peer(key)


func _exit_tree() -> void:
	for code in rooms.keys():
		_close_room(code)
	if server != null:
		server.stop()


func _accept_clients() -> void:
	while server != null and server.is_connection_available():
		var tcp := server.take_connection()
		var socket := WebSocketPeer.new()
		var err := socket.accept_stream(tcp)
		if err != OK:
			tcp.disconnect_from_host()
			continue
		var key := next_client_key
		next_client_key += 1
		clients[key] = {
			"tcp": tcp,
			"socket": socket,
			"room": "",
			"peer_id": 0,
			"pending_type": "",
			"pending_peer": 0,
			"host": false,
		}


func _poll_client(key: int) -> void:
	if not clients.has(key):
		return
	var client: Dictionary = clients[key]
	var socket: WebSocketPeer = client["socket"]
	socket.poll()
	var state := socket.get_ready_state()
	if state == WebSocketPeer.STATE_OPEN:
		while socket.get_available_packet_count() > 0:
			var packet := socket.get_packet()
			if packet.size() > MAX_CONTROL_PACKET:
				_remove_client(key)
				return
			_handle_message(key, JSON.parse_string(packet.get_string_from_utf8()))
			if not clients.has(key):
				return
	elif state == WebSocketPeer.STATE_CLOSED:
		_remove_client(key)


func _handle_message(key: int, message) -> void:
	if not message is Dictionary:
		_send_error(key, "Invalid relay message.")
		return
	var client: Dictionary = clients[key]
	match message.get("type", ""):
		"create_room":
			if not client["room"].is_empty():
				_send_error(key, "Already in a room.")
				return
			_create_room(key)
		"join_room":
			if not client["room"].is_empty():
				_send_error(key, "Already in a room.")
				return
			_join_room(key, str(message.get("code", "")).to_upper())
		"host_ready", "member_ready":
			_mark_pending_peer(key, message)
		"leave_room":
			_queue_leave(key)
		"ping":
			_send(key, {"type": "pong"})
		_:
			_send_error(key, "Unknown relay message.")


func _create_room(key: int) -> void:
	var port := _allocate_port()
	if port < 0:
		_send_error(key, "The relay is full.")
		return
	var room_server := TCPServer.new()
	var err := room_server.listen(port, bind_address)
	if err != OK:
		free_ports.append(port)
		_send_error(key, "Could not allocate a room port.")
		return
	var code := _unique_code()
	rooms[code] = {
		"server": room_server,
		"port": port,
		"clients": {key: true},
		"host_key": key,
		"host_peer_id": 0,
		"members": {},
		"game_peers": {},
		"pending": [],
	}
	clients[key]["room"] = code
	clients[key]["host"] = true
	_send(key, {"type": "room_created", "code": code, "url": _room_url(port)})
	print("ROOM_CREATED code=", code, " port=", port)


func _join_room(key: int, code: String) -> void:
	if not rooms.has(code):
		_send_error(key, "Room not found. Check the code.")
		return
	var room: Dictionary = rooms[code]
	if room["clients"].size() >= MAX_PLAYERS:
		_send_error(key, "Room is full.")
		return
	room["clients"][key] = true
	clients[key]["room"] = code
	_send(key, {"type": "room_joined", "code": code, "url": _room_url(room["port"])})
	if int(room["host_peer_id"]) > 0:
		_send(key, {"type": "host_ready", "peer_id": room["host_peer_id"]})
	print("ROOM_JOINED code=", code, " players=", room["clients"].size())


func _mark_pending_peer(key: int, message: Dictionary) -> void:
	var client: Dictionary = clients[key]
	var code: String = client["room"]
	if code.is_empty() or not rooms.has(code):
		_send_error(key, "Join a room first.")
		return
	var message_type: String = message.get("type", "")
	if message_type == "host_ready" and key != int(rooms[code]["host_key"]):
		_send_error(key, "Only the host can assign the host peer.")
		return
	var peer_id := int(message.get("peer_id", 0))
	if peer_id <= 1:
		_send_error(key, "Invalid game peer ID.")
		return
	client["pending_type"] = message_type
	client["pending_peer"] = peer_id
	_retry_pending_peer(key)


func _retry_pending_peer(key: int) -> void:
	if not clients.has(key):
		return
	var client: Dictionary = clients[key]
	var pending_type: String = client["pending_type"]
	if pending_type.is_empty():
		return
	var code: String = client["room"]
	if code.is_empty() or not rooms.has(code):
		client["pending_type"] = ""
		return
	var room: Dictionary = rooms[code]
	var peer_id := int(client["pending_peer"])
	if not room["game_peers"].has(peer_id):
		return
	client["pending_type"] = ""
	client["peer_id"] = peer_id
	room["members"][peer_id] = key
	if pending_type == "host_ready":
		room["host_peer_id"] = peer_id
		for member_key in room["clients"].keys():
			_send(member_key, {"type": "host_ready", "peer_id": peer_id})
		print("ROOM_HOST_READY code=", code, " peer=", peer_id)


func _queue_leave(key: int) -> void:
	if not leave_queue.has(key):
		leave_queue.append(key)


func _process_leave_queue() -> void:
	if leave_queue.is_empty():
		return
	var key: int = leave_queue.pop_front()
	if clients.has(key):
		_remove_client(key)


func _poll_room(code: String) -> void:
	var room: Dictionary = rooms[code]
	while room["server"].is_connection_available():
		var tcp: StreamPeerTCP = room["server"].take_connection()
		var socket := WebSocketPeer.new()
		var err := socket.accept_stream(tcp)
		if err == OK:
			room["pending"].append({"tcp": tcp, "socket": socket})
		else:
			tcp.disconnect_from_host()
	var still_pending: Array = []
	for member in room["pending"]:
		var socket: WebSocketPeer = member["socket"]
		socket.poll()
		var state := socket.get_ready_state()
		if state == WebSocketPeer.STATE_OPEN:
			_accept_game_peer(room, member)
		elif state == WebSocketPeer.STATE_CLOSED:
			member["tcp"].disconnect_from_host()
		else:
			still_pending.append(member)
	room["pending"] = still_pending
	for peer_id in room["game_peers"].keys():
		if not room["game_peers"].has(peer_id):
			continue
		var member: Dictionary = room["game_peers"][peer_id]
		var socket: WebSocketPeer = member["socket"]
		socket.poll()
		while socket.get_ready_state() == WebSocketPeer.STATE_OPEN and socket.get_available_packet_count() > 0:
			var packet := socket.get_packet()
			if packet.size() > MAX_GAME_PACKET:
				_remove_game_peer(room, peer_id)
				break
			_route_game_packet(room, peer_id, packet)
		if room["game_peers"].has(peer_id) and socket.get_ready_state() == WebSocketPeer.STATE_CLOSED:
			_remove_game_peer(room, peer_id)


func _accept_game_peer(room: Dictionary, member: Dictionary) -> void:
	if room["game_peers"].size() >= MAX_PLAYERS:
		member["socket"].close()
		return
	var peer_id := _unique_peer_id(room)
	member["peer_id"] = peer_id
	room["game_peers"][peer_id] = member
	_send_game_packet(member, _peer_id_packet(peer_id))
	for other_id in room["game_peers"].keys():
		if other_id == peer_id:
			continue
		_send_game_packet(room["game_peers"][other_id], _system_packet(SYS_COMMAND_ADD_PEER, peer_id))
		_send_game_packet(member, _system_packet(SYS_COMMAND_ADD_PEER, other_id))


func _remove_game_peer(room: Dictionary, peer_id: int) -> void:
	if not room["game_peers"].has(peer_id):
		return
	var member: Dictionary = room["game_peers"][peer_id]
	member["socket"].close()
	room["game_peers"].erase(peer_id)
	var packet := _system_packet(SYS_COMMAND_DEL_PEER, peer_id)
	for other_id in room["game_peers"].keys():
		_send_game_packet(room["game_peers"][other_id], packet)


func _route_game_packet(room: Dictionary, sender_id: int, packet: PackedByteArray) -> void:
	if packet.size() < SYS_CMD_SIZE or (packet[0] & COMMAND_MASK) != NETWORK_COMMAND_SYS or packet[1] != SYS_COMMAND_RELAY:
		return
	var destination := packet.decode_s32(2)
	var outgoing := _system_packet(SYS_COMMAND_RELAY, sender_id)
	outgoing.append_array(packet.slice(SYS_CMD_SIZE))
	if destination > 0:
		if room["game_peers"].has(destination):
			_send_game_packet(room["game_peers"][destination], outgoing)
		return
	var excluded := -destination
	for peer_id in room["game_peers"].keys():
		if peer_id == sender_id or peer_id == excluded:
			continue
		_send_game_packet(room["game_peers"][peer_id], outgoing)


func _peer_id_packet(peer_id: int) -> PackedByteArray:
	var packet := PackedByteArray()
	packet.resize(4)
	packet.encode_s32(0, peer_id)
	return packet


func _system_packet(command: int, peer_id: int) -> PackedByteArray:
	var packet := PackedByteArray()
	packet.resize(SYS_CMD_SIZE)
	packet[0] = NETWORK_COMMAND_SYS
	packet[1] = command
	packet.encode_s32(2, peer_id)
	return packet


func _send_game_packet(member: Dictionary, packet: PackedByteArray) -> void:
	var socket: WebSocketPeer = member["socket"]
	if socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
		socket.put_packet(packet)


func _unique_peer_id(room: Dictionary) -> int:
	var peer_id := 0
	while peer_id <= 1 or room["game_peers"].has(peer_id) or room["members"].has(peer_id):
		peer_id = rng.randi_range(2, 2147483647)
	return peer_id


func _remove_client(key: int) -> void:
	if not clients.has(key):
		return
	var client: Dictionary = clients[key]
	var code: String = client["room"]
	var was_host: bool = client["host"]
	var peer_id := int(client["peer_id"])
	if peer_id > 0 and rooms.has(code):
		_remove_game_peer(rooms[code], peer_id)
	_send(key, {"type": "leave_ack"})
	client["socket"].close()
	clients.erase(key)
	if code.is_empty() or not rooms.has(code):
		return
	var room: Dictionary = rooms[code]
	room["clients"].erase(key)
	if peer_id > 0:
		room["members"].erase(peer_id)
	if was_host:
		_close_room(code)
		return
	if clients.has(int(room["host_key"])):
		_send(int(room["host_key"]), {"type": "member_left", "peer_id": peer_id})
	if room["clients"].is_empty():
		_close_room(code)


func _close_room(code: String) -> void:
	if not rooms.has(code):
		return
	var room: Dictionary = rooms[code]
	for key in room["clients"].keys():
		if clients.has(key):
			clients[key]["room"] = ""
			_send(key, {"type": "room_closed"})
	for member in room["pending"]:
		member["socket"].close()
	for peer_id in room["game_peers"].keys():
		room["game_peers"][peer_id]["socket"].close()
	room["server"].stop()
	rooms.erase(code)
	free_ports.append(int(room["port"]))
	free_ports.sort()
	print("ROOM_CLOSED code=", code)


func _allocate_port() -> int:
	if not free_ports.is_empty():
		return free_ports.pop_front()
	if next_room_port >= room_port_start + MAX_ROOMS:
		return -1
	var port := next_room_port
	next_room_port += 1
	return port


func _unique_code() -> String:
	var code := ""
	while code.is_empty() or rooms.has(code):
		code = ""
		for i in range(6):
			code += CODE_ALPHABET[rng.randi_range(0, CODE_ALPHABET.length() - 1)]
	return code


func _room_url(port: int) -> String:
	return "%s://%s:%d" % [public_scheme, public_host, port]


func _send(key: int, message: Dictionary) -> void:
	if not clients.has(key):
		return
	var socket: WebSocketPeer = clients[key]["socket"]
	if socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
		socket.send_text(JSON.stringify(message))


func _send_error(key: int, text: String) -> void:
	_send(key, {"type": "error", "message": text})

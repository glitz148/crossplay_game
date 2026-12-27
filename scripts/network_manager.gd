extends Node

signal players_changed
signal connection_succeeded
signal connection_failed
signal disconnected_from_server
signal game_started
signal room_changed
signal returned_to_lobby
signal left_game
signal room_code_ready(code: String)

const LevelDataScript := preload("res://scripts/level_data.gd")
const OnlineConfigScript := preload("res://scripts/online_config.gd")
const SignalingClientScript := preload("res://scripts/signaling_client.gd")

const DEFAULT_PORT := 7000
const MAX_PLAYERS := 4
const TRANSPORT_LAN := "lan"
const TRANSPORT_RELAY := "relay"
const RELAY_TIMEOUT_MSEC := 20000
const PLAYER_COLORS := [
	Color("e74c3c"),
	Color("3498db"),
	Color("2ecc71"),
	Color("f1c40f"),
]

var players: Dictionary = {}
var local_name := "Player"
var is_host := false
var game_in_progress := false
var online := false
var current_room := 0
var transport := TRANSPORT_LAN
var host_peer_id := 1
var room_code := ""
var last_error := ""
var signaling: Node = null
var game_peer: MultiplayerPeer = null
var registration_sent := false
var session_active := false
var connect_deadline := 0
var leaving := false


func _ready() -> void:
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


func _process(_delta: float) -> void:
	if transport != TRANSPORT_RELAY or not online:
		return
	if not session_active and connect_deadline > 0 and Time.get_ticks_msec() > connect_deadline:
		_fail_relay("Connection timed out. Check the room code and relay connection.")
		return
	_try_finish_relay_connection()


func is_online() -> bool:
	return online


func host_game(player_name: String) -> bool:
	_finish_leave_game()
	local_name = player_name
	transport = TRANSPORT_LAN
	host_peer_id = 1
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(DEFAULT_PORT, MAX_PLAYERS - 1)
	if err != OK:
		return false
	multiplayer.multiplayer_peer = peer
	online = true
	is_host = true
	session_active = true
	game_in_progress = false
	current_room = 0
	players = {1: {"name": local_name, "color_index": 0}}
	players_changed.emit()
	return true


func join_game(address: String, player_name: String) -> bool:
	_finish_leave_game()
	local_name = player_name
	transport = TRANSPORT_LAN
	host_peer_id = 1
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(address, DEFAULT_PORT)
	if err != OK:
		return false
	multiplayer.multiplayer_peer = peer
	online = true
	is_host = false
	session_active = false
	game_in_progress = false
	current_room = 0
	players = {}
	return true


func host_online(player_name: String) -> bool:
	_finish_leave_game()
	local_name = player_name
	transport = TRANSPORT_RELAY
	is_host = true
	online = false
	session_active = false
	registration_sent = false
	host_peer_id = 0
	players = {}
	if not _start_signaling():
		return false
	signaling.create_room()
	return true


func join_online(code: String, player_name: String) -> bool:
	var normalized := code.strip_edges().to_upper()
	if normalized.length() != 6:
		last_error = "Enter the 6-character room code."
		return false
	_finish_leave_game()
	local_name = player_name
	transport = TRANSPORT_RELAY
	is_host = false
	online = false
	session_active = false
	registration_sent = false
	host_peer_id = 0
	room_code = normalized
	players = {}
	if not _start_signaling():
		return false
	signaling.join_room(normalized)
	return true


func _start_signaling() -> bool:
	signaling = SignalingClientScript.new()
	add_child(signaling)
	signaling.room_created.connect(_on_room_created)
	signaling.room_joined.connect(_on_room_joined)
	signaling.host_ready.connect(_on_relay_host_ready)
	signaling.room_closed.connect(_on_relay_closed)
	signaling.leave_confirmed.connect(_on_leave_confirmed)
	signaling.error_message.connect(_on_relay_error)
	signaling.disconnected.connect(_on_relay_disconnected)
	var err: Error = signaling.connect_relay(OnlineConfigScript.relay_url())
	if err != OK:
		_fail_relay("Could not connect to the relay.")
		return false
	return true


func _on_room_created(code: String, url: String) -> void:
	room_code = code
	room_code_ready.emit(code)
	_connect_relay_game(url)


func _on_room_joined(code: String, url: String) -> void:
	room_code = code
	room_code_ready.emit(code)
	_connect_relay_game(url)


func _connect_relay_game(url: String) -> void:
	var peer := WebSocketMultiplayerPeer.new()
	var err := peer.create_client(url)
	if err != OK:
		_fail_relay("Could not connect to the game room.")
		return
	game_peer = peer
	multiplayer.multiplayer_peer = peer
	online = true
	connect_deadline = Time.get_ticks_msec() + RELAY_TIMEOUT_MSEC


func _on_relay_host_ready(peer_id: int) -> void:
	if transport != TRANSPORT_RELAY:
		return
	host_peer_id = peer_id
	set_multiplayer_authority(peer_id)
	_try_finish_relay_connection()


func _try_finish_relay_connection() -> void:
	if leaving:
		return
	if transport != TRANSPORT_RELAY or not online or session_active or host_peer_id <= 0:
		return
	var my_id := multiplayer.get_unique_id()
	if my_id <= 0:
		return
	if is_host:
		if my_id != host_peer_id:
			return
		session_active = true
		registration_sent = true
		connect_deadline = 0
		if players.is_empty():
			players = {host_peer_id: {"name": local_name, "color_index": 0}}
		players_changed.emit()
		return
	if registration_sent or not multiplayer.get_peers().has(host_peer_id):
		return
	registration_sent = true
	rpc_id(host_peer_id, "register_player", local_name)


func leave_game() -> void:
	if transport == TRANSPORT_RELAY and online and session_active and not leaving:
		leaving = true
		if signaling != null:
			signaling.send_message({"type": "leave_room", "code": room_code})
		get_tree().create_timer(1.0).timeout.connect(_finish_leave_game)
		return
	_finish_leave_game()


func _finish_leave_game() -> void:
	var was_active := online or signaling != null or transport == TRANSPORT_RELAY
	leaving = true
	online = false
	is_host = false
	transport = TRANSPORT_LAN
	players = {}
	session_active = false
	if multiplayer.multiplayer_peer != null:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = null
	game_peer = null
	if signaling != null:
		signaling.close()
		if signaling.get_parent() == self:
			remove_child(signaling)
		signaling.queue_free()
		signaling = null
	game_in_progress = false
	current_room = 0
	host_peer_id = 1
	room_code = ""
	registration_sent = false
	connect_deadline = 0
	last_error = ""
	set_multiplayer_authority(1)
	leaving = false
	if was_active:
		players_changed.emit()
		left_game.emit()


func broadcast_rpc(node: Node, method: StringName, arguments: Array = []) -> void:
	var target := -1 if transport == TRANSPORT_RELAY else 0
	node.get_multiplayer().rpc(target, node, method, arguments)


func start_game() -> void:
	if not is_host or not online or not session_active:
		return
	game_in_progress = true
	current_room = 0
	broadcast_rpc(self, "start_game_all", [players, current_room])


func advance_room() -> void:
	if not is_host or not online:
		return
	if current_room + 1 < LevelDataScript.ROOMS.size():
		current_room += 1
		broadcast_rpc(self, "room_changed_all", [current_room])
	else:
		return_to_lobby()


func return_to_lobby() -> void:
	if not is_host or not online:
		return
	game_in_progress = false
	broadcast_rpc(self, "return_to_lobby_all")


func _on_peer_disconnected(id: int) -> void:
	if leaving:
		return
	if transport == TRANSPORT_RELAY and not is_host and id == host_peer_id:
		_finish_leave_game()
		last_error = "The host left the room."
		disconnected_from_server.emit()
		return
	if not players.has(id):
		return
	players.erase(id)
	players_changed.emit()
	if is_host and online:
		broadcast_rpc(self, "receive_players", [players])


func _on_connected_to_server() -> void:
	if leaving:
		return
	if transport == TRANSPORT_RELAY:
		if signaling != null:
			signaling.send_message({
				"type": "host_ready" if is_host else "member_ready",
				"code": room_code,
				"peer_id": multiplayer.get_unique_id(),
			})
		_try_finish_relay_connection()
		return
	registration_sent = true
	rpc_id(host_peer_id, "register_player", local_name)
	session_active = true
	connection_succeeded.emit()


func _on_connection_failed() -> void:
	if leaving:
		return
	if transport == TRANSPORT_RELAY:
		_fail_relay("Could not connect to the game room.")
		return
	online = false
	players = {}
	if multiplayer.multiplayer_peer != null:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = null
	connection_failed.emit()


func _on_server_disconnected() -> void:
	if leaving:
		return
	if transport == TRANSPORT_RELAY:
		_finish_leave_game()
		last_error = "Disconnected from the room relay."
		disconnected_from_server.emit()
		return
	online = false
	is_host = false
	game_in_progress = false
	current_room = 0
	players = {}
	multiplayer.multiplayer_peer = null
	players_changed.emit()
	disconnected_from_server.emit()


func _on_relay_error(text: String) -> void:
	if leaving:
		return
	if transport == TRANSPORT_RELAY:
		_fail_relay(text)


func _on_relay_disconnected() -> void:
	if leaving:
		return
	if transport == TRANSPORT_RELAY:
		_fail_relay("Disconnected from the relay.")


func _on_relay_closed() -> void:
	if leaving:
		return
	if transport != TRANSPORT_RELAY:
		return
	if session_active:
		_finish_leave_game()
		last_error = "The host closed the room."
		disconnected_from_server.emit()
	else:
		_fail_relay("The room closed before the connection completed.")


func _on_leave_confirmed() -> void:
	if leaving:
		_finish_leave_game()


func _fail_relay(text: String) -> void:
	if transport != TRANSPORT_RELAY:
		return
	_finish_leave_game()
	last_error = text
	connection_failed.emit()


@rpc("any_peer", "call_remote", "reliable")
func register_player(player_name: String) -> void:
	if not is_host or not online:
		return
	var sender := multiplayer.get_remote_sender_id()
	if players.has(sender) or players.size() >= MAX_PLAYERS:
		return
	players[sender] = {
		"name": _unique_name(player_name),
		"color_index": _free_color_index(),
	}
	broadcast_rpc(self, "receive_players", [players])
	if game_in_progress:
		rpc_id(sender, "start_game_all", players, current_room)
	players_changed.emit()


@rpc("authority", "call_remote", "reliable")
func receive_players(player_list: Dictionary) -> void:
	players = player_list
	players_changed.emit()
	if transport == TRANSPORT_RELAY and not is_host and not session_active and players.has(multiplayer.get_unique_id()):
		session_active = true
		connect_deadline = 0
		connection_succeeded.emit()


@rpc("authority", "call_local", "reliable")
func start_game_all(player_list: Dictionary, room_index: int) -> void:
	players = player_list
	current_room = room_index
	game_in_progress = true
	game_started.emit()


@rpc("authority", "call_local", "reliable")
func room_changed_all(room_index: int) -> void:
	current_room = room_index
	room_changed.emit()


@rpc("authority", "call_local", "reliable")
func return_to_lobby_all() -> void:
	game_in_progress = false
	returned_to_lobby.emit()


func _unique_name(base: String) -> String:
	var taken := {}
	for id in players:
		taken[players[id]["name"]] = true
	var candidate := base
	var suffix := 2
	while taken.has(candidate):
		candidate = "%s (%d)" % [base, suffix]
		suffix += 1
	return candidate


func _free_color_index() -> int:
	var used := {}
	for id in players:
		used[players[id]["color_index"]] = true
	for i in range(PLAYER_COLORS.size()):
		if not used.has(i):
			return i
	return 0

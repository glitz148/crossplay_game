extends Node

signal players_changed
signal connection_succeeded
signal connection_failed
signal disconnected_from_server
signal game_started
signal room_changed
signal returned_to_lobby
signal left_game

const LevelDataScript := preload("res://scripts/level_data.gd")

const DEFAULT_PORT := 7000
const MAX_PLAYERS := 4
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


func _ready() -> void:
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


func is_online() -> bool:
	return online


func host_game(player_name: String) -> bool:
	leave_game()
	local_name = player_name
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(DEFAULT_PORT, MAX_PLAYERS - 1)
	if err != OK:
		return false
	multiplayer.multiplayer_peer = peer
	online = true
	is_host = true
	game_in_progress = false
	current_room = 0
	players = {1: {"name": local_name, "color_index": 0}}
	players_changed.emit()
	return true


func join_game(address: String, player_name: String) -> bool:
	leave_game()
	local_name = player_name
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(address, DEFAULT_PORT)
	if err != OK:
		return false
	multiplayer.multiplayer_peer = peer
	online = true
	is_host = false
	game_in_progress = false
	current_room = 0
	players = {}
	return true


func leave_game() -> void:
	var was_online := online
	online = false
	is_host = false
	game_in_progress = false
	current_room = 0
	players = {}
	if multiplayer.multiplayer_peer != null:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = null
	if was_online:
		players_changed.emit()
		left_game.emit()


func start_game() -> void:
	if not is_host or not online:
		return
	game_in_progress = true
	current_room = 0
	rpc("start_game_all", players, current_room)


func advance_room() -> void:
	if not is_host or not online:
		return
	if current_room + 1 < LevelDataScript.ROOMS.size():
		current_room += 1
		rpc("room_changed_all", current_room)
	else:
		return_to_lobby()


func return_to_lobby() -> void:
	if not is_host or not online:
		return
	game_in_progress = false
	rpc("return_to_lobby_all")


func _on_peer_disconnected(id: int) -> void:
	if not players.has(id):
		return
	players.erase(id)
	players_changed.emit()
	if is_host and online:
		rpc("receive_players", players)


func _on_connected_to_server() -> void:
	rpc_id(1, "register_player", local_name)
	connection_succeeded.emit()


func _on_connection_failed() -> void:
	online = false
	players = {}
	if multiplayer.multiplayer_peer != null:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = null
	connection_failed.emit()


func _on_server_disconnected() -> void:
	online = false
	is_host = false
	game_in_progress = false
	current_room = 0
	players = {}
	multiplayer.multiplayer_peer = null
	players_changed.emit()
	disconnected_from_server.emit()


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
	rpc("receive_players", players)
	if game_in_progress:
		rpc_id(sender, "start_game_all", players, current_room)
	players_changed.emit()


@rpc("authority", "call_remote", "reliable")
func receive_players(player_list: Dictionary) -> void:
	players = player_list
	players_changed.emit()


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

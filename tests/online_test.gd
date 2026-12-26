extends Node

var role := ""
var room_code := ""
var expected_players := 2
var actor := false
var failures := 0
var main_node = null


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--role="):
			role = arg.trim_prefix("--role=")
		elif arg.begins_with("--code="):
			room_code = arg.trim_prefix("--code=")
		elif arg.begins_with("--players="):
			expected_players = arg.trim_prefix("--players=").to_int()
		elif arg == "--actor":
			actor = true
	NetworkManager.room_code_ready.connect(_on_room_code_ready)
	main_node = preload("res://scenes/main.tscn").instantiate()
	add_child(main_node)
	print("ONLINE TEST START role=", role)
	if role == "host":
		await _run_host()
	elif role == "client":
		await _run_client()
	else:
		_check(false, "unknown role")
	print("ONLINE TEST DONE role=", role, " failures=", failures)
	get_tree().quit(1 if failures > 0 else 0)


func _on_room_code_ready(code: String) -> void:
	print("ROOM_CODE=", code)


func _check(condition: bool, label: String) -> void:
	if condition:
		print("TEST PASS: ", label)
	else:
		failures += 1
		print("TEST FAIL: ", label)
		if not NetworkManager.last_error.is_empty():
			print("NETWORK ERROR: ", NetworkManager.last_error)


func _poll(predicate: Callable, timeout: float) -> bool:
	var waited := 0.0
	while waited < timeout:
		if predicate.call():
			return true
		await get_tree().create_timer(0.1).timeout
		waited += 0.1
	return predicate.call()


func _wait_room(old_game, expected_index: int) -> bool:
	var old_id: int = old_game.get_instance_id()
	return await _poll(func() -> bool: return NetworkManager.current_room == expected_index and main_node.game != null and main_node.game.get_instance_id() != old_id, 10.0)


func _movement_ack_pos() -> Vector2:
	return Vector2(96, 96)


func _relay_objectives_done(game) -> bool:
	if not game._objectives_complete():
		return false
	for open in game.gate_open_states:
		if not open:
			return false
	return true


func _activate_relay_switches(game) -> bool:
	game.local_player.position = game.player_spawn.get(game.local_player.peer_id, Vector2(128, 128))
	await get_tree().create_timer(0.2).timeout
	for i in range(game.switch_positions.size()):
		game.local_player.position = game.switch_positions[i]
		var activated: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.switch_states[i], 4.0)
		if not activated:
			return false
	return _relay_objectives_done(game)


func _run_host() -> void:
	_check(NetworkManager.host_online("RelayHost"), "host starts online room creation")
	var ready: bool = await _poll(func() -> bool: return NetworkManager.session_active, 10.0)
	_check(ready, "relay host session becomes ready")
	_check(NetworkManager.room_code.length() == 6, "host receives a 6-character room code")
	_check(NetworkManager.host_peer_id == multiplayer.get_unique_id(), "relay host keeps its assigned peer authority")
	var registered: bool = await _poll(func() -> bool: return NetworkManager.players.size() == expected_players, 15.0)
	_check(registered, "host registers room-code clients")
	if not registered:
		return
	NetworkManager.start_game()
	var game_ready: bool = await _poll(func() -> bool: return main_node.game != null, 10.0)
	_check(game_ready, "room-code client receives game start")
	if not game_ready:
		return
	var game = main_node.game
	_check(game.get_multiplayer_authority() == NetworkManager.host_peer_id, "game uses dynamic relay host authority")
	var remote = null
	for player in game.players_node.get_children():
		if player.peer_id != multiplayer.get_unique_id():
			remote = player
			break
	_check(remote != null, "host finds relay client player")
	if remote == null:
		return
	var start_pos: Vector2 = remote.remote_target
	var moved: bool = await _poll(func() -> bool: return is_instance_valid(remote) and remote.remote_target.distance_to(start_pos) > 40.0, 10.0)
	_check(moved, "relay forwards client movement to host")
	var movement_ack := _movement_ack_pos()
	var all_acknowledged: bool = await _poll(func() -> bool:
		for player in game.players_node.get_children():
			if player.peer_id != multiplayer.get_unique_id() and player.remote_target.distance_to(movement_ack) > 30.0:
				return false
		return true, 10.0)
	_check(all_acknowledged, "all relay clients acknowledge movement")
	if not all_acknowledged:
		return
	for target_room in range(1, 4):
		var old_game = game
		game.win_timer = 0.5
		var advanced: bool = await _wait_room(old_game, target_room)
		_check(advanced, "relay advances to room %d" % (target_room + 1))
		if not advanced:
			return
		game = main_node.game
		for peer_id in game.player_spawn:
			game.invuln_until[peer_id] = game.enemy_time + 60.0
	_check(game.switch_positions.size() == 2, "relay switch room has two team switches")
	var switches_done: bool = await _poll(func() -> bool: return is_instance_valid(game) and _relay_objectives_done(game), 20.0)
	_check(switches_done, "relay host registers remote switch activation and opens gates")
	NetworkManager.return_to_lobby()
	var lobby: bool = await _poll(func() -> bool: return main_node.game == null and not NetworkManager.game_in_progress, 10.0)
	_check(lobby, "relay broadcasts return to lobby")
	var left: bool = await _poll(func() -> bool: return NetworkManager.players.size() == 1, 10.0)
	_check(left, "host sees room-code client disconnect")
	NetworkManager.leave_game()


func _run_client() -> void:
	_check(NetworkManager.join_online(room_code, "RelayClient"), "client starts joining with room code")
	var connected: bool = await _poll(func() -> bool: return NetworkManager.session_active and NetworkManager.players.size() == expected_players, 15.0)
	_check(connected, "client completes room-code registration")
	_check(NetworkManager.host_peer_id > 1 and NetworkManager.host_peer_id != multiplayer.get_unique_id(), "client learns dynamic host peer ID")
	if not connected:
		return
	var game_ready: bool = await _poll(func() -> bool: return main_node.game != null, 10.0)
	_check(game_ready, "client enters game through relay")
	if not game_ready:
		return
	var game = main_node.game
	_check(game.get_multiplayer_authority() == NetworkManager.host_peer_id, "client game trusts relay host authority")
	var start_pos: Vector2 = game.local_player.position
	Input.action_press("move_right")
	await get_tree().create_timer(0.8).timeout
	Input.action_release("move_right")
	_check(game.local_player.position.distance_to(start_pos) > 30.0, "client moves in relay game")
	game.local_player.position = _movement_ack_pos()
	for target_room in range(1, 4):
		var old_game = game
		var advanced: bool = await _wait_room(old_game, target_room)
		_check(advanced, "client advances with relay to room %d" % (target_room + 1))
		if not advanced:
			return
		game = main_node.game
	if actor:
		var activated: bool = await _activate_relay_switches(game)
		_check(activated, "remote client activates team switches through relay")
	else:
		var synced: bool = await _poll(func() -> bool: return is_instance_valid(game) and _relay_objectives_done(game), 20.0)
		_check(synced, "client sees relay switch and gate synchronization")
	var lobby: bool = await _poll(func() -> bool: return main_node.game == null and not NetworkManager.game_in_progress, 10.0)
	_check(lobby, "client receives relay return to lobby")
	NetworkManager.leave_game()

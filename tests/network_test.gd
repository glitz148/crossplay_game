extends Node

const HOST_ID := 1
const CLIENT_SPAWN_R1 := Vector2(224, 288)
const LevelDataScript := preload("res://scripts/level_data.gd")
const TouchControlsScript := preload("res://scripts/touch_controls.gd")

var role := ""
var failures := 0
var main_node = null


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--role="):
			role = arg.trim_prefix("--role=")
	print("TEST START role=", role, " rooms=", LevelDataScript.ROOMS.size())
	main_node = preload("res://scenes/main.tscn").instantiate()
	add_child(main_node)
	if role == "host":
		await _run_host()
	elif role == "client":
		TouchInput.enabled = true
		await _run_client()
	else:
		_check(false, "unknown role '%s'" % role)
	print("TEST DONE role=", role, " failures=", failures)
	get_tree().quit(1 if failures > 0 else 0)


func _check(condition: bool, label: String) -> void:
	if condition:
		print("TEST PASS: ", label)
	else:
		failures += 1
		print("TEST FAIL: ", label)


func _poll(predicate: Callable, timeout: float) -> bool:
	var waited := 0.0
	while waited < timeout:
		if predicate.call():
			return true
		await get_tree().create_timer(0.1).timeout
		waited += 0.1
	return predicate.call()


func _win(canvas_pos: Vector2) -> Vector2:
	return get_viewport().get_final_transform() * canvas_pos


func _find_remote_player(game):
	for player in game.players_node.get_children():
		if player.peer_id != HOST_ID:
			return player
	return null


func _wait_room_change(old_game, expected_index: int) -> bool:
	var old_id: int = old_game.get_instance_id()
	return await _poll(func() -> bool: return NetworkManager.current_room == expected_index and main_node.game != null and main_node.game.get_instance_id() != old_id, 10.0)


func _expected_enemies(room: int) -> int:
	return LevelDataScript.ROOMS[room]["enemies"].size()


func _expected_coins(room: int) -> int:
	var count := 0
	for row in LevelDataScript.ROOMS[room]["grid"]:
		count += row.count("C")
	return count


func _goal_pos(game, fraction: float) -> Vector2:
	var r: Rect2 = game.goal_rect
	return r.position + r.size * Vector2(fraction, 0.5)


func _all_coins(game) -> bool:
	for state in game.coin_collected:
		if not state:
			return false
	return true


func _hold_goal_until_solved(game, pos: Vector2, timeout: float) -> bool:
	var waited := 0.0
	while waited < timeout:
		if is_instance_valid(game) and game.solved:
			return true
		if is_instance_valid(game) and game.local_player != null:
			game.local_player.position = pos
		await get_tree().create_timer(0.2).timeout
		waited += 0.2
	return false


func _collect_all_coins(game, timeout: float) -> bool:
	var waited := 0.0
	while waited < timeout:
		var next := -1
		for i in range(game.coin_positions.size()):
			if not game.coin_collected[i]:
				next = i
				break
		if next == -1:
			return true
		game.local_player.position = game.coin_positions[next]
		await get_tree().create_timer(0.25).timeout
		waited += 0.25
	return false


func _suicide_into_enemy(game, baseline: int, timeout: float) -> bool:
	var waited := 0.0
	while waited < timeout:
		if game.deaths > baseline:
			return true
		if game.local_player != null and game.enemies.size() > 0:
			game.local_player.position = game.enemies[0].position
		await get_tree().create_timer(0.1).timeout
		waited += 0.1
	return false


func _run_host() -> void:
	_check(NetworkManager.host_game("Host"), "host_game starts server")
	var registered: bool = await _poll(func() -> bool: return NetworkManager.players.size() == 2, 15.0)
	_check(registered, "host sees 2 registered players")
	if not registered:
		return
	NetworkManager.start_game()
	var game_ready: bool = await _poll(func() -> bool: return main_node.game != null, 5.0)
	_check(game_ready, "host game screen created")
	if not game_ready:
		return
	var game = main_node.game
	var room_count := LevelDataScript.ROOMS.size()
	for room in range(room_count):
		if room > 0:
			var old_game = game
			game.win_timer = 0.5
			var advanced: bool = await _wait_room_change(old_game, room)
			_check(advanced, "host advances to room %d" % (room + 1))
			if not advanced:
				return
			game = main_node.game
		var host_goal := _goal_pos(game, 0.35)
		var client_goal := _goal_pos(game, 0.65)
		_check(game.enemies.size() == _expected_enemies(room), "room %d has %d enemies" % [room + 1, _expected_enemies(room)])
		_check(game.coins.size() == _expected_coins(room), "room %d has %d coins" % [room + 1, _expected_coins(room)])
		if room == 0:
			var enemy_start: Vector2 = game.enemy_positions[0]
			var enemy_moves: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.enemy_positions[0].distance_to(enemy_start) > 20.0, 4.0)
			_check(enemy_moves, "host enemies patrol (positions update)")
			var remote = _find_remote_player(game)
			_check(remote != null, "host finds remote player node")
			if remote == null:
				return
			var start_pos: Vector2 = remote.remote_target
			var moved: bool = await _poll(func() -> bool: return is_instance_valid(remote) and remote.remote_target.distance_to(start_pos) > 50.0, 12.0)
			_check(moved, "host receives client position updates")
			var client_died: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.deaths >= 1, 15.0)
			_check(client_died, "host registers client death by enemy")
			var respawned: bool = await _poll(func() -> bool: return is_instance_valid(remote) and remote.remote_target.distance_to(game.player_spawn.get(remote.peer_id, Vector2.ZERO)) < 10.0, 4.0)
			_check(respawned, "host sees client respawn at spawn point")
			var baseline: int = game.deaths
			var host_died: bool = await _suicide_into_enemy(game, baseline, 8.0)
			_check(host_died, "host death by enemy works (direct server path)")
			var deaths_after: int = game.deaths
			await get_tree().create_timer(0.5).timeout
			game.local_player.position = game.enemies[0].position
			await get_tree().create_timer(0.5).timeout
			_check(game.deaths == deaths_after, "respawn invulnerability prevents instant re-death")
		if room == 1:
			game.local_player.position = host_goal
			var remote1 = _find_remote_player(game)
			var client_in_goal: bool = await _poll(func() -> bool: return is_instance_valid(remote1) and remote1.remote_target.distance_to(client_goal) < 40.0, 6.0)
			_check(client_in_goal, "host sees client waiting in goal")
			if client_in_goal:
				await get_tree().create_timer(0.6).timeout
				_check(not game.solved, "goal does not count before coins collected")
		if _expected_coins(room) > 0:
			var collected: bool = await _collect_all_coins(game, 20.0)
			_check(collected, "host collects all coins in room %d" % (room + 1))
			if not collected:
				return
		var solved: bool = await _hold_goal_until_solved(game, host_goal, 12.0)
		_check(solved, "room %d solved on host (team in goal)" % (room + 1))
		if not solved:
			return
		_check(game.hud_win.visible, "win banner visible on host (room %d)" % (room + 1))
	game.win_timer = 0.5
	var lobby: bool = await _poll(func() -> bool: return main_node.game == null and not NetworkManager.game_in_progress, 10.0)
	_check(lobby, "host returns to lobby after final room")
	_check(main_node.lobby.visible, "lobby visible on host")
	var left: bool = await _poll(func() -> bool: return NetworkManager.players.size() == 1, 10.0)
	_check(left, "host sees client disconnect in lobby")


func _run_client() -> void:
	var connected := false
	for attempt in range(3):
		NetworkManager.join_game("127.0.0.1", "Client")
		var ok: bool = await _poll(func() -> bool: return NetworkManager.players.size() >= 2, 5.0)
		if ok:
			connected = true
			break
		await get_tree().create_timer(1.0).timeout
	_check(connected, "client connects and sees 2 players")
	if not connected:
		return
	var game_ready: bool = await _poll(func() -> bool: return main_node.game != null, 10.0)
	_check(game_ready, "client game screen created after host start")
	if not game_ready:
		return
	var game = main_node.game
	var room_count := LevelDataScript.ROOMS.size()
	for room in range(room_count):
		if room > 0:
			var old_game = game
			var advanced: bool = await _wait_room_change(old_game, room)
			_check(advanced, "client advances to room %d" % (room + 1))
			if not advanced:
				return
			game = main_node.game
		var client_goal := _goal_pos(game, 0.65)
		_check(game.enemies.size() == _expected_enemies(room), "client room %d enemy count" % (room + 1))
		_check(game.coins.size() == _expected_coins(room), "client room %d coin count" % (room + 1))
		if room == 0:
			var enemy_start: Vector2 = game.enemies[0].position
			var enemy_moves: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.enemies[0].position.distance_to(enemy_start) > 20.0, 5.0)
			_check(enemy_moves, "client sees enemies move (position sync)")
			var start_pos: Vector2 = game.local_player.position
			var max_dist := 0.0
			var t := 0.0
			while t < 3.0:
				Input.action_press("move_right")
				await get_tree().create_timer(0.7).timeout
				Input.action_release("move_right")
				max_dist = maxf(max_dist, game.local_player.position.distance_to(start_pos))
				Input.action_press("move_left")
				await get_tree().create_timer(0.7).timeout
				Input.action_release("move_left")
				max_dist = maxf(max_dist, game.local_player.position.distance_to(start_pos))
				t += 1.4
			_check(max_dist > 50.0, "client local movement works (max dist %.1f)" % max_dist)
			var drag_canvas := TouchControlsScript.JOYSTICK_CENTER + Vector2(90, 0)
			var joy_press := InputEventScreenTouch.new()
			joy_press.index = 0
			joy_press.position = _win(TouchControlsScript.JOYSTICK_CENTER)
			joy_press.pressed = true
			Input.parse_input_event(joy_press)
			var joy_drag := InputEventScreenDrag.new()
			joy_drag.index = 0
			joy_drag.position = _win(drag_canvas)
			Input.parse_input_event(joy_drag)
			var start_x: float = game.local_player.position.x
			var touch_moved: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.local_player.position.x > start_x + 30.0, 4.0)
			_check(touch_moved, "touchscreen joystick moves player")
			var joy_release := InputEventScreenTouch.new()
			joy_release.index = 0
			joy_release.position = _win(drag_canvas)
			joy_release.pressed = false
			Input.parse_input_event(joy_release)
			await get_tree().create_timer(0.2).timeout
			_check(TouchInput.move_vector == Vector2.ZERO, "touch joystick recenters on release")
			var died: bool = await _suicide_into_enemy(game, 0, 15.0)
			_check(died, "client death by enemy registers")
			var respawned: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.local_player != null and game.local_player.position.distance_to(CLIENT_SPAWN_R1) < 10.0, 4.0)
			_check(respawned, "client respawns at spawn point")
			var host_died: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.deaths >= 2, 10.0)
			_check(host_died, "client sees host death (broadcast)")
		if room == 1:
			var host_goal := _goal_pos(game, 0.35)
			var host_node = game.players_node.get_node_or_null("Player_1")
			var host_in_goal: bool = await _poll(func() -> bool: return is_instance_valid(host_node) and host_node.position.distance_to(host_goal) < 40.0, 6.0)
			_check(host_in_goal, "client sees host waiting in goal")
			if not host_in_goal:
				return
			game.local_player.position = client_goal
			await get_tree().create_timer(0.6).timeout
			_check(not game.solved, "goal does not count before coins collected")
		if _expected_coins(room) > 0:
			var coins_done: bool = await _poll(func() -> bool: return is_instance_valid(game) and _all_coins(game), 20.0)
			_check(coins_done, "client sees coins collected in room %d" % (room + 1))
			if not coins_done:
				return
		var solved: bool = await _hold_goal_until_solved(game, client_goal, 12.0)
		_check(solved, "room %d solved on client" % (room + 1))
		if not solved:
			return
		_check(game.hud_win.visible, "win banner visible on client (room %d)" % (room + 1))
	var lobby: bool = await _poll(func() -> bool: return main_node.game == null and not NetworkManager.game_in_progress, 10.0)
	_check(lobby, "client returns to lobby after final room")
	_check(main_node.lobby.visible, "lobby visible on client")

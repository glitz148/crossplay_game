extends Node

const LevelDataScript := preload("res://scripts/level_data.gd")
const TILE := 64
const DIRECTIONS := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
const MOVE_ACTIONS := ["move_left", "move_right", "move_up", "move_down"]

var role := ""
var room_code := ""
var expected_players := 4
var client_index := 0
var failures := 0
var main_node = null
var commands: Array[Dictionary] = []
var events: Array[Dictionary] = []
var client_peers: Array[int] = []


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--role="):
			role = arg.trim_prefix("--role=")
		elif arg.begins_with("--code="):
			room_code = arg.trim_prefix("--code=")
		elif arg.begins_with("--players="):
			expected_players = arg.trim_prefix("--players=").to_int()
		elif arg.begins_with("--client-index="):
			client_index = arg.trim_prefix("--client-index=").to_int()
	NetworkManager.room_code_ready.connect(_on_room_code_ready)
	main_node = preload("res://scenes/main.tscn").instantiate()
	add_child(main_node)
	print("ONLINE TEST START role=", role, " client=", client_index)
	if role == "host":
		await _run_host()
	elif role == "client":
		await _run_client()
	else:
		_check(false, "unknown role")
	print("ONLINE TEST DONE role=", role, " client=", client_index, " failures=", failures)
	get_tree().quit(1 if failures > 0 else 0)


func _process(_delta: float) -> void:
	if NetworkManager.host_peer_id > 0 and get_multiplayer_authority() != NetworkManager.host_peer_id:
		set_multiplayer_authority(NetworkManager.host_peer_id)


func _on_room_code_ready(code: String) -> void:
	print("ROOM_CODE=", code)


func _check(condition: bool, label: String) -> bool:
	if condition:
		print("TEST PASS: ", label)
	else:
		failures += 1
		print("TEST FAIL: ", label)
		if not NetworkManager.last_error.is_empty():
			print("NETWORK ERROR: ", NetworkManager.last_error)
	return condition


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


func _command(action: String, data: Dictionary = {}) -> void:
	NetworkManager.broadcast_rpc(self, "team_command", [action, data])


func _send_event(action: String, room: int, ok: bool) -> void:
	rpc_id(NetworkManager.host_peer_id, "team_event", action, {"room": room, "ok": ok})


func _wait_events(action: String, room: int, timeout: float) -> bool:
	var found: Dictionary = {}
	var waited := 0.0
	while waited < timeout:
		for i in range(events.size() - 1, -1, -1):
			var event: Dictionary = events[i]
			var peer := int(event["peer"])
			if event["action"] == action and int(event["room"]) == room and client_peers.has(peer) and not found.has(peer):
				found[peer] = event
				events.remove_at(i)
		if found.size() == client_peers.size():
			for peer in client_peers:
				if not bool(found[peer].get("ok", true)):
					return false
			return true
		await get_tree().create_timer(0.05).timeout
		waited += 0.05
	return false


@rpc("authority", "call_remote", "reliable")
func team_command(action: String, data: Dictionary) -> void:
	commands.append({"action": action, "data": data})


@rpc("any_peer", "call_remote", "reliable")
func team_event(action: String, data: Dictionary) -> void:
	if not NetworkManager.is_host:
		return
	var event := data.duplicate()
	event["action"] = action
	event["peer"] = multiplayer.get_remote_sender_id()
	events.append(event)


func _expected_cells(room: int, cell: String) -> int:
	var count := 0
	for row in LevelDataScript.ROOMS[room]["grid"]:
		count += row.count(cell)
	return count


func _first_room_with(cell: String) -> int:
	for i in range(LevelDataScript.ROOMS.size()):
		if _expected_cells(i, cell) > 0:
			return i
	return -1


func _internal_pillars(room: int) -> int:
	var grid: Array = LevelDataScript.ROOMS[room]["grid"]
	var count := 0
	for y in range(1, grid.size() - 1):
		for x in range(1, grid[y].length() - 1):
			if grid[y][x] == "#":
				count += 1
	return count


func _first_conveyor_room() -> int:
	for i in range(LevelDataScript.ROOMS.size()):
		if not LevelDataScript.ROOMS[i].get("conveyors", []).is_empty():
			return i
	return -1


func _first_turret_room() -> int:
	for i in range(LevelDataScript.ROOMS.size()):
		if not LevelDataScript.ROOMS[i].get("turrets", []).is_empty():
			return i
	return -1


func _first_crumble_room() -> int:
	for i in range(LevelDataScript.ROOMS.size()):
		if not LevelDataScript.ROOMS[i].get("crumbles", []).is_empty():
			return i
	return -1


func _first_chaser_room() -> int:
	for i in range(LevelDataScript.ROOMS.size()):
		if not LevelDataScript.ROOMS[i].get("chasers", []).is_empty():
			return i
	return -1


func _chaser_positions_changed(game, start: Array) -> bool:
	if game.chaser_positions.size() != start.size():
		return true
	for i in range(start.size()):
		var previous: Vector2 = start[i]
		if game.chaser_positions[i].distance_to(previous) > 5.0:
			return true
	return false


func _first_spinner_room() -> int:
	for i in range(LevelDataScript.ROOMS.size()):
		if not LevelDataScript.ROOMS[i].get("spinners", []).is_empty():
			return i
	return -1


func _chaser_lure_pos(game) -> Vector2:
	var offsets := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	for coin in game.coin_positions:
		var coin_pos: Vector2 = coin
		var coin_cell: Vector2i = game._chaser_cell(coin_pos)
		for offset in offsets:
			var cell: Vector2i = coin_cell + offset
			if not game._chaser_cell_walkable(cell):
				continue
			var candidate := Vector2(cell) * 64.0 + Vector2(32, 32)
			var near_coin := false
			for other in game.coin_positions:
				if candidate.distance_to(other) < 48.0:
					near_coin = true
					break
			if not near_coin and game.conveyor_velocity_at(candidate) == Vector2.ZERO:
				return candidate
	return game.chaser_positions[0]


func _spinner_angles_changed(game, start: Array) -> bool:
	if game.spinner_angles.size() != start.size():
		return true
	for i in range(start.size()):
		if absf(wrapf(float(game.spinner_angles[i]) - float(start[i]), -PI, PI)) > 0.05:
			return true
	return false


func _gates_open(game) -> bool:
	for open in game.gate_open_states:
		if not open:
			return false
	return true


func _gates_closed(game) -> bool:
	for open in game.gate_open_states:
		if open:
			return false
	return true


func _objectives_done(game) -> bool:
	return game._objectives_complete() and _gates_open(game)


func _no_coins_collected(game) -> bool:
	for state in game.coin_collected:
		if state:
			return false
	return true


func _safe_pos(game) -> Vector2:
	return game.player_spawn.get(game.local_player.peer_id, Vector2(96, 96))


func _position_cell(pos: Vector2) -> Vector2i:
	return Vector2i(floori(pos.x / TILE), floori(pos.y / TILE))


func _tile_center(cell: Vector2i) -> Vector2:
	return Vector2(cell) * TILE + Vector2(TILE, TILE) * 0.5


func _goal_cell(game) -> Vector2i:
	for y in range(game.grid.size()):
		for x in range(game.grid[y].length()):
			if game.grid[y][x] == "G":
				return Vector2i(x, y)
	return Vector2i(-1, -1)


func _goal_pos(game) -> Vector2:
	return _tile_center(_goal_cell(game))


func _walkable(game, cell: Vector2i, safe_route: bool = true) -> bool:
	if cell.x < 0 or cell.y < 0 or cell.y >= game.grid.size() or cell.x >= game.grid[cell.y].length():
		return false
	var value: String = game.grid[cell.y][cell.x]
	if value == "#":
		return false
	return not safe_route or (value != "D" and value != "E" and value != "L")


func _find_path(game, start_pos: Vector2, target: Vector2i, safe_route: bool = true) -> Array:
	var start := _position_cell(start_pos)
	if not _walkable(game, start, safe_route) or not _walkable(game, target, safe_route):
		return []
	var queue: Array[Vector2i] = [start]
	var came_from: Dictionary = {start: start}
	var found := false
	while not queue.is_empty():
		var current: Vector2i = queue.pop_front()
		if current == target:
			found = true
			break
		for direction in DIRECTIONS:
			var next: Vector2i = current + direction
			if came_from.has(next) or not _walkable(game, next, safe_route):
				continue
			came_from[next] = current
			queue.append(next)
	if not found:
		return []
	var path: Array = []
	var cursor := target
	while cursor != start:
		path.push_front(_tile_center(cursor))
		cursor = came_from[cursor]
	path.push_front(_tile_center(start))
	return path


func _release_movement() -> void:
	for action in MOVE_ACTIONS:
		Input.action_release(action)


func _walk_path(game, path: Array) -> bool:
	if path.size() < 2 or game.local_player == null:
		return false
	for i in range(1, path.size()):
		var target: Vector2 = path[i]
		var waited := 0.0
		while waited < 4.0:
			if not is_instance_valid(game) or game.local_player == null:
				_release_movement()
				return false
			var offset: Vector2 = target - game.local_player.position
			if offset.length() <= 10.0:
				break
			_release_movement()
			if absf(offset.x) > absf(offset.y):
				Input.action_press("move_right" if offset.x > 0.0 else "move_left")
			else:
				Input.action_press("move_down" if offset.y > 0.0 else "move_up")
			await get_tree().physics_frame
			waited += get_physics_process_delta_time()
		_release_movement()
		if waited >= 4.0 or game.local_player.position.distance_to(target) > 14.0:
			return false
	_release_movement()
	return true


func _validate_room(game, room: int) -> bool:
	var ok := _check(game.players_node.get_child_count() == expected_players, "room %d has four players" % (room + 1))
	if game.local_player == null:
		return _check(false, "room %d has a local player" % (room + 1)) and ok
	ok = _check(game.enemies.size() == LevelDataScript.ROOMS[room]["enemies"].size(), "room %d enemy count" % (room + 1)) and ok
	ok = _check(game.coins.size() == _expected_cells(room, "C"), "room %d coin count" % (room + 1)) and ok
	if room == 3:
		ok = _check(game.coins.size() == 2, "room 4 has a reduced two-coin requirement") and ok
	ok = _check(game.features_node.boost_pads.size() == LevelDataScript.ROOMS[room].get("boosts", []).size(), "room %d boost count" % (room + 1)) and ok
	ok = _check(game.features_node.portal_pairs.size() == LevelDataScript.ROOMS[room].get("portals", []).size(), "room %d portal count" % (room + 1)) and ok
	ok = _check(game.spinner_data.size() == LevelDataScript.ROOMS[room].get("spinners", []).size(), "room %d spinner count" % (room + 1)) and ok
	ok = _check(game.chaser_data.size() == LevelDataScript.ROOMS[room].get("chasers", []).size(), "room %d chaser count" % (room + 1)) and ok
	ok = _check(game.features_node.conveyors.size() == LevelDataScript.ROOMS[room].get("conveyors", []).size(), "room %d conveyor count" % (room + 1)) and ok
	ok = _check(game.turret_data.size() == LevelDataScript.ROOMS[room].get("turrets", []).size(), "room %d turret count" % (room + 1)) and ok
	ok = _check(game.crumble_data.size() == LevelDataScript.ROOMS[room].get("crumbles", []).size(), "room %d crumble count" % (room + 1)) and ok
	ok = _check(_internal_pillars(room) == 32, "room %d has a 32-pillar maze layout" % (room + 1)) and ok
	ok = _check(game.lava_positions.size() == _expected_cells(room, "L"), "room %d lava count" % (room + 1)) and ok
	ok = _check(game.switch_positions.size() == _expected_cells(room, "S"), "room %d switch count" % (room + 1)) and ok
	ok = _check(game.button_positions.size() == _expected_cells(room, "B"), "room %d button count" % (room + 1)) and ok
	ok = _check(game.gate_bodies.size() == _expected_cells(room, "D") + _expected_cells(room, "E"), "room %d gate count" % (room + 1)) and ok
	ok = _check(game.walls_node.get_child_count() == _expected_cells(room, "#") + _expected_cells(room, "D") + _expected_cells(room, "E"), "room %d wall collision count" % (room + 1)) and ok
	var goal := _goal_cell(game)
	for spawn in game.player_spawn.values():
		ok = _check(not _find_path(game, spawn, goal, false).is_empty(), "room %d pillar route reaches goal" % (room + 1)) and ok
	for coin in game.coin_positions:
		ok = _check(not _find_path(game, game.player_spawn.values()[0], _position_cell(coin), false).is_empty(), "room %d pillar route reaches coin" % (room + 1)) and ok
	for objective in game.switch_positions:
		ok = _check(not _find_path(game, game.player_spawn.values()[0], _position_cell(objective), false).is_empty(), "room %d pillar route reaches switch" % (room + 1)) and ok
	for objective in game.button_positions:
		ok = _check(not _find_path(game, game.player_spawn.values()[0], _position_cell(objective), false).is_empty(), "room %d pillar route reaches button" % (room + 1)) and ok
	for turret in game.turret_data:
		var turret_pos: Vector2 = turret["position"]
		ok = _check(not _find_path(game, game.player_spawn.values()[0], _position_cell(turret_pos), false).is_empty(), "room %d pillar route reaches turret" % (room + 1)) and ok
	for crumble in game.crumble_data:
		var crumble_pos: Vector2 = crumble["position"]
		ok = _check(not _find_path(game, game.player_spawn.values()[0], _position_cell(crumble_pos), false).is_empty(), "room %d pillar route reaches crumbling tile" % (room + 1)) and ok
	return ok


func _prepare_host_room(game) -> void:
	game.evaluation_timer = -1000.0
	game.win_timer = -1.0
	for peer_id in game.player_spawn:
		game.invuln_until[peer_id] = game.enemy_time + 60.0
		game.portal_cooldown_until[peer_id] = game.enemy_time + 60.0


func _remote_players_at_spawns(game) -> bool:
	for peer_id in client_peers:
		var player = game.players_node.get_node_or_null("Player_%d" % peer_id)
		if not is_instance_valid(player):
			return false
		var spawn: Vector2 = game.player_spawn.get(peer_id, Vector2(96, 96))
		if player.remote_target.distance_to(spawn) > 35.0:
			return false
	return true


func _remote_player_at_spawn(game, peer_id: int) -> bool:
	var player = game.players_node.get_node_or_null("Player_%d" % peer_id)
	if not is_instance_valid(player):
		return false
	var spawn: Vector2 = game.player_spawn.get(peer_id, Vector2(96, 96))
	return player.remote_target.distance_to(spawn) <= 35.0


func _remote_players_at_goal(game) -> bool:
	var goal := _goal_pos(game)
	for peer_id in client_peers:
		var player = game.players_node.get_node_or_null("Player_%d" % peer_id)
		if not is_instance_valid(player) or player.remote_target.distance_to(goal) > 40.0:
			return false
	return true


func _remote_players_moved(game, starts: Dictionary) -> bool:
	for peer_id in client_peers:
		var player = game.players_node.get_node_or_null("Player_%d" % peer_id)
		if not is_instance_valid(player):
			return false
		var start: Vector2 = starts[peer_id]
		if player.remote_target.distance_to(start) <= 30.0:
			return false
	return true


func _peer_for_client(index: int) -> int:
	var expected_name := "RelayClient%d" % index
	for peer_id in NetworkManager.players:
		if NetworkManager.players[peer_id]["name"] == expected_name:
			return int(peer_id)
	return -1


func _run_host() -> void:
	_check(NetworkManager.host_online("RelayHost"), "host starts online room creation")
	var ready: bool = await _poll(func() -> bool: return NetworkManager.session_active, 10.0)
	_check(ready, "relay host session becomes ready")
	_check(NetworkManager.room_code.length() == 6, "host receives a 6-character room code")
	if not ready:
		return
	var registered: bool = await _poll(func() -> bool: return NetworkManager.players.size() == expected_players, 15.0)
	_check(registered, "host registers all four players")
	if not registered:
		return
	client_peers.clear()
	for peer_id in NetworkManager.players:
		if int(peer_id) != NetworkManager.host_peer_id:
			client_peers.append(int(peer_id))
	_check(client_peers.size() == 3, "host tracks three remote teammates")
	_check(NetworkManager.host_peer_id == multiplayer.get_unique_id(), "relay host keeps dynamic peer authority")
	NetworkManager.start_game()
	var game_ready: bool = await _poll(func() -> bool: return main_node.game != null, 10.0)
	_check(game_ready, "host enters the full-team game")
	if not game_ready:
		return
	var game = main_node.game
	_check(game.get_multiplayer_authority() == NetworkManager.host_peer_id, "game uses dynamic relay host authority")
	_check(game.players_node.get_child_count() == 4, "game spawns the full team")
	var room_count := LevelDataScript.ROOMS.size()
	var last_room := 0
	var session_ok := true
	for room in range(room_count):
		last_room = room
		if room > 0:
			var old_game = game
			game.win_timer = 0.5
			var advanced: bool = await _wait_room(old_game, room)
			if not _check(advanced, "host advances the full team to room %d" % (room + 1)):
				session_ok = false
				break
			game = main_node.game
		_prepare_host_room(game)
		var valid := _validate_room(game, room)
		_command("inspect", {"room": room})
		var clients_ready := await _wait_events("room_ready", room, 15.0)
		if not _check(valid and clients_ready, "all four peers validate room %d" % (room + 1)):
			session_ok = false
			break
		var mechanic: String = LevelDataScript.ROOMS[room]["mechanic"]
		var action_ok := false
		if room == 0:
			action_ok = await _host_move(game, room)
		elif not LevelDataScript.ROOMS[room].get("conveyors", []).is_empty() or not LevelDataScript.ROOMS[room].get("chasers", []).is_empty():
			action_ok = await _host_new_mechanics(game, room)
		elif not LevelDataScript.ROOMS[room].get("spinners", []).is_empty():
			action_ok = await _host_spinners(game, room)
		elif mechanic == "maze":
			action_ok = await _host_maze(game, room)
			if action_ok and room == _first_turret_room():
				action_ok = await _host_turrets(game, room)
			if action_ok and room == _first_crumble_room():
				action_ok = await _host_crumbles(game, room)
		elif mechanic == "switches":
			action_ok = await _host_switches(game, room)
		elif mechanic == "buttons":
			action_ok = await _host_buttons(game, room)
		elif mechanic == "lava" and room == _first_room_with("L"):
			action_ok = await _host_lava(game, room)
		else:
			action_ok = await _host_ack(game, room)
		if not action_ok:
			session_ok = false
			break
	NetworkManager.return_to_lobby()
	var lobby: bool = await _poll(func() -> bool: return main_node.game == null and not NetworkManager.game_in_progress, 10.0)
	_check(lobby, "host returns the full team to the lobby")
	_command("finish", {"room": last_room})
	var clients_lobby := await _wait_events("lobby_ready", last_room, 15.0)
	_check(clients_lobby, "all clients acknowledge the final lobby")
	var left: bool = await _poll(func() -> bool: return NetworkManager.players.size() == 1, 10.0)
	_check(left, "host sees all three teammates disconnect")
	NetworkManager.leave_game()
	await get_tree().create_timer(1.2).timeout
	_check(session_ok, "full-team session completes all 20 rooms")


func _host_move(game, room: int) -> bool:
	var starts: Dictionary = {}
	for peer_id in client_peers:
		var player = game.players_node.get_node_or_null("Player_%d" % peer_id)
		starts[peer_id] = player.remote_target
	_command("move", {"room": room})
	var events_ok := await _wait_events("move_done", room, 10.0)
	var moved: bool = await _poll(func() -> bool: return is_instance_valid(game) and _remote_players_moved(game, starts), 5.0)
	var ok := _check(events_ok and moved, "relay forwards movement from all three clients")
	var ack_ok := await _host_ack(game, room)
	return ok and ack_ok


func _host_ack(game, room: int) -> bool:
	game.local_player.position = _safe_pos(game)
	_command("ack", {"room": room})
	var events_ok := await _wait_events("room_done", room, 10.0)
	var synced: bool = await _poll(func() -> bool: return is_instance_valid(game) and _remote_players_at_spawns(game), 5.0)
	return _check(events_ok and synced, "all four peers synchronize in room %d" % (room + 1))


func _host_maze(game, room: int) -> bool:
	var path := _find_path(game, _safe_pos(game), _goal_cell(game))
	_command("maze", {"room": room})
	var walked := await _walk_path(game, path)
	var events_ok := await _wait_events("maze_done", room, 45.0)
	var synced: bool = await _poll(func() -> bool: return is_instance_valid(game) and _remote_players_at_goal(game), 5.0)
	return _check(walked and events_ok and synced, "all four players physically navigate room %d maze" % (room + 1))


func _host_switches(game, room: int) -> bool:
	var assignments: Dictionary = {}
	for i in range(mini(2, client_peers.size())):
		assignments[client_peers[i]] = i
	game.local_player.position = _safe_pos(game)
	_command("switches", {"room": room, "assignments": assignments})
	var events_ok := await _wait_events("switches_done", room, 20.0)
	var host_done: bool = await _poll(func() -> bool: return is_instance_valid(game) and _objectives_done(game), 5.0)
	return _check(events_ok and host_done, "two remote clients activate permanent switches and all four peers see gates in room %d" % (room + 1))


func _collect_available_coin(game) -> bool:
	for i in range(game.coin_collected.size()):
		if not bool(game.coin_collected[i]):
			game.local_player.position = game.coin_positions[i]
			return await _poll(func() -> bool: return is_instance_valid(game) and bool(game.coin_collected[i]), 5.0)
	return true


func _host_turrets(game, room: int) -> bool:
	game.local_player.position = _chaser_lure_pos(game)
	_command("turret_fire", {"room": room})
	var charged: bool = await _poll(func() -> bool: return is_instance_valid(game) and float(game.turret_data[0]["charge"]) > 0.0, 6.0)
	var charged_events := await _wait_events("turret_charged", room, 8.0)
	var fired: bool = await _poll(func() -> bool: return is_instance_valid(game) and not game.projectile_positions.is_empty(), 6.0)
	var fired_events := await _wait_events("turret_fired", room, 8.0)
	var ok := _check(charged and charged_events and fired and fired_events, "all four peers see turret telegraph and projectile sync in room %d" % (room + 1))
	if not ok:
		return false
	var turret: Dictionary = game.turret_data[0]
	var interval: float = turret["interval"]
	turret["charge"] = 0.0
	turret["timer"] = 999.0
	var projectile_pos: Vector2 = game.projectile_positions[0]
	var velocity: Vector2 = game.projectile_velocities[0]
	var lifetime: float = game.projectile_lifetimes[0]
	game.projectile_velocities[0] = Vector2.ZERO
	game.projectile_lifetimes[0] = 999.0
	var coin_ready: bool = await _collect_available_coin(game)
	if not _check(coin_ready, "team readies a collected coin for the projectile death"):
		turret["timer"] = interval
		game.projectile_velocities[0] = velocity
		game.projectile_lifetimes[0] = lifetime
		return false
	game.local_player.position = _safe_pos(game)
	var victim := client_peers[2]
	var baseline: int = game.deaths
	_prepare_host_room(game)
	game.invuln_until[victim] = 0.0
	_command("turret_die", {"room": room, "victim": victim, "baseline": baseline, "position": projectile_pos})
	var died: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.deaths > baseline and _no_coins_collected(game), 8.0)
	turret["timer"] = interval
	game.projectile_velocities[0] = velocity
	game.projectile_lifetimes[0] = lifetime
	_prepare_host_room(game)
	var reset_events := await _wait_events("turret_reset", room, 10.0)
	var respawned: bool = await _poll(func() -> bool: return is_instance_valid(game) and _remote_player_at_spawn(game, victim), 5.0)
	ok = _check(died and game.deaths == baseline + 1, "remote client dies once to a turret projectile and resets the team coin")
	ok = _check(reset_events and respawned, "all four peers see the projectile coin reset and victim respawn") and ok
	var ack_ok := await _host_ack(game, room)
	return ok and ack_ok


func _host_crumbles(game, room: int) -> bool:
	var coin_ready: bool = await _collect_available_coin(game)
	if not _check(coin_ready, "team readies a collected coin for the crumble death"):
		return false
	game.crumble_data[0]["delay"] = 0.8
	game.local_player.position = _safe_pos(game)
	var victim := client_peers[2]
	var baseline: int = game.deaths
	_prepare_host_room(game)
	_command("crumble_victim", {"room": room, "victim": victim, "baseline": baseline, "tile": 0})
	var warning: bool = await _poll(func() -> bool: return is_instance_valid(game) and int(game.crumble_states[0]) == 1, 5.0)
	var warning_events := await _wait_events("crumble_warning", room, 8.0)
	var ok := _check(warning and warning_events, "all four peers see the remote crumble warning")
	if not ok:
		return false
	game.invuln_until[victim] = 0.0
	var gone: bool = await _poll(func() -> bool: return is_instance_valid(game) and int(game.crumble_states[0]) == 2 and game.deaths > baseline and _no_coins_collected(game), 6.0)
	var reset_events := await _wait_events("crumble_reset", room, 10.0)
	_prepare_host_room(game)
	var respawned: bool = await _poll(func() -> bool: return is_instance_valid(game) and _remote_player_at_spawn(game, victim), 5.0)
	ok = _check(gone and game.deaths == baseline + 1, "remote client dies once when the floor collapses and resets the team coin")
	ok = _check(reset_events and respawned, "all four peers see the crumble coin reset and victim respawn") and ok
	game.crumble_timers[0] = 0.15
	_command("crumble_rearm", {"room": room, "tile": 0})
	var rearmed: bool = await _poll(func() -> bool: return is_instance_valid(game) and int(game.crumble_states[0]) == 0, 4.0)
	var rearm_events := await _wait_events("crumble_rearmed", room, 8.0)
	ok = _check(rearmed and rearm_events, "all four peers see the crumbling tile rearm") and ok
	var ack_ok := await _host_ack(game, room)
	return ok and ack_ok


func _host_new_mechanics(game, room: int) -> bool:
	var ok := true
	if not game.features_node.conveyors.is_empty():
		var conveyor_ok: bool = await _host_conveyors(game, room)
		ok = conveyor_ok and ok
	if not ok:
		return false
	if not game.chaser_data.is_empty():
		var chaser_ok: bool = await _host_chasers(game, room)
		ok = chaser_ok and ok
	if not ok:
		return false
	if not game.spinner_data.is_empty():
		var spinner_ok: bool = await _host_spinners(game, room)
		ok = spinner_ok and ok
	return ok


func _host_conveyors(game, room: int) -> bool:
	var assignments: Dictionary = {}
	for i in range(client_peers.size()):
		assignments[client_peers[i]] = i % game.features_node.conveyors.size()
	var belt: Dictionary = game.features_node.conveyors[0]
	var belt_pos: Vector2 = belt["position"]
	var force: Vector2 = game.conveyor_velocity_at(belt_pos)
	game.local_player.position = belt_pos
	_command("conveyor", {"room": room, "assignments": assignments})
	var pushed: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.local_player != null and game.local_player.position.distance_to(belt_pos) > 12.0, 3.0)
	var events_ok := await _wait_events("conveyor_done", room, 8.0)
	var direction_ok: bool = is_instance_valid(game) and game.local_player != null and (game.local_player.position - belt_pos).dot(force.normalized()) > 12.0
	var ok := _check(force.length() > 0.0 and pushed and direction_ok and events_ok, "all four peers feel conveyor force in room %d" % (room + 1))
	var ack_ok := await _host_ack(game, room)
	return ok and ack_ok


func _host_chasers(game, room: int) -> bool:
	game.local_player.position = _chaser_lure_pos(game)
	var chaser_start: Array = game.chaser_positions.duplicate()
	_command("chaser_move", {"room": room})
	var host_moved: bool = await _poll(func() -> bool: return is_instance_valid(game) and _chaser_positions_changed(game, chaser_start), 4.0)
	var moved_events := await _wait_events("chaser_moved", room, 8.0)
	var geometry: bool = game._chaser_can_occupy(game.chaser_positions[0]) and not game._chaser_can_occupy(Vector2(32, 32)) and not game._chaser_can_occupy(_safe_pos(game)) and not game._chaser_can_occupy(game.goal_rect.get_center())
	var ok := _check(host_moved and moved_events and geometry, "all four peers see chasers pursue while respecting walls and safe zones in room %d" % (room + 1))
	if not ok:
		return false
	if room != _first_chaser_room():
		return await _host_ack(game, room)
	var route: Array = game._chaser_path(game.chaser_positions[0], game.coin_positions[0])
	var route_ok := not route.is_empty()
	for waypoint in route:
		route_ok = game._chaser_can_occupy(waypoint) and route_ok
	ok = _check(route_ok, "chaser pathfinding routes through the pillar maze") and ok
	if not ok:
		return false
	var speed: float = game.chaser_data[0]["speed"]
	game.chaser_data[0]["speed"] = 0.0
	var chaser_pos: Vector2 = game.chaser_positions[0]
	game.local_player.position = game.coin_positions[0]
	_command("chaser_prepare", {"room": room})
	var coin_ready: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.coin_collected.size() > 0 and game.coin_collected[0], 5.0)
	var prepared := await _wait_events("chaser_prepared", room, 8.0)
	if not _check(coin_ready and prepared, "team readies a collected coin for the remote chaser death"):
		game.chaser_data[0]["speed"] = speed
		return false
	game.local_player.position = _safe_pos(game)
	var victim := client_peers[2]
	var baseline: int = game.deaths
	_prepare_host_room(game)
	game.invuln_until[victim] = 0.0
	_command("chaser_die", {"room": room, "victim": victim, "baseline": baseline, "position": chaser_pos})
	var died: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.deaths > baseline and _no_coins_collected(game), 8.0)
	game.chaser_data[0]["speed"] = speed
	_prepare_host_room(game)
	var reset_events := await _wait_events("chaser_reset", room, 10.0)
	var respawned: bool = await _poll(func() -> bool: return is_instance_valid(game) and _remote_player_at_spawn(game, victim), 5.0)
	ok = _check(died and game.deaths == baseline + 1, "remote client dies once on a chaser and resets the team coin")
	ok = _check(reset_events and respawned, "all four peers see the chaser coin reset and victim respawn") and ok
	return ok


func _host_spinners(game, room: int) -> bool:
	var spinner_start: Array = game.spinner_angles.duplicate()
	_command("spinner_rotate", {"room": room})
	var host_spun: bool = await _poll(func() -> bool: return is_instance_valid(game) and _spinner_angles_changed(game, spinner_start), 4.0)
	var rotated := await _wait_events("spinner_rotated", room, 8.0)
	var spinner_center: Vector2 = game.spinner_data[0]["center"]
	var geometry: bool = game._spinner_hit(spinner_center) and not game._spinner_hit(_safe_pos(game))
	var ok := _check(host_spun and rotated and geometry, "all four peers see rotating spinner hit areas in room %d" % (room + 1))
	if not ok:
		return false
	if room != _first_spinner_room():
		return await _host_ack(game, room)
	game.local_player.position = game.coin_positions[0]
	_command("spinner_prepare", {"room": room})
	var coin_ready: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.coin_collected.size() > 0 and game.coin_collected[0], 5.0)
	var prepared := await _wait_events("spinner_prepared", room, 8.0)
	if not _check(coin_ready and prepared, "team readies a collected coin for the remote spinner death"):
		return false
	game.local_player.position = _safe_pos(game)
	var victim := client_peers[2]
	var baseline: int = game.deaths
	_prepare_host_room(game)
	game.invuln_until[victim] = 0.0
	_command("spinner_die", {"room": room, "victim": victim, "baseline": baseline})
	var died: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.deaths > baseline and _no_coins_collected(game), 8.0)
	_prepare_host_room(game)
	var reset_events := await _wait_events("spinner_reset", room, 10.0)
	var respawned: bool = await _poll(func() -> bool: return is_instance_valid(game) and _remote_player_at_spawn(game, victim), 5.0)
	ok = _check(died and game.deaths == baseline + 1, "remote client dies once on a spinning bar and resets the team coin")
	ok = _check(reset_events and respawned, "all four peers see the spinner coin reset and victim respawn") and ok
	return ok


func _host_lava(game, room: int) -> bool:
	var assignments: Dictionary = {}
	for i in range(client_peers.size()):
		assignments[client_peers[i]] = i + 1
	game.local_player.position = game.coin_positions[0]
	_command("lava_prepare", {"room": room, "assignments": assignments})
	var host_coin: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.coin_collected.size() > 0 and game.coin_collected[0], 5.0)
	var prepared := await _wait_events("lava_prepared", room, 10.0)
	var all_collected := host_coin
	for i in range(mini(4, game.coin_collected.size())):
		all_collected = all_collected and bool(game.coin_collected[i])
	if not _check(prepared and all_collected, "all four players collect coins before the lava death in room %d" % (room + 1)):
		return false
	game.local_player.position = _safe_pos(game)
	_command("lava_safe", {"room": room})
	var safe_events := await _wait_events("lava_safe", room, 10.0)
	var safe_synced: bool = await _poll(func() -> bool: return is_instance_valid(game) and _remote_players_at_spawns(game), 5.0)
	if not _check(safe_events and safe_synced, "teammates move clear before the lava death"):
		return false
	var victim := client_peers[2]
	var baseline: int = game.deaths
	_prepare_host_room(game)
	game.invuln_until[victim] = 0.0
	_command("lava_die", {"room": room, "victim": victim, "baseline": baseline})
	var died: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.deaths > baseline and _no_coins_collected(game), 8.0)
	_prepare_host_room(game)
	var reset_events := await _wait_events("lava_reset", room, 10.0)
	var respawned: bool = await _poll(func() -> bool: return is_instance_valid(game) and _remote_player_at_spawn(game, victim), 5.0)
	var ok := _check(died and game.deaths == baseline + 1, "remote client dies once in lava and resets the team coins")
	ok = _check(reset_events and respawned, "all four peers see the lava coin reset and victim respawn") and ok
	return ok


func _host_buttons(game, room: int) -> bool:
	var actor := _peer_for_client(3)
	game.local_player.position = _safe_pos(game)
	_command("button_activate", {"room": room, "actor": actor})
	var active_events := await _wait_events("button_active", room, 10.0)
	var active: bool = await _poll(func() -> bool: return is_instance_valid(game) and _objectives_done(game), 5.0)
	if not _check(active_events and active, "remote button opens gates for all four peers in room %d" % (room + 1)):
		return false
	_command("button_leave", {"room": room, "actor": actor})
	var leave_events := await _wait_events("button_left", room, 10.0)
	var left: bool = await _poll(func() -> bool: return is_instance_valid(game) and _remote_player_at_spawn(game, actor), 5.0)
	if not _check(leave_events and left, "remote button player leaves before expiration"):
		return false
	game.button_until[0] = game.enemy_time + 0.2
	_command("button_expire", {"room": room})
	var expired: bool = await _poll(func() -> bool: return is_instance_valid(game) and not game._buttons_active() and _gates_closed(game), 5.0)
	var expired_events := await _wait_events("button_expired", room, 10.0)
	if not _check(expired and expired_events, "timed button expires and closes gates for all four peers"):
		return false
	_command("button_reactivate", {"room": room, "actor": actor})
	var reactivated_events := await _wait_events("button_reactivated", room, 10.0)
	var reactivated: bool = await _poll(func() -> bool: return is_instance_valid(game) and _objectives_done(game), 5.0)
	return _check(reactivated_events and reactivated, "leave and re-enter reactivates the remote button and gates for the full team")


func _run_client() -> void:
	var player_name := "RelayClient%d" % client_index if client_index > 0 else "RelayClient"
	_check(NetworkManager.join_online(room_code, player_name), "client starts joining with room code")
	var connected: bool = await _poll(func() -> bool: return NetworkManager.session_active and NetworkManager.players.size() == expected_players, 15.0)
	_check(connected, "client completes four-player room-code registration")
	_check(NetworkManager.host_peer_id > 1 and NetworkManager.host_peer_id != multiplayer.get_unique_id(), "client learns dynamic host peer ID")
	if not connected:
		return
	var game_ready: bool = await _poll(func() -> bool: return main_node.game != null, 10.0)
	_check(game_ready, "client enters the full-team game through relay")
	if not game_ready:
		return
	while true:
		while commands.is_empty():
			await get_tree().create_timer(0.05).timeout
		var command: Dictionary = commands.pop_front()
		var action: String = command["action"]
		var data: Dictionary = command["data"]
		var room := int(data.get("room", NetworkManager.current_room))
		match action:
			"inspect":
				await _client_inspect(room)
			"move":
				await _client_move(room)
			"ack":
				await _client_ack(room)
			"maze":
				await _client_maze(room)
			"switches":
				await _client_switches(room, data)
			"conveyor":
				await _client_conveyor(room, data)
			"chaser_move":
				await _client_chaser_move(room)
			"chaser_prepare":
				await _client_chaser_prepare(room)
			"chaser_die":
				await _client_chaser_die(room, data)
			"turret_fire":
				await _client_turret_fire(room)
			"turret_die":
				await _client_turret_die(room, data)
			"crumble_victim":
				await _client_crumble_victim(room, data)
			"crumble_rearm":
				await _client_crumble_rearm(room, data)
			"spinner_rotate":
				await _client_spinner_rotate(room)
			"spinner_prepare":
				await _client_spinner_prepare(room)
			"spinner_die":
				await _client_spinner_die(room, data)
			"lava_prepare":
				await _client_lava_prepare(room, data)
			"lava_safe":
				await _client_lava_safe(room)
			"lava_die":
				await _client_lava_die(room, data)
			"button_activate":
				await _client_button_activate(room, data)
			"button_leave":
				await _client_button_leave(room, data)
			"button_expire":
				await _client_button_expire(room)
			"button_reactivate":
				await _client_button_reactivate(room, data)
			"finish":
				await _client_finish(room)
				return
			_:
				_check(false, "unknown team command %s" % action)
				return


func _client_inspect(room: int) -> void:
	var ready: bool = await _poll(func() -> bool: return NetworkManager.current_room == room and main_node.game != null and main_node.game.room_index == room, 10.0)
	var ok := _check(ready, "client enters room %d" % (room + 1))
	if ready:
		ok = _validate_room(main_node.game, room) and ok
	_send_event("room_ready", room, ok)


func _client_move(room: int) -> void:
	var game = main_node.game
	var start: Vector2 = game.local_player.position
	Input.action_press("move_right")
	await get_tree().create_timer(0.8).timeout
	Input.action_release("move_right")
	var moved: bool = game.local_player.position.distance_to(start) > 30.0
	_check(moved, "client moves locally in the four-player relay game")
	_send_event("move_done", room, moved)


func _client_ack(room: int) -> void:
	var game = main_node.game
	var ok := _check(game != null and game.local_player != null and game.room_index == room, "client acknowledges room %d" % (room + 1))
	if game != null and game.local_player != null:
		game.local_player.position = _safe_pos(game)
	await get_tree().create_timer(0.35).timeout
	_send_event("room_done", room, ok)


func _client_maze(room: int) -> void:
	var game = main_node.game
	var path := _find_path(game, _safe_pos(game), _goal_cell(game))
	var walked := await _walk_path(game, path)
	await get_tree().create_timer(0.35).timeout
	var ok := _check(walked, "client physically navigates room %d maze" % (room + 1))
	_send_event("maze_done", room, ok)


func _client_switches(room: int, data: Dictionary) -> void:
	var game = main_node.game
	var my_id := multiplayer.get_unique_id()
	var assignments: Dictionary = data["assignments"]
	var ok := true
	if assignments.has(my_id):
		var switch_index := int(assignments[my_id])
		game.local_player.position = _safe_pos(game)
		await get_tree().create_timer(0.2).timeout
		game.local_player.position = game.switch_positions[switch_index]
		var activated: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.switch_states[switch_index], 5.0)
		ok = _check(activated, "remote client activates switch %d in room %d" % [switch_index + 1, room + 1]) and ok
	else:
		game.local_player.position = _safe_pos(game)
	var synced: bool = await _poll(func() -> bool: return is_instance_valid(game) and _objectives_done(game), 10.0)
	ok = _check(synced, "client sees team switches and open gates in room %d" % (room + 1)) and ok
	game.local_player.position = _safe_pos(game)
	await get_tree().create_timer(0.4).timeout
	var permanent: bool = await _poll(func() -> bool: return is_instance_valid(game) and _objectives_done(game), 3.0)
	ok = _check(permanent, "client sees switches remain active after leaving in room %d" % (room + 1)) and ok
	_send_event("switches_done", room, ok)


func _client_conveyor(room: int, data: Dictionary) -> void:
	var game = main_node.game
	var assignments: Dictionary = data["assignments"]
	var belt_index := int(assignments.get(multiplayer.get_unique_id(), 0))
	var belt: Dictionary = game.features_node.conveyors[belt_index]
	var belt_pos: Vector2 = belt["position"]
	var force: Vector2 = game.conveyor_velocity_at(belt_pos)
	game.local_player.position = belt_pos
	var pushed: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.local_player != null and game.local_player.position.distance_to(belt_pos) > 12.0, 3.0)
	var direction_ok: bool = is_instance_valid(game) and game.local_player != null and (game.local_player.position - belt_pos).dot(force.normalized()) > 12.0
	var ok := _check(force.length() > 0.0 and pushed and direction_ok, "client feels conveyor force in room %d" % (room + 1))
	_send_event("conveyor_done", room, ok)


func _client_chaser_move(room: int) -> void:
	var game = main_node.game
	var chaser_start: Array = game.chaser_positions.duplicate()
	var moved: bool = await _poll(func() -> bool: return is_instance_valid(game) and _chaser_positions_changed(game, chaser_start), 4.0)
	var ok := _check(moved, "client sees chasers pursue in room %d" % (room + 1))
	_send_event("chaser_moved", room, ok)


func _client_chaser_prepare(room: int) -> void:
	var game = main_node.game
	game.local_player.position = _safe_pos(game)
	await get_tree().create_timer(0.35).timeout
	_send_event("chaser_prepared", room, true)


func _client_chaser_die(room: int, data: Dictionary) -> void:
	var game = main_node.game
	var my_id := multiplayer.get_unique_id()
	var victim := int(data["victim"])
	var baseline := int(data["baseline"])
	if my_id == victim:
		game.local_player.position = data["position"]
	else:
		game.local_player.position = _safe_pos(game)
	var reset: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.deaths > baseline and _no_coins_collected(game), 8.0)
	var ok := _check(reset, "client sees chaser death reset the team coin")
	if my_id == victim:
		var respawned: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.local_player != null and game.local_player.position.distance_to(_safe_pos(game)) <= 20.0, 5.0)
		ok = _check(respawned, "chaser victim respawns at its spawn point") and ok
	_send_event("chaser_reset", room, ok)


func _client_turret_fire(room: int) -> void:
	var game = main_node.game
	var charged: bool = await _poll(func() -> bool: return is_instance_valid(game) and float(game.turret_data[0]["charge"]) > 0.0, 6.0)
	var ok := _check(charged, "client sees turret telegraph in room %d" % (room + 1))
	_send_event("turret_charged", room, ok)
	var fired: bool = await _poll(func() -> bool: return is_instance_valid(game) and not game.projectile_positions.is_empty(), 6.0)
	ok = _check(fired, "client sees turret projectile in room %d" % (room + 1)) and ok
	_send_event("turret_fired", room, ok)


func _client_turret_die(room: int, data: Dictionary) -> void:
	var game = main_node.game
	var my_id := multiplayer.get_unique_id()
	var victim := int(data["victim"])
	var baseline := int(data["baseline"])
	if my_id == victim:
		game.local_player.position = data["position"]
	else:
		game.local_player.position = _safe_pos(game)
	var reset: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.deaths > baseline and _no_coins_collected(game), 8.0)
	var ok := _check(reset, "client sees projectile death reset the team coin")
	if my_id == victim:
		var respawned: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.local_player != null and game.local_player.position.distance_to(_safe_pos(game)) <= 20.0, 5.0)
		ok = _check(respawned, "projectile victim respawns at its spawn point") and ok
	_send_event("turret_reset", room, ok)


func _client_crumble_victim(room: int, data: Dictionary) -> void:
	var game = main_node.game
	var my_id := multiplayer.get_unique_id()
	var victim := int(data["victim"])
	var baseline := int(data["baseline"])
	var tile := int(data["tile"])
	var tile_pos: Vector2 = game.crumble_data[tile]["position"]
	if my_id == victim:
		game.local_player.position = tile_pos
	else:
		game.local_player.position = _safe_pos(game)
	var warning: bool = await _poll(func() -> bool: return is_instance_valid(game) and int(game.crumble_states[tile]) == 1, 5.0)
	var ok := _check(warning, "client sees remote crumble warning")
	_send_event("crumble_warning", room, ok)
	var reset: bool = await _poll(func() -> bool: return is_instance_valid(game) and int(game.crumble_states[tile]) == 2 and game.deaths > baseline and _no_coins_collected(game), 8.0)
	ok = _check(reset, "client sees floor collapse and team coin reset") and ok
	if my_id == victim:
		var respawned: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.local_player != null and game.local_player.position.distance_to(_safe_pos(game)) <= 20.0, 5.0)
		ok = _check(respawned, "crumble victim respawns at its spawn point") and ok
	_send_event("crumble_reset", room, ok)


func _client_crumble_rearm(room: int, data: Dictionary) -> void:
	var game = main_node.game
	var tile := int(data["tile"])
	var rearmed: bool = await _poll(func() -> bool: return is_instance_valid(game) and int(game.crumble_states[tile]) == 0, 4.0)
	var ok := _check(rearmed, "client sees crumbling tile rearm")
	_send_event("crumble_rearmed", room, ok)


func _client_spinner_rotate(room: int) -> void:
	var game = main_node.game
	var spinner_start: Array = game.spinner_angles.duplicate()
	var spun: bool = await _poll(func() -> bool: return is_instance_valid(game) and _spinner_angles_changed(game, spinner_start), 4.0)
	var spinner_center: Vector2 = game.spinner_data[0]["center"]
	var geometry: bool = game._spinner_hit(spinner_center) and not game._spinner_hit(_safe_pos(game))
	var ok := _check(spun and geometry, "client sees rotating spinner hit areas in room %d" % (room + 1))
	_send_event("spinner_rotated", room, ok)


func _client_spinner_prepare(room: int) -> void:
	var game = main_node.game
	game.local_player.position = _safe_pos(game)
	await get_tree().create_timer(0.35).timeout
	_send_event("spinner_prepared", room, true)


func _client_spinner_die(room: int, data: Dictionary) -> void:
	var game = main_node.game
	var my_id := multiplayer.get_unique_id()
	var victim := int(data["victim"])
	var baseline := int(data["baseline"])
	if my_id == victim:
		game.local_player.position = game.spinner_data[0]["center"]
	else:
		game.local_player.position = _safe_pos(game)
	var reset: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.deaths > baseline and _no_coins_collected(game), 8.0)
	var ok := _check(reset, "client sees spinning bar death reset the team coin")
	if my_id == victim:
		var respawned: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.local_player != null and game.local_player.position.distance_to(_safe_pos(game)) <= 20.0, 5.0)
		ok = _check(respawned, "spinner victim respawns at its spawn point") and ok
	_send_event("spinner_reset", room, ok)


func _client_lava_prepare(room: int, data: Dictionary) -> void:
	var game = main_node.game
	var my_id := multiplayer.get_unique_id()
	var assignments: Dictionary = data["assignments"]
	var ok := true
	if assignments.has(my_id):
		var coin_index := int(assignments[my_id])
		game.local_player.position = game.coin_positions[coin_index]
		var collected: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.coin_collected[coin_index], 5.0)
		ok = _check(collected, "remote client collects coin %d before lava" % (coin_index + 1)) and ok
	else:
		game.local_player.position = _safe_pos(game)
	_send_event("lava_prepared", room, ok)


func _client_lava_safe(room: int) -> void:
	var game = main_node.game
	game.local_player.position = _safe_pos(game)
	await get_tree().create_timer(0.35).timeout
	_send_event("lava_safe", room, true)


func _client_lava_die(room: int, data: Dictionary) -> void:
	var game = main_node.game
	var my_id := multiplayer.get_unique_id()
	var victim := int(data["victim"])
	var baseline := int(data["baseline"])
	if my_id == victim:
		game.local_player.position = game.lava_positions[0]
	var reset: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.deaths > baseline and _no_coins_collected(game), 8.0)
	var ok := _check(reset, "client sees lava death reset every team coin")
	if my_id == victim:
		var respawned: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.local_player != null and game.local_player.position.distance_to(_safe_pos(game)) <= 20.0, 5.0)
		ok = _check(respawned, "lava victim respawns at its spawn point") and ok
	_send_event("lava_reset", room, ok)


func _client_button_activate(room: int, data: Dictionary) -> void:
	var game = main_node.game
	if multiplayer.get_unique_id() == int(data["actor"]):
		game.local_player.position = _safe_pos(game)
		await get_tree().create_timer(0.2).timeout
		game.local_player.position = game.button_positions[0]
	else:
		game.local_player.position = _safe_pos(game)
	var active: bool = await _poll(func() -> bool: return is_instance_valid(game) and _objectives_done(game), 8.0)
	var ok := _check(active, "client sees remote button activation and open gates in room %d" % (room + 1))
	_send_event("button_active", room, ok)


func _client_button_leave(room: int, _data: Dictionary) -> void:
	var game = main_node.game
	game.local_player.position = _safe_pos(game)
	await get_tree().create_timer(0.4).timeout
	_send_event("button_left", room, true)


func _client_button_expire(room: int) -> void:
	var game = main_node.game
	var expired: bool = await _poll(func() -> bool: return is_instance_valid(game) and not game._buttons_active() and _gates_closed(game), 5.0)
	var ok := _check(expired, "client sees timed button expiration and closed gates in room %d" % (room + 1))
	_send_event("button_expired", room, ok)


func _client_button_reactivate(room: int, data: Dictionary) -> void:
	var game = main_node.game
	if multiplayer.get_unique_id() == int(data["actor"]):
		game.local_player.position = game.button_positions[0]
	else:
		game.local_player.position = _safe_pos(game)
	var active: bool = await _poll(func() -> bool: return is_instance_valid(game) and _objectives_done(game), 8.0)
	var ok := _check(active, "client sees remote button reactivation and reopened gates in room %d" % (room + 1))
	_send_event("button_reactivated", room, ok)


func _client_finish(room: int) -> void:
	var lobby: bool = await _poll(func() -> bool: return main_node.game == null and not NetworkManager.game_in_progress, 10.0)
	var ok := _check(lobby, "client receives the final relay return to lobby")
	_send_event("lobby_ready", room, ok)
	NetworkManager.leave_game()
	await get_tree().create_timer(1.2).timeout

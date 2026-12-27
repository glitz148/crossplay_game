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


func _expected_boosts(room: int) -> int:
	return LevelDataScript.ROOMS[room].get("boosts", []).size()


func _expected_portals(room: int) -> int:
	return LevelDataScript.ROOMS[room].get("portals", []).size()


func _expected_spinners(room: int) -> int:
	return LevelDataScript.ROOMS[room].get("spinners", []).size()


func _expected_chasers(room: int) -> int:
	return LevelDataScript.ROOMS[room].get("chasers", []).size()


func _expected_conveyors(room: int) -> int:
	return LevelDataScript.ROOMS[room].get("conveyors", []).size()


func _expected_turrets(room: int) -> int:
	return LevelDataScript.ROOMS[room].get("turrets", []).size()


func _expected_crumbles(room: int) -> int:
	return LevelDataScript.ROOMS[room].get("crumbles", []).size()


func _internal_pillars(room: int) -> int:
	var grid: Array = LevelDataScript.ROOMS[room]["grid"]
	var count := 0
	for y in range(1, grid.size() - 1):
		for x in range(1, grid[y].length() - 1):
			if grid[y][x] == "#":
				count += 1
	return count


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


func _first_spinner_room() -> int:
	for i in range(LevelDataScript.ROOMS.size()):
		if _expected_spinners(i) > 0:
			return i
	return -1


func _first_conveyor_room() -> int:
	for i in range(LevelDataScript.ROOMS.size()):
		if _expected_conveyors(i) > 0:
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


func _activate_objectives(game, timeout: float) -> bool:
	var waited := 0.0
	game.local_player.position = game.player_spawn.get(game.local_player.peer_id, Vector2(128, 128))
	await get_tree().create_timer(0.2).timeout
	waited += 0.2
	for i in range(game.switch_positions.size()):
		if game.switch_states[i]:
			continue
		game.local_player.position = game.switch_positions[i]
		var activated: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.switch_states[i], 3.0)
		if not activated:
			return false
		waited += 0.2
		if waited > timeout:
			return false
	for i in range(game.button_positions.size()):
		game.local_player.position = game.button_positions[i]
		var activated: bool = await _poll(func() -> bool: return is_instance_valid(game) and float(game.button_remaining[i]) > 0.0, 3.0)
		if not activated:
			return false
		waited += 0.2
		if waited > timeout:
			return false
	return game._objectives_complete()


func _goal_pos(game, fraction: float) -> Vector2:
	var r: Rect2 = game.goal_rect
	return r.position + r.size * Vector2(fraction, 0.5)


func _all_coins(game) -> bool:
	for state in game.coin_collected:
		if not state:
			return false
	return true


func _no_coins_collected(game) -> bool:
	for state in game.coin_collected:
		if state:
			return false
	return true


func _coins_visible(game) -> bool:
	for coin in game.coins:
		if coin.collected or not coin.visible or coin.scale != Vector2.ONE:
			return false
	return true


func _nearest_open_ack_pos(game, preferred: Vector2) -> Vector2:
	var best := preferred
	var best_distance := INF
	for y in range(game.grid.size()):
		for x in range(game.grid[y].length()):
			var cell: String = game.grid[y][x]
			if cell == "#" or cell == "D" or cell == "E" or cell == "L":
				continue
			var candidate := Vector2(x * 64 + 32, y * 64 + 32)
			var distance := candidate.distance_to(preferred)
			if distance < best_distance:
				best_distance = distance
				best = candidate
	return best


func _reset_ack_pos(game) -> Vector2:
	return _nearest_open_ack_pos(game, Vector2(game.world_rect.size.x - 96.0, 96.0))


func _reset_done_ack_pos(game) -> Vector2:
	return _nearest_open_ack_pos(game, Vector2(96.0, game.world_rect.size.y - 96.0))


func _spinner_coin_ack_pos(game) -> Vector2:
	return _nearest_open_ack_pos(game, Vector2(game.world_rect.size.x - 96.0, game.world_rect.size.y - 96.0))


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
		if room == 3:
			_check(game.coins.size() == 2, "room 4 has a reduced two-coin requirement")
		_check(game.features_node.boost_pads.size() == _expected_boosts(room), "room %d has %d boost pads" % [room + 1, _expected_boosts(room)])
		_check(game.features_node.portal_pairs.size() == _expected_portals(room), "room %d has %d portal pairs" % [room + 1, _expected_portals(room)])
		_check(game.spinner_data.size() == _expected_spinners(room), "room %d has %d spinning bars" % [room + 1, _expected_spinners(room)])
		_check(game.chaser_data.size() == _expected_chasers(room), "room %d has %d chasers" % [room + 1, _expected_chasers(room)])
		_check(game.features_node.conveyors.size() == _expected_conveyors(room), "room %d has %d conveyors" % [room + 1, _expected_conveyors(room)])
		_check(game.turret_data.size() == _expected_turrets(room), "room %d has %d turrets" % [room + 1, _expected_turrets(room)])
		_check(game.crumble_data.size() == _expected_crumbles(room), "room %d has %d crumbling tiles" % [room + 1, _expected_crumbles(room)])
		_check(_internal_pillars(room) == 32, "room %d has a 32-pillar maze layout" % (room + 1))
		_check(game.lava_positions.size() == _expected_cells(room, "L"), "room %d has %d lava tiles" % [room + 1, _expected_cells(room, "L")])
		_check(game.switch_positions.size() == _expected_cells(room, "S"), "room %d has %d switches" % [room + 1, _expected_cells(room, "S")])
		_check(game.button_positions.size() == _expected_cells(room, "B"), "room %d has %d buttons" % [room + 1, _expected_cells(room, "B")])
		_check(game.gate_bodies.size() == _expected_cells(room, "D") + _expected_cells(room, "E"), "room %d has synchronized gates" % (room + 1))
		if room > 0:
			for peer_id in game.player_spawn:
				game.invuln_until[peer_id] = game.enemy_time + 60.0
		if not game.turret_data.is_empty():
			game.local_player.position = _chaser_lure_pos(game)
			var charged: bool = await _poll(func() -> bool: return is_instance_valid(game) and float(game.turret_data[0]["charge"]) > 0.0, 6.0)
			_check(charged, "host turret telegraphs its shot in room %d" % (room + 1))
			var fired: bool = await _poll(func() -> bool: return is_instance_valid(game) and not game.projectile_positions.is_empty(), 6.0)
			var projectile_moved := false
			if fired:
				var projectile_start: Vector2 = game.projectile_positions[0]
				projectile_moved = await _poll(func() -> bool: return is_instance_valid(game) and not game.projectile_positions.is_empty() and game.projectile_positions[0].distance_to(projectile_start) > 5.0, 4.0)
			_check(fired and projectile_moved, "host turret fires a moving projectile in room %d" % (room + 1))
			_check(game._turret_hit(game.turret_data[0]["position"]), "turret hub has a live hit area")
			_check(not game._projectile_can_travel(Vector2(32, 32)), "pillars block turret projectiles")
			_check(not game._projectile_can_travel(game.player_spawn.get(HOST_ID, Vector2(128, 128))), "safe zones block turret projectiles")
			game.local_player.position = game.player_spawn.get(HOST_ID, Vector2(128, 128))
		if not game.crumble_data.is_empty():
			var crumble_remote = _find_remote_player(game)
			var crumble_ready := _reset_ack_pos(game)
			var ready: bool = await _poll(func() -> bool: return is_instance_valid(crumble_remote) and crumble_remote.remote_target.distance_to(crumble_ready) < 40.0, 6.0)
			_check(ready, "client acknowledges crumble test readiness in room %d" % (room + 1))
			var crumble_pos: Vector2 = game.crumble_data[0]["position"]
			game.local_player.position = crumble_pos
			var warning: bool = await _poll(func() -> bool: return is_instance_valid(game) and int(game.crumble_states[0]) == 1, 4.0)
			_check(warning, "host crumbling tile warns before collapse in room %d" % (room + 1))
			var gone: bool = await _poll(func() -> bool: return is_instance_valid(game) and int(game.crumble_states[0]) == 2, 4.0)
			_check(gone and game._crumble_collapsed_at(crumble_pos), "host crumbling tile collapses in room %d" % (room + 1))
			var crumble_done := _reset_done_ack_pos(game)
			var done: bool = await _poll(func() -> bool: return is_instance_valid(crumble_remote) and crumble_remote.remote_target.distance_to(crumble_done) < 40.0, 6.0)
			_check(done, "client acknowledges crumble collapse in room %d" % (room + 1))
			game.local_player.position = game.player_spawn.get(HOST_ID, Vector2(128, 128))
			game.crumble_timers[0] = 0.15
			var rearmed: bool = await _poll(func() -> bool: return is_instance_valid(game) and int(game.crumble_states[0]) == 0, 4.0)
			_check(rearmed, "host crumbling tile rearms in room %d" % (room + 1))
		if not game.chaser_data.is_empty():
			game.local_player.position = _chaser_lure_pos(game)
			var chaser_start: Array = game.chaser_positions.duplicate()
			var chasers_moved: bool = await _poll(func() -> bool: return is_instance_valid(game) and _chaser_positions_changed(game, chaser_start), 4.0)
			_check(chasers_moved, "host chasers pursue players in room %d" % (room + 1))
			_check(game._chaser_can_occupy(game.chaser_positions[0]), "host chaser stays outside walls and safe zones")
			_check(not game._chaser_can_occupy(Vector2(32, 32)), "chaser wall exclusion works")
			_check(not game._chaser_can_occupy(game.player_spawn.get(HOST_ID, Vector2(128, 128))), "chaser spawn exclusion works")
			_check(not game._chaser_can_occupy(game.goal_rect.get_center()), "chaser goal exclusion works")
			if room == 1 and not game.coin_positions.is_empty():
				var route: Array = game._chaser_path(game.chaser_positions[0], game.coin_positions[0])
				var route_ok := not route.is_empty()
				for waypoint in route:
					route_ok = game._chaser_can_occupy(waypoint) and route_ok
				_check(route_ok, "chaser pathfinding routes through the pillar maze")
			game.local_player.position = game.player_spawn.get(HOST_ID, Vector2(128, 128))
		if room == _first_conveyor_room() and not game.features_node.conveyors.is_empty():
			var belt: Dictionary = game.features_node.conveyors[0]
			var belt_pos: Vector2 = belt["position"]
			var force: Vector2 = game.conveyor_velocity_at(belt_pos)
			game.local_player.position = belt_pos
			var pushed: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.local_player != null and game.local_player.position.distance_to(belt_pos) > 12.0, 3.0)
			var direction_ok: bool = is_instance_valid(game) and game.local_player != null and (game.local_player.position - belt_pos).dot(force.normalized()) > 12.0
			_check(force.length() > 0.0 and pushed and direction_ok, "host conveyor pushes player in its arrow direction")
			game.local_player.position = game.player_spawn.get(HOST_ID, Vector2(128, 128))
		if room == 0:
			if not game.features_node.boost_pads.is_empty():
				var pad_pos: Vector2 = game.features_node.boost_pads[0]["position"]
				game.local_player.position = pad_pos
				var boosted: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.local_player != null and game.local_player.boosted, 3.0)
				_check(boosted, "host speed pad boosts player")
				game.local_player.position = game.player_spawn.get(HOST_ID, Vector2(128, 128))
				var unboosted: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.local_player != null and not game.local_player.boosted, 3.0)
				_check(unboosted, "host boost ends away from speed pad")
				_check(game.speed_multiplier_at(Vector2(-100, -100)) == 1.0, "host speed multiplier defaults to normal")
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
			if not game.features_node.portal_pairs.is_empty():
				for peer_id in game.player_spawn:
					game.invuln_until[peer_id] = game.enemy_time + 30.0
				var pair: Dictionary = game.features_node.portal_pairs[0]
				var portal_a: Vector2 = pair["a"]
				var portal_b: Vector2 = pair["b"]
				game.local_player.position = portal_a
				var host_portal: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.local_player != null and game.local_player.position.distance_to(portal_b) < 12.0, 4.0)
				_check(host_portal, "host portal teleports to linked exit")
				game.portal_cooldown_until[HOST_ID] = game.enemy_time + 30.0
				var remote_portal = _find_remote_player(game)
				var client_portal: bool = await _poll(func() -> bool: return is_instance_valid(remote_portal) and remote_portal.remote_target.distance_to(portal_b) < 12.0, 8.0)
				_check(client_portal, "host teleports client through linked portal")
				if is_instance_valid(remote_portal):
					game.portal_cooldown_until[remote_portal.peer_id] = game.enemy_time + 30.0
		if room == 1:
			game.local_player.position = host_goal
			var remote1 = _find_remote_player(game)
			var client_in_goal: bool = await _poll(func() -> bool: return is_instance_valid(remote1) and remote1.remote_target.distance_to(client_goal) < 40.0, 6.0)
			_check(client_in_goal, "host sees client waiting in goal")
			if client_in_goal:
				await get_tree().create_timer(0.6).timeout
				_check(not game.solved, "goal does not count before coins collected")
		if room == 1 and _expected_coins(room) >= 2:
			var remote_reset = _find_remote_player(game)
			var reset_ack := _reset_ack_pos(game)
			var reset_done_ack := _reset_done_ack_pos(game)
			var prepared := true
			for i in range(2):
				game.local_player.position = game.coin_positions[i]
				var coin_ready: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.coin_collected[i], 3.0)
				prepared = prepared and coin_ready
			_check(prepared, "host collects two coins before death reset")
			var acknowledged: bool = await _poll(func() -> bool: return is_instance_valid(remote_reset) and remote_reset.remote_target.distance_to(reset_ack) < 40.0, 6.0)
			_check(acknowledged, "client acknowledges collected coins before reset")
			var baseline_reset: int = game.deaths
			game.invuln_until[HOST_ID] = 0.0
			game.local_player.position = game.enemies[0].position
			var reset: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.deaths > baseline_reset and _no_coins_collected(game), 5.0)
			_check(reset, "death resets every coin on host")
			var reset_visible: bool = await _poll(func() -> bool: return is_instance_valid(game) and _coins_visible(game), 2.0)
			_check(reset_visible, "reset coins are visible again on host")
			var done_ack: bool = await _poll(func() -> bool: return is_instance_valid(remote_reset) and remote_reset.remote_target.distance_to(reset_done_ack) < 40.0, 6.0)
			_check(done_ack, "client acknowledges synchronized coin reset")
			for peer_id in game.player_spawn:
				game.invuln_until[peer_id] = game.enemy_time + 60.0
		if not game.spinner_data.is_empty():
			var spinner_start: Array = game.spinner_angles.duplicate()
			var spun: bool = await _poll(func() -> bool: return is_instance_valid(game) and _spinner_angles_changed(game, spinner_start), 4.0)
			_check(spun, "host spinning bars rotate in room %d" % (room + 1))
			var spinner_center: Vector2 = game.spinner_data[0]["center"]
			_check(game._spinner_hit(spinner_center), "spinner hub has a live hit area on host")
			_check(not game._spinner_hit(game.player_spawn.get(HOST_ID, Vector2(128, 128))), "spinner sweep keeps host spawn safe")
			if room == _first_spinner_room() and not game.coin_positions.is_empty():
				var spinner_remote = _find_remote_player(game)
				var spinner_ready := _reset_ack_pos(game)
				var ready: bool = await _poll(func() -> bool: return is_instance_valid(spinner_remote) and spinner_remote.remote_target.distance_to(spinner_ready) < 40.0, 6.0)
				_check(ready, "client acknowledges spinner test readiness")
				game.local_player.position = game.coin_positions[0]
				var coin_ready: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.coin_collected[0], 3.0)
				_check(coin_ready, "host collects a coin before spinner death")
				var coin_ack := _spinner_coin_ack_pos(game)
				var coin_acknowledged: bool = await _poll(func() -> bool: return is_instance_valid(spinner_remote) and spinner_remote.remote_target.distance_to(coin_ack) < 40.0, 6.0)
				_check(coin_acknowledged, "client acknowledges coin collection before spinner death")
				var spinner_baseline: int = game.deaths
				game.invuln_until[HOST_ID] = 0.0
				game.local_player.position = spinner_center
				var spinner_died: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.deaths > spinner_baseline and _no_coins_collected(game), 5.0)
				_check(spinner_died, "spinning bar kills host and resets collected coins")
				for peer_id in game.player_spawn:
					game.invuln_until[peer_id] = game.enemy_time + 60.0
				var reset_done := _reset_done_ack_pos(game)
				var reset_acknowledged: bool = await _poll(func() -> bool: return is_instance_valid(spinner_remote) and spinner_remote.remote_target.distance_to(reset_done) < 40.0, 6.0)
				_check(reset_acknowledged, "client acknowledges spinner coin reset")
		if room == _first_room_with("L") and not game.lava_positions.is_empty() and not game.coin_positions.is_empty():
			game.local_player.position = game.coin_positions[0]
			await _poll(func() -> bool: return is_instance_valid(game) and game.coin_collected[0], 3.0)
			var lava_baseline: int = game.deaths
			game.invuln_until[HOST_ID] = 0.0
			game.local_player.position = game.lava_positions[0]
			var lava_died: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.deaths > lava_baseline and _no_coins_collected(game), 5.0)
			_check(lava_died, "lava kills host and resets collected coins")
			for peer_id in game.player_spawn:
				game.invuln_until[peer_id] = game.enemy_time + 60.0
		if _expected_coins(room) > 0:
			var collected: bool = await _collect_all_coins(game, 20.0)
			_check(collected, "host collects all coins in room %d" % (room + 1))
			if not collected:
				return
		if _expected_cells(room, "S") > 0 or _expected_cells(room, "B") > 0:
			if room == _first_room_with("S"):
				game.local_player.position = host_goal
				var remote_objective = _find_remote_player(game)
				var client_ready: bool = await _poll(func() -> bool: return is_instance_valid(remote_objective) and remote_objective.remote_target.distance_to(client_goal) < 40.0, 6.0)
				_check(client_ready, "host sees client waiting before objectives")
				if client_ready:
					await get_tree().create_timer(0.6).timeout
					_check(not game.solved, "goal does not count before multiplayer objectives")
				var client_objectives: bool = await _poll(func() -> bool: return is_instance_valid(game) and game._objectives_complete(), 20.0)
				_check(client_objectives, "host registers client-activated switches")
			else:
				var host_objectives: bool = await _activate_objectives(game, 20.0)
				_check(host_objectives, "host activates multiplayer objectives in room %d" % (room + 1))
			var gates_open: bool = await _poll(func() -> bool: return is_instance_valid(game) and _gates_open(game), 3.0)
			_check(gates_open, "gates open on host in room %d" % (room + 1))
			if room == _first_room_with("B"):
				game.button_until[0] = game.enemy_time + 0.2
				game.local_player.position = game.player_spawn.get(HOST_ID, Vector2(128, 128))
				var expired: bool = await _poll(func() -> bool: return is_instance_valid(game) and not game._buttons_active(), 3.0)
				_check(expired, "timed button expires and closes host gates")
				var remote_button = _find_remote_player(game)
				var button_ack := _reset_ack_pos(game)
				var acknowledged: bool = await _poll(func() -> bool: return is_instance_valid(remote_button) and remote_button.remote_target.distance_to(button_ack) < 40.0, 6.0)
				_check(acknowledged, "client acknowledges timed button expiry")
				var reactivated: bool = await _activate_objectives(game, 10.0)
				_check(reactivated and _gates_open(game), "host reactivates timed button and gates")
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
		if room == 3:
			_check(game.coins.size() == 2, "client room 4 has a reduced two-coin requirement")
		_check(game.features_node.boost_pads.size() == _expected_boosts(room), "client room %d boost pad count" % (room + 1))
		_check(game.features_node.portal_pairs.size() == _expected_portals(room), "client room %d portal pair count" % (room + 1))
		_check(game.spinner_data.size() == _expected_spinners(room), "client room %d spinning bar count" % (room + 1))
		_check(game.chaser_data.size() == _expected_chasers(room), "client room %d chaser count" % (room + 1))
		_check(game.features_node.conveyors.size() == _expected_conveyors(room), "client room %d conveyor count" % (room + 1))
		_check(game.turret_data.size() == _expected_turrets(room), "client room %d turret count" % (room + 1))
		_check(game.crumble_data.size() == _expected_crumbles(room), "client room %d crumbling tile count" % (room + 1))
		_check(_internal_pillars(room) == 32, "client room %d has a 32-pillar maze layout" % (room + 1))
		_check(game.lava_positions.size() == _expected_cells(room, "L"), "client room %d lava count" % (room + 1))
		_check(game.switch_positions.size() == _expected_cells(room, "S"), "client room %d switch count" % (room + 1))
		_check(game.button_positions.size() == _expected_cells(room, "B"), "client room %d button count" % (room + 1))
		_check(game.gate_bodies.size() == _expected_cells(room, "D") + _expected_cells(room, "E"), "client room %d gate count" % (room + 1))
		if not game.turret_data.is_empty():
			var fired: bool = await _poll(func() -> bool: return is_instance_valid(game) and not game.projectile_positions.is_empty(), 8.0)
			var projectile_moved := false
			if fired:
				var projectile_start: Vector2 = game.projectile_positions[0]
				projectile_moved = await _poll(func() -> bool: return is_instance_valid(game) and not game.projectile_positions.is_empty() and game.projectile_positions[0].distance_to(projectile_start) > 5.0, 4.0)
			_check(fired and projectile_moved, "client sees turret projectiles move in room %d" % (room + 1))
		if not game.crumble_data.is_empty():
			game.local_player.position = _reset_ack_pos(game)
			var warning: bool = await _poll(func() -> bool: return is_instance_valid(game) and int(game.crumble_states[0]) == 1, 6.0)
			_check(warning, "client sees crumble warning in room %d" % (room + 1))
			var gone: bool = await _poll(func() -> bool: return is_instance_valid(game) and int(game.crumble_states[0]) == 2, 6.0)
			_check(gone, "client sees crumble collapse in room %d" % (room + 1))
			game.local_player.position = _reset_done_ack_pos(game)
			var rearmed: bool = await _poll(func() -> bool: return is_instance_valid(game) and int(game.crumble_states[0]) == 0, 6.0)
			_check(rearmed, "client sees crumble tile rearm in room %d" % (room + 1))
		if not game.chaser_data.is_empty():
			var chaser_start: Array = game.chaser_positions.duplicate()
			var chasers_moved: bool = await _poll(func() -> bool: return is_instance_valid(game) and _chaser_positions_changed(game, chaser_start), 4.0)
			_check(chasers_moved, "client sees chasers move in room %d" % (room + 1))
		if room == _first_conveyor_room() and game.features_node.conveyors.size() > 1:
			var belt: Dictionary = game.features_node.conveyors[1]
			var belt_pos: Vector2 = belt["position"]
			var force: Vector2 = game.conveyor_velocity_at(belt_pos)
			game.local_player.position = belt_pos
			var pushed: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.local_player != null and game.local_player.position.distance_to(belt_pos) > 12.0, 3.0)
			var direction_ok: bool = is_instance_valid(game) and game.local_player != null and (game.local_player.position - belt_pos).dot(force.normalized()) > 12.0
			_check(force.length() > 0.0 and pushed and direction_ok, "client conveyor pushes player in its arrow direction")
			game.local_player.position = game.player_spawn.get(game.local_player.peer_id, Vector2(128, 128))
		if room == 0:
			if not game.features_node.boost_pads.is_empty():
				var pad_pos: Vector2 = game.features_node.boost_pads[0]["position"]
				game.local_player.position = pad_pos
				var boosted: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.local_player != null and game.local_player.boosted, 3.0)
				_check(boosted, "client speed pad boosts player")
				game.local_player.position = CLIENT_SPAWN_R1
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
			if not game.features_node.portal_pairs.is_empty():
				var pair: Dictionary = game.features_node.portal_pairs[0]
				var portal_a: Vector2 = pair["a"]
				var portal_b: Vector2 = pair["b"]
				var host_node = game.players_node.get_node_or_null("Player_%d" % HOST_ID)
				var host_portal_seen: bool = await _poll(func() -> bool: return is_instance_valid(host_node) and host_node.position.distance_to(portal_b) < 12.0, 6.0)
				_check(host_portal_seen, "client sees host portal teleport")
				game.local_player.position = portal_a
				var client_portal: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.local_player != null and game.local_player.position.distance_to(portal_b) < 12.0, 6.0)
				_check(client_portal, "client portal teleports to linked exit")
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
		if room == 1 and _expected_coins(room) >= 2:
			var saw_coins: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.coin_collected.size() >= 2 and game.coin_collected[0] and game.coin_collected[1], 8.0)
			_check(saw_coins, "client sees coins collected before death")
			game.local_player.position = _reset_ack_pos(game)
			var reset_seen: bool = await _poll(func() -> bool: return is_instance_valid(game) and _no_coins_collected(game), 8.0)
			_check(reset_seen, "client sees every coin reset after death")
			var reset_visible: bool = await _poll(func() -> bool: return is_instance_valid(game) and _coins_visible(game), 2.0)
			_check(reset_visible, "reset coins are visible again on client")
			game.local_player.position = _reset_done_ack_pos(game)
		if not game.spinner_data.is_empty():
			var spinner_start: Array = game.spinner_angles.duplicate()
			var spun: bool = await _poll(func() -> bool: return is_instance_valid(game) and _spinner_angles_changed(game, spinner_start), 4.0)
			_check(spun, "client sees spinning bars rotate in room %d" % (room + 1))
			if room == _first_spinner_room() and not game.coin_positions.is_empty():
				game.local_player.position = _reset_ack_pos(game)
				var deaths_before: int = game.deaths
				var saw_coin: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.coin_collected.size() > 0 and game.coin_collected[0], 8.0)
				_check(saw_coin, "client sees coin collected before spinner death")
				game.local_player.position = _spinner_coin_ack_pos(game)
				var reset_seen: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.deaths > deaths_before and _no_coins_collected(game), 8.0)
				_check(reset_seen, "client sees spinning bar death and team coin reset")
				var reset_visible: bool = await _poll(func() -> bool: return is_instance_valid(game) and _coins_visible(game), 2.0)
				_check(reset_visible, "spinner-reset coins are visible again on client")
				game.local_player.position = _reset_done_ack_pos(game)
		if _expected_coins(room) > 0:
			var coins_done: bool = await _poll(func() -> bool: return is_instance_valid(game) and _all_coins(game), 20.0)
			_check(coins_done, "client sees coins collected in room %d" % (room + 1))
			if not coins_done:
				return
		if _expected_cells(room, "S") > 0 or _expected_cells(room, "B") > 0:
			if room == _first_room_with("S"):
				game.local_player.position = client_goal
				var host_node = game.players_node.get_node_or_null("Player_%d" % HOST_ID)
				var host_ready: bool = await _poll(func() -> bool: return is_instance_valid(host_node) and host_node.position.distance_to(_goal_pos(game, 0.35)) < 40.0, 6.0)
				_check(host_ready, "client sees host waiting before objectives")
				if host_ready:
					await get_tree().create_timer(0.6).timeout
					_check(not game.solved, "client goal waits for multiplayer objectives")
				var client_objectives: bool = await _activate_objectives(game, 20.0)
				_check(client_objectives, "client activates switches for the team")
			else:
				var synced_objectives: bool = await _poll(func() -> bool: return is_instance_valid(game) and game._objectives_complete(), 20.0)
				_check(synced_objectives, "client sees host objectives in room %d" % (room + 1))
			var gates_open: bool = await _poll(func() -> bool: return is_instance_valid(game) and _gates_open(game), 3.0)
			_check(gates_open, "gates open on client in room %d" % (room + 1))
			if room == _first_room_with("B"):
				var expired: bool = await _poll(func() -> bool: return is_instance_valid(game) and not game._buttons_active(), 5.0)
				_check(expired, "client sees timed button expire and gates close")
				game.local_player.position = _reset_ack_pos(game)
				var reactivated: bool = await _poll(func() -> bool: return is_instance_valid(game) and game._objectives_complete() and _gates_open(game), 10.0)
				_check(reactivated, "client sees timed button reactivate and gates reopen")
		var solved: bool = await _hold_goal_until_solved(game, client_goal, 12.0)
		_check(solved, "room %d solved on client" % (room + 1))
		if not solved:
			return
		_check(game.hud_win.visible, "win banner visible on client (room %d)" % (room + 1))
	var lobby: bool = await _poll(func() -> bool: return main_node.game == null and not NetworkManager.game_in_progress, 10.0)
	_check(lobby, "client returns to lobby after final room")
	_check(main_node.lobby.visible, "lobby visible on client")

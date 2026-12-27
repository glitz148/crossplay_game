extends Node2D

const PlayerScene := preload("res://scenes/player.tscn")
const EnemyScene := preload("res://scenes/enemy.tscn")
const CoinScene := preload("res://scenes/coin.tscn")
const LevelDataScript := preload("res://scripts/level_data.gd")
const TouchControlsScript := preload("res://scripts/touch_controls.gd")

const TILE := 64
const HIT_DISTANCE := 30.0
const COIN_PICKUP_DISTANCE := 34.0
const RESPAWN_INVULN := 1.5
const START_INVULN := 2.0
const ENEMY_SYNC_INTERVAL := 0.05
const EVALUATION_INTERVAL := 0.1
const WIN_RETURN_DELAY := 4.0
const COIN_RESET_LOCKOUT := 0.75
const PORTAL_COOLDOWN := 1.25
const OBJECTIVE_DISTANCE := 30.0
const BUTTON_DURATION := 6.0
const BUTTON_SYNC_INTERVAL := 0.1
const SPINNER_HIT_DISTANCE := 22.0
const CHASER_HIT_DISTANCE := 28.0
const CHASER_RADIUS := 14.0
const CHASER_SPAWN_SAFE_RADIUS := 120.0
const CHASER_LEASH_RADIUS := 384.0
const CHASER_GOAL_MARGIN := 24.0
const CHASER_REPATH_INTERVAL := 0.25
const TURRET_CHARGE_TIME := 0.65
const TURRET_RANGE := 640.0
const TURRET_HIT_DISTANCE := 24.0
const PROJECTILE_HIT_DISTANCE := 20.0
const PROJECTILE_LIFETIME := 3.0
const CRUMBLE_TRIGGER_DISTANCE := 30.0
const CRUMBLE_IDLE := 0
const CRUMBLE_WARNING := 1
const CRUMBLE_GONE := 2

@onready var features_node = $Features
@onready var walls_node: Node2D = $Walls
@onready var enemies_node: Node2D = $Enemies
@onready var coins_node: Node2D = $Coins
@onready var players_node: Node2D = $Players

var room_index := 0
var room_count := 1
var room_name := ""
var grid: Array = []
var spawn_points: Array[Vector2] = []
var goal_rect := Rect2()
var world_rect := Rect2()

var enemies: Array = []
var enemy_data: Array = []
var enemy_positions: Array = []
var enemy_targets: Array = []
var enemy_time := 0.0
var enemy_sync_timer := 0.0

var spinner_data: Array = []
var spinner_angles: Array = []
var spinner_targets: Array = []

var chaser_data: Array = []
var chaser_positions: Array = []
var chaser_targets: Array = []

var turret_data: Array = []
var projectile_positions: Array = []
var projectile_targets: Array = []
var projectile_velocities: Array = []
var projectile_lifetimes: Array = []

var crumble_data: Array = []
var crumble_states: Array = []
var crumble_timers: Array = []
var crumble_occupied: Array = []

var coins: Array = []
var coin_positions: Array = []
var coin_collected: Array = []
var coin_lockout_until := 0.0

var deaths := 0
var invuln_until: Dictionary = {}
var player_spawn: Dictionary = {}
var portal_cooldown_until: Dictionary = {}
var lava_cells: Dictionary = {}
var lava_positions: Array[Vector2] = []
var switch_positions: Array[Vector2] = []
var button_positions: Array[Vector2] = []
var switch_states: Array = []
var button_until: Array = []
var button_remaining: Array = []
var button_latches: Dictionary = {}
var button_sync_timer := 0.0
var gate_bodies: Array = []
var gate_shapes: Array = []
var gate_kinds: Array = []
var gate_open_states: Array = []

var solved := false
var win_timer := -1.0
var evaluation_timer := 0.0

var hud_status: Label = null
var hud_win: Label = null
var local_player = null


func _ready() -> void:
	set_multiplayer_authority(NetworkManager.host_peer_id)
	room_index = NetworkManager.current_room
	room_count = LevelDataScript.ROOMS.size()
	var room: Dictionary = LevelDataScript.ROOMS[room_index]
	room_name = room["name"]
	grid = room["grid"]
	_parse_level()
	features_node.setup(room, room_index, goal_rect)
	_build_walls()
	_build_spinners(room.get("spinners", []))
	_build_chasers(room.get("chasers", []))
	_build_turrets(room.get("turrets", []))
	_build_crumbles(room.get("crumbles", []))
	_initialize_objectives()
	_apply_objectives()
	_build_enemies(room.get("enemies", []))
	_build_coins()
	_build_hud()
	_spawn_all_players()
	if NetworkManager.is_host:
		NetworkManager.players_changed.connect(_on_server_players_changed)
		for peer_id in NetworkManager.players:
			invuln_until[peer_id] = START_INVULN
	elif NetworkManager.is_online():
		rpc_id(NetworkManager.host_peer_id, "request_snapshot")
	_apply_hud()


func _physics_process(delta: float) -> void:
	if NetworkManager.is_host:
		enemy_time += delta
		_update_spinners()
		_update_chasers(delta)
		_update_turrets(delta)
		_update_crumbles(delta)
		_update_button_remaining()
		for i in range(enemies.size()):
			enemy_positions[i] = _enemy_pos(enemy_data[i], enemy_time)
			enemies[i].position = enemy_positions[i]
		enemy_sync_timer += delta
		if enemy_sync_timer >= ENEMY_SYNC_INTERVAL:
			enemy_sync_timer = 0.0
			NetworkManager.broadcast_rpc(self, "sync_enemies", [PackedVector2Array(enemy_positions)])
			if not spinner_data.is_empty():
				NetworkManager.broadcast_rpc(self, "sync_spinners", [PackedFloat32Array(spinner_angles)])
			if not chaser_data.is_empty():
				NetworkManager.broadcast_rpc(self, "sync_chasers", [PackedVector2Array(chaser_positions)])
			if not turret_data.is_empty():
				_sync_turret_state()
			if not crumble_data.is_empty():
				_sync_crumble_state()
		if not solved:
			_check_objectives()
			_check_portals()
			_check_deaths()
			_check_coins()
			_apply_objectives()
			button_sync_timer += delta
			if button_sync_timer >= BUTTON_SYNC_INTERVAL:
				button_sync_timer = 0.0
				_sync_button_remaining()
		if win_timer > 0.0:
			win_timer -= delta
			if win_timer <= 0.0:
				win_timer = -1.0
				NetworkManager.advance_room()
			return
		evaluation_timer += delta
		if evaluation_timer >= EVALUATION_INTERVAL:
			evaluation_timer = 0.0
			_check_win()
	else:
		for i in range(enemies.size()):
			if i < enemy_targets.size():
				enemies[i].position = enemies[i].position.lerp(enemy_targets[i], clampf(delta * 12.0, 0.0, 1.0))
		if not spinner_data.is_empty():
			for i in range(spinner_angles.size()):
				if i < spinner_targets.size():
					spinner_angles[i] = lerp_angle(float(spinner_angles[i]), float(spinner_targets[i]), clampf(delta * 12.0, 0.0, 1.0))
			features_node.set_spinners(spinner_data, spinner_angles)
		if not chaser_data.is_empty():
			for i in range(chaser_positions.size()):
				if i < chaser_targets.size():
					chaser_positions[i] = chaser_positions[i].lerp(chaser_targets[i], clampf(delta * 12.0, 0.0, 1.0))
			features_node.set_chasers(chaser_positions)
		if not turret_data.is_empty():
			for i in range(projectile_positions.size()):
				if i < projectile_targets.size():
					projectile_positions[i] = projectile_positions[i].lerp(projectile_targets[i], clampf(delta * 16.0, 0.0, 1.0))
			features_node.set_turrets(turret_data, projectile_positions)
		if not crumble_data.is_empty():
			for i in range(crumble_timers.size()):
				crumble_timers[i] = maxf(0.0, float(crumble_timers[i]) - delta)
			features_node.set_crumbles(crumble_data, crumble_states, crumble_timers)
		for i in range(button_remaining.size()):
			button_remaining[i] = maxf(0.0, float(button_remaining[i]) - delta)
		_apply_objectives()


func _parse_level() -> void:
	var height := grid.size()
	var width: int = grid[0].length()
	world_rect = Rect2(0, 0, width * TILE, height * TILE)
	for y in range(height):
		var row: String = grid[y]
		for x in range(row.length()):
			var cell := row[x]
			var tile := Vector2i(x, y)
			match cell:
				"P":
					spawn_points.append(_tile_center(tile))
				"C":
					coin_positions.append(_tile_center(tile))
				"G":
					var tile_rect := Rect2(Vector2(tile) * TILE, Vector2(TILE, TILE))
					goal_rect = goal_rect.merge(tile_rect) if goal_rect.size != Vector2.ZERO else tile_rect
				"L":
					lava_cells[tile] = true
					lava_positions.append(_tile_center(tile))
				"S":
					switch_positions.append(_tile_center(tile))
				"B":
					button_positions.append(_tile_center(tile))
	if goal_rect.size != Vector2.ZERO:
		goal_rect = goal_rect.grow(10.0)


func _build_walls() -> void:
	for y in range(grid.size()):
		var row: String = grid[y]
		for x in range(row.length()):
			var cell := row[x]
			if cell != "#" and cell != "D" and cell != "E":
				continue
			var body := StaticBody2D.new()
			body.collision_layer = 1
			body.collision_mask = 0
			body.position = _tile_center(Vector2i(x, y))
			body.name = "Wall_%d_%d" % [x, y] if cell == "#" else "Gate_%d_%d" % [x, y]
			var shape := CollisionShape2D.new()
			var rect := RectangleShape2D.new()
			rect.size = Vector2(TILE, TILE)
			shape.shape = rect
			body.add_child(shape)
			walls_node.add_child(body)
			if cell == "D" or cell == "E":
				gate_bodies.append(body)
				gate_shapes.append(shape)
				gate_kinds.append(cell)
				gate_open_states.append(false)


func _build_spinners(defs: Array) -> void:
	for def in defs:
		var cell: Array = def["cell"]
		var phase := float(def.get("phase", 0.0))
		spinner_data.append({
			"center": _tile_center(Vector2i(cell[0], cell[1])),
			"radius": float(def.get("radius", 2.0)) * TILE,
			"speed": float(def.get("speed", 1.0)),
			"phase": phase,
		})
		spinner_angles.append(phase)
		spinner_targets.append(phase)
	features_node.set_spinners(spinner_data, spinner_angles)


func _update_spinners() -> void:
	if spinner_data.is_empty():
		return
	for i in range(spinner_data.size()):
		spinner_angles[i] = fposmod(float(spinner_data[i]["phase"]) + enemy_time * float(spinner_data[i]["speed"]), TAU)
	features_node.set_spinners(spinner_data, spinner_angles)


func _spinner_hit(pos: Vector2) -> bool:
	for i in range(spinner_data.size()):
		var center: Vector2 = spinner_data[i]["center"]
		var offset := Vector2.from_angle(float(spinner_angles[i])) * float(spinner_data[i]["radius"])
		var closest := Geometry2D.get_closest_point_to_segment(pos, center - offset, center + offset)
		if pos.distance_to(closest) < SPINNER_HIT_DISTANCE:
			return true
	return false


func _build_chasers(defs: Array) -> void:
	for def in defs:
		var cell: Array = def["cell"]
		var spawn := _tile_center(Vector2i(cell[0], cell[1]))
		chaser_data.append({
			"spawn": spawn,
			"speed": float(def.get("speed", 80.0)),
			"path": [],
			"target_cell": Vector2i(-1, -1),
			"repath": 0.0,
		})
		chaser_positions.append(spawn)
		chaser_targets.append(spawn)
	features_node.set_chasers(chaser_positions)


func _update_chasers(delta: float) -> void:
	if chaser_data.is_empty():
		return
	for i in range(chaser_data.size()):
		var data: Dictionary = chaser_data[i]
		data["repath"] = maxf(0.0, float(data["repath"]) - delta)
		var current: Vector2 = chaser_positions[i]
		var target := _chaser_target(i, current)
		var target_cell := _chaser_cell(target)
		if float(data["repath"]) <= 0.0 or target_cell != data["target_cell"]:
			data["path"] = _chaser_path(current, target)
			data["target_cell"] = target_cell
			data["repath"] = CHASER_REPATH_INTERVAL
		var path: Array = data["path"]
		while not path.is_empty() and current.distance_to(path[0]) < 5.0:
			path.pop_front()
		if not path.is_empty():
			var waypoint: Vector2 = path[0]
			var offset := waypoint - current
			var motion := offset.normalized() * minf(float(data["speed"]) * delta, offset.length())
			var next := current + motion
			if _chaser_can_occupy(next):
				current = next
			else:
				var horizontal := current + Vector2(motion.x, 0.0)
				if _chaser_can_occupy(horizontal):
					current = horizontal
				var vertical := current + Vector2(0.0, motion.y)
				if _chaser_can_occupy(vertical):
					current = vertical
		chaser_positions[i] = current
	features_node.set_chasers(chaser_positions)


func _chaser_target(index: int, current: Vector2) -> Vector2:
	var spawn: Vector2 = chaser_data[index]["spawn"]
	if current.distance_to(spawn) > CHASER_LEASH_RADIUS:
		return spawn
	var target := spawn
	var best_distance := INF
	for player in players_node.get_children():
		var player_pos := _server_view_position(player)
		if _hazard_safe_zone_contains(player_pos):
			continue
		var distance := current.distance_to(player_pos)
		if distance < best_distance:
			best_distance = distance
			target = player_pos
	return target


func _chaser_cell(pos: Vector2) -> Vector2i:
	return Vector2i(floori(pos.x / TILE), floori(pos.y / TILE))


func _chaser_cell_walkable(cell: Vector2i) -> bool:
	if cell.x < 0 or cell.y < 0 or cell.y >= grid.size() or cell.x >= grid[cell.y].length():
		return false
	var value: String = grid[cell.y][cell.x]
	if value == "#" or value == "D" or value == "E":
		return false
	return _chaser_can_occupy(_tile_center(cell))


func _chaser_path(start_pos: Vector2, target_pos: Vector2) -> Array:
	var start := _chaser_cell(start_pos)
	var target := _chaser_cell(target_pos)
	if start == target or not _chaser_cell_walkable(target):
		return []
	var queue: Array[Vector2i] = [start]
	var came_from: Dictionary = {start: start}
	var found := false
	while not queue.is_empty():
		var current: Vector2i = queue.pop_front()
		if current == target:
			found = true
			break
		for direction in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var next: Vector2i = current + direction
			if came_from.has(next) or not _chaser_cell_walkable(next):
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
	return path


func _chaser_can_occupy(pos: Vector2) -> bool:
	if not world_rect.grow(-CHASER_RADIUS).has_point(pos):
		return false
	var min_tile := Vector2i(floori((pos.x - CHASER_RADIUS) / TILE), floori((pos.y - CHASER_RADIUS) / TILE))
	var max_tile := Vector2i(floori((pos.x + CHASER_RADIUS) / TILE), floori((pos.y + CHASER_RADIUS) / TILE))
	for y in range(min_tile.y, max_tile.y + 1):
		for x in range(min_tile.x, max_tile.x + 1):
			if x < 0 or y < 0 or y >= grid.size() or x >= grid[y].length():
				return false
			var cell: String = grid[y][x]
			if cell != "#" and cell != "D" and cell != "E":
				continue
			var rect := Rect2(Vector2(x, y) * TILE, Vector2(TILE, TILE))
			var closest := Vector2(clampf(pos.x, rect.position.x, rect.end.x), clampf(pos.y, rect.position.y, rect.end.y))
			if pos.distance_squared_to(closest) < CHASER_RADIUS * CHASER_RADIUS:
				return false
	return not _hazard_safe_zone_contains(pos)


func _hazard_safe_zone_contains(pos: Vector2) -> bool:
	for spawn in player_spawn.values():
		var spawn_pos: Vector2 = spawn
		if pos.distance_to(spawn_pos) < CHASER_SPAWN_SAFE_RADIUS:
			return true
	return goal_rect.grow(CHASER_GOAL_MARGIN).has_point(pos)


func _build_turrets(defs: Array) -> void:
	for def in defs:
		var cell: Array = def["cell"]
		var tile := Vector2i(cell[0], cell[1])
		turret_data.append({
			"cell": tile,
			"position": _tile_center(tile),
			"interval": float(def.get("interval", 2.5)),
			"speed": float(def.get("speed", 180.0)),
			"timer": float(def.get("phase", 0.0)),
			"charge": 0.0,
			"aim": Vector2.RIGHT,
		})
	features_node.set_turrets(turret_data, projectile_positions)


func _update_turrets(delta: float) -> void:
	if turret_data.is_empty():
		return
	_update_projectiles(delta)
	for i in range(turret_data.size()):
		var turret: Dictionary = turret_data[i]
		if float(turret["charge"]) > 0.0:
			turret["charge"] = maxf(0.0, float(turret["charge"]) - delta)
			if float(turret["charge"]) <= 0.0:
				_fire_turret(i)
				turret["timer"] = float(turret["interval"])
		else:
			turret["timer"] = float(turret["timer"]) - delta
			if float(turret["timer"]) <= 0.0:
				var target = _turret_target(turret["position"])
				if target == null:
					turret["timer"] = 0.2
				else:
					turret["aim"] = (target - turret["position"]).normalized()
					turret["charge"] = TURRET_CHARGE_TIME
	features_node.set_turrets(turret_data, projectile_positions)


func _turret_target(pos: Vector2):
	var target = null
	var best_distance := TURRET_RANGE
	for player in players_node.get_children():
		var player_pos := _server_view_position(player)
		if _hazard_safe_zone_contains(player_pos):
			continue
		var distance := pos.distance_to(player_pos)
		if distance < best_distance:
			best_distance = distance
			target = player_pos
	return target


func _fire_turret(index: int) -> void:
	var turret: Dictionary = turret_data[index]
	var aim: Vector2 = turret["aim"]
	var pos: Vector2 = turret["position"] + aim * 26.0
	if not _projectile_can_travel(pos):
		return
	projectile_positions.append(pos)
	projectile_velocities.append(aim * float(turret["speed"]))
	projectile_lifetimes.append(PROJECTILE_LIFETIME)


func _update_projectiles(delta: float) -> void:
	for i in range(projectile_positions.size() - 1, -1, -1):
		projectile_lifetimes[i] = float(projectile_lifetimes[i]) - delta
		var next: Vector2 = projectile_positions[i] + projectile_velocities[i] * delta
		if float(projectile_lifetimes[i]) <= 0.0 or not _projectile_can_travel(next):
			projectile_positions.remove_at(i)
			projectile_velocities.remove_at(i)
			projectile_lifetimes.remove_at(i)
		else:
			projectile_positions[i] = next


func _projectile_can_travel(pos: Vector2) -> bool:
	if not world_rect.has_point(pos):
		return false
	var cell := _chaser_cell(pos)
	var value: String = grid[cell.y][cell.x]
	if value == "#" or value == "D" or value == "E":
		return false
	return not _hazard_safe_zone_contains(pos)


func _turret_hit(pos: Vector2) -> bool:
	for turret in turret_data:
		if pos.distance_to(turret["position"]) < TURRET_HIT_DISTANCE:
			return true
	for projectile_pos in projectile_positions:
		if pos.distance_to(projectile_pos) < PROJECTILE_HIT_DISTANCE:
			return true
	return false


func _sync_turret_state() -> void:
	var charges := PackedFloat32Array()
	var aims := PackedVector2Array()
	for turret in turret_data:
		charges.append(float(turret["charge"]))
		aims.append(turret["aim"])
	NetworkManager.broadcast_rpc(self, "sync_turrets", [charges, aims, PackedVector2Array(projectile_positions)])


func _build_crumbles(defs: Array) -> void:
	for def in defs:
		var cell: Array = def["cell"]
		var tile := Vector2i(cell[0], cell[1])
		crumble_data.append({
			"cell": tile,
			"position": _tile_center(tile),
			"delay": float(def.get("delay", 1.0)),
			"respawn": float(def.get("respawn", 4.0)),
		})
		crumble_states.append(CRUMBLE_IDLE)
		crumble_timers.append(0.0)
		crumble_occupied.append(false)
	features_node.set_crumbles(crumble_data, crumble_states, crumble_timers)


func _update_crumbles(delta: float) -> void:
	if crumble_data.is_empty():
		return
	for i in range(crumble_data.size()):
		var inside := false
		var pos: Vector2 = crumble_data[i]["position"]
		for player in players_node.get_children():
			if _server_view_position(player).distance_to(pos) < CRUMBLE_TRIGGER_DISTANCE:
				inside = true
				break
		var state := int(crumble_states[i])
		if state == CRUMBLE_IDLE:
			if inside and not bool(crumble_occupied[i]):
				crumble_states[i] = CRUMBLE_WARNING
				crumble_timers[i] = float(crumble_data[i]["delay"])
		elif state == CRUMBLE_WARNING:
			crumble_timers[i] = maxf(0.0, float(crumble_timers[i]) - delta)
			if float(crumble_timers[i]) <= 0.0:
				crumble_states[i] = CRUMBLE_GONE
				crumble_timers[i] = float(crumble_data[i]["respawn"])
		elif state == CRUMBLE_GONE:
			crumble_timers[i] = maxf(0.0, float(crumble_timers[i]) - delta)
			if float(crumble_timers[i]) <= 0.0:
				crumble_states[i] = CRUMBLE_IDLE
				crumble_timers[i] = 0.0
		crumble_occupied[i] = inside
	features_node.set_crumbles(crumble_data, crumble_states, crumble_timers)


func _crumble_collapsed_at(pos: Vector2) -> bool:
	var cell := _chaser_cell(pos)
	for i in range(crumble_data.size()):
		if crumble_data[i]["cell"] == cell and int(crumble_states[i]) == CRUMBLE_GONE:
			return true
	return false


func _sync_crumble_state() -> void:
	NetworkManager.broadcast_rpc(self, "sync_crumbles", [PackedInt32Array(crumble_states), PackedFloat32Array(crumble_timers)])


func _build_enemies(defs: Array) -> void:
	for i in range(defs.size()):
		var def: Dictionary = defs[i]
		var points := PackedVector2Array()
		for p in def["path"]:
			points.append(_tile_center(Vector2i(p[0], p[1])))
		var loop: bool = def.get("loop", false)
		if loop and points.size() > 1 and points[0] != points[points.size() - 1]:
			points.append(points[0])
		var cum := PackedFloat32Array()
		cum.append(0.0)
		var total := 0.0
		for j in range(points.size() - 1):
			total += points[j].distance_to(points[j + 1])
			cum.append(total)
		enemy_data.append({
			"points": points,
			"cum": cum,
			"total": total,
			"speed": float(def.get("speed", 100.0)),
			"phase": float(def.get("phase", 0.0)),
			"loop": loop,
		})
		var enemy = EnemyScene.instantiate()
		enemy.name = "Enemy_%d" % i
		enemies_node.add_child(enemy)
		enemies.append(enemy)
		var pos := _enemy_pos(enemy_data[i], 0.0)
		enemy.position = pos
		enemy_positions.append(pos)
		enemy_targets.append(pos)


func _enemy_pos(data: Dictionary, t: float) -> Vector2:
	var total: float = data["total"]
	var loop: bool = data["loop"]
	var cycle: float = total if loop else total * 2.0
	if cycle <= 0.0:
		return data["points"][0]
	var s: float = fmod(t * float(data["speed"]) + float(data["phase"]), cycle)
	if s < 0.0:
		s += cycle
	if not loop and s > total:
		s = cycle - s
	var points: PackedVector2Array = data["points"]
	var cum: PackedFloat32Array = data["cum"]
	for i in range(points.size() - 1):
		if s <= cum[i + 1]:
			var seg_len: float = cum[i + 1] - cum[i]
			var f: float = (s - cum[i]) / seg_len if seg_len > 0.0 else 0.0
			return points[i].lerp(points[i + 1], f)
	return points[points.size() - 1]


func _build_coins() -> void:
	for i in range(coin_positions.size()):
		var coin = CoinScene.instantiate()
		coin.position = coin_positions[i]
		coin.name = "Coin_%d" % i
		coins_node.add_child(coin)
		coins.append(coin)
		coin_collected.append(false)


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	layer.name = "HUD"
	add_child(layer)
	hud_status = Label.new()
	hud_status.position = Vector2(16, 12)
	hud_status.add_theme_font_size_override("font_size", 20)
	layer.add_child(hud_status)
	hud_win = Label.new()
	hud_win.position = Vector2(290, 300)
	hud_win.size = Vector2(700, 80)
	hud_win.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hud_win.add_theme_font_size_override("font_size", 44)
	hud_win.add_theme_color_override("font_color", Color("2ecc71"))
	hud_win.visible = false
	layer.add_child(hud_win)
	var hint := Label.new()
	hint.position = Vector2(16, 664)
	hint.add_theme_font_size_override("font_size", 16)
	hint.text = "WASD/joystick  Cyan boost  Green conveyor  Purple chasers  Orange turrets\nLava/spinners/cracked floors kill  Switches/buttons open gates  Death resets coins"
	layer.add_child(hint)
	var leave_button := Button.new()
	leave_button.text = "Leave Game"
	leave_button.position = Vector2(1096, 12)
	leave_button.size = Vector2(168, 44)
	leave_button.pressed.connect(_on_leave_pressed)
	layer.add_child(leave_button)
	var touch := TouchControlsScript.new()
	touch.name = "TouchControls"
	layer.add_child(touch)


func _on_leave_pressed() -> void:
	NetworkManager.leave_game()


func _spawn_all_players() -> void:
	var index := 0
	for peer_id in NetworkManager.players:
		_spawn_player(peer_id, NetworkManager.players[peer_id], index)
		index += 1


func _spawn_player(peer_id: int, info: Dictionary, index: int) -> void:
	var node_name := "Player_%d" % peer_id
	if players_node.has_node(node_name):
		return
	var player = PlayerScene.instantiate()
	player.setup(peer_id, info["name"], info["color_index"], self)
	var spawn := Vector2(128, 128)
	if not spawn_points.is_empty():
		spawn = spawn_points[index % spawn_points.size()]
	player.position = spawn
	player.name = node_name
	players_node.add_child(player)
	player_spawn[peer_id] = spawn
	if NetworkManager.is_online() and peer_id == multiplayer.get_unique_id():
		local_player = player
		player.input_enabled = true
		_enable_camera(player)


func _enable_camera(player) -> void:
	var camera := Camera2D.new()
	camera.name = "Camera2D"
	camera.position_smoothing_enabled = true
	camera.position_smoothing_speed = 8.0
	camera.limit_left = 0
	camera.limit_top = 0
	camera.limit_right = int(world_rect.size.x)
	camera.limit_bottom = int(world_rect.size.y)
	player.add_child(camera)
	camera.make_current()


func _on_server_players_changed() -> void:
	if not NetworkManager.is_host:
		return
	for peer_id in NetworkManager.players:
		var node_name := "Player_%d" % peer_id
		if not players_node.has_node(node_name):
			var info: Dictionary = NetworkManager.players[peer_id]
			_spawn_player(peer_id, info, players_node.get_child_count())
			invuln_until[peer_id] = enemy_time + START_INVULN
			NetworkManager.broadcast_rpc(self, "spawn_player", [peer_id, info])
	for child in players_node.get_children():
		var peer_id := str(child.name).trim_prefix("Player_").to_int()
		if not NetworkManager.players.has(peer_id):
			child.queue_free()
			NetworkManager.broadcast_rpc(self, "despawn_player", [peer_id])


func _server_view_position(player) -> Vector2:
	if player.is_multiplayer_authority():
		return player.position
	return player.remote_target


func _tile_center(tile: Vector2i) -> Vector2:
	return Vector2(tile) * TILE + Vector2(TILE, TILE) * 0.5


func _all_players_in_goal() -> bool:
	if players_node.get_child_count() == 0:
		return false
	for player in players_node.get_children():
		if not goal_rect.has_point(_server_view_position(player)):
			return false
	return true


func _check_deaths() -> void:
	for player in players_node.get_children():
		var peer_id: int = player.peer_id
		if enemy_time < float(invuln_until.get(peer_id, 0.0)):
			continue
		var pos := _server_view_position(player)
		var tile := Vector2i(floori(pos.x / TILE), floori(pos.y / TILE))
		if lava_cells.has(tile):
			_kill_player(peer_id)
			continue
		var killed := false
		for epos in enemy_positions:
			if pos.distance_to(epos) < HIT_DISTANCE:
				_kill_player(peer_id)
				killed = true
				break
		if killed:
			continue
		for chaser_pos in chaser_positions:
			if pos.distance_to(chaser_pos) < CHASER_HIT_DISTANCE:
				_kill_player(peer_id)
				killed = true
				break
		if killed:
			continue
		if _turret_hit(pos):
			_kill_player(peer_id)
			continue
		if _crumble_collapsed_at(pos):
			_kill_player(peer_id)
			continue
		if _spinner_hit(pos):
			_kill_player(peer_id)


func _kill_player(peer_id: int) -> void:
	deaths += 1
	invuln_until[peer_id] = enemy_time + RESPAWN_INVULN
	var spawn: Vector2 = player_spawn.get(peer_id, Vector2(128, 128))
	var player = players_node.get_node_or_null("Player_%d" % peer_id)
	if player != null:
		player.remote_target = spawn
		player.has_remote_target = true
	if peer_id == multiplayer.get_unique_id():
		respawn_me(spawn)
	else:
		rpc_id(peer_id, "respawn_me", spawn)
	_reset_coins()
	player_died(peer_id, deaths)
	NetworkManager.broadcast_rpc(self, "player_died", [peer_id, deaths])


func _reset_coins() -> void:
	var had_collected := false
	for i in range(coin_collected.size()):
		if coin_collected[i]:
			had_collected = true
		coin_collected[i] = false
	if not had_collected:
		return
	coin_lockout_until = enemy_time + COIN_RESET_LOCKOUT
	_apply_coins()
	NetworkManager.broadcast_rpc(self, "sync_coins", [coin_collected])


func speed_multiplier_at(pos: Vector2) -> float:
	return features_node.speed_multiplier_at(pos)


func conveyor_velocity_at(pos: Vector2) -> Vector2:
	return features_node.conveyor_velocity_at(pos)


func _check_portals() -> void:
	for player in players_node.get_children():
		var peer_id: int = player.peer_id
		if enemy_time < float(portal_cooldown_until.get(peer_id, 0.0)):
			continue
		var target = features_node.portal_target_at(_server_view_position(player))
		if target == null:
			continue
		portal_cooldown_until[peer_id] = enemy_time + PORTAL_COOLDOWN
		sync_teleport(peer_id, target)
		NetworkManager.broadcast_rpc(self, "sync_teleport", [peer_id, target])


func _initialize_objectives() -> void:
	for i in range(switch_positions.size()):
		switch_states.append(false)
	for i in range(button_positions.size()):
		button_until.append(0.0)
		button_remaining.append(0.0)


func _update_button_remaining() -> void:
	for i in range(button_until.size()):
		button_remaining[i] = maxf(0.0, float(button_until[i]) - enemy_time)


func _sync_button_remaining() -> void:
	NetworkManager.broadcast_rpc(self, "sync_buttons", [PackedFloat32Array(button_remaining)])


func _check_objectives() -> void:
	var switches_changed := false
	for i in range(switch_positions.size()):
		if switch_states[i]:
			continue
		for player in players_node.get_children():
			if _server_view_position(player).distance_to(switch_positions[i]) < OBJECTIVE_DISTANCE:
				switch_states[i] = true
				switches_changed = true
				break
	if switches_changed:
		NetworkManager.broadcast_rpc(self, "sync_switches", [switch_states])
	var buttons_changed := false
	for i in range(button_positions.size()):
		for player in players_node.get_children():
			var key := "%d:%d" % [player.peer_id, i]
			var inside := _server_view_position(player).distance_to(button_positions[i]) < OBJECTIVE_DISTANCE
			if inside and not bool(button_latches.get(key, false)):
				button_until[i] = enemy_time + BUTTON_DURATION
				buttons_changed = true
			button_latches[key] = inside
	if buttons_changed:
		_update_button_remaining()
		_sync_button_remaining()


func _switches_complete() -> bool:
	for state in switch_states:
		if not state:
			return false
	return true


func _buttons_active() -> bool:
	if button_positions.is_empty():
		return true
	for remaining in button_remaining:
		if float(remaining) > 0.0:
			return true
	return false


func _objectives_complete() -> bool:
	return _switches_complete() and _buttons_active()


func _apply_objectives() -> void:
	features_node.set_objectives(switch_states, button_remaining)
	_update_gates()
	_apply_hud()


func _update_gates() -> void:
	for i in range(gate_bodies.size()):
		var open := _switches_complete() if gate_kinds[i] == "D" else _buttons_active()
		if open == gate_open_states[i]:
			continue
		gate_open_states[i] = open
		gate_bodies[i].set_deferred("collision_layer", 0 if open else 1)
		gate_shapes[i].set_deferred("disabled", open)


func _check_coins() -> void:
	if enemy_time < coin_lockout_until:
		return
	var changed := false
	for i in range(coin_positions.size()):
		if coin_collected[i]:
			continue
		for player in players_node.get_children():
			if _server_view_position(player).distance_to(coin_positions[i]) < COIN_PICKUP_DISTANCE:
				coin_collected[i] = true
				changed = true
				break
	if changed:
		_apply_coins()
		NetworkManager.broadcast_rpc(self, "sync_coins", [coin_collected])


func _check_win() -> void:
	if solved:
		return
	for state in coin_collected:
		if not state:
			return
	if not _objectives_complete():
		return
	if not _all_players_in_goal():
		return
	solved = true
	win_timer = WIN_RETURN_DELAY
	_apply_hud()
	NetworkManager.broadcast_rpc(self, "sync_solved", [true])


func _apply_coins() -> void:
	for i in range(coins.size()):
		coins[i].set_collected(coin_collected[i])
	_apply_hud()


func _apply_hud() -> void:
	if hud_status != null:
		var collected := 0
		for state in coin_collected:
			if state:
				collected += 1
		hud_status.text = "Room %d/%d: %s    Coins: %d/%d    Deaths: %d    Players: %d/%d" % [
			room_index + 1,
			room_count,
			room_name,
			collected,
			coin_collected.size(),
			deaths,
			NetworkManager.players.size(),
			NetworkManager.MAX_PLAYERS,
		]
		if not switch_positions.is_empty():
			var active := 0
			for state in switch_states:
				if state:
					active += 1
			hud_status.text += "    Switches: %d/%d" % [active, switch_states.size()]
		if not button_positions.is_empty():
			var remaining := 0.0
			for value in button_remaining:
				remaining = maxf(remaining, float(value))
			hud_status.text += "    Button: %.1fs" % remaining
	if hud_win != null:
		hud_win.visible = solved
		if room_index + 1 < room_count:
			hud_win.text = "Room complete! Next room..."
		else:
			hud_win.text = "You beat all %d rooms! Returning to lobby..." % room_count


@rpc("authority", "call_remote", "unreliable")
func sync_enemies(positions: PackedVector2Array) -> void:
	enemy_targets = Array(positions)


@rpc("authority", "call_remote", "unreliable")
func sync_spinners(angles: PackedFloat32Array) -> void:
	spinner_targets = Array(angles)


@rpc("authority", "call_remote", "unreliable")
func sync_chasers(positions: PackedVector2Array) -> void:
	chaser_targets = Array(positions)


@rpc("authority", "call_remote", "unreliable")
func sync_turrets(charges: PackedFloat32Array, aims: PackedVector2Array, positions: PackedVector2Array) -> void:
	for i in range(turret_data.size()):
		if i < charges.size():
			turret_data[i]["charge"] = float(charges[i])
		if i < aims.size():
			turret_data[i]["aim"] = aims[i]
	projectile_targets = Array(positions)
	var snap := projectile_positions.size() != projectile_targets.size()
	if not snap:
		for i in range(projectile_positions.size()):
			if projectile_positions[i].distance_to(projectile_targets[i]) > 128.0:
				snap = true
				break
	if snap:
		projectile_positions = projectile_targets.duplicate()
	features_node.set_turrets(turret_data, projectile_positions)


@rpc("authority", "call_remote", "unreliable")
func sync_crumbles(states: PackedInt32Array, timers: PackedFloat32Array) -> void:
	crumble_states = Array(states)
	crumble_timers = Array(timers)
	features_node.set_crumbles(crumble_data, crumble_states, crumble_timers)


@rpc("authority", "call_remote", "reliable")
func respawn_me(pos: Vector2) -> void:
	if local_player != null:
		local_player.teleport_to(pos)


@rpc("authority", "call_remote", "reliable")
func sync_teleport(peer_id: int, pos: Vector2) -> void:
	var player = players_node.get_node_or_null("Player_%d" % peer_id)
	if player != null:
		player.teleport_to(pos)


@rpc("authority", "call_remote", "reliable")
func player_died(peer_id: int, total: int) -> void:
	deaths = total
	var player = players_node.get_node_or_null("Player_%d" % peer_id)
	if player != null:
		player.flash_death()
	_apply_hud()


@rpc("authority", "call_remote", "reliable")
func sync_coins(states: Array) -> void:
	coin_collected = states
	_apply_coins()


@rpc("authority", "call_remote", "reliable")
func sync_switches(states: Array) -> void:
	switch_states = states
	_apply_objectives()


@rpc("authority", "call_remote", "unreliable")
func sync_buttons(remaining: PackedFloat32Array) -> void:
	button_remaining = Array(remaining)
	_apply_objectives()


@rpc("authority", "call_remote", "reliable")
func sync_solved(value: bool) -> void:
	solved = value
	_apply_hud()


@rpc("authority", "call_remote", "reliable")
func spawn_player(peer_id: int, info: Dictionary) -> void:
	_spawn_player(peer_id, info, players_node.get_child_count())


@rpc("authority", "call_remote", "reliable")
func despawn_player(peer_id: int) -> void:
	var node_name := "Player_%d" % peer_id
	if players_node.has_node(node_name):
		var node := players_node.get_node(node_name)
		if node == local_player:
			local_player = null
		node.queue_free()


@rpc("any_peer", "call_remote", "unreliable")
func relay_position(pos: Vector2) -> void:
	if not NetworkManager.is_host:
		return
	var sender := multiplayer.get_remote_sender_id()
	if not NetworkManager.players.has(sender):
		return
	var player = players_node.get_node_or_null("Player_%d" % sender)
	if player == null:
		return
	player.remote_target = pos
	player.has_remote_target = true
	NetworkManager.broadcast_rpc(self, "apply_position", [sender, pos])


@rpc("authority", "call_remote", "unreliable")
func apply_position(peer_id: int, pos: Vector2) -> void:
	if NetworkManager.is_online() and peer_id == multiplayer.get_unique_id():
		return
	var player = players_node.get_node_or_null("Player_%d" % peer_id)
	if player != null:
		player.remote_target = pos
		player.has_remote_target = true


@rpc("any_peer", "call_remote", "reliable")
func request_snapshot() -> void:
	if not NetworkManager.is_host:
		return
	var sender := multiplayer.get_remote_sender_id()
	var charges := PackedFloat32Array()
	var aims := PackedVector2Array()
	for turret in turret_data:
		charges.append(float(turret["charge"]))
		aims.append(turret["aim"])
	rpc_id(sender, "sync_snapshot", {
		"coins": coin_collected.duplicate(),
		"switches": switch_states.duplicate(),
		"buttons": PackedFloat32Array(button_remaining),
		"spinners": PackedFloat32Array(spinner_angles),
		"chasers": PackedVector2Array(chaser_positions),
		"turret_charges": charges,
		"turret_aims": aims,
		"projectiles": PackedVector2Array(projectile_positions),
		"crumble_states": PackedInt32Array(crumble_states),
		"crumble_timers": PackedFloat32Array(crumble_timers),
		"deaths": deaths,
		"solved": solved,
	})


@rpc("authority", "call_remote", "reliable")
func sync_snapshot(snapshot: Dictionary) -> void:
	coin_collected = snapshot["coins"]
	switch_states = snapshot.get("switches", [])
	button_remaining = Array(snapshot.get("buttons", PackedFloat32Array()))
	spinner_targets = Array(snapshot.get("spinners", PackedFloat32Array()))
	spinner_angles = spinner_targets.duplicate()
	features_node.set_spinners(spinner_data, spinner_angles)
	chaser_targets = Array(snapshot.get("chasers", PackedVector2Array()))
	chaser_positions = chaser_targets.duplicate()
	features_node.set_chasers(chaser_positions)
	var charges: PackedFloat32Array = snapshot.get("turret_charges", PackedFloat32Array())
	var aims: PackedVector2Array = snapshot.get("turret_aims", PackedVector2Array())
	for i in range(turret_data.size()):
		if i < charges.size():
			turret_data[i]["charge"] = float(charges[i])
		if i < aims.size():
			turret_data[i]["aim"] = aims[i]
	projectile_targets = Array(snapshot.get("projectiles", PackedVector2Array()))
	projectile_positions = projectile_targets.duplicate()
	features_node.set_turrets(turret_data, projectile_positions)
	crumble_states = Array(snapshot.get("crumble_states", PackedInt32Array()))
	crumble_timers = Array(snapshot.get("crumble_timers", PackedFloat32Array()))
	features_node.set_crumbles(crumble_data, crumble_states, crumble_timers)
	deaths = snapshot["deaths"]
	solved = snapshot["solved"]
	_apply_coins()
	_apply_objectives()

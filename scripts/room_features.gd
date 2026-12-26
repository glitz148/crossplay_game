extends Node2D

const TILE := 64
const BOOST_RADIUS := 28.0
const BOOST_MULTIPLIER := 1.5
const PORTAL_RADIUS := 26.0
const CONVEYOR_RADIUS := 30.0
const TURRET_CHARGE_TIME := 0.65
const CRUMBLE_WARNING := 1
const CRUMBLE_GONE := 2
const THEMES := [
	{
		"name": "Harbor",
		"floor": Color("142734"),
		"floor_alt": Color("193040"),
		"wall": Color("35566d"),
		"wall_top": Color("527d91"),
		"wall_shadow": Color("203b4d"),
		"grid": Color(0.45, 0.75, 0.9, 0.07),
		"accent": Color("55d6ff"),
	},
	{
		"name": "Sunset",
		"floor": Color("382b3a"),
		"floor_alt": Color("412f40"),
		"wall": Color("76505c"),
		"wall_top": Color("a86f72"),
		"wall_shadow": Color("4d3442"),
		"grid": Color(1.0, 0.65, 0.45, 0.07),
		"accent": Color("ffb65c"),
	},
	{
		"name": "Toxic",
		"floor": Color("1d3429"),
		"floor_alt": Color("223c2e"),
		"wall": Color("3f6b4f"),
		"wall_top": Color("5f8f62"),
		"wall_shadow": Color("294936"),
		"grid": Color(0.65, 1.0, 0.45, 0.06),
		"accent": Color("b7f34a"),
	},
	{
		"name": "Arcade",
		"floor": Color("25213d"),
		"floor_alt": Color("2c2747"),
		"wall": Color("5b4d8a"),
		"wall_top": Color("8470b3"),
		"wall_shadow": Color("393255"),
		"grid": Color(0.8, 0.55, 1.0, 0.08),
		"accent": Color("d67cff"),
	},
]

var grid: Array = []
var room_index := 0
var theme: Dictionary = {}
var theme_name := ""
var world_rect := Rect2()
var goal_rect := Rect2()
var boost_pads: Array = []
var conveyors: Array = []
var portal_pairs: Array = []
var decor: Array = []
var feature_cells: Dictionary = {}
var elapsed := 0.0
var switch_states: Array = []
var button_remaining: Array = []
var switch_gate_open := true
var button_gate_open := true
var spinner_data: Array = []
var spinner_angles: Array = []
var chaser_positions: Array = []
var turret_data: Array = []
var projectile_positions: Array = []
var crumble_data: Array = []
var crumble_states: Array = []
var crumble_timers: Array = []


func setup(room: Dictionary, index: int, p_goal_rect: Rect2) -> void:
	grid = room["grid"]
	room_index = index
	theme = THEMES[index % THEMES.size()]
	theme_name = theme["name"]
	goal_rect = p_goal_rect
	world_rect = Rect2(0, 0, grid[0].length() * TILE, grid.size() * TILE)
	boost_pads.clear()
	conveyors.clear()
	portal_pairs.clear()
	feature_cells.clear()
	for def in room.get("boosts", []):
		var cell: Array = def["cell"]
		var dir: Array = def["dir"]
		var tile := Vector2i(cell[0], cell[1])
		feature_cells[tile] = true
		boost_pads.append({
			"position": _tile_center(tile),
			"direction": Vector2(dir[0], dir[1]).normalized(),
		})
	for def in room.get("conveyors", []):
		var cell: Array = def["cell"]
		var dir: Array = def["dir"]
		var tile := Vector2i(cell[0], cell[1])
		feature_cells[tile] = true
		conveyors.append({
			"position": _tile_center(tile),
			"direction": Vector2(dir[0], dir[1]).normalized(),
			"strength": float(def.get("strength", 80.0)),
		})
	for def in room.get("portals", []):
		var a: Array = def["a"]
		var b: Array = def["b"]
		var tile_a := Vector2i(a[0], a[1])
		var tile_b := Vector2i(b[0], b[1])
		feature_cells[tile_a] = true
		feature_cells[tile_b] = true
		portal_pairs.append({
			"a": _tile_center(tile_a),
			"b": _tile_center(tile_b),
		})
	_build_decor()
	queue_redraw()


func _process(delta: float) -> void:
	elapsed += delta
	queue_redraw()


func speed_multiplier_at(pos: Vector2) -> float:
	for pad in boost_pads:
		if pos.distance_to(pad["position"]) <= BOOST_RADIUS:
			return BOOST_MULTIPLIER
	return 1.0


func conveyor_velocity_at(pos: Vector2) -> Vector2:
	var force := Vector2.ZERO
	for belt in conveyors:
		if pos.distance_to(belt["position"]) <= CONVEYOR_RADIUS:
			force += belt["direction"] * float(belt["strength"])
	return force.limit_length(150.0)


func portal_target_at(pos: Vector2):
	for pair in portal_pairs:
		if pos.distance_to(pair["a"]) <= PORTAL_RADIUS:
			return pair["b"]
		if pos.distance_to(pair["b"]) <= PORTAL_RADIUS:
			return pair["a"]
	return null


func set_objectives(states: Array, remaining: Array) -> void:
	switch_states = states
	button_remaining = remaining
	switch_gate_open = true
	for state in switch_states:
		if not state:
			switch_gate_open = false
			break
	button_gate_open = button_remaining.is_empty()
	for value in button_remaining:
		if float(value) > 0.0:
			button_gate_open = true
			break
	queue_redraw()


func set_spinners(data: Array, angles: Array) -> void:
	spinner_data = data
	spinner_angles = angles
	queue_redraw()


func set_chasers(positions: Array) -> void:
	chaser_positions = positions
	queue_redraw()


func set_turrets(data: Array, projectiles: Array) -> void:
	turret_data = data
	projectile_positions = projectiles
	queue_redraw()


func set_crumbles(data: Array, states: Array, timers: Array) -> void:
	crumble_data = data
	crumble_states = states
	crumble_timers = timers
	queue_redraw()


func _tile_center(tile: Vector2i) -> Vector2:
	return Vector2(tile) * TILE + Vector2(TILE, TILE) * 0.5


func _alpha(color: Color, value: float) -> Color:
	return Color(color.r, color.g, color.b, value)


func _build_decor() -> void:
	decor.clear()
	for y in range(grid.size()):
		var row: String = grid[y]
		for x in range(row.length()):
			if row[x] != "." or feature_cells.has(Vector2i(x, y)):
				continue
			var seed_value := x * 29 + y * 47 + room_index * 71
			if seed_value % 17 > 1:
				continue
			var offset := Vector2(float((seed_value * 37) % 21) - 10.0, float((seed_value * 53) % 21) - 10.0)
			decor.append({
				"position": _tile_center(Vector2i(x, y)) + offset,
				"kind": (x * 13 + y * 7 + room_index * 3) % 4,
				"phase": float(seed_value % 11) * 0.37,
			})


func _draw() -> void:
	if grid.is_empty():
		return
	draw_rect(world_rect, theme["floor"])
	for y in range(grid.size()):
		var row: String = grid[y]
		for x in range(row.length()):
			if row[x] == "#":
				continue
			var rect := Rect2(x * TILE, y * TILE, TILE, TILE)
			var floor_color: Color = theme["floor_alt"] if (x + y) % 2 == 0 else theme["floor"]
			draw_rect(rect, floor_color)
			draw_line(rect.position, Vector2(rect.end.x, rect.position.y), theme["grid"], 1.0)
			draw_line(rect.position, Vector2(rect.position.x, rect.end.y), theme["grid"], 1.0)
	for y in range(grid.size()):
		var row: String = grid[y]
		for x in range(row.length()):
			if row[x] != "#":
				continue
			var rect := Rect2(x * TILE, y * TILE, TILE, TILE)
			draw_rect(rect, theme["wall"])
			draw_line(rect.position + Vector2(3, 3), Vector2(rect.end.x - 3, rect.position.y + 3), theme["wall_top"], 2.0)
			draw_line(Vector2(rect.position.x + 3, rect.end.y - 3), rect.end - Vector2(3, 3), theme["wall_shadow"], 2.0)
			if (x + y) % 2 == 0:
				draw_line(Vector2(rect.position.x + 32, rect.position.y + 8), Vector2(rect.position.x + 32, rect.end.y - 8), theme["wall_shadow"], 1.0)
	for y in range(grid.size()):
		var row: String = grid[y]
		for x in range(row.length()):
			if row[x] == "L":
				_draw_lava(Rect2(x * TILE, y * TILE, TILE, TILE), x, y)
	for i in range(crumble_data.size()):
		var state := int(crumble_states[i]) if i < crumble_states.size() else 0
		var timer := float(crumble_timers[i]) if i < crumble_timers.size() else 0.0
		_draw_crumble(crumble_data[i], state, timer)
	for y in range(grid.size()):
		var row: String = grid[y]
		for x in range(row.length()):
			if row[x] == "D" or row[x] == "E":
				_draw_gate(Rect2(x * TILE, y * TILE, TILE, TILE), row[x])
	var switch_index := 0
	var button_index := 0
	for y in range(grid.size()):
		var row: String = grid[y]
		for x in range(row.length()):
			if row[x] == "S":
				_draw_switch(_tile_center(Vector2i(x, y)), switch_index)
				switch_index += 1
			elif row[x] == "B":
				_draw_button(_tile_center(Vector2i(x, y)), button_index)
				button_index += 1
	if goal_rect.size != Vector2.ZERO:
		var glow := 0.2 + sin(elapsed * 3.0) * 0.04
		draw_rect(goal_rect, Color(0.18, 0.8, 0.44, glow))
		draw_rect(goal_rect, Color(0.18, 0.9, 0.5, 0.95), false, 3.0)
	for item in decor:
		_draw_decor(item)
	for belt in conveyors:
		_draw_conveyor(belt)
	for pad in boost_pads:
		_draw_boost_pad(pad)
	for pair in portal_pairs:
		_draw_portal(pair["a"])
		_draw_portal(pair["b"])
	for i in range(spinner_data.size()):
		if i < spinner_angles.size():
			_draw_spinner(spinner_data[i], float(spinner_angles[i]))
	for pos in chaser_positions:
		_draw_chaser(pos)
	for turret in turret_data:
		_draw_turret(turret)
	for pos in projectile_positions:
		draw_circle(pos, 13.0, Color(1.0, 0.35, 0.1, 0.18))
		draw_circle(pos, 7.0, Color("ff9f43"))
		draw_circle(pos, 3.0, Color.WHITE)
	for i in range(14):
		var mx := fposmod(float(i * 83 + room_index * 37), world_rect.size.x)
		var my := fposmod(float(i * 47 + room_index * 61) + sin(elapsed * 0.4 + i) * 18.0, world_rect.size.y)
		var alpha := 0.08 + (sin(elapsed * 1.3 + i) + 1.0) * 0.025
		draw_circle(Vector2(mx, my), 1.5, Color(1, 1, 1, alpha))


func _draw_turret(turret: Dictionary) -> void:
	var pos: Vector2 = turret["position"]
	var aim: Vector2 = turret["aim"]
	var charge := float(turret["charge"])
	var progress := 1.0 - clampf(charge / TURRET_CHARGE_TIME, 0.0, 1.0)
	if charge > 0.0:
		draw_line(pos, pos + aim * 640.0, Color(1.0, 0.45, 0.12, 0.12 + progress * 0.38), 2.0 + progress * 2.0, true)
		draw_arc(pos, 22.0 + progress * 10.0, -PI * 0.5, -PI * 0.5 + TAU * progress, 32, Color(1.0, 0.65, 0.25, 0.8), 3.0, true)
	draw_line(pos, pos + aim * 25.0, Color("ffb35c"), 7.0, true)
	var rect := Rect2(pos - Vector2(13, 13), Vector2(26, 26))
	draw_rect(rect, Color("5b2d36"))
	draw_rect(rect, Color("ff9f43"), false, 3.0)
	draw_circle(pos, 5.0, Color("ffe0a3"))


func _draw_crumble(data: Dictionary, state: int, timer: float) -> void:
	var pos: Vector2 = data["position"]
	var rect := Rect2(pos - Vector2(30, 30), Vector2(60, 60))
	if state == CRUMBLE_GONE:
		draw_rect(rect, Color("080b12"))
		draw_rect(rect.grow(-5.0), Color("1b1018"))
		draw_line(rect.position, rect.end, Color(0.8, 0.2, 0.15, 0.45), 2.0)
		draw_line(Vector2(rect.end.x, rect.position.y), Vector2(rect.position.x, rect.end.y), Color(0.8, 0.2, 0.15, 0.45), 2.0)
		return
	var crack_color := Color(0.65, 0.45, 0.3, 0.5)
	if state == CRUMBLE_WARNING:
		var pulse := 0.5 + sin(elapsed * 18.0) * 0.5
		draw_rect(rect, Color(1.0, 0.25, 0.1, 0.18 + pulse * 0.25))
		crack_color = Color(1.0, 0.65, 0.25, 0.9)
		var fraction := clampf(timer / maxf(0.01, float(data["delay"])), 0.0, 1.0)
		draw_arc(pos, 25.0, -PI * 0.5, -PI * 0.5 + TAU * fraction, 32, Color("ffd166"), 3.0, true)
	else:
		draw_rect(rect, Color(0.4, 0.25, 0.2, 0.12))
	draw_rect(rect, crack_color, false, 1.5)
	draw_line(pos + Vector2(-22, -18), pos + Vector2(-4, -2), crack_color, 2.0)
	draw_line(pos + Vector2(-4, -2), pos + Vector2(-12, 14), crack_color, 2.0)
	draw_line(pos + Vector2(-4, -2), pos + Vector2(14, -16), crack_color, 2.0)
	draw_line(pos + Vector2(-4, -2), pos + Vector2(20, 12), crack_color, 2.0)


func _draw_conveyor(belt: Dictionary) -> void:
	var pos: Vector2 = belt["position"]
	var direction: Vector2 = belt["direction"]
	var perpendicular := Vector2(-direction.y, direction.x)
	var rect := Rect2(pos - Vector2(28, 28), Vector2(56, 56))
	draw_rect(rect, Color(0.2, 0.85, 0.55, 0.12))
	draw_rect(rect, Color(0.35, 0.95, 0.65, 0.65), false, 2.0)
	for i in range(3):
		var shift := fposmod(elapsed * 30.0 + i * 18.0, 42.0) - 21.0
		var center := pos + direction * shift
		var tip := center + direction * 7.0
		draw_line(center - direction * 5.0 + perpendicular * 8.0, tip, Color("63e6a4"), 3.0, true)
		draw_line(center - direction * 5.0 - perpendicular * 8.0, tip, Color("63e6a4"), 3.0, true)


func _draw_chaser(pos: Vector2) -> void:
	var pulse := 1.0 + sin(elapsed * 6.0 + pos.x * 0.02) * 0.08
	var points := PackedVector2Array([
		pos + Vector2(0, -17) * pulse,
		pos + Vector2(17, 0) * pulse,
		pos + Vector2(0, 17) * pulse,
		pos + Vector2(-17, 0) * pulse,
	])
	draw_colored_polygon(points, Color("b967ff"))
	draw_polyline(PackedVector2Array([points[0], points[1], points[2], points[3], points[0]]), Color("f0d5ff"), 2.0, true)
	draw_circle(pos, 5.0, Color.WHITE)
	draw_arc(pos, 23.0, elapsed * 2.0, elapsed * 2.0 + PI * 1.4, 24, Color(0.75, 0.4, 1.0, 0.45), 2.0, true)


func _draw_spinner(data: Dictionary, angle: float) -> void:
	var center: Vector2 = data["center"]
	var offset := Vector2.from_angle(angle) * float(data["radius"])
	var endpoint_a := center - offset
	var endpoint_b := center + offset
	draw_line(endpoint_a, endpoint_b, Color(1.0, 0.2, 0.12, 0.16), 20.0, true)
	draw_line(endpoint_a, endpoint_b, Color("ff6257"), 9.0, true)
	draw_line(endpoint_a, endpoint_b, Color("ffe0a3"), 3.0, true)
	draw_circle(endpoint_a, 6.0, Color("ff6257"))
	draw_circle(endpoint_b, 6.0, Color("ff6257"))
	draw_circle(center, 14.0, Color(1.0, 0.35, 0.2, 0.2))
	draw_circle(center, 9.0, Color("ff6257"))
	draw_circle(center, 4.0, Color("ffe0a3"))


func _draw_decor(item: Dictionary) -> void:
	var pos: Vector2 = item["position"]
	var kind: int = item["kind"]
	var phase: float = item["phase"]
	match kind:
		0:
			var rect := Rect2(pos - Vector2(9, 7), Vector2(18, 14))
			draw_rect(rect, Color(0.55, 0.38, 0.24, 0.42))
			draw_rect(rect, Color(0.8, 0.62, 0.4, 0.45), false, 1.5)
			draw_line(rect.position, rect.end, Color(0.8, 0.62, 0.4, 0.35), 1.0)
		1:
			var sway := sin(elapsed * 1.5 + phase) * 2.0
			draw_line(pos + Vector2(0, 8), pos + Vector2(sway, -7), Color(0.35, 0.75, 0.45, 0.55), 2.0)
			draw_circle(pos + Vector2(-4 + sway, -4), 5.0, Color(0.3, 0.7, 0.42, 0.45))
			draw_circle(pos + Vector2(4 + sway, -6), 5.0, Color(0.4, 0.8, 0.48, 0.45))
		2:
			var color := _alpha(theme["accent"], 0.2)
			draw_arc(pos, 12.0, 0.0, TAU, 24, color, 1.5)
			draw_line(pos - Vector2(7, 0), pos + Vector2(7, 0), color, 1.5)
			draw_line(pos - Vector2(0, 7), pos + Vector2(0, 7), color, 1.5)
		3:
			var pulse := 0.5 + sin(elapsed * 2.0 + phase) * 0.15
			draw_circle(pos, 15.0, _alpha(theme["accent"], 0.05 * pulse))
			draw_circle(pos, 4.0, _alpha(theme["accent"], pulse))
			draw_arc(pos, 8.0, 0.0, TAU, 20, _alpha(theme["accent"], 0.35), 1.0)


func _draw_boost_pad(pad: Dictionary) -> void:
	var pos: Vector2 = pad["position"]
	var direction: Vector2 = pad["direction"]
	var perpendicular := Vector2(-direction.y, direction.x)
	var rect := Rect2(pos - Vector2(25, 25), Vector2(50, 50))
	draw_rect(rect, _alpha(theme["accent"], 0.12))
	draw_rect(rect, _alpha(theme["accent"], 0.75), false, 2.0)
	for i in range(3):
		var shift := fposmod(elapsed * 24.0 + i * 12.0, 36.0) - 18.0
		var center := pos + direction * shift
		var tip := center + direction * 5.0
		draw_line(center - direction * 4.0 + perpendicular * 7.0, tip, theme["accent"], 2.5)
		draw_line(tip, center - direction * 4.0 - perpendicular * 7.0, theme["accent"], 2.5)


func _draw_portal(pos: Vector2) -> void:
	var pulse := 1.0 + sin(elapsed * 4.0 + pos.x) * 0.08
	draw_circle(pos, 24.0 * pulse, Color(0.55, 0.3, 1.0, 0.12))
	draw_arc(pos, 22.0 * pulse, elapsed * 1.8, elapsed * 1.8 + PI * 1.35, 32, Color("d7a1ff"), 3.0)
	draw_arc(pos, 15.0 * pulse, -elapsed * 2.2, -elapsed * 2.2 + PI * 1.2, 24, Color("75e6ff"), 2.0)
	draw_circle(pos, 4.0, Color.WHITE)



func _draw_lava(rect: Rect2, x: int, y: int) -> void:
	var pulse := 0.5 + sin(elapsed * 2.2 + x * 0.7 + y * 0.4) * 0.5
	draw_rect(rect, Color("641c1c"))
	draw_rect(rect.grow(-4.0), Color(0.95, 0.2 + pulse * 0.15, 0.04, 0.9))
	for i in range(3):
		var bx := rect.position.x + 14.0 + i * 17.0 + sin(elapsed * 1.7 + i + x) * 4.0
		var by := rect.position.y + 18.0 + fposmod(elapsed * 13.0 + i * 19.0 + y * 7.0, 30.0)
		draw_circle(Vector2(bx, by), 3.0 + pulse * 2.0, Color("ffd166"))
	draw_line(rect.position + Vector2(8, 46), rect.position + Vector2(26, 30), Color(1.0, 0.75, 0.2, 0.65), 2.0)
	draw_line(rect.position + Vector2(26, 30), rect.position + Vector2(42, 40), Color(1.0, 0.75, 0.2, 0.65), 2.0)
	draw_line(rect.position + Vector2(42, 40), rect.position + Vector2(56, 22), Color(1.0, 0.75, 0.2, 0.65), 2.0)


func _draw_gate(rect: Rect2, kind: String) -> void:
	var open := switch_gate_open if kind == "D" else button_gate_open
	if open:
		draw_rect(rect.grow(-5.0), Color(0.2, 0.9, 0.5, 0.08))
		draw_line(rect.position + Vector2(5, 5), Vector2(rect.end.x - 5, rect.position.y + 5), Color(0.2, 0.9, 0.5, 0.65), 2.0)
		draw_line(Vector2(rect.position.x + 5, rect.end.y - 5), rect.end - Vector2(5, 5), Color(0.2, 0.9, 0.5, 0.65), 2.0)
		return
	draw_rect(rect.grow(-4.0), Color(0.12, 0.08, 0.16, 0.9))
	for i in range(4):
		var x := rect.position.x + 10.0 + i * 14.0
		draw_line(Vector2(x, rect.position.y + 4), Vector2(x, rect.end.y - 4), Color("e67e22"), 5.0)
	draw_rect(rect.grow(-3.0), Color("f39c12"), false, 2.0)


func _draw_switch(pos: Vector2, index: int) -> void:
	var active := index < switch_states.size() and bool(switch_states[index])
	var color := Color("2ecc71") if active else Color("55d6ff")
	draw_circle(pos, 21.0, _alpha(color, 0.14))
	draw_arc(pos, 20.0, 0.0, TAU, 32, color, 3.0)
	var direction := Vector2(0.8, -0.6) if active else Vector2(-0.8, -0.6)
	draw_line(pos, pos + direction * 15.0, color, 4.0)
	draw_circle(pos + direction * 15.0, 4.0, color)


func _draw_button(pos: Vector2, index: int) -> void:
	var remaining := float(button_remaining[index]) if index < button_remaining.size() else 0.0
	var active := remaining > 0.0
	var color := Color("f39c12") if active else Color("d67cff")
	var pulse := 1.0 + sin(elapsed * 6.0) * 0.08 if active else 1.0
	draw_circle(pos, 22.0, _alpha(color, 0.15))
	draw_arc(pos, 21.0, 0.0, TAU, 32, color, 3.0)
	draw_circle(pos, 12.0 * pulse, _alpha(color, 0.85))
	if active:
		draw_arc(pos, 26.0, -PI * 0.5, -PI * 0.5 + TAU * clampf(remaining / 6.0, 0.0, 1.0), 32, Color("ffe08a"), 2.0)

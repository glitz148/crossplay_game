extends Node2D

const TILE := 64
const BOOST_RADIUS := 28.0
const BOOST_MULTIPLIER := 1.5
const PORTAL_RADIUS := 26.0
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
var portal_pairs: Array = []
var decor: Array = []
var feature_cells: Dictionary = {}
var elapsed := 0.0


func setup(room: Dictionary, index: int, p_goal_rect: Rect2) -> void:
	grid = room["grid"]
	room_index = index
	theme = THEMES[index % THEMES.size()]
	theme_name = theme["name"]
	goal_rect = p_goal_rect
	world_rect = Rect2(0, 0, grid[0].length() * TILE, grid.size() * TILE)
	boost_pads.clear()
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


func portal_target_at(pos: Vector2):
	for pair in portal_pairs:
		if pos.distance_to(pair["a"]) <= PORTAL_RADIUS:
			return pair["b"]
		if pos.distance_to(pair["b"]) <= PORTAL_RADIUS:
			return pair["a"]
	return null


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
	if goal_rect.size != Vector2.ZERO:
		var glow := 0.2 + sin(elapsed * 3.0) * 0.04
		draw_rect(goal_rect, Color(0.18, 0.8, 0.44, glow))
		draw_rect(goal_rect, Color(0.18, 0.9, 0.5, 0.95), false, 3.0)
	for item in decor:
		_draw_decor(item)
	for pad in boost_pads:
		_draw_boost_pad(pad)
	for pair in portal_pairs:
		_draw_portal(pair["a"])
		_draw_portal(pair["b"])
	for i in range(14):
		var mx := fposmod(float(i * 83 + room_index * 37), world_rect.size.x)
		var my := fposmod(float(i * 47 + room_index * 61) + sin(elapsed * 0.4 + i) * 18.0, world_rect.size.y)
		var alpha := 0.08 + (sin(elapsed * 1.3 + i) + 1.0) * 0.025
		draw_circle(Vector2(mx, my), 1.5, Color(1, 1, 1, alpha))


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

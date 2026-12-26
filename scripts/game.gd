extends Node2D

const PlayerScene := preload("res://scenes/player.tscn")
const BlockScene := preload("res://scenes/block.tscn")
const PlateScene := preload("res://scenes/plate.tscn")
const DoorScene := preload("res://scenes/door.tscn")
const LevelDataScript := preload("res://scripts/level_data.gd")

const TILE := 64
const EVALUATION_INTERVAL := 0.1
const PUSH_COOLDOWN := 0.3
const PUSH_RANGE := 96.0
const BLOCK_MOVE_TIME := 0.18
const WIN_RETURN_DELAY := 8.0

@onready var walls_node: Node2D = $Walls
@onready var plates_node: Node2D = $Plates
@onready var blocks_node: Node2D = $Blocks
@onready var players_node: Node2D = $Players

var grid: Array = []
var spawn_points: Array[Vector2] = []
var plate_tiles: Array[Vector2i] = []
var block_spawns: Array[Vector2i] = []
var plates: Array = []
var blocks: Dictionary = {}
var block_tiles: Dictionary = {}
var block_moving: Dictionary = {}
var door = null
var door_tile := Vector2i.ZERO
var goal_rect := Rect2()
var world_rect := Rect2()

var plate_states: Array = []
var pressed_count := 0
var required_count := 1
var door_open := false
var puzzle_solved := false

var evaluation_timer := 0.0
var win_timer := -1.0
var push_cooldowns: Dictionary = {}

var hud_status: Label = null
var hud_win: Label = null
var local_player = null


func _ready() -> void:
	grid = LevelDataScript.LEVEL_1
	_parse_level()
	_build_walls()
	_build_plates()
	_build_blocks()
	_build_door()
	_build_hud()
	_spawn_all_players()
	if NetworkManager.is_host:
		NetworkManager.players_changed.connect(_on_server_players_changed)
	elif NetworkManager.is_online():
		rpc_id(1, "request_snapshot")
	_apply_puzzle_state()
	queue_redraw()


func _physics_process(delta: float) -> void:
	if not NetworkManager.is_host:
		return
	for peer_id in push_cooldowns:
		push_cooldowns[peer_id] = maxf(0.0, push_cooldowns[peer_id] - delta)
	if win_timer > 0.0:
		win_timer -= delta
		if win_timer <= 0.0:
			win_timer = -1.0
			NetworkManager.return_to_lobby()
		return
	evaluation_timer += delta
	if evaluation_timer >= EVALUATION_INTERVAL:
		evaluation_timer = 0.0
		_evaluate_puzzle(false)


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
				"1", "2", "3", "4":
					plate_tiles.append(tile)
				"B":
					block_spawns.append(tile)
				"D":
					door_tile = tile
				"G":
					var tile_rect := Rect2(Vector2(tile) * TILE, Vector2(TILE, TILE))
					goal_rect = goal_rect.merge(tile_rect) if goal_rect.size != Vector2.ZERO else tile_rect
	if goal_rect.size != Vector2.ZERO:
		goal_rect = goal_rect.grow(10.0)


func _build_walls() -> void:
	for y in range(grid.size()):
		var row: String = grid[y]
		for x in range(row.length()):
			if row[x] != "#":
				continue
			var body := StaticBody2D.new()
			body.collision_layer = 1
			body.collision_mask = 0
			body.position = _tile_center(Vector2i(x, y))
			body.name = "Wall_%d_%d" % [x, y]
			var shape := CollisionShape2D.new()
			var rect := RectangleShape2D.new()
			rect.size = Vector2(TILE, TILE)
			shape.shape = rect
			body.add_child(shape)
			walls_node.add_child(body)


func _build_plates() -> void:
	for i in range(plate_tiles.size()):
		var plate = PlateScene.instantiate()
		plate.position = _tile_center(plate_tiles[i])
		plate.name = "Plate_%d" % i
		plates_node.add_child(plate)
		plates.append(plate)
		plate_states.append(false)


func _build_blocks() -> void:
	for i in range(block_spawns.size()):
		var block = BlockScene.instantiate()
		block.block_id = i
		block.position = _tile_center(block_spawns[i])
		block.name = "Block_%d" % i
		blocks_node.add_child(block)
		blocks[i] = block
		block_tiles[i] = block_spawns[i]
		block_moving[i] = false


func _build_door() -> void:
	door = DoorScene.instantiate()
	door.position = _tile_center(door_tile)
	door.name = "Door"
	add_child(door)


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
	hint.position = Vector2(16, 682)
	hint.add_theme_font_size_override("font_size", 16)
	hint.text = "Move: WASD / Arrow keys    Push crates: walk into them    Goal: press enough plates at the same time, then reach the green zone together"
	layer.add_child(hint)
	var leave_button := Button.new()
	leave_button.text = "Leave Game"
	leave_button.position = Vector2(1096, 12)
	leave_button.size = Vector2(168, 44)
	leave_button.pressed.connect(_on_leave_pressed)
	layer.add_child(leave_button)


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
	if not spawn_points.is_empty():
		player.position = spawn_points[index % spawn_points.size()]
	player.name = node_name
	players_node.add_child(player)
	if NetworkManager.is_online() and peer_id == multiplayer.get_unique_id():
		local_player = player
		player.input_enabled = true
		_enable_camera(player)


func _enable_camera(player) -> void:
	var camera := Camera2D.new()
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
			rpc("spawn_player", peer_id, info)
	for child in players_node.get_children():
		var peer_id := str(child.name).trim_prefix("Player_").to_int()
		if not NetworkManager.players.has(peer_id):
			child.queue_free()
			rpc("despawn_player", peer_id)
	_evaluate_puzzle(true)


func _server_view_position(player) -> Vector2:
	if player.is_multiplayer_authority():
		return player.position
	return player.remote_target


func _tile_center(tile: Vector2i) -> Vector2:
	return Vector2(tile) * TILE + Vector2(TILE, TILE) * 0.5


func _tile_is_free_for_block(tile: Vector2i) -> bool:
	if tile.y < 0 or tile.y >= grid.size() or tile.x < 0 or tile.x >= grid[0].length():
		return false
	var cell: String = grid[tile.y][tile.x]
	if cell == "#":
		return false
	if cell == "D" and not door_open:
		return false
	for block_id in block_tiles:
		if block_tiles[block_id] == tile:
			return false
	var rect := Rect2(Vector2(tile) * TILE, Vector2(TILE, TILE)).grow(20.0)
	for player in players_node.get_children():
		if rect.has_point(_server_view_position(player)):
			return false
	return true


func _animate_block(block_id: int, from_tile: Vector2i, to_tile: Vector2i) -> void:
	var block = blocks[block_id]
	var tween := create_tween()
	tween.tween_property(block, "position", _tile_center(to_tile), BLOCK_MOVE_TIME).from(_tile_center(from_tile))
	tween.finished.connect(func() -> void:
		block_moving[block_id] = false
		if NetworkManager.is_host:
			_evaluate_puzzle(true)
	)


func _all_players_in_goal() -> bool:
	if players_node.get_child_count() == 0:
		return false
	for player in players_node.get_children():
		if not goal_rect.has_point(_server_view_position(player)):
			return false
	return true


func _evaluate_puzzle(force: bool) -> void:
	if not NetworkManager.is_host or puzzle_solved:
		return
	required_count = clampi(NetworkManager.players.size(), 1, maxi(plate_tiles.size(), 1))
	var new_states: Array = []
	var pressed := 0
	for i in range(plate_tiles.size()):
		var rect := Rect2(Vector2(plate_tiles[i]) * TILE, Vector2(TILE, TILE)).grow(12.0)
		var is_pressed := false
		for player in players_node.get_children():
			if rect.has_point(_server_view_position(player)):
				is_pressed = true
				break
		if not is_pressed:
			for block_id in block_tiles:
				if block_moving.get(block_id, false):
					continue
				if rect.has_point(blocks[block_id].position):
					is_pressed = true
					break
		new_states.append(is_pressed)
		if is_pressed:
			pressed += 1
	var changed := force or new_states != plate_states or pressed != pressed_count
	plate_states = new_states
	pressed_count = pressed
	if not door_open and pressed_count >= required_count and pressed_count > 0:
		door_open = true
		changed = true
	if door_open and not puzzle_solved and _all_players_in_goal():
		puzzle_solved = true
		win_timer = WIN_RETURN_DELAY
		changed = true
	if changed:
		_apply_puzzle_state()
		rpc("sync_puzzle", plate_states, door_open, pressed_count, required_count, puzzle_solved)


func _apply_puzzle_state() -> void:
	for i in range(plates.size()):
		plates[i].set_pressed(plate_states[i] if i < plate_states.size() else false)
	if door != null:
		door.set_open(door_open)
	if hud_status != null:
		hud_status.text = "Plates: %d/%d    Door: %s    Players: %d/%d" % [
			pressed_count,
			required_count,
			"OPEN" if door_open else "CLOSED",
			NetworkManager.players.size(),
			NetworkManager.MAX_PLAYERS,
		]
	if hud_win != null:
		hud_win.visible = puzzle_solved
		hud_win.text = "Puzzle solved! Returning to lobby..."


func _draw() -> void:
	draw_rect(world_rect, Color("1e272e"))
	var x := 0
	while x <= int(world_rect.size.x):
		draw_line(Vector2(x, 0), Vector2(x, world_rect.size.y), Color(1, 1, 1, 0.05))
		x += TILE
	var y := 0
	while y <= int(world_rect.size.y):
		draw_line(Vector2(0, y), Vector2(world_rect.size.x, y), Color(1, 1, 1, 0.05))
		y += TILE
	for row_y in range(grid.size()):
		var row: String = grid[row_y]
		for row_x in range(row.length()):
			if row[row_x] == "#":
				draw_rect(Rect2(row_x * TILE, row_y * TILE, TILE, TILE), Color("4b6584"))
	if goal_rect.size != Vector2.ZERO:
		draw_rect(goal_rect, Color(0.18, 0.8, 0.44, 0.25))
		draw_rect(goal_rect, Color(0.18, 0.8, 0.44, 0.9), false, 3.0)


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
	rpc("apply_position", sender, pos)


@rpc("authority", "call_remote", "unreliable")
func apply_position(peer_id: int, pos: Vector2) -> void:
	if NetworkManager.is_online() and peer_id == multiplayer.get_unique_id():
		return
	var player = players_node.get_node_or_null("Player_%d" % peer_id)
	if player != null:
		player.remote_target = pos
		player.has_remote_target = true


@rpc("any_peer", "call_remote", "reliable")
func request_push(block_id: int, dir: Vector2i) -> void:
	if not NetworkManager.is_host or puzzle_solved:
		return
	var sender := multiplayer.get_remote_sender_id()
	if not NetworkManager.players.has(sender):
		return
	if push_cooldowns.get(sender, 0.0) > 0.0:
		return
	if not blocks.has(block_id) or block_moving.get(block_id, false):
		return
	if absi(dir.x) + absi(dir.y) != 1:
		return
	var player = players_node.get_node_or_null("Player_%d" % sender)
	if player == null:
		return
	var block = blocks[block_id]
	if _server_view_position(player).distance_to(block.position) > PUSH_RANGE:
		return
	var from_tile: Vector2i = block_tiles[block_id]
	var to_tile: Vector2i = from_tile + dir
	if not _tile_is_free_for_block(to_tile):
		return
	push_cooldowns[sender] = PUSH_COOLDOWN
	block_moving[block_id] = true
	block_tiles[block_id] = to_tile
	_animate_block(block_id, from_tile, to_tile)
	rpc("block_move", block_id, from_tile, to_tile)


@rpc("authority", "call_remote", "reliable")
func block_move(block_id: int, from_tile: Vector2i, to_tile: Vector2i) -> void:
	if not blocks.has(block_id):
		return
	block_tiles[block_id] = to_tile
	block_moving[block_id] = true
	_animate_block(block_id, from_tile, to_tile)


@rpc("authority", "call_remote", "reliable")
func sync_puzzle(new_states: Array, new_door_open: bool, new_pressed: int, new_required: int, solved: bool) -> void:
	plate_states = new_states
	door_open = new_door_open
	pressed_count = new_pressed
	required_count = new_required
	puzzle_solved = solved
	_apply_puzzle_state()


@rpc("any_peer", "call_remote", "reliable")
func request_snapshot() -> void:
	if not NetworkManager.is_host:
		return
	var sender := multiplayer.get_remote_sender_id()
	var snapshot := {
		"block_tiles": block_tiles.duplicate(),
		"plate_states": plate_states.duplicate(),
		"door_open": door_open,
		"pressed_count": pressed_count,
		"required_count": required_count,
		"puzzle_solved": puzzle_solved,
	}
	rpc_id(sender, "sync_snapshot", snapshot)


@rpc("authority", "call_remote", "reliable")
func sync_snapshot(snapshot: Dictionary) -> void:
	var tiles: Dictionary = snapshot["block_tiles"]
	for block_id in tiles:
		var id := int(block_id)
		block_tiles[id] = tiles[block_id]
		block_moving[id] = false
		if blocks.has(id):
			blocks[id].position = _tile_center(block_tiles[id])
	plate_states = snapshot["plate_states"]
	door_open = snapshot["door_open"]
	pressed_count = snapshot["pressed_count"]
	required_count = snapshot["required_count"]
	puzzle_solved = snapshot["puzzle_solved"]
	_apply_puzzle_state()

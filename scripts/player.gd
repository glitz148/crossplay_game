extends CharacterBody2D

const SPEED := 260.0
const SYNC_INTERVAL := 0.05
const PUSH_COOLDOWN_LOCAL := 0.35

var peer_id := 0
var player_name := ""
var color_index := 0
var body_color := Color.WHITE
var game = null
var input_enabled := false
var remote_target := Vector2.ZERO
var has_remote_target := false
var sync_timer := 0.0
var push_timer := 0.0


func setup(p_peer_id: int, p_name: String, p_color_index: int, p_game) -> void:
	peer_id = p_peer_id
	player_name = p_name
	color_index = p_color_index
	body_color = NetworkManager.PLAYER_COLORS[color_index % NetworkManager.PLAYER_COLORS.size()]
	game = p_game
	set_multiplayer_authority(p_peer_id)


func _ready() -> void:
	remote_target = position
	var label := Label.new()
	label.text = player_name
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.position = Vector2(-60, -48)
	label.size = Vector2(120, 24)
	label.add_theme_color_override("font_color", body_color)
	label.add_theme_font_size_override("font_size", 16)
	add_child(label)
	queue_redraw()


func _draw() -> void:
	draw_circle(Vector2.ZERO, 18.0, body_color)
	draw_arc(Vector2.ZERO, 18.0, 0.0, TAU, 32, Color(0, 0, 0, 0.6), 2.0)


func _physics_process(delta: float) -> void:
	push_timer = maxf(0.0, push_timer - delta)
	if is_multiplayer_authority():
		if input_enabled:
			var dir := Input.get_vector("move_left", "move_right", "move_up", "move_down")
			velocity = dir * SPEED
			move_and_slide()
			_try_push(dir)
			sync_timer += delta
			if sync_timer >= SYNC_INTERVAL and game != null and NetworkManager.is_online():
				sync_timer = 0.0
				if NetworkManager.is_host:
					game.rpc("apply_position", peer_id, position)
				else:
					game.rpc_id(1, "relay_position", position)
	elif has_remote_target:
		position = position.lerp(remote_target, clampf(delta * 10.0, 0.0, 1.0))


func _try_push(dir: Vector2) -> void:
	if dir == Vector2.ZERO or game == null or push_timer > 0.0:
		return
	for i in range(get_slide_collision_count()):
		var collision := get_slide_collision(i)
		var collider = collision.get_collider()
		if collider != null and collider.is_in_group("pushable_blocks"):
			var normal := collision.get_normal()
			var push_dir := Vector2i(-roundi(normal.x), -roundi(normal.y))
			if absi(push_dir.x) + absi(push_dir.y) == 1:
				push_timer = PUSH_COOLDOWN_LOCAL
				game.rpc_id(1, "request_push", collider.block_id, push_dir)
				return

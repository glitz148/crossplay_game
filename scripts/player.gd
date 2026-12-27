extends CharacterBody2D

const SPEED := 260.0
const SYNC_INTERVAL := 0.05

var peer_id := 0
var player_name := ""
var color_index := 0
var body_color := Color.WHITE
var game = null
var input_enabled := false
var remote_target := Vector2.ZERO
var has_remote_target := false
var sync_timer := 0.0
var boosted := false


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
	if boosted:
		draw_arc(Vector2.ZERO, 23.0, 0.0, TAU, 32, Color("55d6ff"), 2.0)
	draw_circle(Vector2.ZERO, 18.0, body_color)
	draw_arc(Vector2.ZERO, 18.0, 0.0, TAU, 32, Color(0, 0, 0, 0.6), 2.0)


func _physics_process(delta: float) -> void:
	if is_multiplayer_authority():
		if input_enabled:
			var dir := Input.get_vector("move_left", "move_right", "move_up", "move_down")
			if TouchInput.enabled:
				dir = (dir + TouchInput.move_vector).limit_length(1.0)
			var multiplier := 1.0
			var conveyor := Vector2.ZERO
			if game != null:
				multiplier = game.speed_multiplier_at(position)
				conveyor = game.conveyor_velocity_at(position)
			var is_boosted := multiplier > 1.0
			if is_boosted != boosted:
				boosted = is_boosted
				queue_redraw()
			velocity = dir * SPEED * multiplier + conveyor
			move_and_slide()
			sync_timer += delta
			if sync_timer >= SYNC_INTERVAL and game != null and NetworkManager.is_online():
				sync_timer = 0.0
				if NetworkManager.is_host:
					NetworkManager.broadcast_rpc(game, "apply_position", [peer_id, position])
				else:
					game.rpc_id(NetworkManager.host_peer_id, "relay_position", position)
	elif has_remote_target:
		position = position.lerp(remote_target, clampf(delta * 10.0, 0.0, 1.0))


func teleport_to(pos: Vector2) -> void:
	position = pos
	velocity = Vector2.ZERO
	remote_target = pos
	has_remote_target = true
	var camera := get_node_or_null("Camera2D")
	if camera != null:
		camera.reset_smoothing()


func flash_death() -> void:
	modulate = Color(1.0, 0.3, 0.3)
	var tween := create_tween()
	tween.tween_property(self, "modulate", Color.WHITE, 0.4)

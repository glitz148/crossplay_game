extends Control

const JOYSTICK_CENTER := Vector2(180, 540)
const JOYSTICK_RADIUS := 110.0
const BUTTON_CENTER := Vector2(1100, 540)
const BUTTON_RADIUS := 70.0

var joystick_index := -1
var button_index := -1


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = TouchInput.enabled


func _input(event: InputEvent) -> void:
	if not TouchInput.enabled:
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			if joystick_index == -1 and event.position.distance_to(JOYSTICK_CENTER) <= JOYSTICK_RADIUS:
				joystick_index = event.index
				_update_joystick(event.position)
			elif button_index == -1 and event.position.distance_to(BUTTON_CENTER) <= BUTTON_RADIUS:
				button_index = event.index
				TouchInput.queue_interact()
				queue_redraw()
		else:
			if event.index == joystick_index:
				joystick_index = -1
				TouchInput.move_vector = Vector2.ZERO
				queue_redraw()
			if event.index == button_index:
				button_index = -1
				queue_redraw()
	elif event is InputEventScreenDrag:
		if event.index == joystick_index:
			_update_joystick(event.position)


func _update_joystick(pos: Vector2) -> void:
	var offset := (pos - JOYSTICK_CENTER).limit_length(JOYSTICK_RADIUS)
	TouchInput.move_vector = offset / JOYSTICK_RADIUS
	queue_redraw()


func _draw() -> void:
	if not TouchInput.enabled:
		return
	draw_circle(JOYSTICK_CENTER, JOYSTICK_RADIUS, Color(1, 1, 1, 0.08))
	draw_arc(JOYSTICK_CENTER, JOYSTICK_RADIUS, 0.0, TAU, 48, Color(1, 1, 1, 0.35), 3.0)
	var knob := JOYSTICK_CENTER + TouchInput.move_vector * JOYSTICK_RADIUS
	draw_circle(knob, 44.0, Color(1, 1, 1, 0.25))
	draw_arc(knob, 44.0, 0.0, TAU, 32, Color(1, 1, 1, 0.5), 2.0)
	var button_color := Color(0.2, 0.9, 0.4, 0.5) if button_index == -1 else Color(0.2, 0.9, 0.4, 0.9)
	draw_circle(BUTTON_CENTER, BUTTON_RADIUS, button_color)
	draw_arc(BUTTON_CENTER, BUTTON_RADIUS, 0.0, TAU, 40, Color(1, 1, 1, 0.6), 3.0)
	draw_string(ThemeDB.fallback_font, BUTTON_CENTER + Vector2(-40, 8), "USE", HORIZONTAL_ALIGNMENT_CENTER, 80, 28, Color(1, 1, 1, 0.9))

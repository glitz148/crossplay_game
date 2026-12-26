extends Node2D

var active := false
var pulse_time := 0.0


func set_active(value: bool) -> void:
	if active != value:
		active = value
		queue_redraw()


func _process(delta: float) -> void:
	if active:
		pulse_time += delta
		queue_redraw()


func _draw() -> void:
	var color := Color("2ecc71") if active else Color("7f8c8d")
	draw_rect(Rect2(-20, 6, 40, 18), Color("34495e"))
	draw_rect(Rect2(-20, 6, 40, 18), Color("1e272e"), false, 2.0)
	var handle := Vector2(0, -14) if active else Vector2(0, 2)
	if active:
		var glow := 0.7 + 0.3 * sin(pulse_time * 6.0)
		draw_circle(handle, 14.0 * glow, Color(color, 0.35))
	draw_line(Vector2(0, 8), handle, color, 5.0)
	draw_circle(handle, 8.0, color)

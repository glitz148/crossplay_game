extends Node2D

var pressed := false


func set_pressed(value: bool) -> void:
	if pressed != value:
		pressed = value
		queue_redraw()


func _draw() -> void:
	var color := Color("2ecc71") if pressed else Color("7f8c8d")
	draw_rect(Rect2(-26, -26, 52, 52), Color(color, 0.35))
	draw_rect(Rect2(-26, -26, 52, 52), color, false, 3.0)
	if pressed:
		draw_circle(Vector2.ZERO, 10.0, color)

extends Node2D

var pressed := false
var base_color := Color("7f8c8d")
var pressed_color := Color("2ecc71")
var order := -1
var dimmed := false


func set_pressed(value: bool) -> void:
	if pressed != value:
		pressed = value
		queue_redraw()


func set_dimmed(value: bool) -> void:
	if dimmed != value:
		dimmed = value
		queue_redraw()


func _draw() -> void:
	var color := pressed_color if pressed else base_color
	if dimmed:
		color = Color(color, 0.25)
	draw_rect(Rect2(-26, -26, 52, 52), Color(color, 0.35))
	draw_rect(Rect2(-26, -26, 52, 52), color, false, 3.0)
	if pressed:
		draw_circle(Vector2.ZERO, 10.0, color)
	if order >= 0:
		for i in range(order + 1):
			draw_circle(Vector2(-18 + i * 12, 36), 4.0, color)

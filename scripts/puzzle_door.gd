extends StaticBody2D

var open := false

@onready var collision_shape: CollisionShape2D = $CollisionShape2D


func set_open(value: bool) -> void:
	if open == value:
		return
	open = value
	collision_shape.set_deferred("disabled", open)
	queue_redraw()


func _draw() -> void:
	if open:
		draw_rect(Rect2(-32, -32, 64, 64), Color(0.2, 0.9, 0.4, 0.15))
		draw_rect(Rect2(-32, -32, 64, 64), Color(0.2, 0.9, 0.4, 0.5), false, 2.0)
	else:
		draw_rect(Rect2(-32, -32, 64, 64), Color("8b5a2b"))
		draw_rect(Rect2(-32, -32, 64, 64), Color("5c3a00"), false, 3.0)
		for i in range(1, 4):
			draw_line(Vector2(-32 + i * 16, -32), Vector2(-32 + i * 16, 32), Color(0.36, 0.23, 0, 0.6), 2.0)

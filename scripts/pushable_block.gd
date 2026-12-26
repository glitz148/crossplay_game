extends AnimatableBody2D

var block_id := 0


func _ready() -> void:
	add_to_group("pushable_blocks")
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(-28, -28, 56, 56), Color("b8860b"))
	draw_rect(Rect2(-28, -28, 56, 56), Color("5c3a00"), false, 3.0)
	draw_line(Vector2(-28, -28), Vector2(28, 28), Color(0.36, 0.23, 0, 0.8), 2.0)
	draw_line(Vector2(28, -28), Vector2(-28, 28), Color(0.36, 0.23, 0, 0.8), 2.0)

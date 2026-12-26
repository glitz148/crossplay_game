extends Node2D

const RADIUS := 16.0


func _draw() -> void:
	draw_circle(Vector2.ZERO, RADIUS, Color("e74c3c"))
	draw_arc(Vector2.ZERO, RADIUS, 0.0, TAU, 32, Color("922b21"), 3.0)
	draw_circle(Vector2(-5, -4), 3.0, Color.WHITE)
	draw_circle(Vector2(5, -4), 3.0, Color.WHITE)

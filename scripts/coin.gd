extends Node2D

var collected := false
var pulse := 0.0
var collect_tween: Tween = null


func _process(delta: float) -> void:
	if not collected:
		pulse += delta
		queue_redraw()


func set_collected(value: bool) -> void:
	if collected == value:
		return
	collected = value
	if collect_tween != null and collect_tween.is_valid():
		collect_tween.kill()
	if collected:
		collect_tween = create_tween()
		collect_tween.tween_property(self, "scale", Vector2.ZERO, 0.15)
		collect_tween.tween_callback(hide)
	else:
		scale = Vector2.ONE
		show()
		pulse = 0.0
	queue_redraw()


func _draw() -> void:
	var r := 12.0 + sin(pulse * 4.0) * 2.0
	draw_circle(Vector2.ZERO, r, Color("f1c40f"))
	draw_arc(Vector2.ZERO, r, 0.0, TAU, 24, Color("9a7d0a"), 2.0)

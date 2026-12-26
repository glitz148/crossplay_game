extends Node

var enabled := false
var move_vector := Vector2.ZERO


func _ready() -> void:
	enabled = DisplayServer.is_touchscreen_available() or OS.has_feature("mobile")

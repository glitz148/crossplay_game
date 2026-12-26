extends Node

var enabled := false
var move_vector := Vector2.ZERO
var _interact_queued := false


func _ready() -> void:
	enabled = DisplayServer.is_touchscreen_available() or OS.has_feature("mobile")


func queue_interact() -> void:
	_interact_queued = true


func consume_interact() -> bool:
	var queued := _interact_queued
	_interact_queued = false
	return queued

extends Node

var lobby = null
var game = null


func _ready() -> void:
	lobby = preload("res://scenes/lobby.tscn").instantiate()
	add_child(lobby)
	NetworkManager.game_started.connect(_on_game_started)
	NetworkManager.returned_to_lobby.connect(_on_returned_to_lobby)
	NetworkManager.left_game.connect(_on_left_game)
	NetworkManager.disconnected_from_server.connect(_on_disconnected_from_server)


func _on_game_started() -> void:
	if game != null:
		return
	lobby.hide()
	game = preload("res://scenes/game.tscn").instantiate()
	add_child(game)


func _show_lobby() -> void:
	if game != null:
		game.queue_free()
		game = null
	lobby.show()


func _on_returned_to_lobby() -> void:
	_show_lobby()


func _on_left_game() -> void:
	_show_lobby()


func _on_disconnected_from_server() -> void:
	_show_lobby()

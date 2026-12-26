extends Node

var lobby = null
var game = null
var retiring_game = null


func _ready() -> void:
	lobby = preload("res://scenes/lobby.tscn").instantiate()
	add_child(lobby)
	NetworkManager.game_started.connect(_on_game_started)
	NetworkManager.room_changed.connect(_on_room_changed)
	NetworkManager.returned_to_lobby.connect(_on_returned_to_lobby)
	NetworkManager.left_game.connect(_on_left_game)
	NetworkManager.disconnected_from_server.connect(_on_disconnected_from_server)


func _on_game_started() -> void:
	if game != null:
		return
	_show_game()


func _on_room_changed() -> void:
	_show_game()


func _show_game() -> void:
	_free_retiring_game()
	if game != null:
		remove_child(game)
		game.queue_free()
		game = null
	lobby.hide()
	game = preload("res://scenes/game.tscn").instantiate()
	add_child(game)


func _show_lobby() -> void:
	_retire_game()
	lobby.show()


func _retire_game() -> void:
	if game == null:
		return
	retiring_game = game
	game = null
	retiring_game.hide()
	retiring_game.process_mode = Node.PROCESS_MODE_DISABLED
	get_tree().create_timer(1.0).timeout.connect(_free_retiring_game)


func _free_retiring_game() -> void:
	if retiring_game != null and is_instance_valid(retiring_game):
		if retiring_game.get_parent() != null:
			retiring_game.get_parent().remove_child(retiring_game)
		retiring_game.queue_free()
	retiring_game = null


func _on_returned_to_lobby() -> void:
	_show_lobby()


func _on_left_game() -> void:
	_show_lobby()


func _on_disconnected_from_server() -> void:
	_show_lobby()

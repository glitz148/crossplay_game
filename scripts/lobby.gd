extends Control

@onready var name_edit: LineEdit = $VBox/NameRow/NameEdit
@onready var ip_edit: LineEdit = $VBox/IpRow/IpEdit
@onready var code_edit: LineEdit = $VBox/CodeRow/CodeEdit
@onready var host_button: Button = $VBox/Buttons/HostButton
@onready var join_button: Button = $VBox/Buttons/JoinButton
@onready var start_button: Button = $VBox/Buttons/StartButton
@onready var leave_button: Button = $VBox/Buttons/LeaveButton
@onready var online_host_button: Button = $VBox/OnlineButtons/OnlineHostButton
@onready var online_join_button: Button = $VBox/OnlineButtons/OnlineJoinButton
@onready var status_label: Label = $VBox/Status
@onready var players_title: Label = $VBox/PlayersTitle
@onready var player_list: Label = $VBox/PlayerList


func _ready() -> void:
	host_button.pressed.connect(_on_host_pressed)
	join_button.pressed.connect(_on_join_pressed)
	start_button.pressed.connect(_on_start_pressed)
	leave_button.pressed.connect(_on_leave_pressed)
	online_host_button.pressed.connect(_on_online_host_pressed)
	online_join_button.pressed.connect(_on_online_join_pressed)
	NetworkManager.players_changed.connect(_refresh_players)
	NetworkManager.connection_succeeded.connect(_on_connection_succeeded)
	NetworkManager.connection_failed.connect(_on_connection_failed)
	NetworkManager.disconnected_from_server.connect(_on_disconnected_from_server)
	NetworkManager.returned_to_lobby.connect(_on_returned_to_lobby)
	NetworkManager.left_game.connect(_on_left_game)
	NetworkManager.room_code_ready.connect(_on_room_code_ready)
	_set_idle_ui()
	_refresh_players()


func _on_host_pressed() -> void:
	if NetworkManager.host_game(_player_name()):
		var ips := _local_ipv4_addresses()
		if ips.is_empty():
			ips.append("127.0.0.1 (this machine only)")
		status_label.text = "Hosting on port %d. Share this IP: %s" % [NetworkManager.DEFAULT_PORT, ", ".join(ips)]
		_set_host_ui()
	else:
		status_label.text = "Could not host - port %d is busy." % NetworkManager.DEFAULT_PORT


func _on_join_pressed() -> void:
	var address := ip_edit.text.strip_edges()
	if address.is_empty():
		status_label.text = "Enter the host's IP address first."
		return
	if NetworkManager.join_game(address, _player_name()):
		status_label.text = "Connecting to %s:%d..." % [address, NetworkManager.DEFAULT_PORT]
		_set_connecting_ui()
	else:
		status_label.text = "Invalid address."


func _on_online_host_pressed() -> void:
	if NetworkManager.host_online(_player_name()):
		status_label.text = "Creating an online room..."
		_set_connecting_ui()
	else:
		status_label.text = NetworkManager.last_error if not NetworkManager.last_error.is_empty() else "Could not create an online room."
		_set_idle_ui()


func _on_online_join_pressed() -> void:
	if NetworkManager.join_online(code_edit.text, _player_name()):
		status_label.text = "Joining online room..."
		_set_connecting_ui()
	else:
		status_label.text = NetworkManager.last_error if not NetworkManager.last_error.is_empty() else "Enter a valid room code."
		_set_idle_ui()


func _on_room_code_ready(code: String) -> void:
	code_edit.text = code
	if NetworkManager.is_host:
		status_label.text = "Share this room code: %s" % code
		_set_host_ui()
	else:
		status_label.text = "Room found. Connecting to the host..."


func _on_start_pressed() -> void:
	NetworkManager.start_game()


func _on_leave_pressed() -> void:
	NetworkManager.leave_game()


func _on_connection_succeeded() -> void:
	status_label.text = "Connected! Waiting for the host to start the game."
	_set_client_ui()


func _on_connection_failed() -> void:
	status_label.text = NetworkManager.last_error if not NetworkManager.last_error.is_empty() else "Connection failed. Check the address or room code."
	_set_idle_ui()


func _on_disconnected_from_server() -> void:
	status_label.text = NetworkManager.last_error if not NetworkManager.last_error.is_empty() else "Disconnected from the host."
	_set_idle_ui()
	_refresh_players()


func _on_returned_to_lobby() -> void:
	status_label.text = "Round over - back in the lobby. Ready for the next one!"
	_refresh_players()
	if NetworkManager.is_host:
		_set_host_ui()
	elif NetworkManager.is_online():
		_set_client_ui()
	else:
		_set_idle_ui()


func _on_left_game() -> void:
	status_label.text = "Left the game."
	_set_idle_ui()
	_refresh_players()


func _refresh_players() -> void:
	var count: int = NetworkManager.players.size()
	players_title.text = "Players (%d/%d):" % [count, NetworkManager.MAX_PLAYERS]
	var my_id := multiplayer.get_unique_id() if NetworkManager.is_online() else -1
	var lines := PackedStringArray()
	for peer_id in NetworkManager.players:
		var info: Dictionary = NetworkManager.players[peer_id]
		var suffix := " (you)" if peer_id == my_id else ""
		lines.append("%s%s" % [info["name"], suffix])
	player_list.text = "\n".join(lines)
	start_button.disabled = not NetworkManager.is_host or count < 1 or not NetworkManager.session_active


func _player_name() -> String:
	var player_name := name_edit.text.strip_edges()
	return player_name if not player_name.is_empty() else "Player"


func _local_ipv4_addresses() -> PackedStringArray:
	var result := PackedStringArray()
	for address in IP.get_local_addresses():
		if address.contains(".") and not address.begins_with("127."):
			result.append(address)
	return result


func _set_idle_ui() -> void:
	host_button.disabled = false
	join_button.disabled = false
	online_host_button.disabled = false
	online_join_button.disabled = false
	start_button.visible = false
	leave_button.visible = false
	name_edit.editable = true
	ip_edit.editable = true
	code_edit.editable = true


func _set_connecting_ui() -> void:
	host_button.disabled = true
	join_button.disabled = true
	online_host_button.disabled = true
	online_join_button.disabled = true
	start_button.visible = false
	leave_button.visible = true
	name_edit.editable = false
	ip_edit.editable = false
	code_edit.editable = false


func _set_host_ui() -> void:
	_set_connecting_ui()
	start_button.visible = true
	start_button.disabled = not NetworkManager.session_active or NetworkManager.players.is_empty()


func _set_client_ui() -> void:
	_set_connecting_ui()

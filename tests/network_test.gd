extends Node

const HOST_ID := 1
const PLATE_0_POS := Vector2(160, 480)
const PLATE_1_POS := Vector2(416, 480)
const GOAL_HOST_POS := Vector2(940, 190)
const GOAL_CLIENT_POS := Vector2(980, 190)
const BLOCK_0_LEFT_POS := Vector2(224, 544)
const BLOCK_0_TARGET := Vector2i(5, 8)
const BLOCK_0_TARGET_POS := Vector2(352, 544)
const BLOCK_1_TARGET := Vector2i(7, 8)
const HOST_PUSH_STAND := Vector2(352, 544)
const HOST_SPAWN := Vector2(224, 160)
const LEVER_0_STAND := Vector2(160, 466)
const LEVER_1_STAND := Vector2(544, 466)
const COLOR_HOST_POS := Vector2(160, 480)
const COLOR_CLIENT_POS := Vector2(480, 480)
const SEQ_1 := Vector2(160, 416)
const SEQ_2 := Vector2(544, 416)
const SEQ_3 := Vector2(160, 624)
const SEQ_4 := Vector2(544, 624)
const NEUTRAL_A := Vector2(320, 416)
const NEUTRAL_B := Vector2(320, 624)
const TIMED_LEVER_STAND := Vector2(544, 402)
const TouchControlsScript := preload("res://scripts/touch_controls.gd")

var role := ""
var failures := 0
var main_node = null


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--role="):
			role = arg.trim_prefix("--role=")
	print("TEST START role=", role)
	main_node = preload("res://scenes/main.tscn").instantiate()
	add_child(main_node)
	if role == "host":
		await _run_host()
	elif role == "client":
		TouchInput.enabled = true
		await _run_client()
	else:
		_check(false, "unknown role '%s'" % role)
	print("TEST DONE role=", role, " failures=", failures)
	get_tree().quit(1 if failures > 0 else 0)


func _check(condition: bool, label: String) -> void:
	if condition:
		print("TEST PASS: ", label)
	else:
		failures += 1
		print("TEST FAIL: ", label)


func _poll(predicate: Callable, timeout: float) -> bool:
	var waited := 0.0
	while waited < timeout:
		if predicate.call():
			return true
		await get_tree().create_timer(0.1).timeout
		waited += 0.1
	return predicate.call()


func _tap_action(action: String, duration: float = 0.15) -> void:
	Input.action_press(action)
	await get_tree().create_timer(duration).timeout
	Input.action_release(action)


func _win(canvas_pos: Vector2) -> Vector2:
	return get_viewport().get_final_transform() * canvas_pos


func _tap_screen(pos: Vector2, index: int = 1) -> void:
	var press := InputEventScreenTouch.new()
	press.index = index
	press.position = _win(pos)
	press.pressed = true
	Input.parse_input_event(press)
	await get_tree().create_timer(0.1).timeout
	var release := InputEventScreenTouch.new()
	release.index = index
	release.position = _win(pos)
	release.pressed = false
	Input.parse_input_event(release)


func _find_remote_player(game):
	for player in game.players_node.get_children():
		if player.peer_id != HOST_ID:
			return player
	return null


func _wait_room_change(old_game, expected_index: int) -> bool:
	var old_id: int = old_game.get_instance_id()
	return await _poll(func() -> bool: return NetworkManager.current_room == expected_index and main_node.game != null and main_node.game.get_instance_id() != old_id, 10.0)


func _run_host() -> void:
	_check(NetworkManager.host_game("Host"), "host_game starts server")
	var registered: bool = await _poll(func() -> bool: return NetworkManager.players.size() == 2, 15.0)
	_check(registered, "host sees 2 registered players")
	if not registered:
		return
	NetworkManager.start_game()
	var game_ready: bool = await _poll(func() -> bool: return main_node.game != null, 5.0)
	_check(game_ready, "host game screen created")
	if not game_ready:
		return
	var game = main_node.game

	# ---- Room 1: plates + crates ----
	_check(game.mechanic == "plates", "room 1 uses plates mechanic")
	var spawned: bool = await _poll(func() -> bool: return game.players_node.get_child_count() == 2, 5.0)
	_check(spawned, "host spawned 2 player nodes")
	var remote = _find_remote_player(game)
	_check(remote != null, "host finds remote player node")
	if remote == null:
		return
	var start_pos: Vector2 = remote.remote_target
	var moved: bool = await _poll(func() -> bool: return is_instance_valid(remote) and remote.remote_target.distance_to(start_pos) > 50.0, 12.0)
	_check(moved, "host receives client position updates")
	game.local_player.position = HOST_PUSH_STAND
	await get_tree().create_timer(0.2).timeout
	await _tap_action("move_right", 0.35)
	var host_pushed: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.block_tiles.get(1, Vector2i.ZERO) == BLOCK_1_TARGET, 5.0)
	_check(host_pushed, "host crate push works (direct server path)")
	game.local_player.position = HOST_SPAWN
	var pushed: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.block_tiles.get(0, Vector2i.ZERO) == BLOCK_0_TARGET, 15.0)
	_check(pushed, "host validates and applies client crate push")
	game.local_player.position = PLATE_0_POS
	var opened: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.door_open, 12.0)
	_check(opened, "room 1 door opens when enough plates pressed")
	if not opened:
		return
	game.local_player.position = GOAL_HOST_POS
	var solved: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.puzzle_solved, 12.0)
	_check(solved, "room 1 solved on host")
	if not solved:
		return
	_check(game.hud_win.visible, "win banner visible on host (room 1)")

	# ---- Room 2: timed levers ----
	var old_game = game
	game.win_timer = 0.5
	var advanced: bool = await _wait_room_change(old_game, 1)
	_check(advanced, "host advances to room 2")
	if not advanced:
		return
	game = main_node.game
	_check(game.mechanic == "levers" and game.levers.size() == 4, "room 2 built with 4 levers")
	var client_lever: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.lever_states[0], 15.0)
	_check(client_lever, "host sees client lever pull")
	_check(not game.door_open, "door stays closed with too few levers")
	var expired: bool = await _poll(func() -> bool: return is_instance_valid(game) and not game.lever_states[0], 12.0)
	_check(expired, "host sees lever expire")
	game.local_player.position = LEVER_1_STAND
	await get_tree().create_timer(0.3).timeout
	await _tap_action("interact")
	var opened2: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.door_open, 12.0)
	_check(opened2, "room 2 door opens when levers active simultaneously")
	if not opened2:
		return
	game.local_player.position = GOAL_HOST_POS
	var solved2: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.puzzle_solved, 12.0)
	_check(solved2, "room 2 solved on host")
	if not solved2:
		return

	# ---- Room 3: color plates ----
	old_game = game
	game.win_timer = 0.5
	advanced = await _wait_room_change(old_game, 2)
	_check(advanced, "host advances to room 3")
	if not advanced:
		return
	game = main_node.game
	_check(game.mechanic == "color" and game.plates.size() == 4, "room 3 built with 4 color plates")
	game.local_player.position = COLOR_HOST_POS
	var opened3: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.door_open, 12.0)
	_check(opened3, "room 3 door opens when everyone stands on their color")
	if not opened3:
		return
	game.local_player.position = GOAL_HOST_POS
	var solved3: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.puzzle_solved, 12.0)
	_check(solved3, "room 3 solved on host")
	if not solved3:
		return

	# ---- Room 4: sequence plates ----
	old_game = game
	game.win_timer = 0.5
	advanced = await _wait_room_change(old_game, 3)
	_check(advanced, "host advances to room 4")
	if not advanced:
		return
	game = main_node.game
	_check(game.mechanic == "sequence" and game.plates.size() == 4, "room 4 built with 4 sequence plates")
	game.local_player.position = SEQ_1
	var step1: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.sequence_progress == 1, 5.0)
	_check(step1, "host sequence step 1 registers")
	game.local_player.position = NEUTRAL_A
	if not step1:
		return
	var reset: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.sequence_progress == 0, 6.0)
	_check(reset, "wrong plate resets sequence progress")
	if not reset:
		return
	var remote4 = _find_remote_player(game)
	var client_ready: bool = await _poll(func() -> bool: return is_instance_valid(remote4) and remote4.remote_target.distance_to(NEUTRAL_B) < 40.0, 6.0)
	_check(client_ready, "client acknowledges reset")
	if not client_ready:
		return
	game.local_player.position = SEQ_1
	var restart1: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.sequence_progress == 1, 5.0)
	_check(restart1, "sequence restarts at 1")
	game.local_player.position = NEUTRAL_A
	if not restart1:
		return
	var progress2: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.sequence_progress == 2, 6.0)
	_check(progress2, "sequence reaches 2 after client step")
	if not progress2:
		return
	game.local_player.position = SEQ_3
	var progress3: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.sequence_progress == 3, 5.0)
	_check(progress3, "sequence reaches 3 after host step")
	game.local_player.position = NEUTRAL_A
	if not progress3:
		return
	var opened4: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.door_open, 6.0)
	_check(opened4, "room 4 door opens after full sequence")
	if not opened4:
		return
	game.local_player.position = GOAL_HOST_POS
	var solved4: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.puzzle_solved, 12.0)
	_check(solved4, "room 4 solved on host")
	if not solved4:
		return

	# ---- Room 5: timed door ----
	old_game = game
	game.win_timer = 0.5
	advanced = await _wait_room_change(old_game, 4)
	_check(advanced, "host advances to room 5")
	if not advanced:
		return
	game = main_node.game
	_check(game.mechanic == "timed" and game.levers.size() == 2, "room 5 built with 2 levers")
	game.local_player.position = TIMED_LEVER_STAND
	await get_tree().create_timer(0.3).timeout
	await _tap_action("interact")
	var opened5: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.door_open and game.door_time_left > 0.0, 6.0)
	_check(opened5, "room 5 lever opens timed door")
	var closed5: bool = await _poll(func() -> bool: return is_instance_valid(game) and not game.door_open, 12.0)
	_check(closed5, "room 5 timed door closes after timeout")
	if not closed5:
		return
	var remote5 = _find_remote_player(game)
	var client_ack5: bool = await _poll(func() -> bool: return is_instance_valid(remote5) and remote5.remote_target.distance_to(NEUTRAL_A) < 40.0, 6.0)
	_check(client_ack5, "client acknowledges door close")
	if not client_ack5:
		return
	await _tap_action("interact")
	var reopened5: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.door_open, 6.0)
	_check(reopened5, "room 5 door reopens on second pull")
	if not reopened5:
		return
	game.local_player.position = GOAL_HOST_POS
	var solved5: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.puzzle_solved, 8.0)
	_check(solved5, "room 5 solved on host before door closes")
	if not solved5:
		return

	# ---- Final room -> lobby ----
	game.win_timer = 0.5
	var lobby: bool = await _poll(func() -> bool: return main_node.game == null and not NetworkManager.game_in_progress, 10.0)
	_check(lobby, "host returns to lobby after final room")
	_check(main_node.lobby.visible, "lobby visible on host")
	var left: bool = await _poll(func() -> bool: return NetworkManager.players.size() == 1, 10.0)
	_check(left, "host sees client disconnect in lobby")


func _run_client() -> void:
	var connected := false
	for attempt in range(3):
		NetworkManager.join_game("127.0.0.1", "Client")
		var ok: bool = await _poll(func() -> bool: return NetworkManager.players.size() >= 2, 5.0)
		if ok:
			connected = true
			break
		await get_tree().create_timer(1.0).timeout
	_check(connected, "client connects and sees 2 players")
	if not connected:
		return
	var game_ready: bool = await _poll(func() -> bool: return main_node.game != null, 10.0)
	_check(game_ready, "client game screen created after host start")
	if not game_ready:
		return
	var game = main_node.game

	# ---- Room 1 ----
	var spawned: bool = await _poll(func() -> bool: return game.players_node.get_child_count() == 2, 5.0)
	_check(spawned, "client spawned 2 player nodes")
	_check(game.local_player != null, "client has local player")
	if game.local_player == null:
		return
	var start_pos: Vector2 = game.local_player.position
	var max_dist := 0.0
	var t := 0.0
	while t < 3.0:
		Input.action_press("move_right")
		await get_tree().create_timer(0.7).timeout
		Input.action_release("move_right")
		max_dist = maxf(max_dist, game.local_player.position.distance_to(start_pos))
		Input.action_press("move_left")
		await get_tree().create_timer(0.7).timeout
		Input.action_release("move_left")
		max_dist = maxf(max_dist, game.local_player.position.distance_to(start_pos))
		t += 1.4
	_check(max_dist > 50.0, "client local movement works (max dist %.1f)" % max_dist)
	var host_pushed: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.block_tiles.get(1, Vector2i.ZERO) == BLOCK_1_TARGET, 10.0)
	_check(host_pushed, "client sees host crate push")
	game.local_player.position = BLOCK_0_LEFT_POS
	await get_tree().create_timer(0.5).timeout
	game.rpc_id(1, "request_push", game.local_player.peer_id, 0, Vector2i(1, 0))
	var pushed: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.block_tiles.get(0, Vector2i.ZERO) == BLOCK_0_TARGET, 6.0)
	_check(pushed, "client sees crate move after push request")
	var block_arrived: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.blocks.has(0) and game.blocks[0].position.distance_to(BLOCK_0_TARGET_POS) < 4.0, 5.0)
	_check(block_arrived, "client crate tween reaches target tile")
	var host_node = game.players_node.get_node_or_null("Player_1")
	_check(host_node != null, "client sees host player node")
	if host_node == null:
		return
	var host_on_plate: bool = await _poll(func() -> bool: return is_instance_valid(host_node) and host_node.position.distance_to(PLATE_0_POS) < 40.0, 12.0)
	_check(host_on_plate, "client sees host move onto plate")
	if not host_on_plate:
		return
	game.local_player.position = PLATE_1_POS
	var opened: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.door_open, 10.0)
	_check(opened, "client sees room 1 door open")
	if not opened:
		return
	var host_in_goal: bool = await _poll(func() -> bool: return is_instance_valid(host_node) and host_node.position.distance_to(GOAL_HOST_POS) < 40.0, 12.0)
	_check(host_in_goal, "client sees host enter goal (room 1)")
	if not host_in_goal:
		return
	game.local_player.position = GOAL_CLIENT_POS
	var solved: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.puzzle_solved, 10.0)
	_check(solved, "client sees room 1 solved")
	_check(game.hud_win.visible, "win banner visible on client (room 1)")

	# ---- Room 2: levers + touchscreen ----
	var old_game = game
	var advanced: bool = await _wait_room_change(old_game, 1)
	_check(advanced, "client advances to room 2")
	if not advanced:
		return
	game = main_node.game
	_check(game.mechanic == "levers" and game.levers.size() == 4, "client room 2 built with 4 levers")
	var touch_layer = game.get_node_or_null("HUD/TouchControls")
	_check(touch_layer != null and touch_layer.visible, "touch controls visible on client")
	var drag_canvas := TouchControlsScript.JOYSTICK_CENTER + Vector2(90, 0)
	var joy_press := InputEventScreenTouch.new()
	joy_press.index = 0
	joy_press.position = _win(TouchControlsScript.JOYSTICK_CENTER)
	joy_press.pressed = true
	Input.parse_input_event(joy_press)
	var joy_drag := InputEventScreenDrag.new()
	joy_drag.index = 0
	joy_drag.position = _win(drag_canvas)
	Input.parse_input_event(joy_drag)
	var start_x: float = game.local_player.position.x
	var touch_moved: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.local_player.position.x > start_x + 30.0, 4.0)
	_check(touch_moved, "touchscreen joystick moves player")
	var joy_release := InputEventScreenTouch.new()
	joy_release.index = 0
	joy_release.position = _win(drag_canvas)
	joy_release.pressed = false
	Input.parse_input_event(joy_release)
	await get_tree().create_timer(0.2).timeout
	_check(TouchInput.move_vector == Vector2.ZERO, "touch joystick recenters on release")
	game.local_player.position = LEVER_0_STAND
	await get_tree().create_timer(0.3).timeout
	await _tap_action("interact")
	var pulled: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.active_states[0], 6.0)
	_check(pulled, "client lever pull registers")
	var expired: bool = await _poll(func() -> bool: return is_instance_valid(game) and not game.active_states[0], 12.0)
	_check(expired, "client sees lever expire")
	var host_lever: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.active_states[1], 12.0)
	_check(host_lever, "client sees host lever pull")
	if not host_lever:
		return
	await _tap_screen(TouchControlsScript.BUTTON_CENTER, 1)
	var opened2: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.door_open, 8.0)
	_check(opened2, "client sees room 2 door open (touch USE button)")
	if not opened2:
		return
	host_node = game.players_node.get_node_or_null("Player_1")
	var host_in_goal2: bool = await _poll(func() -> bool: return is_instance_valid(host_node) and host_node.position.distance_to(GOAL_HOST_POS) < 40.0, 12.0)
	_check(host_in_goal2, "client sees host enter goal (room 2)")
	if not host_in_goal2:
		return
	game.local_player.position = GOAL_CLIENT_POS
	var solved2: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.puzzle_solved, 10.0)
	_check(solved2, "client sees room 2 solved")

	# ---- Room 3: color plates ----
	old_game = game
	advanced = await _wait_room_change(old_game, 2)
	_check(advanced, "client advances to room 3")
	if not advanced:
		return
	game = main_node.game
	_check(game.mechanic == "color" and game.local_player.color_index == 1, "client room 3 color assigned (blue)")
	game.local_player.position = COLOR_CLIENT_POS
	var opened3: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.door_open, 12.0)
	_check(opened3, "client sees room 3 door open")
	if not opened3:
		return
	host_node = game.players_node.get_node_or_null("Player_1")
	var host_in_goal3: bool = await _poll(func() -> bool: return is_instance_valid(host_node) and host_node.position.distance_to(GOAL_HOST_POS) < 40.0, 12.0)
	_check(host_in_goal3, "client sees host enter goal (room 3)")
	if not host_in_goal3:
		return
	game.local_player.position = GOAL_CLIENT_POS
	var solved3: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.puzzle_solved, 10.0)
	_check(solved3, "client sees room 3 solved")

	# ---- Room 4: sequence ----
	old_game = game
	advanced = await _wait_room_change(old_game, 3)
	_check(advanced, "client advances to room 4")
	if not advanced:
		return
	game = main_node.game
	var first: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.active_count == 1, 6.0)
	_check(first, "client sees sequence step 1")
	if not first:
		return
	host_node = game.players_node.get_node_or_null("Player_1")
	var host_off: bool = await _poll(func() -> bool: return is_instance_valid(host_node) and host_node.position.distance_to(NEUTRAL_A) < 40.0, 6.0)
	_check(host_off, "client sees host leave plate 1")
	if not host_off:
		return
	game.local_player.position = SEQ_3
	var reset: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.active_count == 0, 6.0)
	_check(reset, "client sees sequence reset after wrong plate")
	game.local_player.position = NEUTRAL_B
	if not reset:
		return
	var again: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.active_count == 1, 6.0)
	_check(again, "client sees sequence restart")
	if not again:
		return
	game.local_player.position = SEQ_2
	var progress3: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.active_count == 3, 6.0)
	_check(progress3, "client sees sequence progress 3")
	game.local_player.position = NEUTRAL_B
	if not progress3:
		return
	game.local_player.position = SEQ_4
	var opened4: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.door_open, 6.0)
	_check(opened4, "client sees room 4 door open")
	game.local_player.position = NEUTRAL_B
	if not opened4:
		return
	host_node = game.players_node.get_node_or_null("Player_1")
	var host_in_goal4: bool = await _poll(func() -> bool: return is_instance_valid(host_node) and host_node.position.distance_to(GOAL_HOST_POS) < 40.0, 12.0)
	_check(host_in_goal4, "client sees host enter goal (room 4)")
	if not host_in_goal4:
		return
	game.local_player.position = GOAL_CLIENT_POS
	var solved4: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.puzzle_solved, 10.0)
	_check(solved4, "client sees room 4 solved")

	# ---- Room 5: timed door ----
	old_game = game
	advanced = await _wait_room_change(old_game, 4)
	_check(advanced, "client advances to room 5")
	if not advanced:
		return
	game = main_node.game
	var opened5: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.door_open and game.door_time_left > 0.0, 8.0)
	_check(opened5, "client sees room 5 timed door open")
	if not opened5:
		return
	var closed5: bool = await _poll(func() -> bool: return is_instance_valid(game) and not game.door_open, 12.0)
	_check(closed5, "client sees room 5 door close after timeout")
	game.local_player.position = NEUTRAL_A
	if not closed5:
		return
	var reopened5: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.door_open, 8.0)
	_check(reopened5, "client sees room 5 door reopen")
	if not reopened5:
		return
	host_node = game.players_node.get_node_or_null("Player_1")
	var host_in_goal5: bool = await _poll(func() -> bool: return is_instance_valid(host_node) and host_node.position.distance_to(GOAL_HOST_POS) < 40.0, 10.0)
	_check(host_in_goal5, "client sees host enter goal (room 5)")
	if not host_in_goal5:
		return
	game.local_player.position = GOAL_CLIENT_POS
	var solved5: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.puzzle_solved, 8.0)
	_check(solved5, "client sees room 5 solved")

	# ---- Lobby ----
	var lobby: bool = await _poll(func() -> bool: return main_node.game == null and not NetworkManager.game_in_progress, 10.0)
	_check(lobby, "client returns to lobby after final room")
	_check(main_node.lobby.visible, "lobby visible on client")

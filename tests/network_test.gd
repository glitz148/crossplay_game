extends Node

const HOST_ID := 1
const PLATE_0_POS := Vector2(160, 480)
const PLATE_1_POS := Vector2(416, 480)
const GOAL_HOST_POS := Vector2(940, 190)
const GOAL_CLIENT_POS := Vector2(980, 190)
const BLOCK_0_LEFT_POS := Vector2(224, 544)
const BLOCK_0_TARGET := Vector2i(5, 8)
const BLOCK_0_TARGET_POS := Vector2(352, 544)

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


func _find_remote_player(game):
	for player in game.players_node.get_children():
		if player.peer_id != HOST_ID:
			return player
	return null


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
	var spawned: bool = await _poll(func() -> bool: return game.players_node.get_child_count() == 2, 5.0)
	_check(spawned, "host spawned 2 player nodes")
	var remote = _find_remote_player(game)
	_check(remote != null, "host finds remote player node")
	if remote == null:
		return
	var start_pos: Vector2 = remote.remote_target
	var moved: bool = await _poll(func() -> bool: return is_instance_valid(remote) and remote.remote_target.distance_to(start_pos) > 50.0, 12.0)
	_check(moved, "host receives client position updates")
	var pushed: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.block_tiles.get(0, Vector2i.ZERO) == BLOCK_0_TARGET, 15.0)
	_check(pushed, "host validates and applies client crate push")
	game.local_player.position = PLATE_0_POS
	var opened: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.door_open, 12.0)
	_check(opened, "door opens on host when enough plates pressed")
	if not opened:
		return
	game.local_player.position = GOAL_HOST_POS
	var solved: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.puzzle_solved, 12.0)
	_check(solved, "puzzle solved on host when all players in goal")
	if not solved:
		return
	game.win_timer = 999.0
	_check(game.hud_win.visible, "win banner visible on host")
	var left: bool = await _poll(func() -> bool: return NetworkManager.players.size() == 1, 10.0)
	_check(left, "host sees client disconnect")
	var despawned: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.players_node.get_child_count() == 1, 5.0)
	_check(despawned, "host despawns disconnected player node")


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
	game.local_player.position = BLOCK_0_LEFT_POS
	await get_tree().create_timer(0.5).timeout
	game.rpc_id(1, "request_push", 0, Vector2i(1, 0))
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
	_check(opened, "client sees door open (sync_puzzle)")
	if not opened:
		return
	var host_in_goal: bool = await _poll(func() -> bool: return is_instance_valid(host_node) and host_node.position.distance_to(GOAL_HOST_POS) < 40.0, 12.0)
	_check(host_in_goal, "client sees host enter goal")
	if not host_in_goal:
		return
	game.local_player.position = GOAL_CLIENT_POS
	var solved: bool = await _poll(func() -> bool: return is_instance_valid(game) and game.puzzle_solved, 10.0)
	_check(solved, "client sees puzzle solved")
	_check(game.hud_win.visible, "win banner visible on client")

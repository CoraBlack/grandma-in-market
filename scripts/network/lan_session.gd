extends Node
## 大厅与对局共用的房主连接。只有房主分配席位并推动对局状态。

signal changed

enum State { IDLE, CONNECTING, LOBBY, LOADING, PLAYING, RESULTS }
enum Avatar { DEFAULT, ANGRY, PROUD, UPSET }

const LOBBY_SCENE := "res://scenes/ui/lan_lobby.tscn"
const MARKET_SCENE := "res://scenes/levels/market_demo.tscn"
const FOUR_PLAYER_SCENE := "res://scenes/levels/market_four.tscn"
const LoadingScreen := preload("res://scripts/ui/loading/loading.gd")
const RoundAssignments := preload("res://scripts/levels/round_assignments.gd")
const LOADING_SCENE := preload("res://scenes/ui/loading.tscn")
const ROUND_DRIVER := "res://scripts/network/lan_market.gd"
const HOST_ID := 1
const MAX_PLAYERS := 8
const SMALL_ROOM_PLAYERS := 4
const NPC_PROFILES := 7
const DEFAULT_PORT := 7777
const PROTOCOL := 10
const TIMEOUT := 12.0
const LOAD_TIMEOUT := 30.0

var state := State.IDLE
var hosting := false
var room_capacity := MAX_PLAYERS
var room_port := DEFAULT_PORT
var members: Dictionary[int, String] = {}
var _member_avatars: Dictionary[int, int] = {}
var status := ""
var preferred_name := ""
var target_ip := ""
var port_text := str(DEFAULT_PORT)
var round_id := 0
var round_driver: Node
var _peer: ENetMultiplayerPeer
var _deadline := 0
var _pending: Dictionary[int, int] = {}
var _loaded: Dictionary[int, bool] = {}
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.randomize()
	multiplayer.connected_to_server.connect(_connected)
	multiplayer.connection_failed.connect(_connection_failed)
	multiplayer.server_disconnected.connect(_server_disconnected)
	multiplayer.peer_connected.connect(_peer_connected)
	multiplayer.peer_disconnected.connect(_peer_disconnected)
	(multiplayer as SceneMultiplayer).server_relay = false


static func multiplayer_unavailable_reason() -> String:
	if OS.has_feature("web"):
		return "网页端不支持"
	if OS.has_feature("no_mutiplayer") or OS.get_cmdline_user_args().has("--no_mutiplayer"):
		return "正在开发中"
	return ""


func host_room(username: String, port: String) -> void:
	if state != State.IDLE or not _can_open_connection(username, port):
		return
	var peer := ENetMultiplayerPeer.new()
	# 除七个访客外留一个握手名额，以便房间满员时仍能回复原因。
	if peer.create_server(port.to_int(), MAX_PLAYERS) != OK:
		_report("无法监听 UDP 端口 %s，请检查端口是否已被占用。" % port)
		return
	_peer = peer
	hosting = true
	room_capacity = MAX_PLAYERS
	room_port = port.to_int()
	members[HOST_ID] = preferred_name
	state = State.LOBBY
	multiplayer.multiplayer_peer = peer
	_report("")


func join_room(username: String, address: String, port: String) -> void:
	if state != State.IDLE or not _can_open_connection(username, port):
		return
	target_ip = address.strip_edges()
	if not target_ip.is_valid_ip_address():
		_report("请输入有效的房主 IP 地址。")
		return
	var peer := ENetMultiplayerPeer.new()
	if peer.create_client(target_ip, port.to_int()) != OK:
		_report("无法发起连接，请检查 IP 地址和端口。")
		return
	_peer = peer
	room_port = port.to_int()
	state = State.CONNECTING
	_deadline = _after(TIMEOUT)
	multiplayer.multiplayer_peer = peer
	_report("正在连接房主…")


func local_id() -> int:
	return multiplayer.get_unique_id() if _peer else 0


func can_start() -> bool:
	return hosting and state == State.LOBBY and members.size() >= 2


func toggle_room_size() -> void:
	if not hosting or state != State.LOBBY:
		return
	if room_capacity == MAX_PLAYERS and members.size() > SMALL_ROOM_PLAYERS:
		_report("房间已有超过 4 位玩家，无法切换为四人模式。")
		return
	room_capacity = SMALL_ROOM_PLAYERS if room_capacity == MAX_PLAYERS else MAX_PLAYERS
	status = ""
	_broadcast_members()


func avatar_for(peer_id: int) -> int:
	return _member_avatars.get(peer_id, Avatar.DEFAULT)


func choose_avatar(avatar: int) -> void:
	if state != State.LOBBY or not Avatar.values().has(avatar):
		return
	if hosting:
		_set_avatar(HOST_ID, avatar)
	else:
		_request_avatar.rpc_id(HOST_ID, avatar)


func start_round() -> void:
	if not can_start():
		return
	round_id += 1
	_loaded.clear()
	state = State.LOADING
	_deadline = _after(LOAD_TIMEOUT)
	var seed_value := maxi(1, _rng.randi())
	var slots := _make_slots(seed_value)
	for peer_id in members:
		if peer_id != HOST_ID:
			_prepare_round.rpc_id(peer_id, round_id, seed_value, slots)
	_load_round.call_deferred(round_id, seed_value, slots)
	_report("正在等待玩家加载…")


func arena_loaded(driver: Node, id: int) -> void:
	if state != State.LOADING or id != round_id:
		return
	round_driver = driver
	if hosting:
		_mark_loaded(HOST_ID, id)
	else:
		_player_loaded.rpc_id(HOST_ID, id)


func round_failed(message: String) -> void:
	if hosting:
		_restore_lobby(message)
	else:
		leave_room(message)


func finish_game(rankings: Array, summaries: Dictionary) -> void:
	if not hosting or state != State.PLAYING:
		return
	for peer_id in members:
		if peer_id != HOST_ID:
			_results.rpc_id(peer_id, round_id, rankings, summaries.get(peer_id, {}))
	_show_results(rankings, summaries.get(HOST_ID, {}))


func return_to_room() -> void:
	if hosting and state == State.RESULTS:
		_restore_lobby("")


func leave_room(message := "") -> void:
	var was_in_round := state >= State.LOADING
	state = State.IDLE
	hosting = false
	room_capacity = MAX_PLAYERS
	members.clear()
	_member_avatars.clear()
	_pending.clear()
	_loaded.clear()
	round_driver = null
	if _peer:
		_peer.close()
		_peer = null
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	_report(message)
	if was_in_round:
		_show_lobby.call_deferred()


func publish_world(additions: Array, removals: PackedInt32Array, carts: Array, event: Array) -> void:
	for peer_id in members:
		if peer_id != HOST_ID:
			_world.rpc_id(peer_id, round_id, additions, removals, carts, event)


func publish_motion(stamp: int, phase: int, remaining: float, poses: Array) -> void:
	for peer_id in members:
		if peer_id != HOST_ID:
			_motion.rpc_id(peer_id, round_id, stamp, phase, remaining, poses)


func ping_ms() -> int:
	if hosting:
		return 0
	if not _peer or _peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return -1
	var host := _peer.get_peer(HOST_ID)
	return roundi(host.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME)) if host else -1


func publish_inventory(peer_id: int, data: Dictionary) -> void:
	if peer_id != HOST_ID and members.has(peer_id):
		_inventory.rpc_id(peer_id, round_id, data)


func send_input(direction: Vector2) -> void:
	if state == State.PLAYING and not hosting:
		_drive.rpc_id(HOST_ID, round_id, direction)


func send_action(action: int, aim: Vector2, point: Vector2) -> void:
	if state == State.PLAYING and not hosting:
		_action.rpc_id(HOST_ID, round_id, action, aim, point)


func _can_open_connection(username: String, port: String) -> bool:
	var reason := multiplayer_unavailable_reason()
	if not reason.is_empty():
		_report("局域网联机（%s）" % reason)
		return false
	preferred_name = username.strip_edges()
	port_text = port
	if not _valid_name(preferred_name):
		_report("请输入 1–16 个字符的用户名。")
		return false
	if not port.is_valid_int() or port.to_int() < 1 or port.to_int() > 65535:
		_report("请输入 1–65535 的 UDP 端口。")
		return false
	return true


func _valid_name(username: String) -> bool:
	return not username.is_empty() and username.length() <= 16 and username == username.strip_escapes()


func _unique_name(username: String) -> String:
	var taken := PackedStringArray()
	for existing in members.values():
		taken.append(existing.to_lower())
	var candidate := username
	while taken.has(candidate.to_lower()):
		candidate = "玩家_%04d" % _rng.randi_range(1000, 9999)
	return candidate


func _make_slots(seed_value: int) -> Array:
	var slots: Array = []
	for peer_id in members:
		slots.append({"id": peer_id, "name": members[peer_id]})
	var profiles := RoundAssignments.draw_profiles(NPC_PROFILES, seed_value)
	for index in room_capacity - members.size():
		slots.append({"id": -(index + 1), "profile": profiles[index]})
	return slots


func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if state == State.CONNECTING and now >= _deadline:
		leave_room("连接超时，请检查房主 IP、UDP 端口和防火墙后重试。")
	elif hosting and state == State.LOADING and now >= _deadline:
		_restore_lobby("有人加载超时，已返回大厅。")
	if hosting:
		var expired: Array[int] = []
		for peer_id in _pending:
			if now >= _pending[peer_id]:
				expired.append(peer_id)
		for peer_id in expired:
			_pending.erase(peer_id)
			_peer.disconnect_peer(peer_id)


func _after(seconds: float) -> int:
	return Time.get_ticks_msec() + int(seconds * 1000)


func _report(message: String) -> void:
	status = message
	changed.emit()


func _connected() -> void:
	if state == State.CONNECTING:
		_request_join.rpc_id(HOST_ID, PROTOCOL, preferred_name)


func _connection_failed() -> void:
	if state == State.CONNECTING:
		leave_room("连接失败，请检查房主是否在线以及 IP 和 UDP 端口是否正确。")


func _server_disconnected() -> void:
	if not hosting and state != State.IDLE:
		leave_room("与房主的连接已断开。")


func _peer_connected(peer_id: int) -> void:
	if hosting:
		_pending[peer_id] = _after(TIMEOUT)


func _peer_disconnected(peer_id: int) -> void:
	if not hosting:
		return
	_pending.erase(peer_id)
	if not members.erase(peer_id):
		return
	_member_avatars.erase(peer_id)
	match state:
		State.LOADING:
			_restore_lobby("有玩家在加载时离开，已返回大厅。")
		State.PLAYING:
			if is_instance_valid(round_driver):
				round_driver.remove_player(peer_id)
		State.LOBBY:
			_broadcast_members()


@rpc("any_peer", "call_remote", "reliable")
func _request_join(version: int, username: String) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if not hosting or not _pending.has(sender):
		return
	var clean_name := username.strip_edges()
	var error := ""
	if version != PROTOCOL:
		error = "游戏版本不兼容。"
	elif state != State.LOBBY:
		error = "房主已经开局，请等下一局。"
	elif members.size() >= room_capacity:
		error = "房间已满。"
	elif not _valid_name(clean_name):
		error = "用户名无效。"
	if not error.is_empty():
		_rejected.rpc_id(sender, error)
		_pending[sender] = _after(2)
		return
	_pending.erase(sender)
	members[sender] = _unique_name(clean_name)
	_broadcast_members()


@rpc("authority", "call_remote", "reliable")
func _rejected(reason: String) -> void:
	if state == State.CONNECTING:
		leave_room(reason)


@rpc("any_peer", "call_remote", "reliable")
func _request_avatar(avatar: int) -> void:
	if hosting:
		_set_avatar(multiplayer.get_remote_sender_id(), avatar)


func _set_avatar(peer_id: int, avatar: int) -> void:
	if state != State.LOBBY or not members.has(peer_id) or not Avatar.values().has(avatar):
		return
	if avatar_for(peer_id) != avatar:
		_member_avatars[peer_id] = avatar
		_broadcast_members()


func _broadcast_members() -> void:
	for peer_id in members:
		if peer_id != HOST_ID:
			_lobby_members.rpc_id(peer_id, members, _member_avatars, status, room_capacity)
	changed.emit()


@rpc("authority", "call_remote", "reliable")
func _lobby_members(roster: Dictionary, avatars: Dictionary, message: String, capacity: int) -> void:
	if state != State.IDLE and roster.has(local_id()):
		var was_in_round := state >= State.LOADING
		state = State.LOBBY
		members.assign(roster)
		_member_avatars.assign(avatars)
		room_capacity = capacity
		round_driver = null
		_report(message)
		if was_in_round:
			_show_lobby.call_deferred()


func _restore_lobby(message: String) -> void:
	state = State.LOBBY
	round_driver = null
	_loaded.clear()
	status = message
	_broadcast_members()
	_show_lobby.call_deferred()


func _show_lobby() -> void:
	var tree := get_tree()
	if tree.current_scene == null:
		await tree.scene_changed
	if state <= State.LOBBY and tree.current_scene.scene_file_path != LOBBY_SCENE:
		tree.change_scene_to_file(LOBBY_SCENE)


@rpc("authority", "call_remote", "reliable")
func _prepare_round(id: int, seed_value: int, slots: Array) -> void:
	if state != State.LOBBY:
		return
	state = State.LOADING
	round_id = id
	_report("正在加载市场…")
	_load_round.call_deferred(id, seed_value, slots)


func _load_round(id: int, seed_value: int, slots: Array) -> void:
	if state != State.LOADING or id != round_id:
		return
	var loading := LOADING_SCENE.instantiate() as LoadingScreen
	loading.next_scene = FOUR_PLAYER_SCENE if slots.size() == SMALL_ROOM_PLAYERS else MARKET_SCENE
	loading.on_loaded = _enter_market.bind(id, seed_value, slots)
	if get_tree().change_scene_to_node(loading) != OK:
		loading.free()
		round_failed("无法打开加载界面。")


func _enter_market(packed: PackedScene, id: int, seed_value: int, slots: Array) -> void:
	if state != State.LOADING or id != round_id:
		return
	if not packed:
		round_failed("无法加载市场场景。")
		return
	var arena := packed.instantiate()
	var driver_script := load(ROUND_DRIVER) as GDScript
	var driver: Node = driver_script.new()
	driver.configure(self, arena, id, slots)
	arena.lan_market = driver
	arena.random_seed = seed_value
	arena.add_child(driver)
	if get_tree().change_scene_to_node(arena) != OK:
		arena.free()
		round_failed("无法加载市场场景。")


@rpc("any_peer", "call_remote", "reliable")
func _player_loaded(id: int) -> void:
	_mark_loaded(multiplayer.get_remote_sender_id(), id)


func _mark_loaded(peer_id: int, id: int) -> void:
	if not hosting or state != State.LOADING or id != round_id or not members.has(peer_id):
		return
	_loaded[peer_id] = true
	if _loaded.size() == members.size() and is_instance_valid(round_driver):
		round_driver.sync_world()
		state = State.PLAYING
		for guest in members:
			if guest != HOST_ID:
				_begin_round.rpc_id(guest, round_id)
		round_driver.begin_round()


@rpc("authority", "call_remote", "reliable")
func _begin_round(id: int) -> void:
	if state == State.LOADING and id == round_id and is_instance_valid(round_driver):
		state = State.PLAYING
		round_driver.begin_round()


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _drive(id: int, direction: Vector2) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if hosting and state == State.PLAYING and id == round_id and members.has(sender) and direction.is_finite():
		round_driver.drive_player(sender, direction.limit_length())


@rpc("any_peer", "call_remote", "reliable")
func _action(id: int, action: int, aim: Vector2, point: Vector2) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if hosting and state == State.PLAYING and id == round_id and members.has(sender) and aim.is_finite() and point.is_finite():
		round_driver.control_player(sender, action, aim.normalized(), point)


@rpc("authority", "call_remote", "reliable")
func _world(id: int, additions: Array, removals: PackedInt32Array, carts: Array, event: Array) -> void:
	if id == round_id and state in [State.LOADING, State.PLAYING] and is_instance_valid(round_driver):
		round_driver.apply_world(additions, removals, carts, event)


@rpc("authority", "call_remote", "unreliable")
func _motion(id: int, stamp: int, phase: int, remaining: float, poses: Array) -> void:
	if id == round_id and state == State.PLAYING and is_instance_valid(round_driver):
		round_driver.apply_motion(stamp, phase, remaining, poses)


@rpc("authority", "call_remote", "reliable")
func _inventory(id: int, data: Dictionary) -> void:
	if id == round_id and state in [State.LOADING, State.PLAYING] and is_instance_valid(round_driver):
		round_driver.apply_inventory(data)


@rpc("authority", "call_remote", "reliable")
func _results(id: int, rankings: Array, summary: Dictionary) -> void:
	if id == round_id and state == State.PLAYING and is_instance_valid(round_driver):
		_show_results(rankings, summary)


func _show_results(rankings: Array, summary: Dictionary) -> void:
	state = State.RESULTS
	round_driver.show_results(rankings, summary)

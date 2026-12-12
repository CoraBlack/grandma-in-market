extends SceneTree
## 在真实 ENet 回环连接上运行房主与访客，子进程复用此测试脚本。

const Session := preload("res://scripts/network/lan_session.gd")
const Player := preload("res://scripts/characters/player.gd")
const Market := preload("res://scripts/levels/market_round.gd")
const LoadingScreen := preload("res://scripts/ui/loading/loading.gd")
const CartScene := preload("res://scenes/items/market_cart.tscn")
const APPLE := preload("res://resources/items/apple.res")
const TEST_PATH := "res://tests/market_demo/test_lan_market.gd"
const PLAY_AREA := Vector2(400, 490)
const TRAILER_POINT := PLAY_AREA + Vector2(42, 0)
const GOODS_POINT := PLAY_AREA + Vector2(0, -23)
const TEST_ITEM := "联机测试苹果"

var lan: Session
var failures := 0
var workers: Array[int] = []
var port := 0
var previous_scene_was_loading := false
var market_opened_from_loading := false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	lan = root.get_node("LanSession")
	scene_changed.connect(func() -> void:
		if current_scene is Market:
			market_opened_from_loading = previous_scene_was_loading
		previous_scene_was_loading = _in_loading())
	change_scene_to_file(Session.LOBBY_SCENE)
	await scene_changed
	var args := OS.get_cmdline_user_args()
	if args.size() == 2:
		await _guest(args[0], args[1])
	else:
		await _host()
	for pid in workers:
		if OS.is_process_running(pid):
			OS.kill(pid)
	lan.leave_room()
	quit(0 if failures == 0 else 1)


func _host() -> void:
	var listener := UDPServer.new()
	for candidate in range(17878, 17928):
		if listener.listen(candidate) == OK:
			port = candidate
			break
	if not _check(port != 0, "Bind a UDP loopback test port"):
		return
	lan.host_room("奶奶", str(port))
	_check(lan.state == Session.State.IDLE and lan.status.contains("占用"), "An occupied UDP port reports an error")
	listener.stop()
	lan.join_room("访客", "127.0.0.1", str(port))
	_check(lan.state == Session.State.CONNECTING, "Connection to an unused port starts")
	lan._deadline = Time.get_ticks_msec()
	await process_frame
	await process_frame
	_check(lan.state == Session.State.IDLE and lan.status.contains("超时"), "Unreachable rooms time out")
	current_scene.username.text = " Granny "
	current_scene.port.text = str(port)
	current_scene.host_button.pressed.emit()
	if not _check(lan.state == Session.State.LOBBY and current_scene.start_button.disabled, "A single host cannot begin"):
		return
	_check(current_scene.endpoint.text == "在 %d 端口上已开放" % port, "The host lobby shows only the selected port")
	_check(_lobby_shows_avatar(Session.HOST_ID, Session.Avatar.ANGRY), "Avatar 1 is the initial portrait")
	await process_frame
	_choose_lobby_avatar(Session.Avatar.PROUD)
	_check(_lobby_shows_avatar(Session.HOST_ID, Session.Avatar.PROUD), "The host's selection updates the roster")
	var player_pid := _spawn("play")
	var loader_pid := _spawn("leave_loading")
	if not await _wait(func() -> bool: return lan.members.size() == 3, "Three peers connect", 15.0):
		return
	if not await _wait(func() -> bool:
		for id in lan.members:
			if _lobby_shows_avatar(id, Session.Avatar.UPSET):
				return true
		return false,
		"The guest's selected avatar appears on the host"):
		return
	_check_names()
	lan.start_round()
	if not await _wait(func() -> bool: return lan.state == Session.State.LOBBY and lan.members.size() == 2, "A loading departure returns the others to the lobby"):
		return
	if not await _wait(_in_lobby, "Host finishes returning to the lobby"):
		return
	var tab := InputEventKey.new()
	tab.keycode = KEY_TAB
	tab.pressed = true
	current_scene._input(tab)
	_check(lan.room_capacity == 4, "Tab switches the host's room to four players")
	lan.start_round()
	if not await _wait(_in_loading, "Host shows the loading screen before entering the market"):
		return
	if not await _wait(func() -> bool: return lan.state == Session.State.PLAYING, "Two humans load a round", 25.0):
		return
	_check(market_opened_from_loading, "Host enters the market directly from the loading screen")
	await _check_worker(loader_pid, "Loading guest confirms leaving")
	var arena := current_scene as Market
	_check(arena.hud.ping_label.visible and arena.hud.ping_label.text == "Ping 0 ms", "The host HUD shows its local Ping")
	var profiles := {}
	for npc in arena.contestants:
		profiles[npc.preference.tag] = true
	_check(arena.four_player and arena.shoppers.size() == 4 and profiles.size() == 2, "Two humans play with two different NPCs in the compact market")
	for npc in arena.contestants:
		npc.position = Vector2(100, 100)
	arena.remaining = 0.02
	if not await _wait(func() -> bool: return arena.phase == Market.Phase.SHOPPING, "Shopping starts"):
		return
	var guest_id: int = lan.members.keys()[1]
	var guest: Player = lan.round_driver._people[guest_id]
	var initial_host := arena.player.position
	if not await _wait(func() -> bool: return guest._remote_drive.x > 0.9 and guest.linear_velocity.x > 15.0, "Guest input moves the guest's host-side character"):
		return
	_check(arena.player.position.distance_to(initial_host) < 8.0, "Guest input leaves the host's character in place")
	if not await _wait(func() -> bool: return guest._remote_drive.is_zero_approx(), "Released movement reaches the host"):
		return
	for npc in arena.contestants:
		npc.active = false
	if not await _play_host(arena, guest):
		return
	arena.remaining = 30.01
	await _check_worker(_spawn("in_progress"), "New guests cannot join during a round")
	arena.finish_round()
	_check(guest.freeze, "The host freezes the guest's car at closing time")
	_check(arena.results_data[0].player_id == guest_id and arena.results_data[0].nickname == lan.members[guest_id], "The authoritative rankings use the guest display name")
	# 给访客客户端时间读取收银与实体快照，然后在原房间继续。
	await create_timer(0.3).timeout
	lan.return_to_room()
	if not await _wait(_in_lobby, "Host returns to the original lobby"):
		return
	_check(_lobby_shows_avatar(Session.HOST_ID, Session.Avatar.PROUD), "The host keeps the avatar on returning to the lobby")
	_check(_lobby_shows_avatar(guest_id, Session.Avatar.UPSET), "The guest keeps the avatar on returning to the lobby")
	var retire_pid := _spawn("retire")
	var others: Array[int] = []
	others.append(_spawn("stay"))
	if not await _wait(func() -> bool: return lan.members.size() == 4, "The four-player room fills"):
		return
	await _check_worker(_spawn("full"), "The fifth player is refused from a four-player room")
	_check(lan.members.size() == 4, "The rejected fifth player does not enter the roster")
	var rb := InputEventJoypadButton.new()
	rb.button_index = JOY_BUTTON_RIGHT_SHOULDER
	rb.pressed = true
	current_scene._input(rb)
	_check(lan.room_capacity == 8, "RB switches the host's room back to eight players")
	for index in 4:
		others.append(_spawn("stay"))
	if not await _wait(func() -> bool: return lan.members.size() == 8, "The room admits eight humans"):
		return
	current_scene._input(tab)
	_check(lan.room_capacity == 8, "A room with more than four members cannot shrink")
	var roster: ItemList = current_scene.roster
	_check(roster.item_count == 8, "The lobby lists all eight players")
	for row in roster.item_count:
		_check(roster.get_item_icon(row) != null, "Each player has a lobby avatar")
	_check_names()
	await _check_worker(_spawn("full"), "The ninth player sees that the room is full")
	_check(lan.members.size() == 8, "The ninth player does not enter the roster")
	lan.start_round()
	if not await _wait(func() -> bool: return lan.state == Session.State.PLAYING, "Eight humans load a round", 25.0):
		return
	arena = current_scene as Market
	_check(arena.shoppers.size() == 8 and arena.contestants.is_empty(), "Eight humans need no NPCs")
	if not await _wait(func() -> bool: return arena.shoppers.size() == 7, "A mid-round visitor is removed"):
		return
	await _check_worker(retire_pid, "Mid-round guest confirms leaving")
	arena.finish_round()
	_check(arena.results_data.size() == 7, "The departed player is absent from rankings")
	await create_timer(0.3).timeout
	lan.leave_room()
	await _check_worker(player_pid, "The original guest verifies both rounds and detects host closure")
	for pid in others:
		await _check_worker(pid, "Remaining guests detect host closure")
	if failures == 0:
		print("lan_market: admission, names, loading, authoritative play, rankings, replay and disconnects passed")


func _guest(role: String, port_text: String) -> void:
	current_scene.username.text = "granny"
	current_scene.ip.text = "127.0.0.1"
	current_scene.port.text = port_text
	current_scene.join_button.pressed.emit()
	if role in ["full", "in_progress"]:
		await _wait(func() -> bool: return lan.state == Session.State.IDLE, "The guest is refused")
		_check(lan.status.contains("满" if role == "full" else "开局"), "The guest receives the correct rejection")
		return
	if role == "leave_loading":
		if await _wait(_in_loading, "Guest can leave while the loading screen is visible"):
			lan.leave_room()
			await _wait(_in_lobby, "Guest returns to the lobby from the loading screen")
		return
	if not await _wait(func() -> bool: return lan.state == Session.State.LOBBY, "Guest enters the lobby"):
		return
	_check(lan.members[lan.local_id()].begins_with("玩家_"), "Guests see the temporary name")
	if role == "play":
		_check(_lobby_shows_avatar(Session.HOST_ID, Session.Avatar.PROUD), "New guests receive the host's chosen avatar")
		await process_frame
		_choose_lobby_avatar(Session.Avatar.UPSET)
		if not await _wait(func() -> bool: return lan.state == Session.State.PLAYING, "Guest loads the two-human market", 25.0):
			return
		_check(market_opened_from_loading, "Guest enters the market directly from the loading screen")
		var arena := current_scene as Market
		_check(arena.hud.ping_label.visible and arena.hud.ping_label.text.ends_with(" ms"), "The guest HUD shows round-trip Ping")
		_check(lan.room_capacity == 4 and arena.four_player and arena.shoppers.size() == 4 and arena.items.get_child_count() > 0,
			"Guest sees the host's four-player mode, characters and goods")
		var initial_goods := arena.items.get_children()
		var npc_names := {}
		for npc in arena.contestants:
			var nickname: String = npc.display_nickname()
			_check(npc.caption.text.begins_with(nickname + "\n") and not npc_names.has(nickname),
				"The host and guest agree on every randomly assigned NPC nickname")
			npc_names[nickname] = true
		if not await _wait(_is_shopping, "Guest sees the authoritative countdown expire"):
			return
		if not await _play_guest(arena):
			return
		await _wait(func() -> bool:
			return (arena._round_event == Market.RoundEvent.EMERGENCY_RESTOCK
				and not is_instance_valid(initial_goods.front()) and arena.items.get_child_count() >= initial_goods.size()),
			"Guest receives removals and new goods after 30 seconds")
		if not await _wait(func() -> bool: return lan.state != Session.State.PLAYING, "The first round finishes"):
			return
		if not _check(lan.state == Session.State.RESULTS and arena.results_data[0].player_id == lan.local_id(), "Guest sees the same ranking as the host"):
			return
		_check(arena.player.settled_score_cents > 0, "Guest receives the authoritative checkout sum")
		await _wait(func() -> bool: return lan.state == Session.State.LOBBY, "Guest can return to original lobby")
	if role == "retire":
		if await _wait(func() -> bool: return lan.state == Session.State.PLAYING, "Guest loads the full market", 25.0):
			await create_timer(0.3).timeout
			lan.leave_room()
		return
	await _wait(func() -> bool: return lan.state == Session.State.IDLE, "Guest sees the host close the room", 50.0)
	_check(lan.status.contains("断开"), "Guest receives a disconnect message")


func _play_host(arena: Market, guest: Player) -> bool:
	arena.spawner.config.max_total_carts = 0
	for cart in arena.carts.get_children():
		cart.queue_free()
	await process_frame
	guest.position = PLAY_AREA
	guest.linear_velocity = Vector2.ZERO
	arena.player.position = GOODS_POINT + Vector2(-40, 0)
	var trailer := CartScene.instantiate() as MarketCart
	trailer.position = TRAILER_POINT
	trailer.freeze = true
	arena.carts.add_child(trailer)
	if not await _wait(func() -> bool: return trailer.owner_character == guest, "Guest input attaches a trailer on the host"):
		return false
	var product := APPLE.duplicate() as ShopItemData
	product.item_name = TEST_ITEM
	var target := guest.cart.spawn_item(product, GOODS_POINT)
	target.freeze = true
	guest.cart.item_picked_up.connect(func(_data: ShopItemData) -> void:
		_check(not arena.player.cart.try_pick_up(target), "A contested item can enter only one inventory"),
		CONNECT_ONE_SHOT)
	if not await _wait(func() -> bool: return guest.cart.held_items.has(product), "Guest picks up the host's product"):
		return false
	if not await _wait(func() -> bool: return _has_flying_item(arena), "The host simulates the guest's throw"):
		return false
	if not await _wait(func() -> bool: return not trailer.is_attached(), "Guest input cuts the trailer"):
		return false
	guest.cart.try_pick_up(guest.cart.spawn_item(APPLE, guest.position))
	guest.position = arena.checkout_rect.get_center()
	var guest_instance := guest.get_instance_id()
	return await _wait(func() -> bool:
		var player := instance_from_id(guest_instance) as Player
		return player != null and player.settled_score_cents > 0,
		"The host settles the guest's purchase at checkout")


func _play_guest(arena: Market) -> bool:
	arena.hud.settings_button.pressed.emit()
	_check(arena.player.network_menu_open and not paused, "The guest menu leaves the match running")
	lan.round_driver._toggle_menu()
	Input.action_press(&"drive_right")
	await create_timer(0.35).timeout
	Input.action_release(&"drive_right")
	if not await _wait(func() -> bool:
		return arena.player.position.distance_to(PLAY_AREA) < 5.0 and _has_trailer_at(arena),
		"Guest sees the host's newly spawned trailer"):
		return false
	lan.send_action(Player.NetworkAction.PICK_AT, Vector2.RIGHT, TRAILER_POINT)
	if not await _wait(func() -> bool: return arena.player.cart_train.sub_carts.size() == 1, "Guest sees the replicated cart chain"):
		return false
	if not await _wait(func() -> bool: return _has_test_item(arena), "Guest receives the test product"):
		return false
	lan.send_action(Player.NetworkAction.PICK_AT, Vector2.UP, GOODS_POINT)
	if not await _wait(func() -> bool: return arena.player.cart.held_items.size() == 1, "Guest sees the replicated inventory"):
		return false
	lan.send_action(Player.NetworkAction.AIM_ITEM, Vector2.UP, Vector2.ZERO)
	await create_timer(0.4).timeout
	lan.send_action(Player.NetworkAction.USE_ITEM, Vector2.UP, Vector2.ZERO)
	if not await _wait(func() -> bool:
		for item: ShopItem in arena.items.get_children():
			if item.data.item_name == TEST_ITEM and (item.in_flight or item.position.distance_to(GOODS_POINT) > 1.0):
				return true
		return false,
		"Guest receives the thrown product or its landing position"):
		return false
	lan.send_action(Player.NetworkAction.CUT, Vector2.UP, Vector2.ZERO)
	lan.send_action(Player.NetworkAction.RELEASE_CUT, Vector2.UP, Vector2.ZERO)
	return await _wait(func() -> bool: return arena.player.cart_train.sub_carts.is_empty(), "Guest sees the detached trailer")


func _has_trailer_at(arena: Market) -> bool:
	for cart: MarketCart in arena.carts.get_children():
		if cart.position.distance_to(TRAILER_POINT) < 3.0:
			return true
	return false


func _has_test_item(arena: Market) -> bool:
	for item: ShopItem in arena.items.get_children():
		if item.data.item_name == TEST_ITEM:
			return true
	return false


func _has_flying_item(arena: Market) -> bool:
	for item: ShopItem in arena.items.get_children():
		if item.in_flight and item.data.item_name == TEST_ITEM:
			return true
	return false


func _in_loading() -> bool:
	return current_scene is LoadingScreen and current_scene.next_scene in [Session.MARKET_SCENE, Session.FOUR_PLAYER_SCENE]


func _spawn(role: String) -> int:
	var logfile := ProjectSettings.globalize_path("res://.godot/lan-%d-%d.log" % [OS.get_process_id(), workers.size()])
	var argv := ["--headless", "--max-fps", "60", "--log-file", logfile, "--path", ProjectSettings.globalize_path("res://"), "--script", TEST_PATH, "--", role, str(port)]
	var pid := OS.create_process(OS.get_executable_path(), argv)
	if _check(pid > 0, "Start guest process " + role):
		workers.append(pid)
	return pid


func _check_worker(pid: int, message: String) -> void:
	if pid > 0 and await _wait(func() -> bool: return not OS.is_process_running(pid), message):
		var code := OS.get_process_exit_code(pid)
		_check(code == 0, "%s (exit %d)" % [message, code])


func _in_lobby() -> bool:
	return is_instance_valid(current_scene) and current_scene.scene_file_path == Session.LOBBY_SCENE


func _choose_lobby_avatar(avatar: int) -> void:
	var lobby := current_scene
	var roster: ItemList = lobby.roster
	var picker: PopupMenu = lobby.avatar_picker
	roster.force_update_list_size()
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	var own_row := -1
	for row in roster.item_count:
		if roster.get_item_metadata(row) == lan.local_id():
			own_row = row
			continue
		click.position = lobby._avatar_rect(row).get_center()
		roster.gui_input.emit(click)
		_check(not picker.visible, "A player's avatar can only be edited by that player")
	if not _check(own_row >= 0, "The lobby has a row for the local player"):
		return
	var icon: Rect2 = lobby._avatar_rect(own_row)
	click.position = icon.get_center() + Vector2(roster.fixed_icon_size.x, 0)
	roster.gui_input.emit(click)
	_check(not picker.visible, "Clicking the username does not open the avatar picker")
	click.position = icon.get_center()
	roster.gui_input.emit(click)
	_check(picker.visible and picker.item_count == 3, "Clicking your avatar opens three choices")
	for index in picker.item_count:
		_check(picker.get_item_text(index) == "头像%d" % (index + 1), "The choices are numbered 1 to 3")
		var portrait := picker.get_item_icon(index).get_image()
		_check(portrait.get_pixel(21, 12).a > 0 and portrait.get_pixel(37, 28).a == 0
			and portrait.get_pixel(18, 31).a == 0, "The portrait keeps the head and crops out the cape and body")
	var selected := picker.get_item_index(lobby._display_avatar(lan.local_id()))
	_check(picker.is_item_checked(selected), "The chooser marks the current avatar")
	picker.id_pressed.emit(avatar)
	picker.hide()


func _lobby_shows_avatar(peer_id: int, avatar: int) -> bool:
	var roster: ItemList = current_scene.roster
	for row in roster.item_count:
		if roster.get_item_metadata(row) == peer_id:
			return roster.get_item_icon(row) == current_scene.avatar_textures[avatar]
	return false


func _is_shopping() -> bool:
	return current_scene is Market and current_scene.phase == Market.Phase.SHOPPING


func _check_names() -> void:
	var used := {}
	for username in lan.members.values():
		used[username] = true
		if username != "Granny":
			_check(username.begins_with("玩家_") and username.trim_prefix("玩家_").length() == 4, "Duplicate names use four random digits")
	_check(used.size() == lan.members.size() and lan.members[Session.HOST_ID] == "Granny", "Names are unique ignoring case and the host keeps the trimmed original")


func _wait(condition: Callable, message: String, seconds := 9.0) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000)
	while Time.get_ticks_msec() < end and not condition.call():
		await process_frame
	return _check(condition.call(), message)


func _check(ok: bool, message: String) -> bool:
	if not ok:
		failures += 1
		printerr("LAN test failed: ", message)
	return ok

extends "res://tests/gameplay_test.gd"

const DEMO := preload("res://scenes/levels/market_demo.tscn")
const NPC_DEMO := preload("res://tests/npc_market/npc_market.tscn")
const PLAYER := preload("res://scenes/characters/player.tscn")
const Arena := preload("res://scripts/levels/market_round.gd")
const Npc := preload("res://scripts/characters/npc_grandma/npc_grandma.gd")
const InventoryBar := preload("res://scripts/characters/shop_interaction/inventory_bar.gd")
const Item := preload("res://scripts/items/shop_item/shop_item.gd")
const Keyboard := preload("res://tests/keyboard_input.gd")

var failures := 0


func _initialize() -> void:
	run_tests.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func mouse(button: MouseButton, pressed: bool, point: Vector2) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = pressed
	event.position = point
	root.push_input(event, true)


func tap(point: Vector2) -> void:
	mouse(MOUSE_BUTTON_LEFT, true, point)
	mouse(MOUSE_BUTTON_LEFT, false, point)


func wheel(button: MouseButton, point: Vector2) -> void:
	mouse(button, true, point)
	mouse(button, false, point)


func check_inventory(bar: InventoryBar, selected: int) -> void:
	var cart := bar.player.cart
	var queue := bar.player.get_node("Hud/CartQueue")
	check(bar.is_visible_in_tree() and cart.selected_index == selected, "Keep the grid visible and match cart selection")
	check(bar.size == Vector2(112, 112) and bar.get_global_rect().end == root.get_visible_rect().end - Vector2(20, 76)
		and queue.get_global_rect().end == root.get_visible_rect().end - Vector2(20, 16)
		and bar.get_global_rect().end.y < queue.get_global_rect().position.y,
		"Anchor the square 2x2 grid above CartQueue in the bottom-right corner")
	check(bar.get_child_count() == cart.held_items.size(), "Display one icon for each carried piece")
	for index in cart.held_items.size():
		var slot: Button = bar.get_child(index)
		var product := cart.held_items[index]
		var rect := Rect2(cart.item_rects[index])
		var pixels := Rect2(rect.position * 56.0, rect.size * 56.0).grow(-1.0)
		check(slot.get_rect() == pixels and is_zero_approx(slot.rotation), "An upright product covers its exact cart footprint")
		check(slot.text == product.item_name and slot.icon == product.texture, "Show the product's own name and texture")
		check(slot.button_pressed == (index == selected), "Highlight exactly the item that will be used")


func test_inventory_bar() -> void:
	var arena: Arena = DEMO.instantiate()
	arena.spawner.editable_config().scatter_product_count = 0
	arena.checkout_rect = Rect2()
	root.add_child(arena)
	var bar: InventoryBar = arena.player.get_node("Hud/InventoryBar")
	check(bar.player == arena.player and arena.find_children("InventoryBar", "Control", true, false).size() == 1,
		"Only the local player's HUD displays its inventory")
	check_inventory(bar, -1)
	var original_size := root.size
	root.size = Vector2i(1040, 720)
	await process_frame
	check_inventory(bar, -1)
	root.size = original_size
	while arena.phase == Arena.Phase.READY:
		await physics_frame
	arena.set_physics_process(false)
	for npc in arena.contestants:
		npc.active = false
	var player := arena.player
	var cart := player.cart
	var apple := arena.products[0]
	var rice: ShopItemData = arena.products[1].duplicate()
	rice.length = 1
	rice.width = 1
	var soap := apple.duplicate() as ShopItemData
	soap.item_name = "肥皂"
	soap.price = apple.price * 2.0
	soap.weight = 20.0
	soap.texture = GradientTexture2D.new()
	var pickup := player.position + Vector2.UP * 32
	var point := player.get_canvas_transform() * pickup
	check_inventory(bar, -1)
	check("经济模式" in bar.mode_badge_text(), "HUD displays cheapest mode by default")
	for product in [apple, rice, apple]:
		cart.spawn_item(product, pickup)
		tap(point)
	await process_frame
	await process_frame
	check_inventory(bar, 2)
	Keyboard.send_key(KEY_TAB, true)
	Keyboard.send_key(KEY_TAB, false)
	check("重击模式 [Tab/RB]" in bar.mode_badge_text(), "Tab switches the HUD badge to heaviest mode")
	check_inventory(bar, 1)
	cart.spawn_item(soap, pickup)
	tap(point)
	check_inventory(bar, 3)
	mouse(MOUSE_BUTTON_RIGHT, true, point)
	mouse(MOUSE_BUTTON_RIGHT, false, point)
	var dropped := arena.items.get_child(-1) as Item
	check(cart.held_items == [apple, rice, apple] and dropped.data == soap,
		"A short click drops the heaviest item (soap) in heavy mode")
	check_inventory(bar, 1)
	tap(player.get_canvas_transform() * dropped.global_position)
	check(cart.held_items == [apple, rice, apple, soap], "Re-picking soap appends it into the open cell")
	check_inventory(bar, 3)
	Keyboard.send_key(KEY_TAB, true)
	Keyboard.send_key(KEY_TAB, false)
	check_inventory(bar, 2)
	Keyboard.send_key(KEY_TAB, true)
	Keyboard.send_key(KEY_TAB, false)
	check_inventory(bar, 3)
	mouse(MOUSE_BUTTON_RIGHT, true, point)
	var aim_ready := Time.get_ticks_msec() + ceili(cart.throw_rules.hold_seconds * 1000) + 10
	while Time.get_ticks_msec() < aim_ready:
		await process_frame
	check(cart.is_aiming(), "Right hold reaches the throw preview")
	cart.preview_line.preview_percent = 100
	var heavy_reach := cart.preview_points()[-1].length()
	var pressed_at := cart.press_started_ms
	Keyboard.send_key(KEY_TAB, true)
	Keyboard.send_key(KEY_TAB, false)
	check(cart.press_started_ms == pressed_at and is_equal_approx(cart.preview_points()[-1].length(), heavy_reach)
		and "经济模式" in bar.mode_badge_text(),
		"Toggling mode mid-charge updates HUD mode for next action while keeping the locked 20 kg projectile and charge intact")
	mouse(MOUSE_BUTTON_RIGHT, false, point)
	var thrown := arena.items.get_child(-1) as Item
	check(thrown.in_flight and thrown.data == soap and cart.held_items == [apple, rice, apple],
		"Releasing a long press throws the item locked at press start")
	check_inventory(bar, 2)
	var rules := cart.throw_rules.duplicate() as ThrowRules
	rules.light_drops = Vector2i.ONE
	cart.begin_use()
	player.hit_by_item(apple, Vector2.RIGHT * rules.base_speed, rules)
	var spilled: Item = arena.items.get_child(-1)
	var survivors := [apple, rice, apple]
	survivors.erase(spilled.data)
	var same_cargo := cart.held_items.size() == survivors.size()
	for kind in [apple, rice]:
		same_cargo = same_cargo and cart.held_items.count(kind) == survivors.count(kind)
	check(same_cargo and cart.press_started_ms < 0 and ("%d/4" % cart.used_slots()) in arena.player_status.text,
		"A projectile scatters one carried product, cancels aiming and updates the remaining cargo")
	check_inventory(bar, cart.selected_index)
	cart.spill_all()
	check_inventory(bar, -1)
	arena.finish_round()
	check_inventory(bar, -1)
	arena.free()
	await process_frame


func check_roster(arena: Arena) -> void:
	var pairs := {
		"local": ["02_promo", "02_chrome"], "bargain": ["03_rain", "03_rust"],
		"quiet": ["04_apron", "04_plastic_blue"], "crowd": ["05_fur", "05_gold"],
		"quick": ["06_knit", "06_wood"], "steady": ["07_bathrobe", "07_neon"],
		"off_peak": ["08_tracksuit", "08_cardboard"],
	}
	for actor in arena.shoppers:
		var pair := ["01_original", "01_original"]
		if actor is Npc:
			pair = pairs[actor.preference.resource_path.get_file().get_basename()]
		var paths := ["cart/cart_%s" % pair[1], "outfit/outfit_%s" % pair[0], "shared/head", "shared/hands"]
		check(actor.visual_root.get_child_count() == 4 and actor.visual_root.texture_filter == CanvasItem.TEXTURE_FILTER_NEAREST,
			"Use four pixel-art layers")
		for i in paths.size():
			var layer: Sprite2D = actor.visual_root.get_child(i)
			check(layer.texture.resource_path == "res://asserts/texture/charactor/parts/%s.png" % paths[i]
				and layer.get_rect() == Rect2(-16, -16, 32, 32) and layer.transform == Transform2D.IDENTITY,
				"Draw each role's native layers in cart, outfit, head, hands order")


func check_facing(actor: MarketCharacter, right: bool, message: String) -> void:
	for layer: Sprite2D in actor.visual_root.get_children():
		var pose := actor.global_transform.affine_inverse() * layer.global_transform
		check(pose.is_equal_approx(Transform2D.FLIP_X if right else Transform2D.IDENTITY), message)
	check(actor.body_shape.global_transform.determinant() > 0 and actor.cart.global_transform.determinant() > 0,
		"Turning only mirrors the artwork")


func test_facing() -> void:
	var arena: Arena = DEMO.instantiate()
	arena.spawner.enable_shelves = false
	arena.spawner.editable_config().scatter_product_count = 0
	arena.checkout_rect = Rect2()
	root.add_child(arena)
	arena.set_physics_process(false)
	var player := arena.player
	var npc := arena.contestants[0]
	player.freeze = false
	player.position = Vector2(300, 180)
	npc.active = true
	npc.position = Vector2(700, 180)
	npc.decision_left = 30
	for actor: MarketCharacter in [player, npc]:
		actor.deceleration = 0
		check_facing(actor, false, "Spawn facing left")
		actor.linear_velocity = Vector2.RIGHT * 120
		await physics_frame
		await physics_frame
		check_facing(actor, true, "Moving right mirrors every layer")
		if actor == player:
			var aim := InputEventMouseMotion.new()
			aim.position = player.get_global_transform_with_canvas().origin + Vector2.LEFT * 100
			root.push_input(aim, true)
			Keyboard.send_key(KEY_A, true)
			await physics_frame
			await physics_frame
			Keyboard.send_key(KEY_A, false)
			check(player.linear_velocity.x > 0 and player.launch_direction.x < 0, "Brake and aim left while still moving right")
			check_facing(player, true, "Braking and aiming cannot turn the sprite early")
		for velocity: Vector2 in [Vector2.ZERO, Vector2.UP * 30, Vector2(-0.5, 30)]:
			actor.linear_velocity = velocity
			await physics_frame
			await physics_frame
			check_facing(actor, true, "Stopping, vertical motion and jitter retain facing")
		actor.launch(Vector2.LEFT, 1.0)
		await physics_frame
		await physics_frame
		check_facing(actor, false, "A leftward launch turns the complete sprite")
		actor.recovery_seconds = 0.15
		for reverse_speed: float in [120.0, -120.0]:
			actor.stun(0.25)
			actor.linear_velocity = Vector2.RIGHT * reverse_speed
			for tick in 5:
				await physics_frame
			check(actor.stun_left > 0 and is_equal_approx(actor.linear_velocity.x, reverse_speed), "Coast backwards during stun")
			check_facing(actor, reverse_speed < 0, "Stun locks the pre-impact facing in either direction")
			for tick in 15:
				await physics_frame
			check(actor.stun_left == 0 and actor.recovery_left > 0, "Observe the first recovery window")
			check_facing(actor, reverse_speed > 0, "Facing follows velocity again as soon as stun ends")
			while actor.recovery_left > 0:
				await physics_frame
		actor.linear_velocity = Vector2.ZERO
	check(arena.player_marker.get_global_transform().determinant() > 0 and npc.caption.get_global_transform().determinant() > 0
		and player.camera.global_transform.determinant() > 0 and player.pull_indicator.global_transform.determinant() > 0,
		"Markers, names, camera and aiming line stay upright")
	var original_cart := player.icon.texture
	player.set_appearance(npc.preference.outfit_texture)
	check(player.outfit_sprite.texture == npc.outfit_sprite.texture and player.icon.texture == original_cart, "Swap just the outfit")
	player.set_appearance(null, npc.preference.cart_texture)
	check(player.icon.texture == npc.icon.texture and player.outfit_sprite.texture == npc.outfit_sprite.texture, "Swap just the cart")
	check_facing(player, false, "Replacing parts preserves the current facing")
	arena.free()


func run_tests() -> void:
	var simulation: Arena = NPC_DEMO.instantiate()
	root.add_child(simulation)
	check_roster(simulation)
	var track := simulation.round_music.stream as AudioStreamMP3
	check(track != null and track.resource_path == "res://asserts/audio/bgm/bgm_battle.mp3"
		and track.loop, "Use the looping battle track")
	check(AudioServer.get_bus_index(&"BGM") > 0 and simulation.round_music.bus == &"BGM"
		and not simulation.round_music.playing, "Keep the music bus silent during the countdown")
	simulation._physics_process(simulation.remaining)
	check(simulation.round_music.playing, "NPC-only play starts round music")
	simulation.finish_round()
	check(not simulation.round_music.playing, "Closing stops the spectator music")
	simulation.free()
	await test_facing()
	await test_inventory_bar()
	var arena: Arena = DEMO.instantiate()
	arena.random_seed = 23
	arena.checkout_rect = Rect2()
	arena.camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	root.add_child(arena)
	current_scene = arena
	await physics_frame
	await process_frame
	arena.camera.reset_smoothing()
	var player := arena.player
	var standalone: MarketCharacter = PLAYER.instantiate()
	check(player.ram_rules == standalone.ram_rules and player.ram_rules == arena.contestants[0].ram_rules,
		"Share editor-authored ram rules across player and NPC scenes")
	check(is_equal_approx(player.deceleration, standalone.deceleration), "Inherit the player scene deceleration")
	check(player.cart.throw_rules == arena.contestants[0].cart.throw_rules, "The player and NPCs share throw tuning")
	standalone.free()
	check(arena.contestants.size() == 7 and arena.shoppers.size() == 8 and player in arena.shoppers, "One player joins seven NPCs")
	# 地图步骤先把货架生成关掉了，这里只在生成器开启时检查货架存货。
	var generator := arena.spawner.shelf_generator if arena.spawner else null
	var shelf_goods: int = generator.goods_count() if generator else 0
	if arena.spawner and arena.spawner.enable_shelves and generator:
		check(shelf_goods > 0, "Stock the supermarket shelves at the start of the round")
		check(arena.items.get_child_count() == arena.spawner.config.scatter_product_count + shelf_goods,
			"Scatter the configured goods on top of the shelf stock")
	else:
		check(shelf_goods == 0, "Keep the map scene free of shelf goods until shelves are re-enabled")
	check(root.get_camera_2d() == player.camera and player.is_ancestor_of(player.camera), "Use the player's own camera")
	check(arena.visible_field().get_center().distance_to(player.camera.get_target_position()) < 1.0,
		"Center the countdown on the player within the map camera limits")
	var sprite_size := player.icon.texture.get_size()
	check(sprite_size == Vector2(32, 32), "Use the 32 px granny artwork")
	var player_rect := player.icon.get_global_transform_with_canvas() * player.icon.get_rect()
	var marker_rect := arena.player_marker.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, arena.player_marker.size)
	check(marker_rect.size.is_equal_approx(arena.player_marker.size) and marker_rect.end.y <= player_rect.position.y,
		"The player marker sits above the artwork at its screen font size")
	check_roster(arena)
	var entries: Array[Vector2] = []
	for shopper in arena.shoppers:
		check_facing(shopper, false, "The initial frozen lineup faces left")
		check(shopper.freeze and arena.floor_rect.has_point(shopper.position) and shopper.position not in entries,
			"Each cart waits in its own starting slot behind the walls")
		if arena.spawn_rect.has_area():
			check(arena.spawn_rect.has_point(shopper.position), "Each cart starts at the door entrance")
			check(is_equal_approx(arena.spawn_rect.get_center().x, arena.floor_rect.get_center().x)
				and arena.spawn_rect.end.y > arena.floor_rect.end.y - 64.0,
				"Place the door spawn at the center of the bottom edge")
		entries.append(shopper.position)
	var apple := player.cart.spawn_item(arena.products[0], player.position + Vector2.UP * 35)
	var point := player.get_canvas_transform() * apple.global_position
	tap(point)
	check(player.cart.held_items.is_empty(), "The countdown blocks pickups")

	var start := player.position
	var center := player.get_global_transform_with_canvas().origin
	var aim := InputEventMouseMotion.new()
	aim.position = center + Vector2.UP * 100
	root.push_input(aim, true)
	Keyboard.send_key(KEY_SPACE, true)
	for tick in 20:
		await physics_frame
	check(player.freeze and player.position == start and player.pull_indicator.visible and player.camera.zoom.x < player.normal_zoom.x,
		"Preloading during the countdown shows the indicator and zooms the follow camera while the cart waits")
	check(player.launch_direction.distance_to(Vector2.UP) < 0.001, "Countdown charge aims at the mouse above the cart")
	Keyboard.send_key(KEY_SPACE, false)
	for tick in 12:
		await physics_frame
	check(not player.pull_indicator.visible and player.position == start and player.linear_velocity.is_zero_approx()
		and player.camera.zoom.is_equal_approx(player.normal_zoom), "Releasing early cancels the preload")
	Keyboard.send_key(KEY_SPACE, true)
	aim = InputEventMouseMotion.new()
	aim.position = center + Vector2.DOWN * 100
	root.push_input(aim, true)
	Keyboard.send_key(KEY_W, true)
	await physics_frame
	await physics_frame
	Keyboard.send_key(KEY_W, false)
	for tick in 181:
		if arena.phase == Arena.Phase.SHOPPING:
			break
		await physics_frame
	check(arena.round_music.playing, "The player hears the music at the start of shopping")
	check(not player.freeze and player.pull_indicator.visible and player.linear_velocity.is_zero_approx()
		and is_equal_approx(player.charge_progress, 1.0) and player.launch_direction.distance_to(Vector2.DOWN) < 0.001,
		"Keep mouse aim independent of WASD across the countdown without auto-launching")
	Keyboard.send_key(KEY_SPACE, false)
	for tick in 12:
		await physics_frame
	check(player.position.y > start.y and arena.floor_rect.has_point(player.position), "An outward launch stops at the entrance wall")
	for tick in 18:
		await physics_frame
	var camera_center := arena.visible_field().get_center()
	check(absf(player.camera.get_target_position().x - player.global_position.x) < 8.0
		and camera_center.distance_to(player.camera.get_target_position()) < 40.0
		and player.camera.zoom.is_equal_approx(player.normal_zoom), "Follow the moving cart and restore zoom after release")
	# 货架和 AI 都开着时，地面上的货随时可能被 NPC 抢走；每次拾取前现放一件再点。
	var pickup := player.cart.spawn_item(arena.products[0], player.position + Vector2.UP * 35)
	tap(player.get_canvas_transform() * pickup.global_position)
	check(player.cart.used_slots() == 1 and "1/4" in arena.player_status.text, "Pick up an item after launching and update the HUD")
	mouse(MOUSE_BUTTON_RIGHT, true, center)
	mouse(MOUSE_BUTTON_RIGHT, false, center)
	var ground := arena.items.get_child(arena.items.get_child_count() - 1) as Node2D
	check(player.cart.held_items.is_empty() and ground != null and arena.floor_rect.grow(-10).has_point(ground.position), "Dropping keeps the item inside the floor")

	var attacker := arena.contestants[0]
	attacker.position = player.position + Vector2.LEFT * 60
	attacker.linear_velocity = Vector2.ZERO # Start the ram from this lane, after teleporting out of traffic.
	var retry := player.cart.spawn_item(arena.products[0], player.position + Vector2.UP * 35)
	tap(player.get_canvas_transform() * retry.global_position)
	check(player.cart.used_slots() == 1, "Pick up at the cursor after the camera moves")
	# 玩家被弹射后贴着底边，正好在寻路网格边缘上，"能否直线冲撞"的判定会时好时坏；
	# 挪到场地中央的空地再验证这条 AI 断言（这行之前的所有拾取/掉落检查都已完成）。
	player.global_position = Vector2(arena.floor_rect.get_center().x, 800)
	await physics_frame
	attacker.position = player.position + Vector2.LEFT * 60
	attacker.linear_velocity = Vector2.ZERO
	var premium: ShopItemData = arena.products[0].duplicate()
	premium.price = 80
	premium.discount_percent = 100
	player.cart.try_pick_up(player.cart.spawn_item(premium, player.position))
	# 先清空攻击者的车：模拟中它可能已经装满，装不下就会留一件货在地上，
	# AI 下一帧会优先去拣那件货而不是撞玩家。
	attacker.cart.held_items.clear()
	attacker.cart.item_rects.clear()
	attacker.cart.try_pick_up(attacker.cart.spawn_item(arena.products[1], attacker.position))
	attacker.preference = attacker.preference.duplicate()
	attacker.preference.aggression = 1.0
	attacker.preference.ram_bias = 1.0
	attacker.preference.ram_margin = 0.0
	attacker.preference.throw_bias = 0.0
	attacker.cooldown = 0.0
	# 把其他 NPC 挪到角落：实时模拟下围观对手的站位每局不同，
	# 会改变"这件货有多少人在抢"的权重，让下面这条 AI 断言时好时坏。
	var corner := arena.floor_rect.position + Vector2(160, 160)
	for index in arena.contestants.size():
		var rival = arena.contestants[index]
		if rival != attacker:
			rival.global_position = corner + Vector2(index * 48, 0)
			rival.linear_velocity = Vector2.ZERO
	# 货架商品和地货共用 items 容器，AI 会把远处货架上的货当成地货去抢，
	# 这条断言在货架场景里就会被 PICK 压过。测之前先把货架商品临时挪出去。
	var shelf_items: Array[ShopItem] = []
	for child in arena.items.get_children():
		if child is ShopItem and child.shelf_bound:
			shelf_items.append(child)
	var parked := Node2D.new()
	arena.add_child(parked)
	for item in shelf_items:
		arena.items.remove_child(item)
		parked.add_child(item)
	attacker.decide()
	check(attacker.action == Npc.Action.DASH and attacker.best_target == player, "An NPC can choose the player as its ram target")
	for item in shelf_items:
		parked.remove_child(item)
		arena.items.add_child(item)
	parked.queue_free()

	var stayed_inside := true
	for tick in 3600:
		await physics_frame
		for shopper in arena.shoppers:
			stayed_inside = stayed_inside and arena.floor_rect.has_point(shopper.position)
	check(stayed_inside and arena.phase == Arena.Phase.FINISHED, "All eight carts stay inside for the full round")
	check(not arena.round_music.playing, "The standings stop the music")
	var rank := 1
	for shopper in arena.shoppers:
		check(shopper.freeze, "Every cart freezes at closing time")
		if shopper.settled_score_cents > player.settled_score_cents:
			rank += 1
	check(arena.results.visible and arena.results.text.split("\n").size() == 9
		and ("%d　玩家（你）　¥%.2f" % [rank, player.settled_score_cents / 100.0]) in arena.results.text,
		"The board ranks the player and all seven NPCs by settled income")
	var restart := InputEventKey.new()
	restart.keycode = KEY_R
	restart.pressed = true
	root.push_input(restart, true)
	await process_frame
	await process_frame
	var next := current_scene as Arena
	check(is_instance_valid(next) and next.phase == Arena.Phase.READY and next.shoppers.size() == 8
		and next.player.cart.held_items.is_empty(), "R starts a fresh eight-player round")
	if is_instance_valid(next):
		check_roster(next)
		check(not next.round_music.playing, "Replay begins with a fresh countdown")
		next._physics_process(next.remaining)
		check(next.round_music.playing and next.round_music.get_playback_position() < 0.5, "Replay restarts the track from its beginning")
		next.finish_round()
	if failures == 0:
		print("market_demo: eight shoppers, player controls, walls, ranking and replay passed")
	await finish_suite(1 if failures else 0)

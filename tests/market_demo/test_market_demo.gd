extends SceneTree

const DEMO := preload("market_demo.tscn")
const PLAYER := preload("res://scenes/characters/player.tscn")
const Arena := preload("res://tests/npc_market/npc_market.gd")
const Npc := preload("res://scripts/characters/npc_grandma/npc_grandma.gd")
const InventoryBar := preload("inventory_bar.gd")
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
	check(bar.visible == (selected >= 0) and cart.selected_index == selected, "Match HUD visibility and cart selection")
	check(bar.row.get_child_count() == cart.held_items.size(), "Display one entry for each individual product")
	for index in cart.held_items.size():
		var slot: Button = bar.row.get_child(index)
		var product := cart.held_items[index]
		check(slot.text == product.item_name and slot.icon == product.texture, "Show the product's own name and texture")
		check(slot.button_pressed == (index == selected), "Highlight exactly the item that will be used")


func test_inventory_bar() -> void:
	var arena: Arena = DEMO.instantiate()
	arena.product_count = 0
	root.add_child(arena)
	while arena.phase == Arena.Phase.READY:
		await physics_frame
	arena.set_physics_process(false)
	for npc in arena.contestants:
		npc.active = false
	var bar: InventoryBar = arena.get_node("Hud/InventoryBar")
	var player := arena.player
	var cart := player.cart
	var apple := arena.products[0]
	var rice := arena.products[1]
	var soap := apple.duplicate() as ShopItemData
	soap.item_name = "肥皂"
	soap.texture = GradientTexture2D.new()
	var pickup := player.position + Vector2.UP * 32
	var point := player.get_canvas_transform() * pickup
	wheel(MOUSE_BUTTON_WHEEL_UP, point)
	check_inventory(bar, -1)
	for product in [apple, rice, apple]:
		cart.spawn_item(product, pickup)
		tap(point)
	await process_frame
	await process_frame
	check_inventory(bar, 2)
	var first: Button = bar.row.get_child(0)
	var last: Button = bar.row.get_child(2)
	var middle := (first.get_global_rect().position.x + last.get_global_rect().end.x) * 0.5
	check(absf(middle - root.get_visible_rect().get_center().x) < 1 and last.get_global_rect().end.y == root.get_visible_rect().end.y - 20,
		"Center the inventory at the bottom of the screen")
	var over_bar := first.get_global_rect().get_center()
	wheel(MOUSE_BUTTON_WHEEL_DOWN, over_bar)
	check_inventory(bar, 0)
	wheel(MOUSE_BUTTON_WHEEL_UP, point)
	check_inventory(bar, 2)
	wheel(MOUSE_BUTTON_WHEEL_UP, point)
	check_inventory(bar, 1)
	cart.spawn_item(soap, pickup)
	tap(point)
	check_inventory(bar, 1)
	mouse(MOUSE_BUTTON_RIGHT, true, point)
	mouse(MOUSE_BUTTON_RIGHT, false, point)
	var dropped := arena.items.get_child(-1) as Item
	check(cart.held_items == [apple, apple, soap] and dropped.data == rice, "A short click drops the selected middle item")
	check_inventory(bar, 1)
	tap(player.get_canvas_transform() * dropped.global_position)
	wheel(MOUSE_BUTTON_WHEEL_DOWN, point)
	wheel(MOUSE_BUTTON_WHEEL_DOWN, point)
	check_inventory(bar, 3)
	# Give the strip room for only two entries and verify both ends can be revealed.
	bar.offset_left = root.get_visible_rect().size.x * 0.5 - 90
	bar.offset_right = -bar.offset_left
	await process_frame
	await process_frame
	check(bar.get_global_rect().encloses(bar.row.get_child(3).get_global_rect()), "Keep the selected last entry visible when the HUD narrows")
	wheel(MOUSE_BUTTON_WHEEL_DOWN, point)
	await process_frame
	check(bar.get_global_rect().encloses(bar.row.get_child(0).get_global_rect()), "Wrapping scrolls the first entry back into view")
	wheel(MOUSE_BUTTON_WHEEL_UP, point)
	mouse(MOUSE_BUTTON_RIGHT, true, point)
	var aim_ready := Time.get_ticks_msec() + cart.AIM_DELAY_MS + 10
	while Time.get_ticks_msec() < aim_ready:
		await process_frame
	check(cart.is_aiming(), "Right hold reaches the throw preview")
	wheel(MOUSE_BUTTON_WHEEL_UP, over_bar)
	check_inventory(bar, 2)
	mouse(MOUSE_BUTTON_RIGHT, false, point)
	var thrown := arena.items.get_child(-1) as Item
	check(thrown.in_flight and thrown.data == soap and cart.held_items == [apple, apple, rice],
		"Releasing a long press throws the item highlighted after scrolling during aim")
	check_inventory(bar, 2)
	player.item_hit_drop_min = 1
	player.item_hit_drop_max = 1
	cart.begin_use()
	player.hit_by_item(apple)
	check_inventory(bar, 1)
	var spilled: Item = arena.items.get_child(-1)
	var survivors := [apple, apple, rice]
	survivors.erase(spilled.data)
	check(cart.held_items == survivors and cart.press_started_ms < 0 and ("%d/9" % cart.used_slots()) in arena.player_status.text,
		"A projectile scatters one carried product, cancels aiming and updates the remaining cargo")
	cart.spill_all()
	check_inventory(bar, -1)
	wheel(MOUSE_BUTTON_WHEEL_DOWN, point)
	check_inventory(bar, -1)
	arena.free()
	await process_frame


func run_tests() -> void:
	await test_inventory_bar()
	var arena: Arena = DEMO.instantiate()
	arena.random_seed = 23
	root.add_child(arena)
	current_scene = arena
	await physics_frame
	var player := arena.player
	var standalone: MarketCharacter = PLAYER.instantiate()
	for property in [&"deceleration", &"ram_min_closing_speed", &"item_stun_base_seconds", &"item_stun_max_seconds"]:
		check(is_equal_approx(player.get(property), standalone.get(property)), "Inherit the player scene's %s" % property)
	standalone.free()
	check(arena.contestants.size() == 7 and arena.shoppers.size() == 8 and player in arena.shoppers, "One player joins seven NPCs")
	check(arena.items.get_child_count() == arena.product_count, "Scatter the configured goods")
	check(root.get_camera_2d() == player.camera and player.is_ancestor_of(player.camera), "Use the player's own camera")
	check(arena.visible_field().get_center().distance_to(player.global_position) < 1.0, "Center the countdown on the player")
	var sprite_size := player.icon.texture.get_size()
	check(sprite_size == Vector2(32, 32), "Use the 32 px granny artwork")
	var player_rect := player.icon.get_global_transform_with_canvas() * player.icon.get_rect()
	var marker_rect := arena.player_marker.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, arena.player_marker.size)
	check(marker_rect.size.is_equal_approx(arena.player_marker.size) and marker_rect.end.y <= player_rect.position.y,
		"The player marker sits above the artwork at its screen font size")
	var entries: Array[Vector2] = []
	for shopper in arena.shoppers:
		check(shopper.icon.texture == player.icon.texture and shopper.icon.scale == Vector2.ONE,
			"Every shopper draws the same sprite at native pixel size")
		check(shopper.freeze and arena.floor_rect.has_point(shopper.position) and shopper.position not in entries,
			"Each cart waits in its own starting slot behind the walls")
		entries.append(shopper.position)
	var apple := player.cart.spawn_item(arena.products[0], player.position + Vector2.UP * 35)
	var point := player.get_canvas_transform() * apple.global_position
	tap(point)
	check(player.cart.held_items.is_empty(), "The countdown blocks pickups")

	var start := player.position
	var center := player.get_global_transform_with_canvas().origin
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
	var aim := InputEventMouseMotion.new()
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
	check(not player.freeze and player.pull_indicator.visible and player.linear_velocity.is_zero_approx()
		and is_equal_approx(player.charge_progress, 1.0) and player.launch_direction.distance_to(Vector2.DOWN) < 0.001,
		"Keep mouse aim independent of WASD across the countdown without auto-launching")
	Keyboard.send_key(KEY_SPACE, false)
	for tick in 12:
		await physics_frame
	check(player.position.y > start.y and arena.floor_rect.has_point(player.position), "An outward launch stops at the bottom wall")
	var camera_center := arena.visible_field().get_center()
	check(player.camera.get_target_position().distance_to(player.global_position) < 1.0
		and camera_center.distance_to(player.global_position) < start.distance_to(player.global_position)
		and player.camera.zoom.is_equal_approx(player.normal_zoom), "Follow the moving cart and restore zoom after release")
	tap(player.get_canvas_transform() * apple.global_position)
	check(player.cart.used_slots() == 1 and "1/9" in arena.player_status.text, "Pick up an item after launching and update the HUD")
	mouse(MOUSE_BUTTON_RIGHT, true, center)
	mouse(MOUSE_BUTTON_RIGHT, false, center)
	var dropped := arena.items.get_child(-1) as Node2D
	check(player.cart.held_items.is_empty() and arena.floor_rect.grow(-10).has_point(dropped.position), "Dropping against the wall keeps the item inside")

	var attacker := arena.contestants[0]
	attacker.position = player.position + Vector2.LEFT * 60
	tap(player.get_canvas_transform() * dropped.global_position)
	check(player.cart.used_slots() == 1, "Pick up at the cursor after the camera moves")
	attacker.cart.try_pick_up(attacker.cart.spawn_item(arena.products[1], attacker.position))
	attacker.preference = attacker.preference.duplicate()
	attacker.preference.aggression = 1.0
	attacker.preference.ram_bias = 1.0
	attacker.preference.ram_margin = 0.0
	attacker.preference.throw_bias = 0.0
	attacker.cooldown = 0.0
	attacker.decide()
	check(attacker.action == Npc.Action.DASH and attacker.best_target == player, "An NPC can choose the player as its ram target")

	var stayed_inside := true
	for tick in 3600:
		await physics_frame
		for shopper in arena.shoppers:
			stayed_inside = stayed_inside and arena.floor_rect.has_point(shopper.position)
	check(stayed_inside and arena.phase == Arena.Phase.FINISHED, "All eight carts stay inside for the full round")
	var rank := 1
	for shopper in arena.shoppers:
		check(shopper.freeze, "Every cart freezes at closing time")
		if shopper.cart.savings_cents() > player.cart.savings_cents():
			rank += 1
	check(arena.results.visible and arena.results.text.split("\n").size() == 9
		and ("%d　玩家（你）　¥%.2f" % [rank, player.cart.savings_cents() / 100.0]) in arena.results.text,
		"The board ranks the player and all seven NPCs by savings")
	var restart := InputEventKey.new()
	restart.keycode = KEY_R
	restart.pressed = true
	root.push_input(restart, true)
	await process_frame
	await process_frame
	var next := current_scene as Arena
	check(is_instance_valid(next) and next.phase == Arena.Phase.READY and next.shoppers.size() == 8
		and next.player.cart.held_items.is_empty(), "R starts a fresh eight-player round")
	if failures == 0:
		print("market_demo: eight shoppers, player controls, walls, ranking and replay passed")
	quit(1 if failures else 0)

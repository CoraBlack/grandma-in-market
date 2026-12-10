extends "res://tests/gameplay_test.gd"

const DEMO := preload("res://scenes/levels/market_demo.tscn")
const Arena := preload("res://scripts/levels/market_round.gd")
const Item := preload("res://scripts/items/shop_item/shop_item.gd")
const Interact := preload("res://scripts/characters/shop_interaction/shop_interaction.gd")
const Keyboard := preload("res://tests/keyboard_input.gd")
const PAD := 2

var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, description: String) -> void:
	if not ok:
		failures += 1
		push_error(description)


func axis(which: JoyAxis, value: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.device = PAD
	event.axis = which
	event.axis_value = value
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func tap(which: JoyButton) -> void:
	for down: bool in [true, false]:
		var event := InputEventJoypadButton.new()
		event.device = PAD
		event.button_index = which
		event.pressed = down
		Input.parse_input_event(event)
		Input.flush_buffered_events()


func ticks(count: int) -> void:
	for tick in count:
		await physics_frame


func run() -> void:
	var arena: Arena = DEMO.instantiate()
	arena.spawner.editable_config().scatter_product_count = 0
	arena.checkout_rect = Rect2()
	root.add_child(arena)
	current_scene = arena
	var player := arena.player
	var cart := player.cart
	await ticks(3)
	var entrance := player.position
	var apple := arena.products[0]
	var rice := arena.products[1]
	cart.spawn_item(apple, entrance + Vector2.LEFT * 36)
	tap(JOY_BUTTON_A)
	axis(JOY_AXIS_LEFT_X, -0.7)
	axis(JOY_AXIS_RIGHT_X, 1.0)
	axis(JOY_AXIS_TRIGGER_LEFT, 0.8)
	await ticks(8)
	check(cart.held_items.is_empty() and player.position == entrance and player.charging
		and player.launch_direction.is_equal_approx(Vector2.RIGHT), "Prepare with LT and right stick while driving and pickup are locked")
	axis(JOY_AXIS_TRIGGER_LEFT, 0.0)
	check(not player.charging and player.linear_velocity.is_zero_approx(), "Early trigger release cancels the preload")
	axis(JOY_AXIS_LEFT_X, 0.0)
	axis(JOY_AXIS_RIGHT_X, 0.0)
	axis(JOY_AXIS_TRIGGER_LEFT, 1.0)
	while arena.phase == Arena.Phase.READY:
		await physics_frame
	arena.set_physics_process(false)
	for npc in arena.contestants:
		npc.active = false
	axis(JOY_AXIS_TRIGGER_LEFT, 0.0)
	await ticks(1)
	check(player.linear_velocity.x > player.cruise_speed and absf(player.linear_velocity.y) < 0.01,
		"Release the precharged launch along the last right-stick heading after recentering")

	player.linear_velocity = Vector2.ZERO
	axis(JOY_AXIS_LEFT_Y, -0.1)
	await ticks(3)
	check(player.linear_velocity.is_zero_approx(), "Left-stick drift stays inside the mapped deadzone")
	axis(JOY_AXIS_LEFT_Y, -0.6)
	await ticks(5)
	var partial_speed := -player.linear_velocity.y
	player.linear_velocity = Vector2.ZERO
	axis(JOY_AXIS_LEFT_Y, -1)
	await ticks(5)
	check(partial_speed > 0 and -player.linear_velocity.y > partial_speed * 1.3, "Left-stick deflection controls throttle")
	axis(JOY_AXIS_LEFT_Y, 0)
	player.linear_velocity = Vector2.ZERO

	var too_large: ShopItemData = rice.duplicate()
	too_large.length = 10
	var origin := player.position
	var blocked := cart.spawn_item(too_large, origin + Vector2.LEFT * 23)
	var near := cart.spawn_item(rice, origin + Vector2.UP * 28)
	tap(JOY_BUTTON_A)
	check(near.is_queued_for_deletion() and not blocked.is_queued_for_deletion() and cart.held_items == [rice],
		"A picks the nearest eligible ground product and skips one that cannot fit")
	tap(JOY_BUTTON_A)
	check(cart.held_items == [rice, apple], "One A press takes one product")
	check(cart.selected_index == 1, "Cheapest mode highlights the cheapest tail product (apple)")
	tap(JOY_BUTTON_RIGHT_SHOULDER)
	check(cart.throw_mode == Interact.ThrowMode.HEAVIEST and cart.selected_index == 0,
		"LB switches to heaviest mode and highlights the heavier rice")
	tap(JOY_BUTTON_RIGHT_SHOULDER)
	check(cart.throw_mode == Interact.ThrowMode.CHEAPEST and cart.selected_index == 1,
		"LB toggles back to cheapest mode and restores apple highlight")
	tap(JOY_BUTTON_RIGHT_SHOULDER)
	axis(JOY_AXIS_TRIGGER_RIGHT, 0.85)
	axis(JOY_AXIS_TRIGGER_RIGHT, 0.0)
	var dropped := arena.items.get_child(-1) as Item
	check(dropped.data == rice and not dropped.in_flight and cart.held_items == [apple], "A short RT press drops the mode-selected product")
	tap(JOY_BUTTON_A)
	tap(JOY_BUTTON_RIGHT_SHOULDER)
	check(cart.throw_mode == Interact.ThrowMode.CHEAPEST and cart.selected_index == 0,
		"In cheapest mode, apple stays highlighted even after re-picking rice")
	axis(JOY_AXIS_TRIGGER_RIGHT, 1)
	axis(JOY_AXIS_RIGHT_Y, -1)
	var ready_at := Time.get_ticks_msec() + ceili(cart.throw_rules.hold_seconds * 1000) + 15
	while Time.get_ticks_msec() < ready_at:
		await process_frame
	check(cart.is_aiming() and cart.preview_line.get_point_count() > 0 and cart.aim_direction().is_equal_approx(Vector2.UP),
		"RT hold shows a trajectory steered with the right stick")
	axis(JOY_AXIS_RIGHT_Y, 0)
	tap(JOY_BUTTON_RIGHT_SHOULDER)
	check(cart.throw_mode == Interact.ThrowMode.HEAVIEST and cart.press_started_ms >= 0,
		"Pressing LB while charging updates next throw mode without breaking the locked projectile")
	axis(JOY_AXIS_TRIGGER_RIGHT, 0)
	var thrown := arena.items.get_child(-1) as Item
	check(thrown.in_flight and thrown.data == apple and thrown.flight_velocity.normalized().is_equal_approx(Vector2.UP)
		and cart.held_items == [rice], "RT releases the projectile that was locked at press start")

	var motion := InputEventMouseMotion.new()
	motion.position = player.get_global_transform_with_canvas().origin + Vector2.LEFT * 100
	root.push_input(motion, true)
	Keyboard.send_key(KEY_SPACE, true)
	axis(JOY_AXIS_RIGHT_Y, 0.08)
	axis(JOY_AXIS_TRIGGER_LEFT, 0.03)
	await ticks(2)
	check(player.charging and player.launch_direction.distance_to(Vector2.LEFT) < 0.02,
		"Stick drift and an idle trigger do not take aim or release a keyboard charge")
	axis(JOY_AXIS_RIGHT_Y, 1)
	Keyboard.send_key(KEY_SPACE, false)
	await ticks(1)
	check(player.linear_velocity.y > 0, "The latest intentional aim can switch back to the right stick before release")
	axis(JOY_AXIS_RIGHT_Y, 0)

	axis(JOY_AXIS_TRIGGER_LEFT, 1)
	axis(JOY_AXIS_TRIGGER_RIGHT, 1)
	Input.joy_connection_changed.emit(PAD, false)
	axis(JOY_AXIS_TRIGGER_LEFT, 0)
	axis(JOY_AXIS_TRIGGER_RIGHT, 0)
	check(not player.charging and cart.press_started_ms < 0 and cart.held_items == [rice], "Disconnect cancels pending controller actions")

	# Rebind pickup at runtime to exercise the action map independently of its defaults.
	var original := InputMap.action_get_events(&"pick_up")
	InputMap.action_erase_events(&"pick_up")
	var key := InputEventKey.new()
	key.physical_keycode = KEY_P
	InputMap.action_add_event(&"pick_up", key)
	cart.spawn_item(apple, player.position + Vector2.LEFT * 30)
	tap(JOY_BUTTON_A)
	check(cart.held_items.size() == 1, "Removing A from the map removes its gameplay effect")
	Keyboard.send_key(KEY_P, true)
	Keyboard.send_key(KEY_P, false)
	check(cart.held_items == [rice, apple], "A newly bound key uses the same pickup action")
	InputMap.action_erase_events(&"pick_up")
	for event in original:
		InputMap.action_add_event(&"pick_up", event)

	# Verify Q/LB mode switching and tail tie-breaking across multiple identical items.
	Keyboard.send_key(KEY_TAB, true)
	Keyboard.send_key(KEY_TAB, false)
	check(cart.throw_mode == Interact.ThrowMode.CHEAPEST and cart.selected_index == 1, "Q toggles back to cheapest mode")
	cart.spill_all()
	for i in 4:
		cart.try_pick_up(cart.spawn_item(apple, player.position))
	check(cart.selected_index == 3, "Ties in auto mode always select the tailmost (latest-picked) copy")
	axis(JOY_AXIS_TRIGGER_RIGHT, 1)
	axis(JOY_AXIS_TRIGGER_RIGHT, 0)
	check(cart.held_items.size() == 3 and cart.selected_index == 2, "After dropping tail copy, the new tail copy becomes next")

	# Use D-pad left/right to select cars and D-pad Down short/long press to cut trailers via InputActions.
	for old_item in arena.items.get_children():
		old_item.free()
	player.linear_velocity = Vector2.ZERO
	await ticks(1)
	var anchor := player.global_position
	var cart_scene := preload("res://scenes/items/market_cart.tscn")
	var sub_a := cart_scene.instantiate()
	var sub_b := cart_scene.instantiate()
	sub_a.position = arena.carts.to_local(anchor + Vector2(-32, -20))
	sub_b.position = arena.carts.to_local(anchor + Vector2(32, -20))
	arena.carts.add_child(sub_a)
	arena.carts.add_child(sub_b)
	tap(JOY_BUTTON_A)
	tap(JOY_BUTTON_A)
	await ticks(1)
	check(player.cart_train.sub_carts.size() == 2 and player.cart_train.selected_cart_index == 0,
		"Gamepad A attaches two sub-carts while Main cart remains selected by default")
	tap(JOY_BUTTON_DPAD_RIGHT)
	check(player.cart_train.selected_cart_index == 1, "D-pad Right selects the 1st sub-cart")
	tap(JOY_BUTTON_DPAD_RIGHT)
	tap(JOY_BUTTON_DPAD_LEFT)
	check(player.cart_train.selected_cart_index == 1, "D-pad Left steps back to the 1st sub-cart")
	tap(JOY_BUTTON_DPAD_DOWN)
	check(player.cart_train.sub_carts.size() == 1 and player.cart_train.selected_cart_index == 1,
		"Short D-pad Down press cuts trailing sub-carts behind the selected cart (Rule 1)")
	var y_down := InputEventJoypadButton.new()
	y_down.device = PAD
	y_down.button_index = JOY_BUTTON_DPAD_DOWN
	y_down.pressed = true
	Input.parse_input_event(y_down)
	Input.flush_buffered_events()
	await ticks(ceili(player.cut_all_hold_seconds * Engine.physics_ticks_per_second) + 3)
	var y_up := InputEventJoypadButton.new()
	y_up.device = PAD
	y_up.button_index = JOY_BUTTON_DPAD_DOWN
	y_up.pressed = false
	Input.parse_input_event(y_up)
	Input.flush_buffered_events()
	check(player.cart_train.sub_carts.is_empty() and player.cart_train.selected_cart_index == 0,
		"Long D-pad Down hold detaches all remaining sub-carts (Rule 2) and falls back selection to Main cart")

	arena.finish_round()
	tap(JOY_BUTTON_START)
	await process_frame
	await process_frame
	check(current_scene != arena and current_scene is Arena and current_scene.phase == Arena.Phase.READY,
		"Start replays the finished round without a keyboard")
	if failures == 0:
		print("gamepad: driving, twin-stick aim, inventory, disconnect cancellation, remapping and replay passed")
	await finish_suite(1 if failures else 0)

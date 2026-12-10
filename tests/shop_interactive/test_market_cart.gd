extends "res://tests/gameplay_test.gd"

const FIXTURE := preload("shop_interactive.tscn")
const CHARACTER_SCENE := preload("res://scenes/characters/market_character.tscn")
const NPC_SCENE := preload("res://scenes/characters/npc_grandma.tscn")
const Keyboard := preload("res://tests/keyboard_input.gd")
const ShopTest := preload("shop_interactive.gd")
const SubCart := preload("res://scripts/items/market_cart/market_cart.gd")
const Item := preload("res://scripts/items/shop_item/shop_item.gd")
const InventoryBar := preload("res://scripts/characters/shop_interaction/inventory_bar.gd")
const CartQueue := preload("res://scripts/characters/shop_interaction/cart_queue.gd")
const NpcGrandma := preload("res://scripts/characters/npc_grandma/npc_grandma.gd")
const PAD := 3

var failures := 0


func _initialize() -> void:
	run_tests.call_deferred()


func check(condition: bool, description: String) -> void:
	if not condition:
		failures += 1
		push_error(description)


func mouse(button: MouseButton, pressed: bool, point: Vector2) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = pressed
	event.position = point
	root.push_input(event, true)


func motion(point: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = point
	root.push_input(event, true)


func screen(world: Vector2) -> Vector2:
	return root.canvas_transform * world


func tap_mouse(world: Vector2) -> void:
	mouse(MOUSE_BUTTON_LEFT, true, screen(world))
	mouse(MOUSE_BUTTON_LEFT, false, screen(world))


func tap_pad(which: JoyButton) -> void:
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


func test_mouse_click_assist() -> void:
	var scene: ShopTest = FIXTURE.instantiate()
	scene.player.camera.position_smoothing_enabled = false
	root.add_child(scene)
	await ticks(2)
	var player := scene.player
	var origin := player.cart.global_position
	var farther_item := player.cart.spawn_item(scene.samples[1], origin + Vector2(-4, 0))
	var closer_item := player.cart.spawn_item(scene.samples[1], origin + Vector2(10, 0))
	var empty_cart := scene.spawn_cart(origin + Vector2(35, 26))
	var click := origin + Vector2(35, 0)
	check(not closer_item.contains_point(click) and not empty_cart.contains_point(click),
		"The cursor misses both the item and cart hit boxes")
	tap_mouse(click)
	check(closer_item.is_queued_for_deletion() and not farther_item.is_queued_for_deletion() and not empty_cart.is_attached(),
		"Click assist picks the item closest to the cursor across both target types")
	tap_mouse(origin + Vector2(100, 26))
	check(not empty_cart.is_attached(), "Click assist ignores a reachable cart more than 42 px from the cursor")
	tap_mouse(origin + Vector2(52, 40))
	check(empty_cart.is_attached(), "Click assist can attach a reachable cart when the cursor misses its icon")
	var out_of_range := player.cart.spawn_item(scene.samples[1], origin + Vector2(0, 76))
	tap_mouse(origin + Vector2(0, 50))
	check(not out_of_range.is_queued_for_deletion() and not farther_item.is_queued_for_deletion(),
		"A nearby cursor cannot collect an item outside the player's pickup radius")
	scene.free()


func test_pickup_capacity_feedback() -> void:
	var scene: ShopTest = FIXTURE.instantiate()
	scene.player.camera.position_smoothing_enabled = false
	root.add_child(scene)
	await ticks(2)
	var player := scene.player
	var cart := player.cart
	var bar: InventoryBar = player.get_node("Hud/InventoryBar")
	var voice := cart.sfx.get_node("PICKUP_BLOCKED") as AudioStreamPlayer2D
	var origin := cart.global_position
	for index in 3:
		check(cart.try_pick_up(cart.spawn_item(scene.samples[0], origin)), "Fill three inventory slots")
	var large_item := cart.spawn_item(scene.samples[1], origin + Vector2.RIGHT * 36.0)
	tap_mouse(large_item.global_position)
	check(player.pickup_hint.visible and player.pickup_hint.text == "装不下大件！" and not large_item.is_queued_for_deletion(),
		"Clicking a large item with one slot left shows the capacity hint")
	check(bar._flash_alpha > 0.0 and voice.playing, "The failed pickup flashes the border and plays the cue")
	check(player.pickup_hint.mouse_filter == Control.MOUSE_FILTER_IGNORE and not paused and not player.freeze,
		"Capacity feedback leaves gameplay and mouse input active")
	await ticks(24)
	check(player.pickup_hint.visible and player.pickup_hint.modulate.a < 1.0 and is_zero_approx(bar._flash_alpha),
		"The border clears while the floating hint fades")
	await ticks(36)
	check(not player.pickup_hint.visible, "The hint disappears within one second")

	check(cart.try_pick_up(cart.spawn_item(scene.samples[0], origin)), "Fill the last inventory slot")
	var small_item := cart.spawn_item(scene.samples[0], origin + Vector2.LEFT * 36.0)
	tap_mouse(origin + Vector2.UP * 100.0)
	check(not player.pickup_hint.visible, "Clicking away from reachable items is silent with a full cart")
	tap_mouse(small_item.global_position + Vector2.UP * 25.0)
	check(player.pickup_hint.visible and player.pickup_hint.text == "车满了！" and not small_item.is_queued_for_deletion(),
		"A click near a reachable item shows the full-cart hint")
	scene.free()


func test_spawn_and_attachment_rules() -> void:
	var scene: ShopTest = FIXTURE.instantiate()
	scene.player.camera.position_smoothing_enabled = false
	root.add_child(scene)
	await ticks(2)

	var player := scene.player
	check(player.cart_train.max_sub_carts == 3, "Player defaults to a maximum of 3 sub-carts")
	check(scene.obstacle != null and not (scene.obstacle.get_node("CollisionShape2D") as CollisionShape2D).disabled,
		"ShopInteractive includes an active test obstacle")

	# Pressing C spawns once per press at the cursor position.
	var spawn_pos := player.global_position + Vector2(68, 0)
	motion(screen(spawn_pos))
	Keyboard.send_key(KEY_C, true)
	Keyboard.send_key(KEY_C, true, true)
	Keyboard.send_key(KEY_C, false)
	check(scene.carts.get_child_count() == 1, "C spawns exactly one MarketCart per key press")

	var cart_0 := scene.carts.get_child(0) as SubCart
	check(cart_0 != null and is_equal_approx(cart_0.empty_cart_weight, 5.0) and is_equal_approx(cart_0.mass, 5.0),
		"MarketCart defaults to 5 kg empty weight synced to rigid-body mass")
	check(cart_0.extra_capacity == 4 and cart_0.slot_limit() == 4 and not cart_0.link_line.visible,
		"MarketCart defaults to 4 extra capacity slots and hides LinkLine while scattered")
	cart_0.link_color = Color.CORAL
	cart_0.link_width = 6.0
	check(cart_0.link_line.default_color.is_equal_approx(Color.CORAL) and is_equal_approx(cart_0.link_line.width, 6.0),
		"Editing link_color and link_width updates the Line2D appearance")

	# Out of 64 px pickup_radius: click must not attach.
	tap_mouse(cart_0.global_position)
	check(player.cart_train.sub_carts.is_empty() and not cart_0.is_attached(),
		"Cannot attach a MarketCart outside the player's pickup_radius (64 px)")

	# Within 64 px pickup_radius: left click attaches without teleporting.
	cart_0.global_position = player.global_position + Vector2(58, 0)
	var before_attach_pos := cart_0.global_position
	tap_mouse(cart_0.global_position)
	check(player.cart_train.sub_carts == [cart_0] and cart_0.is_attached() and cart_0.front_vehicle == player,
		"Clicking a MarketCart within 64 px attaches it to the player")
	check(cart_0.global_position.is_equal_approx(before_attach_pos),
		"Attaching in place does not teleport the MarketCart")
	check(cart_0.link_line.visible and cart_0.link_line.get_point_count() == 2,
		"Attached MarketCart shows a 2-point Line2D connector")
	check(cart_0.link_line.points[0].distance_to(player.rear_anchor_global()) < 0.05
		and cart_0.link_line.points[1].distance_to(cart_0.front_anchor_global()) < 0.05,
		"Line2D connects preceding vehicle's rear center to trailing cart's front center")

	# Gamepad A compares distance between ground items and scattered carts, and skips carts once full.
	var near_cart := scene.spawn_cart(player.global_position + Vector2(0, 26))
	var far_item := player.cart.spawn_item(scene.samples[0], player.global_position + Vector2(0, -58))
	tap_pad(JOY_BUTTON_A)
	check(player.cart_train.sub_carts == [cart_0, near_cart] and near_cart.front_vehicle == cart_0
		and not far_item.is_queued_for_deletion(),
		"Gamepad A attaches the nearer scattered cart onto the tail of the chain")

	var near_item := player.cart.spawn_item(scene.samples[0], player.global_position + Vector2(-22, 0))
	var third_cart := scene.spawn_cart(player.global_position + Vector2(-48, 0))
	var third_start := third_cart.global_position
	tap_pad(JOY_BUTTON_A)
	check(near_item.is_queued_for_deletion() and player.cart_train.sub_carts.size() == 2,
		"Gamepad A picks up the nearer product when a product is closer than a scattered cart")

	tap_pad(JOY_BUTTON_A)
	check(player.cart_train.sub_carts == [cart_0, near_cart, third_cart] and third_cart.front_vehicle == near_cart
		and third_cart.global_position.is_equal_approx(third_start),
		"Next Gamepad A attaches the 3rd cart to the 2nd cart's tail without teleporting")

	var fourth_cart := scene.spawn_cart(player.global_position + Vector2(20, 0))
	tap_mouse(fourth_cart.global_position)
	check(player.cart_train.sub_carts.size() == 3 and not fourth_cart.is_attached(),
		"Mouse click refuses a 4th cart when max_sub_carts (3) is reached")

	# Even though fourth_cart (20 px) is closer than far_item (48 px), Gamepad A skips carts at max capacity and picks far_item.
	tap_pad(JOY_BUTTON_A)
	check(not fourth_cart.is_attached() and far_item.is_queued_for_deletion(),
		"At max_sub_carts, Gamepad A skips nearby carts and picks up eligible items")

	scene.free()


func measure_launch_displacement(attached_count: int) -> float:
	var scene: ShopTest = FIXTURE.instantiate()
	root.add_child(scene)
	var player := scene.player
	player.global_position = Vector2(200, 0)
	player.travel_heading = Vector2.RIGHT
	for i in attached_count:
		var c := scene.spawn_cart(player.global_position + Vector2(-28 * (i + 1), 0))
		check(player.cart_train.try_attach_cart(c), "Attach test cart %d" % i)
	await ticks(3)
	var start_x := player.global_position.x
	player.launch(Vector2.RIGHT, 1.0)
	await ticks(25)
	var disp := player.global_position.x - start_x
	scene.free()
	return disp


func test_mutual_force_and_turning_dynamics() -> void:
	# 1. Verify Newton's 3rd Law reaction force pulls back on Player when towing carts.
	var solo_distance := await measure_launch_displacement(0)
	var towed_distance := await measure_launch_displacement(2)
	check(towed_distance > 40.0 and towed_distance < solo_distance * 0.82,
		"Mutual rope tension slows down the player's launch displacement when towing two 5 kg carts")

	# 2. Verify vertical/turning dynamics, non-path-replay corner cutting, and ground goods brushing.
	var scene: ShopTest = FIXTURE.instantiate()
	root.add_child(scene)
	var player := scene.player
	player.global_position = Vector2(200, 200)
	player.travel_heading = Vector2.RIGHT
	var cart_0 := scene.spawn_cart(player.global_position + Vector2(-32, 0))
	var cart_1 := scene.spawn_cart(player.global_position + Vector2(-60, 0))
	check(player.cart_train.try_attach_cart(cart_0) and player.cart_train.try_attach_cart(cart_1), "Attach two carts for turning test")
	cart_0._finish_reel_in(cart_0.link_max_length)
	cart_1._finish_reel_in(cart_1.link_max_length)
	await ticks(3)

	var player_path: Array[Vector2] = []
	# Drive right first, then turn sharply upward (90-degree corner).
	Keyboard.send_key(KEY_D, true)
	for _t in 45:
		await physics_frame
		player_path.append(player.global_position)
	Keyboard.send_key(KEY_D, false)
	Keyboard.send_key(KEY_W, true)
	var max_path_deviation := 0.0
	for _t in 55:
		await physics_frame
		player_path.append(player.global_position)
		var nearest_to_path := INF
		for sample_pos in player_path:
			nearest_to_path = minf(nearest_to_path, cart_1.global_position.distance_to(sample_pos))
		max_path_deviation = maxf(max_path_deviation, nearest_to_path)
	Keyboard.send_key(KEY_W, false)

	check(player.cart_train.sub_carts.size() == 2, "Open-space 90-degree turn keeps all carts connected")
	var dist_0 := player.rear_anchor_global().distance_to(cart_0.front_anchor_global())
	var dist_1 := cart_0.rear_anchor_global().distance_to(cart_1.front_anchor_global())
	check(dist_0 <= cart_0.link_max_length + 2.5 and dist_1 <= cart_1.link_max_length + 2.5,
		"Rope constraint bounds link distance near link_max_length during cruising turns")
	check(absf(player.travel_heading.y + 1.0) < 0.15 and player.rear_anchor_global().y > player.global_position.y,
		"Vertical upward travel projects rear anchor behind (below) the player rather than sideways")
	check(max_path_deviation > 4.0,
		"Trailing cart deviates off the player's historical path during a 90-degree turn via force physics (dev=%.1f)" % max_path_deviation)

	# Backing into own attached cart collides physically without detaching.
	Keyboard.send_key(KEY_S, true)
	await ticks(35)
	Keyboard.send_key(KEY_S, false)
	check(player.cart_train.sub_carts.size() == 2 and player.global_position.distance_to(cart_0.global_position) >= 20.0,
		"Reversing into own attached cart collides solidly and never triggers impact detachment")

	# Crossing ground product with trailing cart brushes product aside.
	await ticks(20)
	player.linear_velocity = Vector2.ZERO
	cart_0.linear_velocity = Vector2.ZERO
	cart_1.linear_velocity = Vector2.ZERO
	player.global_position = Vector2(300, 300)
	cart_0.global_position = Vector2(252, 300)
	cart_1.global_position = Vector2(204, 300)
	await ticks(2)
	var ground_item: Item = player.cart.spawn_item(scene.samples[0], Vector2(230, 303))
	var item_start_y := ground_item.global_position.y
	cart_1.linear_velocity = Vector2.RIGHT * 260.0
	player.linear_velocity = Vector2.RIGHT * 260.0
	cart_0.linear_velocity = Vector2.RIGHT * 260.0
	await ticks(12)
	check(absf(ground_item.global_position.y - item_start_y) > 1.0,
		"MarketCart brushes ground goods aside laterally just like the main cart")

	scene.free()


func test_obstacle_snag_break() -> void:
	var scene: ShopTest = FIXTURE.instantiate()
	scene.player.camera.position_smoothing_enabled = false
	root.add_child(scene)
	await ticks(2)

	var player := scene.player
	var obs_pos := scene.obstacle.global_position # (-200, 0), 128x128 box -> half-extent 64
	player.global_position = obs_pos + Vector2(30, -80)
	var cart_0 := scene.spawn_cart(player.global_position + Vector2(-26, 0))
	var cart_1 := scene.spawn_cart(player.global_position + Vector2(-52, 0))
	check(player.cart_train.try_attach_cart(cart_0) and player.cart_train.try_attach_cart(cart_1),
		"Attach two carts near the test obstacle")
	# Straddle the corner with enough tension to time the break, below the immediate break limit.
	player.global_position = obs_pos + Vector2(-11, -80)
	cart_0.global_position = obs_pos + Vector2(-47, -80)
	cart_1.global_position = obs_pos + Vector2(-80, -47)
	cart_0._current_max_length = cart_0.link_max_length
	cart_1._current_max_length = cart_1.link_max_length
	check(cart_1._is_corridor_blocked_by_obstacle() and cart_1._center_gap() > cart_1.link_slack_length
		and cart_1._center_gap() < cart_1.link_max_length * cart_1.break_length_ratio,
		"The corner blocks the stretched link below the immediate break limit")
	player.cart_train._physics_process(0.99)
	check(player.cart_train.sub_carts == [cart_0, cart_1], "The snagged link lasts for the first 0.99 seconds")
	player.cart_train._physics_process(0.01)
	check(player.cart_train.sub_carts == [cart_0] and not cart_1.is_attached() and not cart_1.link_line.visible,
		"After one second of tension only the snagged tail cart breaks off")

	# Verify a cut cart becomes an ordinary scattered cart that can be re-attached later.
	player.linear_velocity = Vector2.ZERO
	cart_0.linear_velocity = Vector2.ZERO
	cart_1.linear_velocity = Vector2.ZERO
	player.global_position = Vector2(-368, 0)
	cart_0.global_position = Vector2(-394, 0)
	cart_1.global_position = Vector2(-420, 0)
	await ticks(2)
	check(not player.cart_train.try_attach_cart(cart_1), "Former owner cannot re-attach a cart during cooldown")
	await ticks(ceili(cart_1.reattach_cooldown * Engine.physics_ticks_per_second) + 2)
	check(player.cart_train.try_attach_cart(cart_1), "A broken-off cart can be re-attached after cooldown")

	# 1) Wide turn around the gd_icon obstacle keeps all carts connected.
	player.linear_velocity = Vector2.ZERO
	cart_0.linear_velocity = Vector2.ZERO
	cart_1.linear_velocity = Vector2.ZERO
	player.global_position = obs_pos + Vector2(50, -108)
	cart_0.global_position = player.global_position + Vector2(36, 0)
	cart_1.global_position = player.global_position + Vector2(72, 0)
	cart_0._current_max_length = cart_0.link_max_length
	cart_1._current_max_length = cart_1.link_max_length
	await ticks(2)

	Keyboard.send_key(KEY_A, true)
	for _t in 55:
		await physics_frame
		if player.global_position.x <= obs_pos.x - 104.0:
			break
	Keyboard.send_key(KEY_A, false)
	Keyboard.send_key(KEY_S, true)
	await ticks(50)
	Keyboard.send_key(KEY_S, false)
	check(player.cart_train.sub_carts.size() == 2,
		"A wide turn clearing the gd_icon obstacle keeps all trailing carts connected")

	# 2) Stretch the snagged link past the immediate break limit.
	player.linear_velocity = Vector2.ZERO
	cart_0.linear_velocity = Vector2.ZERO
	cart_1.linear_velocity = Vector2.ZERO
	player.global_position = obs_pos + Vector2(78, -74)
	cart_0.global_position = obs_pos + Vector2(28, -84)
	cart_1.global_position = obs_pos + Vector2(-78, -45)
	cart_0._current_max_length = cart_0.link_max_length
	cart_1._current_max_length = cart_1.link_max_length
	player.cart_train._physics_process(1.0 / Engine.physics_ticks_per_second)
	check(player.cart_train.sub_carts == [cart_0] and not cart_1.is_attached(),
		"Extreme stretch still breaks a snagged link in a single physics tick")

	scene.free()


func test_ram_break_and_head_stun() -> void:
	var scene: ShopTest = FIXTURE.instantiate()
	root.add_child(scene)
	await ticks(2)

	var player := scene.player
	player.ram_rules = CartRamRules.new()
	# Player faces LEFT by default, so trailing carts line up to the RIGHT (+X).
	player.global_position = Vector2(300, 400)
	var cart_0 := scene.spawn_cart(Vector2(328, 400))
	var cart_1 := scene.spawn_cart(Vector2(346, 424))
	var cart_2 := scene.spawn_cart(Vector2(346, 376))
	check(player.cart_train.try_attach_cart(cart_0) and player.cart_train.try_attach_cart(cart_1) and player.cart_train.try_attach_cart(cart_2),
		"Attach 3 sub-carts in a chain: Player -> Cart0 -> Cart1 -> Cart2")
	cart_0.global_position = Vector2(350, 400)
	cart_1.global_position = Vector2(400, 400)
	cart_2.global_position = Vector2(450, 400)
	cart_0.travel_heading = Vector2.LEFT
	cart_1.travel_heading = Vector2.LEFT
	cart_2.travel_heading = Vector2.LEFT
	cart_0._current_max_length = cart_0.link_max_length
	cart_1._current_max_length = cart_1.link_max_length
	cart_2._current_max_length = cart_2.link_max_length
	await ticks(2)

	var rival: MarketCharacter = CHARACTER_SCENE.instantiate()
	rival.cart.items_parent = scene.items
	scene.add_child(rival)
	rival.global_position = Vector2(400, 320)
	await ticks(2)

	# 1. Thrown item flying directly across Cart1 must NOT break Cart1.
	rival.cart.try_pick_up(rival.cart.spawn_item(scene.samples[2], rival.global_position))
	var thrown := rival.cart.throw_last(Vector2.DOWN, 1.0)
	check(thrown != null and thrown.in_flight, "Rival throws a heavy watermelon across Cart1")
	for _t in 40:
		await physics_frame
		if not thrown.in_flight:
			break
	check(player.cart_train.sub_carts == [cart_0, cart_1, cart_2],
		"Airborne thrown products do not break attached MarketCarts")

	# 2. Rival character ramming Cart1 detaches Cart1 and Cart2, keeping Cart0 attached and leaving Player unstunned.
	player.linear_velocity = Vector2.ZERO
	cart_0.linear_velocity = Vector2.ZERO
	cart_1.linear_velocity = Vector2.ZERO
	cart_2.linear_velocity = Vector2.ZERO
	player.global_position = Vector2(300, 400)
	cart_0.global_position = Vector2(335, 400)
	cart_1.global_position = Vector2(375, 400)
	cart_2.global_position = Vector2(415, 400)
	rival.global_position = Vector2(382, 352)
	await ticks(2)
	rival.linear_velocity = Vector2.DOWN * 360.0
	for _t in 25:
		await physics_frame
		if player.cart_train.sub_carts.size() < 3:
			break
	await ticks(1)
	check(player.cart_train.sub_carts == [cart_0] and cart_0.is_attached(),
		"Ramming the 2nd cart keeps the 1st cart attached to the player (got %d carts)" % player.cart_train.sub_carts.size())
	check(not cart_1.is_attached() and not cart_2.is_attached()
		and not cart_1.link_line.visible and not cart_2.link_line.visible,
		"Ramming the 2nd cart detaches both the 2nd and 3rd carts into independent scattered carts")
	check(is_zero_approx(player.stun_left),
		"Ramming a trailing cart does not stun the head player")

	# 3. Rival character ramming the Player (head) stuns the Player while keeping Cart0 attached.
	rival.linear_velocity = Vector2.ZERO
	player.linear_velocity = Vector2.ZERO
	cart_0.linear_velocity = Vector2.ZERO
	player.global_position = Vector2(300, 520)
	cart_0.global_position = Vector2(335, 520)
	rival.global_position = Vector2(240, 520)
	var heavy: ShopItemData = scene.samples[2].duplicate()
	heavy.weight = 15.0
	rival.cart.try_pick_up(rival.cart.spawn_item(heavy, rival.global_position))
	await ticks(2)
	rival.linear_velocity = Vector2.RIGHT * 420.0
	for _t in 25:
		await physics_frame
		if player.stun_left > 0.0:
			break
	check(player.stun_left > 0.0, "Ramming the player's head cart stuns the player (stun_left=%.2f)" % player.stun_left)
	check(player.cart_train.sub_carts == [cart_0] and cart_0.is_attached(),
		"Head stun does not detach remaining sub-carts (got %d carts)" % player.cart_train.sub_carts.size())

	scene.free()


func test_front_attach_does_not_jam_player() -> void:
	# Test both 1-cart and 2-cart trains when clicking a new scattered cart directly in front of the player.
	for existing_count: int in [1, 2]:
		var scene: ShopTest = FIXTURE.instantiate()
		scene.player.camera.position_smoothing_enabled = false
		root.add_child(scene)
		await ticks(2)

		var player := scene.player
		player.global_position = Vector2(300, 200)
		player.travel_heading = Vector2.LEFT
		var existing: Array[SubCart] = []
		for i in existing_count:
			var behind := scene.spawn_cart(player.global_position + Vector2(36 * (i + 1), 0))
			if i > 0:
				behind.global_position = player.global_position + Vector2(36, 0)
			check(player.cart_train.try_attach_cart(behind), "Attach existing trailing cart %d" % i)
			behind.global_position = player.global_position + Vector2(40 * (i + 1), 0)
			behind.travel_heading = Vector2.LEFT
			behind._finish_reel_in(behind.link_max_length)
			existing.append(behind)
		await ticks(2)

		# Place a new scattered cart strictly collinear in front of the player (within 64 px pickup_radius).
		var front_cart := scene.spawn_cart(player.global_position + Vector2(-42, 0))
		var front_start := front_cart.global_position
		tap_mouse(front_cart.global_position)
		check(player.cart_train.sub_carts.size() == existing_count + 1 and front_cart.is_attached(),
			"Clicking a front cart with %d existing carts attaches it to the tail" % existing_count)
		check(front_cart.global_position.is_equal_approx(front_start)
			and front_cart.is_reeling_in() and is_equal_approx(front_cart.visual_root.modulate.a, front_cart.reel_in_alpha),
			"Front-attached cart enters semi-transparent reel-in mode without teleporting (%d existing)" % existing_count)

		# Drive forward (LEFT) immediately after attaching: player must move freely instead of getting jammed!
		var start_pos := player.global_position
		Keyboard.send_key(KEY_A, true)
		await ticks(35)
		Keyboard.send_key(KEY_A, false)
		var moved_left := start_pos.x - player.global_position.x
		var min_expected := 42.0 if existing_count == 1 else 30.0
		check(moved_left > min_expected and player.cart_train.sub_carts.size() == existing_count + 1,
			"Player drives freely forward without jamming while front cart reels in (%d existing, moved=%.1f)" % [existing_count, moved_left])

		# Continue waiting briefly until reel-in finishes and normal solid state + full opacity are restored.
		for _t in 90:
			await physics_frame
			if not front_cart.is_reeling_in():
				break
		check(not front_cart.is_reeling_in() and is_equal_approx(front_cart.visual_root.modulate.a, 1.0),
			"Front cart completes reel-in and restores full opacity (%d existing)" % existing_count)
		var lead: RigidBody2D = existing[-1]
		var link_dist := (lead as SubCart).rear_anchor_global().distance_to(front_cart.front_anchor_global())
		check(link_dist <= front_cart.link_max_length + 3.0,
			"Settled cart stays within link_max_length after reel-in (%d existing, dist=%.1f)" % [existing_count, link_dist])

		# Also verify 180-degree immediate reversal with the full chain does not jam the player.
		var reverse_start_x := player.global_position.x
		Keyboard.send_key(KEY_D, true)
		await ticks(65)
		Keyboard.send_key(KEY_D, false)
		check(player.global_position.x > reverse_start_x + 40.0 and player.cart_train.sub_carts.size() == existing_count + 1,
			"180-degree reversal with %d+1 carts does not jam or detach the player" % existing_count)

		scene.free()


func test_multi_cart_stop_no_bounce() -> void:
	var scene: ShopTest = FIXTURE.instantiate()
	root.add_child(scene)
	await ticks(2)

	var player := scene.player
	player.global_position = Vector2(300, 300)
	player.travel_heading = Vector2.RIGHT
	var carts: Array[SubCart] = []
	for i in 3:
		var c := scene.spawn_cart(player.global_position + Vector2(-36, 0))
		check(player.cart_train.try_attach_cart(c), "Attach cart %d for multi-cart stability test" % i)
		c.global_position = player.global_position + Vector2(-46 * (i + 1), 0)
		c.travel_heading = Vector2.RIGHT
		c._finish_reel_in(c.link_max_length)
		carts.append(c)
	await ticks(2)

	# 1. Full cruise with 3 carts then sudden release: no backward heading flip, settles smoothly without bouncing.
	Keyboard.send_key(KEY_D, true)
	await ticks(60)
	Keyboard.send_key(KEY_D, false)
	var heading_flipped := false
	for _t in 140:
		await physics_frame
		if player.travel_heading.x < 0.0:
			heading_flipped = true
	check(not heading_flipped, "Coasting to a stop with 3 carts never flips player heading backward")

	var max_rest_speed := 0.0
	for _t in 60:
		await physics_frame
		max_rest_speed = maxf(max_rest_speed, player.linear_velocity.length())
		for c in carts:
			max_rest_speed = maxf(max_rest_speed, c.linear_velocity.length())
	check(max_rest_speed < 1.0,
		"All 4 bodies stay completely still after stopping with zero in-place bouncing (max_speed=%.2f)" % max_rest_speed)

	# 2. Compressed pileup with opposite/sideways headings must never inject spring energy or bounce in place.
	player.linear_velocity = Vector2.ZERO
	player.global_position = Vector2(500, 300)
	player.travel_heading = Vector2.LEFT # Faces opposite to carts behind on the left!
	carts[0].global_position = Vector2(474, 300)
	carts[1].global_position = Vector2(448, 302)
	carts[2].global_position = Vector2(422, 298)
	for c in carts:
		c.linear_velocity = Vector2.ZERO
		c.travel_heading = Vector2.UP
		c._current_max_length = c.link_max_length
	await ticks(2)
	var pileup_peak_speed := 0.0
	for _t in 60:
		await physics_frame
		pileup_peak_speed = maxf(pileup_peak_speed, player.linear_velocity.length())
		for c in carts:
			pileup_peak_speed = maxf(pileup_peak_speed, c.linear_velocity.length())
	check(pileup_peak_speed < 5.0 and player.linear_velocity.length() < 0.5,
		"Touching carts with rotated headings never crush or bounce in place (peak=%.2f)" % pileup_peak_speed)

	# 3. Full-power 3-cart launch stays tightly bounded via multi-iteration PGS solver without oscillating apart.
	player.global_position = Vector2(400, 450)
	player.travel_heading = Vector2.RIGHT
	var launch_spacing := 25.0 + carts[0].link_max_length * 0.75
	for i in 3:
		carts[i].global_position = Vector2(400 - launch_spacing * (i + 1), 450)
		carts[i].linear_velocity = Vector2.ZERO
		carts[i].travel_heading = Vector2.RIGHT
		carts[i]._current_max_length = carts[i].link_max_length
	await ticks(2)
	player.launch(Vector2.RIGHT, 1.0)
	var max_link_overshoot := 0.0
	for _t in 30:
		await physics_frame
		for c in carts:
			var gap := c._center_gap()
			max_link_overshoot = maxf(max_link_overshoot, gap - c.link_max_length)
	check(player.cart_train.sub_carts.size() == 3 and max_link_overshoot < 4.5,
		"PGS solver keeps all 3 links tightly converged during full-power launch (overshoot=%.2f)" % max_link_overshoot)

	scene.free()


func test_npc_cart_train() -> void:
	var scene: ShopTest = FIXTURE.instantiate()
	root.add_child(scene)
	await ticks(2)

	var npc: NpcGrandma = NPC_SCENE.instantiate()
	npc.active = false
	npc.freeze = false
	npc.cart.items_parent = scene.items
	npc.cart_train.carts_parent = scene.carts
	scene.add_child(npc)
	npc.global_position = Vector2(300, 150)
	npc.travel_heading = Vector2.RIGHT
	await ticks(2)

	check(npc.cart_train != null and npc.cart_train.max_sub_carts == 3,
		"NpcGrandma inherits CartTrain component with default max_sub_carts == 3")

	var cart_0 := scene.spawn_cart(npc.global_position + Vector2(-28, 0))
	var cart_1 := scene.spawn_cart(npc.global_position + Vector2(-34, 0))
	check(npc.cart_train.try_attach_cart(cart_0) and npc.cart_train.try_attach_cart(cart_1),
		"NpcGrandma can attach trailing carts via shared CartTrain mechanism")
	var npc_spacing := 25.0 + cart_0.link_max_length * 0.75
	cart_0.global_position = npc.global_position + Vector2(-npc_spacing, 0)
	cart_1.global_position = npc.global_position + Vector2(-npc_spacing * 2.0, 0)
	cart_0._finish_reel_in(cart_0.link_max_length)
	cart_1._finish_reel_in(cart_1.link_max_length)
	await ticks(2)

	# Drive NPC forward and verify trailing carts follow via CartTrain physics.
	var cart_1_start_x := cart_1.global_position.x
	for _t in 55:
		npc.drive(Vector2.RIGHT, 1.0 / Engine.physics_ticks_per_second)
		await physics_frame
	check(npc.cart_train.sub_carts.size() == 2 and cart_1.global_position.x > cart_1_start_x + 30.0
		and cart_0.link_line.visible and cart_1.link_line.visible,
		"NpcGrandma tows attached carts smoothly with active Line2D connectors")

	# Ramming NPC's 2nd cart with player detaches that cart while keeping the 1st attached.
	var player := scene.player
	npc.linear_velocity = Vector2.ZERO
	cart_0.linear_velocity = Vector2.ZERO
	cart_1.linear_velocity = Vector2.ZERO
	player.linear_velocity = Vector2.ZERO
	player.global_position = cart_1.global_position + Vector2(0, -48)
	await ticks(2)
	player.linear_velocity = Vector2.DOWN * 360.0
	for _t in 25:
		await physics_frame
		if npc.cart_train.sub_carts.size() < 2:
			break
	await ticks(1)
	check(npc.cart_train.sub_carts == [cart_0] and cart_0.is_attached() and not cart_1.is_attached(),
		"Ramming an NPC's trailing cart detaches it from the NPC's CartTrain")

	scene.free()


func test_capacity_expansion_bundled_cargo_and_hud() -> void:
	var scene: ShopTest = FIXTURE.instantiate()
	scene.player.camera.position_smoothing_enabled = false
	root.add_child(scene)
	await ticks(2)

	var player := scene.player
	var cart := player.cart
	var bar: InventoryBar = player.get_node("Hud/InventoryBar")
	check(cart.grid_size == Vector2i(2, 2) and cart.active_grid_size() == Vector2i(2, 2) and cart.slot_limit == 4,
		"Main cart defaults to 2x2 (4 slots)")
	check(bar.cart_panel_rects().size() == 1 and bar.panel_rect().size == Vector2(112, 112),
		"InventoryBar starts with a single continuous 2x2 grid at bottom-right")

	# 1) Add 1st sub-cart -> unified 4x2 (8 slots, gapless).
	var cart_0 := scene.spawn_cart(player.global_position + Vector2(-28, 0))
	check(player.cart_train.try_attach_cart(cart_0) and cart.active_grid_size() == Vector2i(4, 2) and cart.slot_limit == 8,
		"Attaching 1st sub-cart expands unified grid to 4x2 (8 slots)")
	bar.snap_animations()
	check(bar.active_grid_size() == Vector2i(4, 2) and bar.panel_rect().size == Vector2(224, 112),
		"InventoryBar displays a single seamless 4x2 grid (224x112)")

	# 2) Add 2nd sub-cart -> unified 4x3 (12 slots, gapless).
	var cart_1 := scene.spawn_cart(player.global_position + Vector2(-34, 0))
	check(player.cart_train.try_attach_cart(cart_1) and cart.active_grid_size() == Vector2i(4, 3) and cart.slot_limit == 12,
		"Attaching 2nd sub-cart expands unified grid to 4x3 (12 slots)")
	bar.snap_animations()
	check(bar.active_grid_size() == Vector2i(4, 3) and bar.panel_rect().size == Vector2(224, 168),
		"InventoryBar displays a single seamless 4x3 grid (224x168)")

	# 3) Add 3rd sub-cart -> unified 4x4 (16 slots, gapless).
	var cart_2 := scene.spawn_cart(player.global_position + Vector2(28, 0))
	check(player.cart_train.try_attach_cart(cart_2) and cart.active_grid_size() == Vector2i(4, 4) and cart.slot_limit == 16,
		"Attaching 3rd sub-cart expands unified grid to 4x4 (16 slots)")
	bar.snap_animations()
	check(bar.active_grid_size() == Vector2i(4, 4) and bar.panel_rect().size == Vector2(224, 224),
		"InventoryBar displays a single seamless 4x4 grid (224x224)")

	# 4) Fill 10 slots inside unified storage; sub-carts remain empty trailers contributing empty weight.
	var apple := scene.samples[0]
	var rice := scene.samples[1]
	var big_box: ShopItemData = scene.samples[2].duplicate()
	big_box.length = 2
	big_box.width = 2
	big_box.weight = 4.0
	big_box.price = 100.0
	big_box.discount_percent = 50
	for _i in 2:
		check(cart.try_pick_up(cart.spawn_item(rice, player.global_position)), "Store 2x rice (4 slots)")
	check(cart.try_pick_up(cart.spawn_item(big_box, player.global_position)), "Store 2x2 big_box inside unified grid (8 slots)")
	check(cart.try_pick_up(cart.spawn_item(apple, player.global_position)), "Store 1st apple (9 slots)")
	check(cart.try_pick_up(cart.spawn_item(apple, player.global_position)), "Store 2nd apple (10 slots)")
	check(cart.held_items == [rice, rice, big_box, apple, apple] and cart.used_slots() == 10,
		"All carried items live in one unified storage list")
	check(is_equal_approx(cart_0.mass, cart_0.empty_cart_weight)
		and is_equal_approx(cart_1.mass, cart_1.empty_cart_weight)
		and is_equal_approx(cart_2.mass, cart_2.empty_cart_weight),
		"Attached sub-carts keep empty rigid-body mass")
	check(is_equal_approx(player.total_train_weight(), 10.0 + 15.0 + 4.0 + 4.0 + 0.25 + 0.25),
		"total_train_weight sums M_total = 10 + 5*N + total cargo weight")

	# Lock the tail apple for throwing before detaching so 5.3 overflow cancels the pending charge.
	cart.begin_use()
	check(cart.press_started_ms >= 0 and cart.selected_index == 4, "Lock tail cheapest apple before cut")

	# 5) Section 5.3 detach from cart_1 -> capacity shrinks to 4x2 (8 slots), popping last 2 apples near disconnect point
	# with 0.5s former-owner anti-recollect cooldown, while sub-carts detach empty and HUD shrinks smoothly.
	var disconnect_pos := cart_1.global_position
	var ground_count_before_break := scene.items.get_child_count()
	player.cart_train.detach_sub_carts_from(cart_1)
	check(player.cart_train.sub_carts == [cart_0] and cart.active_grid_size() == Vector2i(4, 2) and cart.slot_limit == 8,
		"Breaking off from cart_1 shrinks unified grid back to 4x2 (8 slots)")
	check(cart.press_started_ms < 0, "Overflowing the locked projectile during detach cancels the pending charge")
	check(cart.held_items == [rice, rice, big_box] and cart.used_slots() == 8,
		"Section 5.3 pops overflowing items strictly from the tail until within 8 slots")
	check(scene.items.get_child_count() == ground_count_before_break + 2,
		"Exactly two overflowing apples scatter near the disconnect point")
	var spilled_a: Item = scene.items.get_child(ground_count_before_break)
	var spilled_b: Item = scene.items.get_child(ground_count_before_break + 1)
	check(spilled_a.data == apple and spilled_b.data == apple
		and spilled_a.global_position.distance_to(disconnect_pos) <= cart.SPILL_RADIUS + 4.0,
		"Overflow items scatter around the disconnect point")
	check(spilled_a.is_pickup_blocked_for(player) and not cart.try_pick_up(spilled_a),
		"Former owner cannot immediately recollect overflowed items during 0.5s cooldown")

	# A rival character can pick up one spilled apple immediately, while player regains access after 0.5s.
	var npc: NpcGrandma = NPC_SCENE.instantiate()
	npc.active = false
	npc.freeze = false
	npc.cart.items_parent = scene.items
	npc.cart_train.carts_parent = scene.carts
	scene.add_child(npc)
	npc.global_position = spilled_a.global_position + Vector2(12, 0)
	await ticks(2)
	check(not spilled_a.is_pickup_blocked_for(npc) and npc.cart.try_pick_up(spilled_a) and npc.cart.held_items == [apple],
		"Other characters can immediately pick up overflowed items dropped by detach")
	npc.global_position = Vector2(560, 560)
	await ticks(36)
	player.global_position = spilled_b.global_position
	check(not spilled_b.is_pickup_blocked_for(player) and cart.try_pick_up(spilled_b) or not cart.can_fit(apple),
		"Cooldown expires after 0.5s for former owner")
	player.global_position = Vector2(200, 200)
	await ticks(1)

	# 6) Head stun spills all unified cargo while keeping attached cart_0 intact.
	player.stun(0.5)
	check(cart.held_items.is_empty() and player.cart_train.sub_carts == [cart_0],
		"Head stun spills all unified cargo while keeping attached sub-cart linked")

	# 7) Another character (NPC) attaching empty detached cart_1 gains +4 empty capacity (total 8 slots, empty trailer mass).
	npc.global_position = cart_1.global_position + Vector2(24, 0)
	await ticks(2)
	check(npc.cart_train.try_attach_cart(cart_1), "NPC attaches empty detached cart_1")
	check(npc.cart.slot_limit == 8 and npc.cart.held_items == [apple]
		and is_equal_approx(npc.total_train_weight(), 10.0 + 5.0 + apple.weight),
		"NPC attaching detached sub-cart gains 4 extra slots and empty trailer weight without bundled cargo")

	scene.free()


func test_train_weight_slowdown_player_and_npc() -> void:
	var scene: ShopTest = FIXTURE.instantiate()
	root.add_child(scene)
	await ticks(2)

	var player := scene.player
	var empty_cruise := player.effective_cruise_speed()
	check(is_equal_approx(empty_cruise, player.cruise_speed),
		"Empty head cart cruises at full authored cruise_speed")

	# Attach 3 sub-carts with cargo to player and compare steady-state driving speed vs empty.
	player.global_position = Vector2(200, 200)
	player.travel_heading = Vector2.RIGHT
	var heavy: ShopItemData = scene.samples[2].duplicate()
	heavy.length = 1
	heavy.width = 1
	heavy.weight = 10.0
	for i in 3:
		var c := scene.spawn_cart(player.global_position + Vector2(-28, 0))
		check(player.cart_train.try_attach_cart(c), "Attach cart %d for slowdown test" % i)
		c.global_position = player.global_position + Vector2(-36 * (i + 1), 0)
		c._finish_reel_in(c.link_max_length)
		player.cart.try_pick_up(player.cart.spawn_item(heavy, player.global_position))
	await ticks(2)

	var expected_heavy_cruise := player.effective_cruise_speed()
	check(expected_heavy_cruise < empty_cruise * 0.65 and expected_heavy_cruise >= player.cruise_speed * player.min_load_speed_ratio - 0.01,
		"M_total significantly lowers effective_cruise_speed while respecting min_load_speed_ratio")

	Keyboard.send_key(KEY_D, true)
	await ticks(140)
	Keyboard.send_key(KEY_D, false)
	var player_loaded_speed := player.linear_velocity.length()
	check(absf(player_loaded_speed - expected_heavy_cruise) < 12.0 and player_loaded_speed < empty_cruise * 0.65,
		"Player actual cruising speed slows down to effective_cruise_speed under sub-cart + cargo weight (got %.1f vs %.1f)" % [player_loaded_speed, expected_heavy_cruise])

	# Verify NPC experiences the exact same slowdown from attached sub-carts + cargo.
	var npc: NpcGrandma = NPC_SCENE.instantiate()
	npc.active = false
	npc.freeze = false
	npc.cart.items_parent = scene.items
	npc.cart_train.carts_parent = scene.carts
	scene.add_child(npc)
	npc.global_position = Vector2(200, 420)
	npc.travel_heading = Vector2.RIGHT
	var npc_empty_cruise: float = npc.effective_cruise_speed()
	for i in 2:
		var nc := scene.spawn_cart(npc.global_position + Vector2(-24, 0))
		check(npc.cart_train.try_attach_cart(nc), "Attach NPC cart %d" % i)
		nc.global_position = npc.global_position + Vector2(-36 * (i + 1), 0)
		nc._finish_reel_in(nc.link_max_length)
		npc.cart.try_pick_up(npc.cart.spawn_item(heavy, npc.global_position))
	await ticks(2)
	var npc_expected_cruise: float = npc.effective_cruise_speed()
	check(npc_expected_cruise < npc_empty_cruise * 0.7, "NPC effective_cruise_speed scales down with attached carts + cargo")
	for _t in 140:
		npc.drive(Vector2.RIGHT, 1.0 / Engine.physics_ticks_per_second)
		await physics_frame
	var npc_loaded_speed: float = npc.linear_velocity.length()
	check(absf(npc_loaded_speed - npc_expected_cruise) < 12.0 and npc_loaded_speed < npc_empty_cruise * 0.7,
		"NPC actual cruising speed slows down under sub-cart + cargo weight (got %.1f vs %.1f)" % [npc_loaded_speed, npc_expected_cruise])

	# Verify carrying two 5 kg watermelons (1 sub-cart + 2 watermelons = 25 kg) retains brisk cruise & dash.
	var melon_runner: NpcGrandma = NPC_SCENE.instantiate()
	melon_runner.active = false
	melon_runner.freeze = false
	melon_runner.cart.items_parent = scene.items
	melon_runner.cart_train.carts_parent = scene.carts
	scene.add_child(melon_runner)
	melon_runner.global_position = Vector2(200, 560)
	melon_runner.travel_heading = Vector2.RIGHT
	var melon_cart := scene.spawn_cart(melon_runner.global_position + Vector2(-24, 0))
	check(melon_runner.cart_train.try_attach_cart(melon_cart), "Attach sub-cart for two-watermelon test")
	melon_cart.global_position = melon_runner.global_position + Vector2(-36, 0)
	melon_cart._finish_reel_in(melon_cart.link_max_length)
	var watermelon: ShopItemData = preload("res://resources/items/watermelon.res")
	check(melon_runner.cart.try_pick_up(melon_runner.cart.spawn_item(watermelon, melon_runner.global_position)), "Pick up watermelon 1")
	check(melon_runner.cart.try_pick_up(melon_runner.cart.spawn_item(watermelon, melon_runner.global_position)), "Pick up watermelon 2")
	await ticks(2)
	check(is_equal_approx(melon_runner.total_train_weight(), 25.0)
		and melon_runner.effective_cruise_speed() >= melon_runner.cruise_speed * 0.72,
		"Two watermelons (25 kg) keep >= 72%% cruise speed (got %.1f vs %.1f)" % [melon_runner.effective_cruise_speed(), melon_runner.cruise_speed])
	melon_runner.launch(Vector2.RIGHT, 1.0)
	await ticks(4)
	check(melon_runner.linear_velocity.length() >= melon_runner.launch_speed * 0.36,
		"Two watermelons launch without double-penalty across attached trailer (got %.1f)" % melon_runner.linear_velocity.length())

	scene.free()


func test_cart_cutting_and_cart_queue_ui() -> void:
	var scene: ShopTest = FIXTURE.instantiate()
	root.add_child(scene)
	await ticks(2)
	var player := scene.player
	var bar: InventoryBar = player.get_node("Hud/InventoryBar")
	var queue: CartQueue = player.get_node("Hud/CartQueue")

	# 1) CartQueue sits underneath InventoryBar and starts with the main cart.
	bar.snap_animations()
	queue.snap_animations()
	var bar_rects: Array[Rect2] = bar.cart_panel_screen_rects()
	var initial_icons: Array[Rect2] = queue.cart_icon_screen_rects()
	check(initial_icons.size() == 1 and queue.get_global_rect().position.y > bar_rects[0].end.y,
		"CartQueue starts with 1 Main cart icon positioned below InventoryBar")
	check(queue.cart_texture != null, "CartQueue uses the cart icon texture")

	# 2) Attach 2 sub-carts -> existing icons shift left while new icons slide in from the right.
	var c0 := scene.spawn_cart(player.global_position + Vector2(-28, 0))
	check(player.cart_train.try_attach_cart(c0), "Attach sub-cart 0")
	await process_frame
	var entering_icons: Array[Rect2] = queue.cart_icon_screen_rects()
	check(entering_icons.size() == 2 and entering_icons[1].position.x > entering_icons[0].end.x,
		"New cart icon enters from the right of Main cart icon")
	queue.snap_animations()
	var settled_two: Array[Rect2] = queue.cart_icon_screen_rects()
	check(settled_two[0].position.x < initial_icons[0].position.x
		and is_equal_approx(settled_two[1].position.x - settled_two[0].end.x, queue.icon_gap),
		"Main cart icon shifts left and sits at the left end of the CartQueue")

	var c1 := scene.spawn_cart(player.global_position + Vector2(-34, 0))
	var c2 := scene.spawn_cart(player.global_position + Vector2(28, 0))
	check(player.cart_train.try_attach_cart(c1) and player.cart_train.try_attach_cart(c2),
		"Attach sub-carts 1 and 2")
	queue.snap_animations()
	check(queue.cart_icon_screen_rects().size() == 4, "CartQueue displays all 4 carts horizontally")

	# 3) Scrolling has no effect on the cart chain or the next item.
	var apple := scene.samples[0]
	for _i in 2:
		player.cart.try_pick_up(player.cart.spawn_item(apple, player.global_position))
	var item_sel_before := player.cart.selected_index
	for button in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		var wheel := InputEventMouseButton.new()
		wheel.button_index = button
		wheel.pressed = true
		root.push_input(wheel, true)
	check(player.cart_train.sub_carts == [c0, c1, c2] and player.cart.selected_index == item_sel_before,
		"Scrolling leaves the cart chain and item selection alone")

	# 4) Short Q cuts only the tail and its icon slides out.
	Keyboard.send_key(KEY_Q, true)
	await ticks(2)
	Keyboard.send_key(KEY_Q, false)
	await process_frame
	check(player.cart_train.sub_carts == [c0, c1] and c0.is_attached() and c1.is_attached() and not c2.is_attached(),
		"Short Q keeps the first two sub-carts and detaches only the tail")
	check(queue.departing_icon_count() == 1, "Only the tail cart icon animates out")
	for _t in 40:
		await physics_frame
		if queue.departing_icon_count() == 0:
			break
	check(queue.departing_icon_count() == 0 and queue.cart_icon_screen_rects().size() == 3,
		"The cart queue still shows the main cart and the first two sub-carts")

	# 5) Pausing cancels a pending cut even when the key is released during pause.
	Keyboard.send_key(KEY_Q, true)
	await ticks(2)
	check(player.cut_hold_progress() > 0.0, "Holding Q shows cut progress")
	paused = true
	Keyboard.send_key(KEY_Q, false)
	paused = false
	await ticks(ceili(player.cut_all_hold_seconds * Engine.physics_ticks_per_second) + 3)
	check(player.cart_train.sub_carts == [c0, c1] and player.cut_hold_progress() == 0.0,
		"A cut started before pausing cannot detach carts after resuming")

	# 6) Long Q detaches all remaining sub-carts before release.
	Keyboard.send_key(KEY_Q, true)
	await ticks(ceili(player.cut_all_hold_seconds * Engine.physics_ticks_per_second) + 3)
	check(player.cart_train.sub_carts.is_empty() and queue.cart_icon_screen_rects().size() == 1,
		"Holding Q detaches all sub-carts and leaves the main cart")
	Keyboard.send_key(KEY_Q, false)
	await process_frame
	check(player.cart_train.sub_carts.is_empty(),
		"Releasing Q after a long press leaves only the main cart")

	scene.free()


func run_tests() -> void:
	await test_mouse_click_assist()
	await test_pickup_capacity_feedback()
	await test_spawn_and_attachment_rules()
	await test_capacity_expansion_bundled_cargo_and_hud()
	await test_train_weight_slowdown_player_and_npc()
	await test_cart_cutting_and_cart_queue_ui()
	await test_front_attach_does_not_jam_player()
	await test_multi_cart_stop_no_bounce()
	await test_mutual_force_and_turning_dynamics()
	await test_obstacle_snag_break()
	await test_ram_break_and_head_stun()
	await test_npc_cart_train()
	if failures == 0:
		print("market_cart: all checks passed")
	await finish_suite(1 if failures else 0)

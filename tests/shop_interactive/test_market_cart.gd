extends "res://tests/gameplay_test.gd"

const FIXTURE := preload("shop_interactive.tscn")
const CHARACTER_SCENE := preload("res://scenes/characters/market_character.tscn")
const NPC_SCENE := preload("res://scenes/characters/npc_grandma.tscn")
const Keyboard := preload("res://tests/keyboard_input.gd")
const ShopTest := preload("shop_interactive.gd")
const SubCart := preload("res://scripts/items/market_cart/market_cart.gd")
const Item := preload("res://scripts/items/shop_item/shop_item.gd")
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
	check(cart_0.extra_capacity == 4 and not cart_0.link_line.visible,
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
	# Position player past the top-right of the obstacle, Cart0 clear above, and Cart1 snagged on the left side of the obstacle.
	player.global_position = obs_pos + Vector2(78, -74)
	cart_0.global_position = obs_pos + Vector2(28, -84)
	cart_1.global_position = obs_pos + Vector2(-78, -45)
	cart_0._current_max_length = cart_0.link_max_length
	cart_1._current_max_length = cart_1.link_max_length
	await ticks(2)

	Keyboard.send_key(KEY_D, true)
	Keyboard.send_key(KEY_S, true)
	for _t in 60:
		await physics_frame
		if player.cart_train.sub_carts.size() < 2:
			break
	Keyboard.send_key(KEY_D, false)
	Keyboard.send_key(KEY_S, false)

	check(player.cart_train.sub_carts == [cart_0] and cart_0.is_attached() and not cart_1.is_attached() and not cart_1.link_line.visible,
		"Snagging the 2nd cart behind the gd_icon obstacle breaks off only the snagged cart and keeps the 1st cart attached")

	# Verify a broken-off cart becomes an ordinary scattered cart that can be re-attached later.
	player.linear_velocity = Vector2.ZERO
	cart_0.linear_velocity = Vector2.ZERO
	cart_1.linear_velocity = Vector2.ZERO
	cart_1.global_position = Vector2(-340, 0)
	player.global_position = Vector2(-376, 0)
	cart_0.global_position = Vector2(-420, 0)
	await ticks(2)
	tap_mouse(cart_1.global_position)
	check(player.cart_train.sub_carts == [cart_0, cart_1] and cart_1.is_attached(),
		"A broken-off scattered cart can be picked up and re-attached again")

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

	# 2) Tight cornering / dash around the gd_icon obstacle snags and snaps trailing carts.
	player.linear_velocity = Vector2.ZERO
	cart_0.linear_velocity = Vector2.ZERO
	cart_1.linear_velocity = Vector2.ZERO
	player.global_position = obs_pos + Vector2(-45, -78)
	cart_0.global_position = obs_pos + Vector2(-5, -78)
	cart_1.global_position = obs_pos + Vector2(35, -78)
	cart_0._current_max_length = cart_0.link_max_length
	cart_1._current_max_length = cart_1.link_max_length
	await ticks(2)

	# Drive past the top-left corner (-64, -64) and launch sharply downward-right along the left face.
	Keyboard.send_key(KEY_A, true)
	for _t in 45:
		await physics_frame
		if player.global_position.x <= obs_pos.x - 78.0:
			break
	Keyboard.send_key(KEY_A, false)
	player.launch(Vector2(0.35, 1.0).normalized(), 1.0)
	Keyboard.send_key(KEY_S, true)
	for _t in 45:
		await physics_frame
		if player.cart_train.sub_carts.size() < 2:
			break
	Keyboard.send_key(KEY_S, false)
	check(player.cart_train.sub_carts.size() < 2,
		"Tight cornering around the gd_icon obstacle snags and snaps off trailing carts")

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

	var npc := NPC_SCENE.instantiate()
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


func run_tests() -> void:
	await test_spawn_and_attachment_rules()
	await test_front_attach_does_not_jam_player()
	await test_multi_cart_stop_no_bounce()
	await test_mutual_force_and_turning_dynamics()
	await test_obstacle_snag_break()
	await test_ram_break_and_head_stun()
	await test_npc_cart_train()
	if failures == 0:
		print("market_cart: all checks passed")
	await finish_suite(1 if failures else 0)

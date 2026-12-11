extends "res://tests/gameplay_test.gd"

const FIXTURE := preload("shop_interactive.tscn")
const MARKET_MAP := preload("res://scenes/map/market_map.tscn")
const Keyboard := preload("res://tests/keyboard_input.gd")
const ShopTest := preload("shop_interactive.gd")
const Item := preload("res://scripts/items/shop_item/shop_item.gd")
const ItemData := preload("res://scripts/items/shop_item/shop_item_data.gd")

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


func tap(world: Vector2) -> void:
	mouse(MOUSE_BUTTON_LEFT, true, screen(world))
	mouse(MOUSE_BUTTON_LEFT, false, screen(world))


func ticks(count: int) -> void:
	for tick in count:
		await physics_frame


func test_movement() -> void:
	var scene: ShopTest = FIXTURE.instantiate()
	# Use the same camera pose for injected cursor coordinates and screen-space checks.
	scene.player.camera.position_smoothing_enabled = false
	scene.player.camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	root.add_child(scene)
	var player := scene.player
	await ticks(2)

	motion(screen(player.position) + Vector2.RIGHT * 90)
	Keyboard.send_key(KEY_SPACE, true)
	await ticks(roundi(player.charge_seconds * Engine.physics_ticks_per_second * 0.5))
	var partial := player.charge_progress
	check(absf(partial - 0.5) < 0.04 and player.pull_indicator.visible, "Space charges proportionally to hold time")
	check(player.extra_pull_chevrons[0].is_visible_in_tree() and not player.extra_pull_chevrons[1].is_visible_in_tree(),
		"Half charge adds one chevron to the starting pair")
	check(player.camera.zoom.y < player.normal_zoom.y and player.cart.items_parent.get_child_count() == 0,
		"Charging zooms the camera and does not spawn a sample")
	Keyboard.send_key(KEY_SPACE, false)
	await ticks(1)
	var frame_drag := player.deceleration / Engine.physics_ticks_per_second
	check(player.linear_velocity.distance_to(Vector2.RIGHT * partial * player.launch_speed) <= frame_drag + 0.01
		and not player.pull_indicator.visible, "A partial charge launches toward the cursor without any drive input")

	player.linear_velocity = Vector2.ZERO
	Keyboard.send_key(KEY_D, true)
	await ticks(12)
	var empty_speed := player.linear_velocity.length()
	check(empty_speed > 0 and empty_speed < player.cruise_speed and is_zero_approx(player.linear_velocity.y),
		"Holding D accelerates the cart to the right")
	Keyboard.send_key(KEY_A, true)
	await ticks(2)
	var coasting := player.linear_velocity.length()
	await ticks(6)
	check(absf(coasting - player.linear_velocity.length() - 6 * frame_drag) < 0.1, "Opposite keys cancel and leave only rolling resistance")
	Keyboard.send_key(KEY_A, false)
	Keyboard.send_key(KEY_D, false)
	player.linear_velocity = Vector2.ZERO
	Keyboard.send_key(KEY_W, true)
	Keyboard.send_key(KEY_D, true)
	await ticks(12)
	check(is_equal_approx(player.linear_velocity.length(), empty_speed)
		and player.linear_velocity.normalized().is_equal_approx(Vector2(1, -1).normalized()),
		"Diagonal and cardinal drive apply the same thrust")
	Keyboard.send_key(KEY_W, false)
	Keyboard.send_key(KEY_D, false)
	player.linear_velocity = Vector2.ZERO

	var ballast: ItemData = scene.samples[0].duplicate()
	ballast.weight = player.cart.empty_cart_weight
	player.cart.try_pick_up(player.cart.spawn_item(ballast, player.position))
	Keyboard.send_key(KEY_D, true)
	await ticks(12)
	check(player.linear_velocity.x > 0 and player.linear_velocity.x < empty_speed * 0.65, "Loaded carts gain speed more slowly")
	player.cart.throw_last(Vector2.LEFT)
	await ticks(150)
	check(absf(player.linear_velocity.length() - player.cruise_speed) <= frame_drag + 0.1, "Long straight drive settles at cruise")

	Keyboard.send_key(KEY_SPACE, true)
	Keyboard.send_key(KEY_D, false)
	Keyboard.send_key(KEY_W, true)
	await ticks(5)
	check(player.linear_velocity.x > 0.7 * player.cruise_speed and player.linear_velocity.y < 0,
		"Driving upward while charging retains the old rightward velocity")
	await ticks(130)
	var aim := Vector2.DOWN * 72
	player.camera.force_update_scroll()
	motion(screen(player.position) + aim)
	player._process(0.0)
	check(player.launch_direction.distance_to(Vector2.DOWN) < 0.001 and player.linear_velocity.y < 0 and player.charge_progress == 1.0,
		"Turning mouse aim downward while driving upward preserves the full charge")
	var arrow_transform := player.pull_indicator.get_global_transform_with_canvas()
	var screen_offset := arrow_transform.origin - player.get_global_transform_with_canvas().origin
	check(screen_offset.distance_to(Vector2.DOWN * player.max_pull_length) < 0.02
		and player.camera.zoom.is_equal_approx(player.normal_zoom * player.pull_zoom), "Full charge caps the indicator and zoom")
	check(arrow_transform.get_scale().is_equal_approx(Vector2.ONE * 2.0)
		and arrow_transform.x.normalized().is_equal_approx(Vector2.DOWN)
		and player.pull_indicator.texture.resource_path.ends_with("/prop_charge_chevron.png"),
		"The textured chevrons point along the aim at a fixed screen scale")
	check(player.extra_pull_chevrons[0].is_visible_in_tree() and player.extra_pull_chevrons[1].is_visible_in_tree(),
		"Full charge displays four chevrons")
	motion(screen(player.position))
	check(player.launch_direction.distance_to(Vector2.DOWN) < 0.001, "A centered cursor keeps the last valid aim")
	motion(screen(player.position) + aim)

	var previous_world := player.pointer_world_position()
	await ticks(5)
	Keyboard.send_key(KEY_G, true)
	Keyboard.send_key(KEY_G, false)
	var probe := player.cart.items_parent.get_child(-1) as Item
	check(probe.global_position.is_equal_approx(player.pointer_world_position())
		and not previous_world.is_equal_approx(probe.global_position), "G spawns under a stationary cursor while driving")
	tap(probe.global_position)
	check(player.cart.held_items == [probe.data] and player.charging, "Click to pick up while driving and charging")
	var throw_pointer := screen(player.position) + Vector2.RIGHT * 120
	mouse(MOUSE_BUTTON_RIGHT, true, throw_pointer)
	var ready_at := Time.get_ticks_msec() + ceili(player.cart.throw_rules.hold_seconds * 1000) + 10
	while Time.get_ticks_msec() < ready_at:
		await process_frame
	var release_velocity := player.linear_velocity
	mouse(MOUSE_BUTTON_RIGHT, false, screen(player.position) + Vector2.RIGHT * 120)
	var thrown := player.cart.items_parent.get_child(-1) as Item
	check(thrown.in_flight and (thrown.flight_velocity - 0.35 * release_velocity).normalized().distance_to(Vector2.RIGHT) < 0.001
		and player.charging, "Throw toward the mouse while driving and charging")
	Keyboard.send_key(KEY_W, false)
	await ticks(2)
	var before_launch := player.linear_velocity
	var final_aim := Vector2(1, -1).normalized()
	motion(screen(player.position) + final_aim * 150)
	Keyboard.send_key(KEY_SPACE, false)
	await ticks(1)
	check(player.linear_velocity.distance_to(before_launch + final_aim * player.launch_speed) <= frame_drag + 0.1
		and player.linear_velocity.length() > player.cruise_speed, "Release uses even a last-moment mouse turn and can exceed cruise")
	var boosted := player.linear_velocity.length()
	Keyboard.send_key(KEY_W, true)
	await ticks(4)
	check(player.linear_velocity.length() < boosted and player.linear_velocity.length() > player.cruise_speed,
		"Overspeed decays gradually even while holding forward")
	Keyboard.send_key(KEY_W, false)
	Keyboard.send_key(KEY_S, true)
	await ticks(6)
	check(boosted - player.linear_velocity.length() > 10 * frame_drag, "Opposite thrust actively brakes an overspeed cart")
	await ticks(85)
	check(player.linear_velocity.y > 0, "Continued reverse input changes travel direction")
	Keyboard.send_key(KEY_S, false)
	Keyboard.send_key(KEY_SPACE, true)
	await ticks(8)
	player.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	var before_release := player.linear_velocity
	Keyboard.send_key(KEY_SPACE, false)
	check(not player.charging and player.linear_velocity == before_release, "Focus loss cancels the pending launch")
	await ticks(ceili(player.cruise_speed / frame_drag) + 5)
	check(player.linear_velocity.is_zero_approx() and player.camera.zoom.is_equal_approx(player.normal_zoom), "Coast to a stop and restore the camera")
	scene.free()


# Start every impact at the same speed and sample after the same number of
# physics steps, so that ordinary rolling resistance cancels out in comparisons.
func measure_impact(goods: ItemData, loaded: bool, oblique := false) -> Vector2:
	var scene: ShopTest = FIXTURE.instantiate()
	root.add_child(scene)
	var player := scene.player
	if loaded:
		var cargo: ItemData = scene.samples[0].duplicate()
		cargo.weight = scene.player.cart.empty_cart_weight
		check(scene.player.cart.try_pick_up(scene.player.cart.spawn_item(cargo, player.position)), "Load the test cart")
	await ticks(2)
	var direction := Vector2(1, 0.5).normalized() if oblique else Vector2.RIGHT
	var side := Vector2(-direction.y, direction.x)
	var start := player.global_position + direction * 50 + side * (8.0 if oblique else 0.0)
	var product: Item
	if goods:
		product = scene.player.cart.spawn_item(goods, start)
	player.linear_velocity = direction * 330.0
	await ticks(15)
	var displacement := 0.0
	if product:
		var offset := product.global_position - start
		displacement = absf(offset.dot(side))
		check(absf(offset.dot(direction)) < 1.0 and (player.global_position - start).dot(direction) > 0,
			"The cart passes through and the product moves sideways")
		if oblique:
			check(offset.dot(side) > 0, "A glancing cart brushes the product toward its original side")
	var result := Vector2(player.linear_velocity.length(), displacement)
	scene.free()
	return result


func test_cart_mass_and_impacts() -> void:
	var scene: ShopTest = FIXTURE.instantiate()
	root.add_child(scene)
	var player := scene.player
	var cart := scene.player.cart
	var ballast: ItemData = scene.samples[0].duplicate()
	ballast.weight = cart.empty_cart_weight
	await ticks(2)
	check(is_equal_approx(player.mass, 10.0), "Default empty cart weighs ten kilograms")
	player.launch(Vector2.RIGHT, 1.0)
	await ticks(1)
	var empty_speed := player.linear_velocity.x
	player.linear_velocity = Vector2.ZERO
	cart.try_pick_up(cart.spawn_item(ballast, player.global_position))
	check(is_equal_approx(player.mass, cart.empty_cart_weight + ballast.weight), "Pickup updates actual rigid-body mass")
	await ticks(2)
	player.launch(Vector2.RIGHT, 1.0)
	await ticks(1)
	var frame_loss := player.deceleration / Engine.physics_ticks_per_second
	check(absf(empty_speed - player.launch_speed) <= frame_loss + 0.01
		and absf(player.linear_velocity.x - player.launch_speed * 0.5) <= frame_loss + 0.01,
		"Doubling total cart mass halves the launch speed increment")
	cart.throw_last(Vector2.RIGHT)
	check(is_equal_approx(player.mass, cart.empty_cart_weight), "Throw immediately removes cargo mass")
	var light: ItemData = scene.samples[0].duplicate()
	var heavy: ItemData = scene.samples[1].duplicate()
	light.weight = 0.25
	heavy.weight = 2.0
	scene.free()
	var free_coast := await measure_impact(null, false)
	var apple := await measure_impact(light, false)
	var rice := await measure_impact(heavy, false)
	var loaded := await measure_impact(heavy, true)
	check(apple.y > rice.y and rice.y > 0, "A normal hit moves both products, the light one farther")
	check(free_coast.x > apple.x and apple.x > rice.x, "A heavier product removes more speed than light cargo or free coasting")
	check(loaded.x > rice.x, "At the same speed a loaded cart loses less speed crossing the same rice")
	await measure_impact(heavy, false, true)


func test_continuous_goods_drag() -> void:
	var scene: ShopTest = FIXTURE.instantiate()
	root.add_child(scene)
	var player := scene.player
	player.deceleration = 0.0
	var heavy: ItemData = scene.samples[1].duplicate()
	heavy.weight = 10.0
	# Pin a pile in place to measure resistance throughout a sustained overlap.
	for i in 4:
		player.cart.spawn_item(heavy, player.position).freeze = true
	await ticks(3)
	check(player.linear_velocity.is_zero_approx(), "Touching goods at rest does not propel the cart")
	player.linear_velocity = Vector2.RIGHT * 55.0
	await ticks(2)
	var before := player.linear_velocity.length()
	await ticks(6)
	var expected := before * exp(-player.max_goods_drag * 6.0 / Engine.physics_ticks_per_second)
	check(absf(player.linear_velocity.length() - expected) < 0.1, "Each tick of overlap applies the bounded combined drag")
	Keyboard.send_key(KEY_D, true)
	await ticks(50)
	Keyboard.send_key(KEY_D, false)
	await ticks(2)
	before = player.linear_velocity.length()
	await ticks(8)
	check(player.position.x > 60 and is_equal_approx(player.linear_velocity.length(), before),
		"Drive through a pinned pile and stop losing extra speed once clear")
	scene.free()


func test_pushable_map_props() -> void:
	for use_trailer in [false, true]:
		var scene: ShopTest = FIXTURE.instantiate()
		root.add_child(scene)
		var vehicle: RigidBody2D = scene.player
		scene.player.deceleration = 0.0
		if use_trailer:
			var trailer := scene.spawn_cart(Vector2(0, 128))
			trailer.deceleration = 0.0
			vehicle = trailer
		var start := vehicle.global_position
		var map := MARKET_MAP.instantiate()
		var prop := map.get_node("Decorations/BoxesNorthwest").duplicate() as RigidBody2D
		map.free()
		scene.add_child(prop)
		prop.global_position = start + Vector2(52, 4)
		var prop_start := prop.global_position
		await ticks(3)
		if not use_trailer:
			tap(prop_start)
			check(scene.player.cart.held_items.is_empty() and not prop.is_queued_for_deletion(),
				"Ground decorations do not enter the player's inventory")
		vehicle.linear_velocity = Vector2.RIGHT * 200.0
		await ticks(54)
		check(vehicle.global_position.x > prop_start.x + 28.0 and vehicle.linear_velocity.x > 10.0,
			"%s passes through the paper boxes" % vehicle.name)
		check(vehicle.linear_velocity.x < 195.0 and prop.global_position.y > prop_start.y + 0.5,
			"%s slows down and pushes the boxes aside" % vehicle.name)
		scene.free()


func test_fast_goods_crossing() -> void:
	var scene: ShopTest = FIXTURE.instantiate()
	root.add_child(scene)
	var player := scene.player
	var first := player.cart.spawn_item(scene.samples[0], player.position + Vector2.RIGHT * 55)
	var second := player.cart.spawn_item(scene.samples[0], player.position + Vector2.RIGHT * 125)
	await ticks(2)
	player.linear_velocity = Vector2.RIGHT * 10000
	await ticks(4)
	check(player.position.x > second.position.x and first.linear_velocity.y * second.linear_velocity.y < 0,
		"A boost crossing two centered goods in one tick scatters them to opposite sides")
	var pushing := player.cart.spawn_item(scene.samples[1], Vector2(0, 150))
	var resting := player.cart.spawn_item(scene.samples[0], Vector2(32, 150))
	pushing.linear_velocity = Vector2.RIGHT * 280
	await ticks(15)
	check(resting.position.x > 36, "Ground goods still push one another")
	scene.free()


func test_single_side_impulse() -> void:
	var scene: ShopTest = FIXTURE.instantiate()
	root.add_child(scene)
	var player := scene.player
	var product := player.cart.spawn_item(scene.samples[1], player.position + Vector2(40, -4))
	product.linear_damp_mode = RigidBody2D.DAMP_MODE_REPLACE
	product.linear_damp = 0
	await ticks(2)
	player.linear_velocity = Vector2.RIGHT * 110
	for tick in 30:
		await physics_frame
		if product.linear_velocity.y < 0:
			break
	var first_push := product.linear_velocity.y
	check(first_push < 0, "Brush a left-offset product toward the left")
	await ticks(4)
	check(player.position.distance_to(product.position) < 24 and is_equal_approx(product.linear_velocity.y, first_push),
		"Remaining in contact keeps the first side impulse without applying it again")
	scene.free()


func test_player_capacity() -> void:
	var scene: ShopTest = FIXTURE.instantiate()
	root.add_child(scene)
	var player := scene.player
	var cart := player.cart
	var box: ItemData = scene.samples[0].duplicate()
	box.length = 3
	box.width = 1
	box.price = 260.0
	var point := player.global_position + Vector2.RIGHT * 35
	var product := cart.spawn_item(box, point)
	check(product.info.text == "%s ¥260 · 3格" % box.item_name, "Show only the item name, price and footprint")
	tap(point)
	check(product.visible and cart.held_items.is_empty(), "A three-cell strip cannot fit in an empty 2x2 cart")
	box.price = 260.5
	box.length = 2
	box.width = 1
	check(product.info.text == "%s ¥260.5 · 2格" % box.item_name,
		"Refresh the footprint and retain fractional prices")
	tap(point)
	var strip: ItemData = scene.samples[0].duplicate()
	strip.length = 1
	strip.width = 1
	cart.spawn_item(strip, point)
	tap(point)
	check(cart.slot_limit == 4 and cart.item_rects == [Rect2i(0, 0, 2, 1), Rect2i(0, 1, 1, 1)],
		"Default 2x2 cart offers 4 slots and packs 2x1 then 1x1 cleanly")

	var rice := cart.spawn_item(scene.samples[1], point)
	var loaded_mass := player.mass
	tap(point)
	check(not rice.is_queued_for_deletion() and rice.visible and cart.held_items == [box, strip] and player.mass == loaded_mass,
		"Clicking a two-slot item with one slot free leaves the goods and cart intact")
	cart.spawn_item(scene.samples[0], point)
	tap(point)
	check(cart.used_slots() == 4, "A one-slot item fills the player's last slot")
	mouse(MOUSE_BUTTON_RIGHT, true, screen(point))
	mouse(MOUSE_BUTTON_RIGHT, false, screen(point))
	check(cart.used_slots() == 3, "Dropping the last item frees its slot")
	tap(player.global_position)
	check(cart.used_slots() == 4, "The freed slot can be filled by clicking the dropped item")
	scene.free()


func test_grid_repacking() -> void:
	var scene: ShopTest = FIXTURE.instantiate()
	root.add_child(scene)
	var cart := scene.player.cart
	var here := cart.global_position
	var apple := scene.samples[0]
	var square: ItemData = apple.duplicate()
	square.length = 2
	square.width = 2
	square.price = apple.price * 2.0
	square.weight = apple.weight * 4.0
	# Test configurable 3x3 grid_size repacking alongside default 2x2 and automatic throw modes.
	cart.grid_size = Vector2i(3, 3)
	for i in 5:
		cart.try_pick_up(cart.spawn_item(apple, here))
	var before := cart.item_rects.duplicate()
	check(cart.can_fit(square) and cart.item_rects == before, "Preview a repack without moving existing goods")
	check(cart.try_pick_up(cart.spawn_item(square, here)) and cart.used_slots() == 9
		and cart.item_rects[5] == Rect2i(0, 0, 2, 2) and cart.selected_index == 4,
		"Repack five singles around a square and auto-select the tail cheapest item")
	cart.toggle_throw_mode()
	check(cart.selected_index == 5, "Switching to heaviest mode auto-selects the heavier 2x2 square")
	cart.toggle_throw_mode()
	cart.spill_all()
	cart.grid_size = Vector2i(2, 2)
	cart.try_pick_up(cart.spawn_item(square, here))
	var another := cart.spawn_item(square, here)
	before = cart.item_rects.duplicate()
	check(not cart.try_pick_up(another, true) and another.visible and not another.is_queued_for_deletion()
		and cart.item_rects == before and cart.selected_index == 0 and cart.held_items == [square],
		"Two equal-value 2x2 squares cannot share a 2x2 grid or trigger an exchange")
	scene.free()


func test_throw_formulas() -> void:
	var rules := ThrowRules.new()
	for weight: float in [0.25, 0.5, 4.99, 5.0, 15.0, 20.0]:
		for charge: float in [0.0, 0.5, 1.0]:
			var expected := (160.0 / 0.45) * (0.75 + 0.45 * charge) / (1.0 + 0.08 * (weight - 0.5))
			check(is_equal_approx(rules.speed(weight, charge), expected), "Use actual weight %.2f and charge %.2f" % [weight, charge])
		var limits := Vector2i(1, 3) if weight < 5.0 else Vector2i(2, 4)
		check(rules.drop_range(weight, 9) == limits and rules.drop_range(weight, 1) == Vector2i.ONE
			and rules.drop_range(weight, 0) == Vector2i.ZERO, "Bound the weight tier by actual item count")
		for ratio: float in [0.0, 0.6, 1.0, 2.0]:
			var seconds := clampf((0.35 + 0.75 * log(1.0 + weight)) * (0.75 + 0.25 * clampf(ratio, 0.3, 1.5)), 0.5, 2.5)
			check(is_equal_approx(rules.stun_seconds(weight, Vector2.UP * rules.base_speed * ratio), seconds),
				"Use relative hit speed and actual weight for stun")
	check(is_zero_approx(rules.charge_at(0.25)) and is_equal_approx(rules.charge_at(0.55), 0.5)
		and rules.charge_at(2.0) == 1.0, "Only time after the hold threshold charges a throw")


func run_tests() -> void:
	test_throw_formulas()
	test_player_capacity()
	test_grid_repacking()
	await test_continuous_goods_drag()
	await test_pushable_map_props()
	await test_fast_goods_crossing()
	await test_single_side_impulse()
	await test_cart_mass_and_impacts()
	await test_movement()
	var scene: ShopTest = FIXTURE.instantiate()
	root.add_child(scene)
	await ticks(2)
	var player := scene.player
	var origin := player.global_position
	var interaction := scene.player.cart
	var items := interaction.items_parent

	mouse(MOUSE_BUTTON_RIGHT, true, screen(origin))
	mouse(MOUSE_BUTTON_RIGHT, false, screen(origin))
	check(items.get_child_count() == 0, "Empty hands must not drop an item")
	scene.samples.clear()
	Keyboard.send_key(KEY_G, true)
	Keyboard.send_key(KEY_G, false)
	check(items.get_child_count() == 0, "An empty sample list must not spawn an item")
	# Keep push distances reproducible when the sample list or product weights are edited.
	var light: ItemData = preload("res://resources/items/apple.res").duplicate()
	var heavy: ItemData = preload("res://resources/items/rice.res").duplicate()
	var custom_texture := GradientTexture2D.new()
	custom_texture.width = 96
	custom_texture.height = 48
	light.texture = custom_texture
	light.throw_spin_speed = -450.0
	heavy.texture = null
	light.weight = 0.25
	heavy.weight = 2.0
	scene.samples.assign([light, null, heavy])
	scene.next_sample = 0
	var spawn_point := origin + Vector2(50, 0)
	motion(screen(spawn_point))
	Keyboard.send_key(KEY_G, true)
	Keyboard.send_key(KEY_G, true, true)
	Keyboard.send_key(KEY_G, false)
	Keyboard.send_key(KEY_G, true)
	Keyboard.send_key(KEY_G, false)
	check(items.get_child_count() == 2, "G must spawn once per key press")
	var apple: Item = items.get_child(0)
	var rice: Item = items.get_child(1)
	check(apple.icon.texture == custom_texture, "Display the texture assigned to the product")
	check(rice.icon.texture == ItemData.DEFAULT_TEXTURE, "An unset texture uses the Godot icon")
	check(apple.icon.scale == Vector2.ONE, "Draw authored product art at its native size")
	check(apple.contains_point(apple.global_position + Vector2(47, 0))
		and not apple.contains_point(apple.global_position + Vector2(49, 0))
		and apple.contains_point(apple.global_position + Vector2(0, 23))
		and not apple.contains_point(apple.global_position + Vector2(0, 25)),
		"The hit area follows the 96 by 48 pixel texture")
	check(rice.contains_point(rice.global_position + Vector2(10, 0))
		and not rice.contains_point(rice.global_position + Vector2(12, 0)),
		"The placeholder remains fitted to the 22 pixel collision box")
	check(apple.global_position.is_equal_approx(spawn_point), "Spawn at cursor")
	check(apple.data == light and rice.data == heavy, "Spawn in list order, skipping empty slots")
	check(is_equal_approx(rice.mass, rice.data.weight), "Weight must set the ground body's mass")

	apple.global_position = origin + Vector2(64, 0)
	rice.global_position = origin + Vector2(-65, 0)
	await physics_frame
	await physics_frame
	check(apple.info.visible and not rice.info.visible, "Show information up to and including 64 px")
	var info_rect := apple.info.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, apple.info.size)
	var item_rect := apple.icon.get_global_transform_with_canvas() * apple.icon.get_rect()
	check(info_rect.size.is_equal_approx(apple.info.size) and info_rect.end.y <= item_rect.position.y,
		"Pickup information stays above the sprite at its screen font size")
	tap(rice.global_position)
	tap(origin + Vector2(0, 30))
	await ticks(2)
	check(player.global_position.is_equal_approx(origin) and interaction.held_items.is_empty(), "Distant product and empty ground taps do not walk or collect")

	apple.global_position = origin
	tap(origin)
	check(not interaction.try_pick_up_at(apple.global_position), "A pending removal cannot be picked twice")
	rice.global_position = origin + Vector2(-40, 0)
	tap(rice.global_position)
	check(interaction.held_items == [light, heavy], "Each clicked item must enter inventory exactly once")
	var bar: Control = player.get_node("Hud/InventoryBar")
	check(bar.is_visible_in_tree() and bar.get_child_count() == 2 and (bar.get_child(0) as Button).button_pressed,
		"The player brings its inventory HUD and highlights the cheapest pickup in default mode")
	interaction.toggle_throw_mode()
	check((bar.get_child(1) as Button).button_pressed, "Heaviest mode highlights the heavy pickup")
	check(player.linear_velocity.is_zero_approx(), "A pickup tap does not launch")
	await process_frame
	await process_frame
	check(items.get_child_count() == 0, "Picked items must disappear")

	mouse(MOUSE_BUTTON_RIGHT, true, screen(origin))
	mouse(MOUSE_BUTTON_RIGHT, false, screen(origin))
	var dropped: Item = items.get_child(0)
	check(is_equal_approx(player.mass, interaction.empty_cart_weight + light.weight), "Dropping updates physical mass immediately")
	check(dropped.icon.texture == heavy.texture, "Use the product texture when dropping")
	check(dropped.data == heavy and not dropped.in_flight, "Tap drops the last item with its data")
	check(is_zero_approx(dropped.icon.rotation), "A short drop stays upright")
	check(dropped.global_position.is_equal_approx(player.global_position), "Drop at feet")
	check(dropped.linear_velocity.is_zero_approx(), "Dropped item starts at rest")

	var start := player.global_position
	var aim := start + Vector2(8, 0)
	var line := interaction.preview_line
	interaction.throw_rules = interaction.throw_rules.duplicate()
	var rules := interaction.throw_rules
	rules.peak_height = 64.0
	rules.flight_seconds = 0.60
	line.preview_percent = 25.0
	line.preview_segments = 5
	mouse(MOUSE_BUTTON_RIGHT, true, screen(aim))
	check(interaction.preview_points().is_empty(), "A tap should not display a trajectory")
	var aim_ready_ms := Time.get_ticks_msec() + ceili(1000 * (rules.hold_seconds + rules.charge_seconds)) + 5
	while Time.get_ticks_msec() < aim_ready_ms:
		await process_frame
	interaction._process(0.0)
	var travel := Vector2.RIGHT * (rules.base_speed * 1.2 / 0.98 * 0.60)
	var preview := interaction.preview_points()
	check(not preview.is_empty(), "Hold must enable aim preview")
	check(line.points == preview and preview.size() == 6, "Render the configured number of segments")
	check(line.width_curve.sample(0.4) > line.width_curve.sample(0.7) and is_zero_approx(line.width_curve.sample(1.0)), "Taper to a point at the tip")
	check(line.gradient.sample(0.4).a > line.gradient.sample(0.7).a and is_zero_approx(line.gradient.sample(1.0).a), "Fade to transparent at the tip")
	if not preview.is_empty():
		check(preview[0].length() < 0.01 and preview[-1].distance_to(travel * 0.25 + Vector2.UP * 48.0) < 0.01, "Preview the first quarter of the configured arc")
	line.preview_percent = 0.0
	check(interaction.preview_points().is_empty(), "Zero percent hides the preview")
	line.preview_percent = 100.0
	check(interaction.preview_points()[-1].distance_to(travel) < 0.01, "Full preview ends at the landing point")
	interaction.ground_bounds = Rect2(start - Vector2(20, 20), Vector2(80, 40))
	check(interaction.preview_points()[-1].distance_to(Vector2.RIGHT * 60) < 0.01, "Full preview respects the arena landing bounds")
	interaction.ground_bounds = Rect2()
	line.preview_percent = 25.0
	motion(screen(start + Vector2(300, 0)))
	var distant_preview := interaction.preview_points()
	check(distant_preview.size() == preview.size(), "Keep the same trajectory segments")
	for index in mini(distant_preview.size(), preview.size()):
		check(distant_preview[index].distance_to(preview[index]) < 0.01, "Cursor distance must not change the trajectory")
	motion(screen(start + Vector2(0, 140)))
	check(interaction.preview_points()[-1].distance_to(preview[-1]) > 1.0, "Aim must turn with the cursor")
	var release_origin := player.global_position
	mouse(MOUSE_BUTTON_RIGHT, false, screen(aim))
	var thrown: Item = items.get_child(1)
	check(thrown.icon.texture == custom_texture, "Use the custom texture when throwing")
	check(thrown.in_flight and thrown.data == light, "Hold releases the next item")
	check(interaction.preview_points().is_empty(), "Hide the trajectory on release")
	check(line.get_point_count() == 0, "Clear the visible line on release")
	check(not interaction.try_pick_up(thrown), "Airborne items must not be picked up")
	# Changes to the next throw must not move an item already in flight.
	rules.base_speed = 300.0
	rules.peak_height = 0.0
	rules.flight_seconds = 0.01
	for tick in 10:
		await physics_frame
	var progress := thrown.flight_elapsed / 0.60
	check(progress > 0 and progress < 0.5, "First half of flight should be in progress")
	check(is_equal_approx(thrown.icon.rotation_degrees, light.throw_spin_speed * thrown.flight_elapsed)
		and is_zero_approx(thrown.rotation), "Only the airborne sprite turns at the product's configured spin speed")
	check(thrown.global_position.is_equal_approx(release_origin + travel * progress), "Use the configured flight duration")
	check(thrown.icon.global_position.is_equal_approx(release_origin + ThrowRules.arc_offset(travel, progress, 64.0)), "Sprite follows the configured preview arc")
	for tick in 30:
		await physics_frame
		if not thrown.in_flight:
			break
	check(not thrown.in_flight and not thrown.freeze and not thrown.collision_shape.disabled, "Land as a solid body")
	check(is_zero_approx(thrown.icon.rotation), "The sprite is upright on the landing tick")
	check(thrown.global_position.is_equal_approx(release_origin + travel), "Land at the configured distance even with a near cursor")

	dropped.global_position = player.global_position + Vector2.DOWN * 24
	var neighbor := interaction.spawn_item(light, dropped.global_position + Vector2(0, 28))
	var dropped_start := dropped.global_position
	var neighbor_start := neighbor.global_position
	motion(screen(player.position) + Vector2.DOWN * 120)
	Keyboard.send_key(KEY_SPACE, true)
	await ticks(ceili(player.charge_seconds * Engine.physics_ticks_per_second))
	Keyboard.send_key(KEY_SPACE, false)
	for tick in 50:
		await physics_frame
	check(player.position.y > neighbor_start.y and absf(dropped.position.x - dropped_start.x) > 1.0,
		"Launch through dropped goods and scatter them across the direction of travel")
	player.global_position = dropped.global_position + Vector2.LEFT * 30
	check(interaction.try_pick_up_at(dropped.global_position), "Can pick up a dropped item again")
	if failures == 0:
		print("shop_interactive: all checks passed")
	await finish_suite(1 if failures else 0)

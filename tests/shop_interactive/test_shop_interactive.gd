extends SceneTree

const FIXTURE := preload("shop_interactive.tscn")
const ShopTest := preload("shop_interactive.gd")
const Player := preload("res://scripts/characters/player.gd")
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


func hold_pull(player: Player, offset: Vector2) -> void:
	var center := screen(player.global_position)
	mouse(MOUSE_BUTTON_LEFT, true, center)
	motion(center + offset)
	await ticks(ceili(player.hold_seconds * Engine.physics_ticks_per_second) + 2)


func indicator_vector(player: Player) -> Vector2:
	var line := player.pull_indicator
	if line.get_point_count() != 2:
		return Vector2.ZERO
	return screen(line.to_global(line.get_point_position(1))) - screen(player.global_position)


func space(echo := false) -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_SPACE
	event.pressed = true
	event.echo = echo
	root.push_input(event, true)


func test_movement(scene: ShopTest) -> void:
	var player := scene.player
	var center := screen(player.global_position)
	var initial_zoom := player.camera.zoom
	var zoom_ticks := ceili(player.zoom_seconds * Engine.physics_ticks_per_second) + 2
	var frame_drag := player.deceleration / Engine.physics_ticks_per_second
	var half_pull := Vector2.RIGHT * player.max_pull_length * 0.5
	var long_pull := Vector2.RIGHT * player.max_pull_length * 2
	mouse(MOUSE_BUTTON_LEFT, true, center + long_pull)
	motion(center)
	await ticks(15)
	mouse(MOUSE_BUTTON_LEFT, false, center + half_pull)
	check(player.linear_velocity.is_zero_approx() and not player.pull_indicator.visible, "Dragging must start on the character")
	mouse(MOUSE_BUTTON_LEFT, true, center)
	motion(center + half_pull)
	mouse(MOUSE_BUTTON_LEFT, false, center + half_pull)
	check(player.linear_velocity.is_zero_approx(), "A quick swipe cannot launch")

	await hold_pull(player, half_pull)
	await ticks(zoom_ticks)
	var tip_on_screen := screen(player.global_position) + indicator_vector(player)
	check(player.pull_indicator.visible and tip_on_screen.distance_to(player.pointer_screen) < 0.001,
		"Half pull stays under the cursor as the camera zooms")
	var full_zoom := initial_zoom * player.pull_zoom
	check(player.camera.zoom.is_equal_approx(initial_zoom.lerp(full_zoom, 0.5)), "Half pull reaches half of the zoom change")
	motion(center + long_pull)
	await ticks(zoom_ticks)
	check(indicator_vector(player).is_equal_approx(Vector2.RIGHT * player.max_pull_length), "Cap the indicator at full strength")
	check(player.camera.zoom.is_equal_approx(full_zoom), "Overpull stops at the configured full-strength zoom")
	motion(center + long_pull.rotated(PI / 2))
	await ticks(2)
	check(indicator_vector(player).is_equal_approx(Vector2.DOWN * player.max_pull_length), "Turn the capped indicator toward the cursor")
	motion(center + half_pull * 0.5)
	await ticks(zoom_ticks)
	check(player.camera.zoom.is_equal_approx(initial_zoom.lerp(full_zoom, 0.25)), "Easing back to quarter strength also brings the camera closer")
	motion(center)
	await ticks(zoom_ticks)
	check(player.pull_indicator.visible and player.camera.zoom.is_equal_approx(initial_zoom), "Zero pull restores the normal zoom while the button is still held")
	mouse(MOUSE_BUTTON_LEFT, false, center + half_pull)
	await ticks(1)
	check(player.linear_velocity.distance_to(Vector2.LEFT * player.launch_speed * 0.5) <= frame_drag + 0.01 and not player.pull_indicator.visible, "Release uses the final direction and proportional strength")

	var stationary_pointer := center + long_pull
	motion(stationary_pointer)
	var previous_world := player.pointer_world_position()
	await ticks(5)
	space()
	var probe: Item = scene.player.cart.items_parent.get_child(0)
	check(probe.global_position.is_equal_approx(root.canvas_transform.affine_inverse() * stationary_pointer)
		and not previous_world.is_equal_approx(probe.global_position), "Spawn under a stationary cursor while the camera follows the sliding player")
	probe.queue_free()
	var before_hold := player.global_position
	await hold_pull(player, long_pull)
	check(player.global_position.x < before_hold.x and player.linear_velocity.x < 0, "Keep sliding while charging again")
	var before_release := player.linear_velocity
	mouse(MOUSE_BUTTON_LEFT, false, screen(player.global_position) + long_pull)
	await ticks(1)
	check(player.linear_velocity.distance_to(before_release + Vector2.LEFT * player.launch_speed) <= frame_drag + 0.01
		and player.linear_velocity.length() > player.launch_speed, "Stack capped launches without a total speed limit")
	await hold_pull(player, -long_pull)
	before_release = player.linear_velocity
	mouse(MOUSE_BUTTON_LEFT, false, screen(player.global_position) - long_pull)
	await ticks(1)
	check(player.linear_velocity.distance_to(before_release + Vector2.RIGHT * player.launch_speed) <= frame_drag + 0.01
		and player.linear_velocity.length() < before_release.length(), "An opposite launch brakes the player")
	var speed := player.linear_velocity.length()
	await ticks(2)
	check(player.linear_velocity.length() < speed, "Gliding loses speed each physics tick")
	await hold_pull(player, half_pull)
	before_release = player.linear_velocity
	player.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	mouse(MOUSE_BUTTON_LEFT, false, screen(player.global_position) + half_pull)
	check(not player.pull_indicator.visible and player.linear_velocity.is_equal_approx(before_release), "Focus loss cancels the gesture without an impulse")
	await ticks(90)
	check(player.linear_velocity == Vector2.ZERO and player.camera.zoom.is_equal_approx(initial_zoom), "Coast to rest and restore the camera")
	check(screen(player.global_position).distance_to(root.get_visible_rect().get_center()) < 1.0, "Camera follows the player")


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
	var start := player.global_position + Vector2(50, 22 if oblique else 0)
	var product: Item
	if goods:
		product = scene.player.cart.spawn_item(goods, start)
	var direction := Vector2(1, 0.5).normalized() if oblique else Vector2.RIGHT
	player.linear_velocity = direction * 330.0
	await ticks(15)
	var displacement := 0.0
	if product:
		displacement = product.global_position.x - start.x
		if oblique:
			check(player.linear_velocity.y > 1 and player.linear_velocity.x > 0 and displacement > 0,
				"Glancing contact redirects the cart and transfers momentum to the product")
	var result := Vector2(player.linear_velocity.x, displacement)
	scene.free()
	return result


func test_cart_mass_and_impacts() -> void:
	var scene: ShopTest = FIXTURE.instantiate()
	root.add_child(scene)
	var player := scene.player
	var cart := scene.player.cart
	var ballast: ItemData = scene.samples[0].duplicate()
	ballast.weight = 5.0
	await ticks(2)
	check(is_equal_approx(player.mass, 5.0), "Default empty cart weighs five kilograms")
	player.launch(Vector2.RIGHT, 1.0)
	await ticks(1)
	var empty_speed := player.linear_velocity.x
	player.linear_velocity = Vector2.ZERO
	cart.try_pick_up(cart.spawn_item(ballast, player.global_position))
	check(is_equal_approx(player.mass, 10.0), "Pickup updates actual rigid-body mass")
	await ticks(2)
	player.launch(Vector2.RIGHT, 1.0)
	await ticks(1)
	var frame_loss := player.deceleration / Engine.physics_ticks_per_second
	check(absf(empty_speed - player.launch_speed) <= frame_loss + 0.01
		and absf(player.linear_velocity.x - player.launch_speed * 0.5) <= frame_loss + 0.01,
		"The same full pull gives a ten-kilogram cart half the speed increment")
	cart.throw_last(Vector2.RIGHT)
	check(is_equal_approx(player.mass, 5.0), "Throw immediately removes cargo mass")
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
	check(loaded.x > rice.x and loaded.y > rice.y, "At the same impact speed, a loaded cart loses less speed and displaces cargo farther")
	await measure_impact(heavy, false, true)


func test_player_capacity() -> void:
	var scene: ShopTest = FIXTURE.instantiate()
	root.add_child(scene)
	var player := scene.player
	var cart := player.cart
	var box: ItemData = scene.samples[0].duplicate()
	box.slots = 8
	var point := player.global_position + Vector2.RIGHT * 35
	cart.spawn_item(box, point)
	tap(point)
	check(cart.slot_limit == 9 and cart.used_slots() == 8, "Player starts with a nine-slot cart and can collect an eight-slot box")

	var rice := cart.spawn_item(scene.samples[1], point)
	var loaded_mass := player.mass
	tap(point)
	check(not rice.is_queued_for_deletion() and rice.visible and cart.held_items == [box] and player.mass == loaded_mass,
		"Clicking a two-slot item with one slot free leaves the goods and cart intact")
	cart.spawn_item(scene.samples[0], point)
	tap(point)
	check(cart.used_slots() == 9, "A one-slot item fills the player's last slot")
	mouse(MOUSE_BUTTON_RIGHT, true, screen(point))
	mouse(MOUSE_BUTTON_RIGHT, false, screen(point))
	check(cart.used_slots() == 8, "Dropping the last item frees its slot")
	tap(player.global_position + cart.drop_offset)
	check(cart.used_slots() == 9, "The freed slot can be filled by clicking the dropped item")
	scene.free()


func run_tests() -> void:
	test_player_capacity()
	await test_cart_mass_and_impacts()
	var scene: ShopTest = FIXTURE.instantiate()
	root.add_child(scene)
	await ticks(2)
	await test_movement(scene)
	var player := scene.player
	var origin := player.global_position
	var interaction := scene.player.cart
	var items := interaction.items_parent

	mouse(MOUSE_BUTTON_RIGHT, true, screen(origin))
	mouse(MOUSE_BUTTON_RIGHT, false, screen(origin))
	check(items.get_child_count() == 0, "Empty hands must not drop an item")
	scene.samples.clear()
	space()
	check(items.get_child_count() == 0, "An empty sample list must not spawn an item")
	# Keep push distances reproducible when the sample list or product weights are edited.
	var light: ItemData = preload("res://resources/items/apple.res").duplicate()
	var heavy: ItemData = preload("res://resources/items/rice.res").duplicate()
	var custom_texture := GradientTexture2D.new()
	custom_texture.width = 96
	custom_texture.height = 48
	light.texture = custom_texture
	heavy.texture = null
	light.weight = 0.25
	heavy.weight = 2.0
	scene.samples.assign([light, null, heavy])
	scene.next_sample = 0
	var spawn_point := origin + Vector2(50, 0)
	motion(screen(spawn_point))
	space()
	space(true)
	space()
	check(items.get_child_count() == 2, "Space must spawn once per key press")
	var apple: Item = items.get_child(0)
	var rice: Item = items.get_child(1)
	check(apple.icon.texture == custom_texture, "Display the texture assigned to the product")
	check(rice.icon.texture == ItemData.DEFAULT_TEXTURE, "An unset texture uses the Godot icon")
	check(apple.contains_point(apple.global_position + Vector2(10, 0)), "A wide image fits the item width")
	check(not apple.contains_point(apple.global_position + Vector2(0, 8)), "Hit area follows image proportions")
	check(apple.global_position.is_equal_approx(spawn_point), "Spawn at cursor")
	check(apple.data == light and rice.data == heavy, "Spawn in list order, skipping empty slots")
	check(is_equal_approx(rice.mass, rice.data.weight), "Weight must set the ground body's mass")

	apple.global_position = origin + Vector2(64, 0)
	rice.global_position = origin + Vector2(-65, 0)
	await physics_frame
	await physics_frame
	check(apple.info.visible and not rice.info.visible, "Show information up to and including 64 px")
	tap(rice.global_position)
	tap(origin + Vector2(0, 30))
	await ticks(2)
	check(player.global_position.is_equal_approx(origin) and interaction.held_items.is_empty(), "Distant product and empty ground taps do not walk or collect")

	apple.global_position = origin
	await hold_pull(player, Vector2(40, 0))
	apple.global_position = origin
	mouse(MOUSE_BUTTON_LEFT, false, screen(origin))
	check(player.linear_velocity.is_zero_approx() and interaction.held_items.is_empty(), "Pulling back to center neither launches nor picks up an overlapping product")
	tap(origin)
	check(not interaction.try_pick_up_at(apple.global_position), "A pending removal cannot be picked twice")
	rice.global_position = origin + Vector2(-40, 0)
	tap(rice.global_position)
	check(interaction.held_items == [light, heavy], "Each clicked item must enter inventory exactly once")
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
	check(dropped.global_position.is_equal_approx(player.global_position + interaction.drop_offset), "Drop at feet")
	check(dropped.linear_velocity.is_zero_approx(), "Dropped item starts at rest")

	var start := player.global_position
	var aim := start + Vector2(8, 0)
	var line := interaction.preview_line
	line.throw_distance = 200.0
	line.throw_height = 64.0
	line.flight_seconds = 0.60
	line.preview_percent = 25.0
	line.preview_segments = 5
	mouse(MOUSE_BUTTON_RIGHT, true, screen(aim))
	check(interaction.preview_points().is_empty(), "A tap should not display a trajectory")
	var aim_ready_ms := Time.get_ticks_msec() + interaction.AIM_DELAY_MS + 30
	while Time.get_ticks_msec() < aim_ready_ms:
		await process_frame
	var preview := interaction.preview_points()
	check(not preview.is_empty(), "Hold must enable aim preview")
	check(line.points == preview and preview.size() == 6, "Render the configured number of segments")
	check(line.width_curve.sample(0.4) > line.width_curve.sample(0.7) and is_zero_approx(line.width_curve.sample(1.0)), "Taper to a point at the tip")
	check(line.gradient.sample(0.4).a > line.gradient.sample(0.7).a and is_zero_approx(line.gradient.sample(1.0).a), "Fade to transparent at the tip")
	if not preview.is_empty():
		check(preview[0].length() < 0.01 and preview[-1].distance_to(Vector2(50, -48)) < 0.01, "Preview the first quarter of the configured arc")
	line.preview_percent = 0.0
	check(interaction.preview_points().is_empty(), "Zero percent hides the preview")
	line.preview_percent = 100.0
	check(interaction.preview_points()[-1].distance_to(Vector2(200, 0)) < 0.01, "Full preview ends at the landing point")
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
	check(not interaction.try_pick_up_at(start), "Airborne items must not be picked up")
	# Changes to the next throw must not move an item already in flight.
	line.throw_distance = 300.0
	line.throw_height = 0.0
	line.flight_seconds = 0.01
	for tick in 10:
		await physics_frame
	var progress := thrown.flight_elapsed / 0.60
	check(progress > 0 and progress < 0.5, "First half of flight should be in progress")
	check(thrown.global_position.is_equal_approx(release_origin + Vector2.RIGHT * 200.0 * progress), "Use the configured flight duration")
	check(thrown.icon.global_position.is_equal_approx(release_origin + Item.arc_offset(Vector2.RIGHT, progress, 200.0, 64.0)), "Sprite follows the configured preview arc")
	for tick in 30:
		await physics_frame
	check(not thrown.in_flight and not thrown.freeze and not thrown.collision_shape.disabled, "Land as a solid body")
	check(thrown.global_position.is_equal_approx(release_origin + Vector2.RIGHT * 200), "Land at the configured distance even with a near cursor")

	var neighbor := interaction.spawn_item(light, dropped.global_position + Vector2(0, 28))
	var neighbor_start := neighbor.global_position
	await hold_pull(player, Vector2.UP * player.max_pull_length)
	mouse(MOUSE_BUTTON_LEFT, false, screen(player.global_position) + Vector2.UP * player.max_pull_length)
	for tick in 50:
		await physics_frame
	check(dropped.global_position.y > neighbor_start.y, "Launching must push the dropped item")
	check(neighbor.global_position.y > neighbor_start.y + 10, "Ground items must push one another")
	check(interaction.try_pick_up_at(dropped.global_position), "Can pick up a dropped item again")
	if failures == 0:
		print("shop_interactive: all checks passed")
	quit(1 if failures else 0)

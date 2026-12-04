extends SceneTree

const FIXTURE := preload("shop_interactive.tscn")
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


func space(echo := false) -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_SPACE
	event.pressed = true
	event.echo = echo
	root.push_input(event, true)


func run_tests() -> void:
	var scene: ShopTest = FIXTURE.instantiate()
	root.add_child(scene)
	var player := scene.player
	var origin := player.global_position
	var interaction := scene.interaction
	var items := interaction.items_parent

	mouse(MOUSE_BUTTON_RIGHT, true, origin)
	mouse(MOUSE_BUTTON_RIGHT, false, origin)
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
	var motion := InputEventMouseMotion.new()
	motion.position = origin + Vector2(50, 0)
	root.push_input(motion, true)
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
	check(apple.global_position.is_equal_approx(motion.position), "Spawn at cursor")
	check(apple.data == light and rice.data == heavy, "Spawn in list order, skipping empty slots")
	check(is_equal_approx(rice.mass, rice.data.weight), "Weight must set the ground body's mass")

	apple.global_position = origin + Vector2(64, 0)
	rice.global_position = origin + Vector2(-65, 0)
	await physics_frame
	await physics_frame
	check(apple.info.visible and not rice.info.visible, "Show information up to and including 64 px")
	mouse(MOUSE_BUTTON_LEFT, true, rice.global_position)
	check(scene.move_target == rice.global_position and interaction.held_items.is_empty(), "Distant click moves")
	var target := origin + Vector2(0, 30)
	mouse(MOUSE_BUTTON_LEFT, true, target)
	await physics_frame
	check(player.position != origin and player.position != target, "Move smoothly toward new target")
	for tick in 15:
		await physics_frame
	check(player.global_position.is_equal_approx(target) and not apple.info.visible, "Arrive and hide distant info")

	apple.global_position = target + Vector2(40, 0)
	rice.global_position = target + Vector2(-40, 0)
	mouse(MOUSE_BUTTON_LEFT, true, apple.global_position)
	check(not interaction.try_pick_up_at(apple.global_position), "A pending removal cannot be picked twice")
	mouse(MOUSE_BUTTON_LEFT, true, rice.global_position)
	check(interaction.held_items == [light, heavy], "Each clicked item must enter inventory exactly once")
	check(scene.move_target == target, "Successful pickup consumes the click")
	await process_frame
	await process_frame
	check(items.get_child_count() == 0, "Picked items must disappear")

	mouse(MOUSE_BUTTON_RIGHT, true, target)
	mouse(MOUSE_BUTTON_RIGHT, false, target)
	var dropped: Item = items.get_child(0)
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
	mouse(MOUSE_BUTTON_RIGHT, true, aim)
	check(interaction.preview_points().is_empty(), "A tap should not display a trajectory")
	await create_timer(0.30).timeout
	var preview := interaction.preview_points()
	check(not preview.is_empty(), "Hold must enable aim preview")
	check(line.points == preview and preview.size() == 6, "Render the configured number of segments")
	check(line.width_curve.sample(0.4) > line.width_curve.sample(0.7) and is_zero_approx(line.width_curve.sample(1.0)), "Taper to a point at the tip")
	check(line.gradient.sample(0.4).a > line.gradient.sample(0.7).a and is_zero_approx(line.gradient.sample(1.0).a), "Fade to transparent at the tip")
	if not preview.is_empty():
		check(preview[0] == Vector2.ZERO and preview[-1] == Vector2(50, -48), "Preview the first quarter of the configured arc")
	line.preview_percent = 0.0
	check(interaction.preview_points().is_empty(), "Zero percent hides the preview")
	line.preview_percent = 100.0
	check(interaction.preview_points()[-1] == Vector2(200, 0), "Full preview ends at the landing point")
	line.preview_percent = 25.0
	motion.position = start + Vector2(300, 0)
	root.push_input(motion, true)
	check(interaction.preview_points() == preview, "Cursor distance must not change the trajectory")
	motion.position = start + Vector2(0, 140)
	root.push_input(motion, true)
	check(interaction.preview_points() != preview, "Aim must turn with the cursor")
	mouse(MOUSE_BUTTON_RIGHT, false, aim)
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
	check(thrown.global_position.is_equal_approx(start + Vector2.RIGHT * 200.0 * progress), "Use the configured flight duration")
	check(thrown.icon.global_position.is_equal_approx(start + Item.arc_offset(Vector2.RIGHT, progress, 200.0, 64.0)), "Sprite follows the configured preview arc")
	for tick in 30:
		await physics_frame
	check(not thrown.in_flight and not thrown.freeze and not thrown.collision_shape.disabled, "Land as a solid body")
	check(thrown.global_position.is_equal_approx(start + Vector2.RIGHT * 200), "Land at the configured distance even with a near cursor")

	var neighbor := interaction.spawn_item(light, dropped.global_position + Vector2(0, 28))
	var neighbor_start := neighbor.global_position
	mouse(MOUSE_BUTTON_LEFT, true, neighbor_start + Vector2(0, 45))
	for tick in 50:
		await physics_frame
	check(dropped.global_position.y > neighbor_start.y, "Walking must push the dropped item")
	check(neighbor.global_position.y > neighbor_start.y + 10, "Ground items must push one another")
	check(interaction.try_pick_up_at(dropped.global_position), "Can pick up a dropped item again")
	if failures == 0:
		print("shop_interactive: all checks passed")
	quit(1 if failures else 0)

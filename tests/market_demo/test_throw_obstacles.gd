extends "res://tests/gameplay_test.gd"

const DEMO := preload("res://tests/market_demo/market_demo.tscn")
const Arena := preload("res://tests/npc_market/npc_market.gd")

var failures := 0


func _initialize() -> void:
	run_tests.call_deferred()


func check(passed: bool, description: String) -> void:
	if not passed:
		failures += 1
		push_error(description)


func run_tests() -> void:
	var arena: Arena = DEMO.instantiate()
	arena.random_seed = 23
	arena.spawner.editable_config().max_total_carts = 0
	root.add_child(arena)
	arena.set_physics_process(false)
	arena.player.freeze_mode = RigidBody2D.FREEZE_MODE_STATIC
	await physics_frame

	var cart := arena.player.cart
	var bounds := cart.ground_bounds
	var preview := cart.preview_line
	preview.preview_percent = 100.0
	for shot in [
		[Vector2(700, 60), Vector2.UP, Vector2(700, bounds.position.y)],
		[Vector2(26, 640), Vector2.LEFT, Vector2(bounds.position.x, 640)],
		[Vector2(2244, 640), Vector2.RIGHT, Vector2(bounds.end.x, 640)],
		[Vector2(700, 1315), Vector2.DOWN, Vector2(700, bounds.end.y)],
		[Vector2(2210, 1315), Vector2(1, 1), Vector2(2223, bounds.end.y)],
	]:
		var origin: Vector2 = shot[0]
		var direction: Vector2 = shot[1]
		var expected_landing: Vector2 = shot[2]
		var points := preview.points_for_throw(origin, direction.normalized() * 192.0, cart.throw_rules.peak_height, bounds)
		for point in points:
			check(bounds.grow(0.01).has_point(preview.to_global(point)), "Keep the aim preview inside the boundary")
		check(preview.to_global(points[-1]).distance_to(expected_landing) < 0.01, "End the preview at the landing point")
		var item := await throw_from(arena, origin, direction)
		check(item.global_position.distance_to(expected_landing) < 0.5,
			"Throw from %s lands at %s, got %s" % [origin, expected_landing, item.global_position])
		item.free()

	var tested_categories := {}
	for shelf in arena.spawner.shelf_generator.shelves:
		if tested_categories.has(shelf.data.category):
			continue
		tested_categories[shelf.data.category] = true
		for direction in [Vector2.DOWN, Vector2.UP]:
			var origin: Vector2 = shelf.global_position - direction * 53.0
			var item := await throw_from(arena, origin, direction)
			var travel := (item.global_position - origin).dot(direction)
			if shelf.data.is_low:
				check(travel > 53.0 + shelf.data.slot_size.y * 0.5,
					"An airborne item clears the low bakery shelf")
			else:
				check(travel >= 0.0 and travel < 53.0 - shelf.data.slot_size.y * 0.5,
					"A high shelf stops the item on the approach side")
				check(item.linear_velocity.length() < 1.0,
					"The item settles without getting ejected by the high shelf")
			item.free()
	check(tested_categories.size() == 4, "Exercise each shelf category on the market map")

	arena.queue_free()
	await process_frame
	if failures == 0:
		print("throw_obstacles: perimeter, high shelves and low bakery shelves passed")
	await finish_suite(1 if failures else 0)


func throw_from(arena: Arena, origin: Vector2, direction: Vector2) -> ShopItem:
	var cart := arena.player.cart
	arena.player.global_position = origin
	arena.player.reset_physics_interpolation()
	await physics_frame
	await physics_frame
	check(cart.try_pick_up(cart.spawn_item(arena.products[0], origin)), "Load the throw through the player cart")
	var item := cart.throw_last(direction, 1.0)
	for tick in 45:
		await physics_frame
		check(arena.floor_rect.has_point(item.icon.global_position), "Keep the airborne or landed item within the market")
		if not item.in_flight:
			break
	check(not item.in_flight and not item.freeze and not item.collision_shape.disabled, "Land as a pickup")
	for tick in 6:
		await physics_frame
		check(arena.floor_rect.has_point(item.global_position), "Keep the item within the map after restoring collisions")
	return item

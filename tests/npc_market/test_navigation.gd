extends SceneTree

const Arena := preload("npc_market.gd")
const MARKET := preload("npc_market.tscn")
const BLOCK := preload("obstacle.tscn")
const Npc := preload("res://scripts/characters/npc_grandma/npc_grandma.gd")
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func fixture() -> Arena:
	var arena: Arena = MARKET.instantiate()
	arena.product_count = 0
	arena.random_seed = 23
	arena.arena_size = Vector2i(720, 512)
	return arena


func start_fixture(arena: Arena) -> void:
	root.add_child(arena)
	arena.set_physics_process(false)
	# Place the stationary actors without a kinematic teleport velocity at kickoff.
	for npc in arena.contestants:
		npc.freeze_mode = RigidBody2D.FREEZE_MODE_STATIC


func wall_tiles(arena: Arena, cells: Array[Vector2i]) -> TileMapLayer:
	var layer := TileMapLayer.new()
	var tiles := TileSet.new()
	tiles.tile_size = Vector2i(32, 32)
	tiles.add_physics_layer()
	var atlas := TileSetAtlasSource.new()
	atlas.texture = preload("res://icon.svg")
	atlas.texture_region_size = tiles.tile_size
	tiles.add_source(atlas, 0)
	atlas.create_tile(Vector2i.ZERO)
	var data := atlas.get_tile_data(Vector2i.ZERO, 0)
	data.set_collision_polygons_count(0, 1)
	data.set_collision_polygon_points(0, 0, PackedVector2Array([Vector2(-16, -16), Vector2(16, -16), Vector2(16, 16), Vector2(-16, 16)]))
	layer.tile_set = tiles
	layer.position = Vector2(128, 128)
	for cell in cells:
		layer.set_cell(cell, 0, Vector2i.ZERO)
	arena.add_child(layer)
	arena.navigation_sources.append(layer)
	return layer


func test_detour_choice() -> void:
	var arena := fixture()
	var cells: Array[Vector2i] = []
	for y in 7:
		cells.append(Vector2i(5, y))
	wall_tiles(arena, cells)
	# The shelf meets the top end of the tile wall, forming an L.
	var shelf := BLOCK.instantiate() as StaticBody2D
	shelf.position = Vector2(352, 160)
	arena.obstacles.add_child(shelf)
	start_fixture(arena)
	var npc := arena.contestants[0]
	npc.position = Vector2(248, 228)
	await physics_frame
	await physics_frame
	npc.active = true
	var behind := npc.cart.spawn_item(arena.products[0], Vector2(360, 228))
	var open := npc.cart.spawn_item(arena.products[0], Vector2(96, 228))
	check(not arena.navigation.clear_segment(npc.position, behind.position), "The tile collision layer obstructs the direct route")
	check(not arena.navigation.clear_segment(Vector2(360, 100), behind.position), "The independent shelf obstructs the top of the L")
	npc.decide()
	check(npc.target == open, "Prefer the physically farther apple with the shorter driving route")
	open.queue_free()
	for tick in 5 * Engine.physics_ticks_per_second:
		await physics_frame
		if not npc.cart.held_items.is_empty():
			break
	check(npc.cart.held_items.size() == 1 and (not is_instance_valid(behind) or behind.is_queued_for_deletion()),
		"Collect the remaining apple around an L-shaped tile wall and shelf")
	arena.free()


func test_sealed_goods_and_pickup_side() -> void:
	var arena := fixture()
	var ring: Array[Vector2i] = []
	for i in 7:
		ring.append(Vector2i(i, 0))
		ring.append(Vector2i(i, 6))
	for i in range(1, 6):
		ring.append(Vector2i(0, i))
		ring.append(Vector2i(6, i))
	wall_tiles(arena, ring)
	start_fixture(arena)
	var npc := arena.contestants[0]
	npc.position = Vector2(460, 287)
	await physics_frame
	await physics_frame
	npc.active = true
	var sealed := npc.cart.spawn_item(arena.products[0], Vector2(240, 240))
	var against_wall := npc.cart.spawn_item(arena.products[0], Vector2(363, 287))
	check(is_inf(arena.navigation.distance(npc.position, sealed.position, npc.cart.pickup_radius)), "A sealed product has no reachable pickup side")
	check(is_finite(arena.navigation.distance(npc.position, against_wall.position, npc.cart.pickup_radius)), "Reach a legal pickup point beside the wall")
	for tick in 100:
		await physics_frame
	check(npc.cart.held_items.size() == 1 and npc.target != sealed and not sealed.is_queued_for_deletion(), "Take only the accessible product and leave the sealed one")
	arena.free()


func test_no_dash_through_wall() -> void:
	var arena := fixture()
	var wall := BLOCK.instantiate() as StaticBody2D
	wall.position = Vector2(350, 300)
	arena.obstacles.add_child(wall)
	start_fixture(arena)
	var a := arena.contestants[0]
	var b := arena.contestants[1]
	a.active = true
	b.active = true
	a.position = wall.position + Vector2.LEFT * 48
	b.position = wall.position + Vector2.RIGHT * 48
	for npc in [a, b]:
		npc.cart.try_pick_up(npc.cart.spawn_item(arena.products[0], npc.position))
	a.cart.try_pick_up(a.cart.spawn_item(arena.products[1], a.position))
	a.preference = a.preference.duplicate()
	a.preference.aggression = 1.0
	a.preference.ram_margin = 0.0
	a.preference.ram_bias = 1.0
	a.preference.throw_bias = 0.0
	a.dash_distance = 240.0
	a.decide()
	check(a.action == Npc.Action.CHASE and a.cooldown == 0.0, "Approach by road instead of spending a dash on the wall")
	b.position = a.position + Vector2.UP * 65
	a.decide()
	check(a.action == Npc.Action.DASH, "Start the ram when the opponent enters a clear lane")
	arena.free()


func test_escape_past_obstacle() -> void:
	var arena := fixture()
	var block := BLOCK.instantiate() as StaticBody2D
	block.position = Vector2(252, 310)
	arena.obstacles.add_child(block)
	start_fixture(arena)
	var guard := arena.contestants[2]
	var threat := arena.contestants[3]
	guard.position = Vector2(303, 310)
	threat.position = Vector2(405, 310)
	for i in 9:
		guard.cart.try_pick_up(guard.cart.spawn_item(arena.products[0], guard.position))
	await physics_frame
	await physics_frame
	guard.active = true
	threat.active = true
	threat.set_physics_process(false)
	threat.linear_velocity = Vector2.LEFT * 180
	guard.decide()
	check(guard.action == Npc.Action.RETREAT and not arena.navigation.path(guard.position, guard.retreat_point).is_empty(),
		"The loaded shopper selects a reachable escape around the obstacle")
	threat.linear_velocity = Vector2.ZERO
	var gap := guard.position.distance_to(threat.position)
	for tick in 72:
		await physics_frame
	check(guard.position.distance_to(threat.position) > gap + 20, "Actually open a gap when straight back is obstructed")
	arena.free()


func test_blocked_by_traffic() -> void:
	var arena := fixture()
	start_fixture(arena)
	# A temporary traffic jam is intentionally absent from the static grid.
	var traffic := RigidBody2D.new()
	traffic.freeze = true
	traffic.position = Vector2(355, 305)
	var collider := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = Vector2(32, 256)
	collider.shape = shape
	traffic.add_child(collider)
	arena.add_child(traffic)
	var npc := arena.contestants[0]
	npc.position = Vector2(300, 305)
	var blocked := npc.cart.spawn_item(arena.products[0], Vector2(420, 305))
	var alternative := npc.cart.spawn_item(arena.products[0], Vector2(85, 305))
	await physics_frame
	await physics_frame
	npc.active = true
	npc.decide()
	check(npc.target == blocked, "A temporary obstruction first looks like an open route")
	var backed_off := false
	var changed_target := false
	for tick in 7 * Engine.physics_ticks_per_second:
		await physics_frame
		backed_off = backed_off or npc.backoff_left > 0
		if npc.target == alternative:
			changed_target = true
			break
	check(backed_off and changed_target, "After driving into traffic the cart backs off, retries and chooses the alternative")
	var expiry: float = npc.ignored_until.get(blocked.get_instance_id(), 0.0)
	check(expiry > npc.drive_time and expiry <= npc.drive_time + 2.0, "Ignore only the failed target for two seconds")
	traffic.queue_free()
	for tick in 5 * Engine.physics_ticks_per_second:
		await physics_frame
		if npc.cart.held_items.size() == 2:
			break
	check(npc.cart.held_items.size() == 2, "Collect both goods once traffic clears and the failed target becomes eligible again")
	arena.free()


func run() -> void:
	await test_detour_choice()
	await test_sealed_goods_and_pickup_side()
	test_no_dash_through_wall()
	await test_escape_past_obstacle()
	await test_blocked_by_traffic()
	if failures == 0:
		print("navigation: obstacle scenarios passed")
	quit(1 if failures else 0)

extends "res://tests/gameplay_test.gd"

const Arena := preload("res://scripts/levels/market_round.gd")
const MARKET := preload("res://scenes/levels/npc_market.tscn")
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
	# Each scenario supplies its own walls and lanes, independent of the demo layout.
	arena.spawner.enable_shelves = false
	var obs := Node2D.new()
	obs.name = "Obstacles"
	arena.obstacles = obs
	arena.obstacles_enabled = true
	arena.add_child(obs)
	arena.spawner.editable_config().scatter_product_count = 0
	arena.random_seed = 23
	arena.arena_size = Vector2i(720, 512)
	arena.spawn_rect = Rect2()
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
	atlas.texture = preload("res://asserts/texture/gd_icon.svg")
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
	for i in 3:
		npc.cart.try_pick_up(npc.cart.spawn_item(arena.products[0], npc.position))
	sealed.data = arena.products[1]
	npc.decide()
	check(npc.cart.used_slots() == 4 and npc.action == Npc.Action.PATROL and npc.target != sealed,
		"A full shopper never discards cargo for an unreachable upgrade")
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


func test_overtake(aggressive: bool, stunned: bool) -> void:
	var arena := fixture()
	start_fixture(arena)
	var rear := arena.contestants[0]
	var front := arena.contestants[1]
	rear.position = Vector2(210, 300)
	front.position = Vector2(288, 300)
	rear.preference = rear.preference.duplicate()
	rear.preference.aggression = 1.0 if aggressive else 0.0
	rear.preference.guard_bias = 0.5
	var item := rear.cart.spawn_item(arena.products[0], Vector2(488, 300))
	await physics_frame
	await physics_frame
	rear.active = true
	front.active = true
	front.set_physics_process(false)
	if stunned:
		front.stun(2.0)
	var squeeze_ticks := 0
	var passed := false
	var max_side := 0.0
	var passed_by_steering := false
	for tick in 5 * Engine.physics_ticks_per_second:
		# Simulate a slow shopper in the aisle, including uninterrupted forward progress.
		if not stunned:
			front.linear_velocity = Vector2.RIGHT * 32
		await physics_frame
		squeeze_ticks += int(rear.traffic.mode == rear.Traffic.Mode.SQUEEZE)
		passed_by_steering = passed_by_steering or rear.traffic.mode == rear.Traffic.Mode.PASS
		max_side = maxf(max_side, absf(rear.position.y - 300))
		passed = passed or rear.position.x > front.position.x + rear.cart_radius()
		if not rear.cart.held_items.is_empty():
			break
	check(passed and passed_by_steering and max_side >= rear.cart_radius() and rear.cart.held_items.size() == 1,
		"Pass the blocking shopper and actually pick up the item (aggressive=%s, stunned=%s)" % [aggressive, stunned])
	check(not is_instance_valid(item) or item.is_queued_for_deletion(), "The original item was picked up")
	if aggressive:
		check(squeeze_ticks > 0 and squeeze_ticks <= ceili(rear.squeeze_seconds * Engine.physics_ticks_per_second) + 1,
			"Even while both carts move, squeeze for at most one window per encounter")
	else:
		check(squeeze_ticks == 0, "Cautious drivers choose a free side straight away")
	arena.free()


func one_lane() -> Arena:
	var arena := fixture()
	# A 32 px aisle between walls is wide enough for one 26 px cart.
	var cells: Array[Vector2i] = []
	for x in range(4, 11):
		cells.append(Vector2i(x, 3))
		cells.append(Vector2i(x, 5))
	wall_tiles(arena, cells)
	start_fixture(arena)
	return arena


func test_one_lane_meeting(simultaneous: bool) -> void:
	var arena := one_lane()
	var inside := arena.contestants[1]
	var entering := arena.contestants[0]
	inside.position = Vector2(197, 272)
	entering.position = Vector2(539, 272) # Symmetric distances from the two entrances.
	for npc in [inside, entering]:
		npc.patrol_speed = 170
		npc.preference = npc.preference.duplicate()
		npc.preference.aggression = 0
	await physics_frame
	await physics_frame
	inside.active = true
	inside.set_action(Npc.Action.PATROL)
	inside.patrol_point = Vector2(635, 272)
	# Deliberately give the later arrival the lower seat number.
	if not simultaneous:
		for tick in 90:
			await physics_frame
			if inside.position.x >= 315:
				break
	entering.active = true
	entering.set_action(Npc.Action.PATROL)
	entering.patrol_point = Vector2(195, 272)
	var yielded := false
	var yielding_cart := inside if simultaneous else entering
	var inside_exited := false
	var other_exited := false
	for tick in 8 * Engine.physics_ticks_per_second:
		await physics_frame
		yielded = yielded or yielding_cart.traffic.mode == yielding_cart.Traffic.Mode.YIELD
		inside_exited = inside_exited or inside.position.x > 502
		other_exited = other_exited or entering.position.x < 240
		if inside_exited and other_exited:
			break
	check(yielded and inside_exited and other_exited,
		"Give priority to entry time, then seat order, and let both carts clear the aisle (simultaneous=%s)" % simultaneous)
	arena.free()


func test_player_in_lane() -> void:
	var arena := one_lane()
	var npc := arena.contestants[0]
	var player := preload("res://scenes/characters/player.tscn").instantiate() as MarketCharacter
	player.position = Vector2(540, 272)
	player.cart.items_parent = arena.items
	arena.add_child(player)
	arena.shoppers.append(player)
	npc.position = Vector2(197, 272)
	await physics_frame
	await physics_frame
	npc.active = true
	npc.set_action(Npc.Action.PATROL)
	npc.patrol_point = Vector2(635, 272)
	var player_driving := false
	var yielded := false
	for tick in 9 * Engine.physics_ticks_per_second:
		await physics_frame
		player_driving = player_driving or npc.position.x > 320
		if player_driving:
			player.drive(Vector2.LEFT, 1.0 / Engine.physics_ticks_per_second, 90.0)
		yielded = yielded or npc.traffic.mode == npc.Traffic.Mode.YIELD
		if player.position.x < 238:
			break
	check(yielded and player.position.x < 238, "The NPC yields even with earlier entry so a manually driven player can pass")
	arena.free()


func test_stopped_cart_in_lane() -> void:
	var arena := one_lane()
	var rear := arena.contestants[2]
	var stopped := arena.contestants[0]
	rear.position = Vector2(200, 272)
	stopped.position = Vector2(360, 272)
	var blocked := rear.cart.spawn_item(arena.products[0], Vector2(502, 272))
	await physics_frame
	await physics_frame
	rear.active = true
	var furthest := rear.position.x
	var backed_up := false
	var offered_alternative := false
	for tick in 8 * Engine.physics_ticks_per_second:
		await physics_frame
		furthest = maxf(furthest, rear.position.x)
		if rear.traffic.mode == rear.Traffic.Mode.FOLLOW and not offered_alternative:
			rear.cart.spawn_item(arena.products[0], Vector2(70, 272))
			offered_alternative = true
		backed_up = backed_up or rear.position.x < furthest - 12.0
		if not rear.cart.held_items.is_empty():
			break
	check(offered_alternative and backed_up and rear.cart.held_items.size() == 1 and is_instance_valid(blocked)
		and not blocked.is_queued_for_deletion(), "A stopped cart in a narrow aisle makes the follower back out and take another item")
	arena.free()


func test_margin_clip_recovers_from_wait() -> void:
	var arena := fixture()
	var shelf := BLOCK.instantiate() as StaticBody2D
	shelf.position = Vector2(360, 256)
	arena.obstacles.add_child(shelf)
	start_fixture(arena)
	var npc := arena.contestants[0]
	await physics_frame
	# 将 NPC 放在障碍物膨胀边距内（未穿透实体外框，但处于 clearance 内部），模拟贴墙挤压后的极端位置。
	var clipped := shelf.position + Vector2.LEFT * (32.0 + npc.cart_radius() * 0.5)
	for offset_x in range(20, 60, 2):
		var candidate := shelf.position + Vector2.LEFT * offset_x
		if arena.navigation.clear_segment(candidate, candidate, false) and not arena.navigation.clear_segment(candidate, candidate, true):
			clipped = candidate
			break
	npc.position = clipped
	await physics_frame
	npc.active = true
	check(not arena.navigation.clear_segment(npc.global_position, npc.global_position, true),
		"Test starts with NPC clipped inside obstacle clearance margin")
	npc.decide()
	check(npc.action != Npc.Action.WAIT, "Clipped NPC escapes clearance margin instead of freezing in WAIT")
	for tick in 3 * Engine.physics_ticks_per_second:
		await physics_frame
		if arena.navigation.clear_segment(npc.global_position, npc.global_position, true):
			break
	check(arena.navigation.clear_segment(npc.global_position, npc.global_position, true) and npc.action != Npc.Action.WAIT,
		"NPC physically drives back into clear navigable space without endless WAIT")
	# 所有巡逻点被 ignored_until 临时屏蔽时也不应陷入 WAIT 死锁。
	for y in arena.navigation.grid.region.size.y:
		for x in arena.navigation.grid.region.size.x:
			npc.ignored_until[Vector2i(x, y)] = npc.drive_time + 10.0
	npc.set_action(Npc.Action.WAIT)
	npc.decide()
	check(npc.action == Npc.Action.PATROL, "Patrol fallback recovers when all navigation cells are temporarily ignored")
	arena.free()


func run() -> void:
	await test_detour_choice()
	await test_sealed_goods_and_pickup_side()
	test_no_dash_through_wall()
	await test_escape_past_obstacle()
	await test_blocked_by_traffic()
	await test_overtake(false, false)
	await test_overtake(false, true)
	await test_overtake(true, false)
	await test_one_lane_meeting(false)
	await test_one_lane_meeting(true)
	await test_player_in_lane()
	await test_stopped_cart_in_lane()
	await test_margin_clip_recovers_from_wait()
	if failures == 0:
		print("navigation: obstacle scenarios passed")
	await finish_suite(1 if failures else 0)

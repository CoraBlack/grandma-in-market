extends "res://tests/gameplay_test.gd"

const Market := preload("res://scenes/levels/npc_market.tscn")
const Arena := preload("res://scripts/levels/market_round.gd")
const Npc := preload("res://scripts/characters/npc_grandma/npc_grandma.gd")
const APPLE := preload("res://resources/items/apple.res")

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await _check_opening(23)
	await _check_opening(61)
	await _check_opening(851)
	await _check_close_traffic_and_leaders()
	if failures == 0:
		print("competitive_ai: opening coverage, close-quarter yielding and leader pressure passed")
	await finish_suite(1 if failures else 0)


func _check_opening(seed_value: int) -> void:
	var arena := Market.instantiate() as Arena
	arena.random_seed = seed_value
	root.add_child(arena)
	arena._physics_process(arena.remaining)
	var zones: Array[Dictionary] = arena.contestants[0].market_zones
	var assigned := {}
	var destinations: Dictionary[Npc, Dictionary] = {}
	for npc in arena.contestants:
		if npc.opening_zone_index >= 0:
			var zone: Dictionary = zones[npc.opening_zone_index]
			destinations[npc] = zone
			assigned[zone.category] = int(assigned.get(zone.category, 0)) + 1
	_check(assigned.size() == 2 and assigned.get(ShopItemData.Category.FRESH) == 2
		and assigned.get(ShopItemData.Category.APPLIANCE) == 2, "Opening scouts split across the two distant zones")
	var first_arrivals := {}
	var frames := 15 * Engine.physics_ticks_per_second
	for frame in frames:
		await physics_frame
		for npc in destinations:
			var zone := destinations[npc]
			var rect: Rect2 = zone.rect
			if rect.has_point(npc.global_position) and not first_arrivals.has(zone.category):
				first_arrivals[zone.category] = float(frame + 1) / Engine.physics_ticks_per_second
		if first_arrivals.size() == 2:
			break
	print("Seed %d opening arrivals %s" % [seed_value, str(first_arrivals)])
	_check(first_arrivals.size() == 2, "Scouts actually reach both assigned zones during the first 15 seconds")
	arena.free()
	await process_frame


func _check_close_traffic_and_leaders() -> void:
	var arena := Market.instantiate() as Arena
	arena.spawner.enable_shelves = false
	arena.spawner.editable_config().initial_free_carts = 0
	root.add_child(arena)
	arena.set_physics_process(false)
	var observer := arena.contestants[0]
	var challenger := arena.contestants[1]
	var leader := arena.contestants[2]
	for npc in [observer, challenger, leader]:
		npc.active = true
		npc.decision_left = 10.0
	observer.preference = observer.preference.duplicate() as NpcPreference
	observer.preference.aggression = 0.0
	observer.position = Vector2(1080, 930)
	challenger.position = Vector2(1124, 930)
	leader.position = Vector2(1430, 930)
	for frame in ceili(0.85 * Engine.physics_ticks_per_second):
		await physics_frame
	_check(challenger in observer.crowd.boxed, "Detect a tight encounter before a long standoff")
	observer.decide()
	_check(observer.action == Npc.Action.DISPERSE, "A peaceful NPC chooses to make space")
	for frame in ceili(1.4 * Engine.physics_ticks_per_second):
		await physics_frame
	_check(observer.position.distance_to(challenger.position) >= 120.0, "The yielding NPC creates a physical gap")

	observer.position = Vector2(1120, 930)
	challenger.position = Vector2(1010, 930)
	leader.position = Vector2(1230, 930)
	for npc in [observer, challenger, leader]:
		npc.linear_velocity = Vector2.ZERO
	observer.preference.aggression = 1.0
	observer.preference.guard_bias = 0.1
	observer.preference.pressure_weight = 1.0
	observer.preference.target_value_bias = 1.0
	observer.preference.ram_bias = 0.0
	observer.preference.throw_bias = 1.0
	observer.set_action(Npc.Action.WAIT)
	var cargo := APPLE.duplicate() as ShopItemData
	cargo.price = 8.0
	cargo.discount_percent = 100
	observer.cart.try_pick_up(observer.cart.spawn_item(APPLE, observer.global_position))
	challenger.cart.try_pick_up(challenger.cart.spawn_item(cargo, challenger.global_position))
	leader.cart.try_pick_up(leader.cart.spawn_item(cargo, leader.global_position))
	leader.settled_score_cents = 5000
	observer.best_score = 0.0
	observer.best_action = Npc.Action.WAIT
	observer.consider_opponent(challenger)
	observer.consider_opponent(leader)
	_check(observer._leader_pressure(leader) > observer._leader_pressure(challenger),
		"The race considers banked value even with identical carts")
	_check(observer.best_target == leader and observer.best_action == Npc.Action.THROW,
		"Between equally reachable and loaded opponents, the NPC attacks the likely leader")
	observer.best_score = 0.0
	observer.best_action = Npc.Action.WAIT
	observer.consider_opponent(leader, false, 10000.0)
	_check(observer.best_action == Npc.Action.WAIT, "A much better pickup opportunity still outweighs denial")
	observer.round_time_left = 0.05
	_check(is_zero_approx(observer._leader_pressure(leader)), "Ignore denial when the rival has no time to cash out")
	arena.free()


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)

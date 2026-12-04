extends SceneTree

const ARENA := preload("npc_market.tscn")
const Arena := preload("npc_market.gd")
const Npc := preload("res://scripts/characters/npc_grandma/npc_grandma.gd")
const Item := preload("res://scripts/items/shop_item/shop_item.gd")
const Data := preload("res://scripts/items/shop_item/shop_item_data.gd")

var failures := 0


func _initialize() -> void:
	run_tests.call_deferred()


func check(ok: bool, description: String) -> void:
	if not ok:
		failures += 1
		push_error(description)


func make_arena(seed_value: int, field_size := Vector2i(1112, 542), count := 20) -> Arena:
	var arena: Arena = ARENA.instantiate()
	arena.random_seed = seed_value
	arena.arena_size = field_size
	arena.product_count = count
	root.add_child(arena)
	return arena


func spawn_signature(arena: Arena) -> Array:
	var layout := []
	for item: Item in arena.items.get_children():
		layout.append([item.data.resource_path, item.position])
	return layout


func round_is_consistent(arena: Arena) -> bool:
	var total := 0
	for item: Item in arena.items.get_children():
		if not item.is_queued_for_deletion():
			total += 1
	for npc in arena.contestants:
		total += npc.cart.held_items.size()
		var counts := {}
		var weight := npc.cart.empty_cart_weight
		var slots := 0
		for product in npc.cart.held_items:
			counts[product.item_name] = counts.get(product.item_name, 0) + 1
			weight += product.weight
			slots += product.slots
		for item_name in counts:
			if not ("%s×%d" % [item_name, counts[item_name]]) in npc.caption.text:
				return false
		if slots > 9 or not ("%d/9格 · 总重 %.2f kg" % [slots, weight]) in npc.caption.text:
			return false
	return total == arena.product_count


func test_arena_configuration() -> void:
	var arena := make_arena(23, Vector2i(820, 400), 87)
	var floor_rect := Rect2(Arena.FLOOR_ORIGIN, Vector2(820, 400))
	check(arena.floor_rect == floor_rect, "Apply the configured play area in pixels")
	check(arena.perimeter.polygon == PackedVector2Array([Vector2(20, 84), Vector2(840, 84),
		Vector2(840, 484), Vector2(20, 484)]), "Resize all four collision walls")
	check(arena.visible_field().encloses(floor_rect), "Fit the full resized field inside the camera")
	for npc in arena.contestants:
		check(npc.cart.ground_bounds == floor_rect.grow(-16) and floor_rect.has_point(npc.position)
			and npc.position.y > arena.spawn_area().end.y, "Use the resized entrance and patrol bounds")
	check(arena.items.get_child_count() == 87, "Scatter the requested count above the original 60-cell grid")
	var positions: Array[Vector2] = []
	for item: Item in arena.items.get_children():
		var bounds := Rect2(item.position - Vector2(11, 11), Vector2(22, 22))
		check(arena.spawn_area().encloses(bounds), "Keep the whole product inside the scatter area")
		for other in positions:
			var gap := (other - item.position).abs()
			check(maxf(gap.x, gap.y) >= 22, "Spawn products without overlapping colliders")
		positions.append(item.position)
	var layout := spawn_signature(arena)
	arena.free()
	arena = make_arena(23, Vector2i(820, 400), 87)
	check(spawn_signature(arena) == layout, "Reproduce resized layouts with the same seed and settings")
	arena.free()
	arena = make_arena(23, Vector2i(1800, 900), 0)
	check(arena.items.get_child_count() == 0 and arena.contestants.size() == 7
		and arena.is_physics_processing(), "Start an empty field with all seven shoppers")
	check(arena.visible_field().encloses(arena.floor_rect), "Fit a field larger than the viewport")
	arena.free()
	arena = make_arena(23, Vector2i(224, 128), 18)
	check(arena.items.get_child_count() == 18, "Use all available cells on the smallest field")
	arena.product_count += 1
	check(not arena.setup_error().is_empty(), "Report a count that exceeds physical capacity")
	arena.free()


func give(npc: Npc, product: Data) -> bool:
	return npc.cart.try_pick_up(npc.cart.spawn_item(product, npc.global_position))


func test_attack_preferences() -> void:
	var arena := make_arena(11, Vector2i(1112, 542), 0)
	var shopper := arena.contestants[0]
	var near_rival := arena.contestants[1]
	var rich_rival := arena.contestants[2]
	shopper.position = Vector2(480, 300)
	# Both rivals are in dash range and lie on equally accurate throw trajectories.
	near_rival.position = shopper.position + Vector2(80, -36)
	rich_rival.position = shopper.position + Vector2(-120, -27)
	for npc in [shopper, near_rival, rich_rival]:
		npc.active = true
	var apple := arena.products[0]
	var valuable: Data = apple.duplicate()
	valuable.price = 20
	valuable.discount_percent = 100
	check(give(near_rival, apple) and give(rich_rival, valuable) and give(shopper, arena.products[1]),
		"Prepare equal-weight rivals carrying different savings")
	var nearby_item := shopper.cart.spawn_item(apple, shopper.position + Vector2(32, 0))
	shopper.preference = shopper.preference.duplicate()
	var preference := shopper.preference
	preference.switch_margin = 0
	preference.value_bias = 0
	preference.crowd_bias = 0
	preference.ram_margin = 0
	preference.ram_bias = 1
	preference.throw_bias = 1
	preference.throw_cost_aversion = 0
	preference.target_value_bias = 0
	preference.aggression = 0
	shopper.decide()
	check(shopper.action == Npc.Action.PICK and shopper.target == nearby_item and shopper.cooldown == 0,
		"Zero aggression leaves an armed, heavier shopper free to shop")
	preference.aggression = 0.5
	shopper.decide()
	check(shopper.action == Npc.Action.PICK, "A good pickup can outweigh an eligible attack")
	preference.aggression = 1
	preference.throw_bias = 0
	shopper.attack_cooldown = 3.0
	shopper.decide()
	check(shopper.action == Npc.Action.DASH and shopper.best_target == near_rival,
		"An eager rammer can pass up a pickup for the closer cart")
	check(is_equal_approx(shopper.cooldown, shopper.attack_cooldown), "Ram uses the configured attack interval")
	shopper.end_dash()
	shopper.decide()
	check(shopper.action == Npc.Action.PICK, "Shop during attack cooldown")
	shopper.cooldown = 0
	preference.target_value_bias = 1
	shopper.decide()
	check(shopper.action == Npc.Action.DASH and shopper.best_target == rich_rival,
		"Value preference redirects the ram to the more valuable cart")
	shopper.end_dash()
	preference.ram_bias = 0
	preference.throw_bias = 1
	shopper.decide()
	check(shopper.action == Npc.Action.PICK, "Ram cooldown also prevents a throw")
	shopper.cooldown = 0
	shopper.decide()
	check(shopper.action == Npc.Action.THROW and shopper.best_target == rich_rival and shopper.cart.held_items.is_empty(),
		"Value preference also selects the more valuable target for an actual throw")
	check(is_equal_approx(shopper.cooldown, shopper.attack_cooldown), "Throw uses the same configured attack interval")
	arena.free()


func test_combat(arena: Arena) -> void:
	arena.set_physics_process(false)
	var a := arena.contestants[0]
	var b := arena.contestants[1]
	for npc in arena.contestants:
		npc.set_physics_process(false)
	a.active = true
	b.active = true
	var apple := arena.products[0]
	var rice := arena.products[1]
	var box: Data = apple.duplicate()
	box.slots = 8
	a.position = Vector2(280, 400)
	b.position = Vector2(310, 400)
	check(give(a, box), "Accept 8 slots in an empty cart")
	check(not give(a, rice), "Refuse 8 + 2")
	var last := a.cart.spawn_item(apple, a.global_position)
	check(a.cart.try_pick_up(last) and not b.cart.try_pick_up(last), "Allow 8 + 1 and only one claimant")
	check(a.cart.used_slots() == 9 and "苹果×2" in a.caption.text and "5.50 kg" in a.caption.text, "Pickup updates head label")
	a.cart.spill_all()
	check("空车" in a.caption.text and "5.00 kg" in a.caption.text, "Spill updates head label")
	check(give(a, rice) and give(b, apple), "Prepare unequal carts")
	a.begin_dash(Vector2.RIGHT)
	a.resolve_ram(b)
	check(b.action == Npc.Action.STUN and b.cart.held_items.is_empty() and a.cart.held_items == [rice], "Heavier attacker wins")
	b.set_action(Npc.Action.WAIT)
	check(give(b, apple), "Restock lighter attacker")
	b.begin_dash(Vector2.LEFT)
	b.resolve_ram(a)
	check(b.action == Npc.Action.STUN and b.cart.held_items.is_empty() and a.cart.held_items == [rice], "Lighter attacker spills itself")
	b.set_action(Npc.Action.WAIT)
	check(give(b, rice), "Prepare equal carts")
	a.begin_dash(Vector2.RIGHT)
	a.resolve_ram(b)
	check(a.action != Npc.Action.STUN and b.action != Npc.Action.STUN and a.shove_velocity.dot(b.shove_velocity) < 0, "Equal carts repel")
	check(a.cart.held_items == [rice] and b.cart.held_items == [rice], "Equal carts preserve cargo")

	# The projectile follows its configured directional arc, ignoring the thrower.
	a.position = Vector2(320, 270)
	b.position = Vector2(400, 234)
	await physics_frame
	await physics_frame
	check(give(a, apple), "Place a light projectile on top of the rice")
	var thrown := a.cart.throw_last(Vector2.RIGHT)
	check(thrown.data == apple and a.cart.held_items == [rice] and "7.00 kg" in a.caption.text, "LIFO throw updates total weight immediately")
	for tick in 32:
		await physics_frame
	check(b.action == Npc.Action.STUN and b.cart.held_items.is_empty(), "Actual flight hits and spills the opponent")
	check(not thrown.in_flight and thrown.can_pick_up(thrown.position, 1), "The projectile lands and can be picked up")
	check(a.action != Npc.Action.STUN and a.cart.held_items == [rice], "The thrower is excluded")
	check(is_equal_approx(b.lock_left, Npc.stun_seconds(apple.weight)) and Npc.stun_seconds(rice.weight) > b.lock_left, "Stun duration uses projectile weight")
	# A zero preference disables that action, even when an opponent is in range.
	b.set_action(Npc.Action.WAIT)
	give(b, apple)
	a.preference = a.preference.duplicate()
	a.preference.ram_bias = 0
	a.preference.throw_bias = 0
	a.cooldown = 0
	a.decide()
	check(a.action == Npc.Action.PICK and a.target is Item, "Zero attack biases still allow shopping")

	# Use a clear lane to check that a physical dash actually reaches the ram resolver.
	a.position = Vector2(200, 535)
	b.position = Vector2(275, 535)
	await physics_frame
	await physics_frame
	a.begin_dash(Vector2.RIGHT)
	for tick in 16:
		await physics_frame
		if a.action == Npc.Action.DASH:
			a.advance_dash(1.0 / 60.0)
	check(a.position.x > 200 and b.action == Npc.Action.STUN and b.cart.held_items.is_empty(), "Dash contact stuns and spills exactly the losing cart")


func test_recovery(arena: Arena) -> void:
	var attacker := arena.contestants[0]
	var victim := arena.contestants[1]
	var rice := arena.products[1]
	# The physical ram at the end of the combat fixture left the victim stunned.
	attacker.position = Vector2(600, 540)
	victim.position = Vector2(640, 540)
	victim.set_physics_process(true)
	var stun_time := victim.lock_left
	for tick in 20:
		await physics_frame
	victim.hit_by_item(rice)
	attacker.begin_dash(Vector2.RIGHT)
	attacker.resolve_ram(victim)
	check(victim.action == Npc.Action.STUN and victim.lock_left < stun_time - 0.2, "Neither another ram nor a projectile refreshes an existing stun")
	for tick in 45:
		await physics_frame
	check(victim.recovery_left > 0 and victim.action == Npc.Action.RETREAT, "Protection starts on waking and the crowded victim moves away")
	var wake_position := victim.position
	check(give(victim, arena.products[0]), "Can collect goods during recovery")
	victim.hit_by_item(rice)
	attacker.begin_dash(Vector2.RIGHT)
	attacker.resolve_ram(victim)
	check(victim.action != Npc.Action.STUN and not victim.cart.held_items.is_empty(), "Recovery blocks both attack types and retains cargo")
	for tick in 30:
		await physics_frame
	check(victim.position.distance_to(wake_position) > 20, "Recovering shopper actually leaves the clash")
	for tick in ceili(victim.recovery_seconds * Engine.physics_ticks_per_second):
		await physics_frame
	victim.hit_by_item(rice)
	check(victim.action == Npc.Action.STUN and victim.cart.held_items.is_empty(), "Attacks can stun and spill again after protection expires")


func test_opportunistic_combat(arena: Arena) -> void:
	var attacker := arena.contestants[0]
	var rival := arena.contestants[1]
	attacker.preference.ram_bias = 1.0
	attacker.preference.ram_margin = 0.0
	attacker.preference.throw_bias = 0.0
	attacker.cooldown = 0
	rival.set_physics_process(false)
	rival.set_action(Npc.Action.WAIT)
	give(rival, arena.products[0])
	attacker.position = Vector2(250, 350)
	rival.position = Vector2(950, 350)
	attacker.decide()
	check(attacker.action == Npc.Action.PICK, "Even a strong rammer shops instead of chasing across the map")
	rival.position = attacker.position + Vector2(70, 0)
	rival.recovery_left = 1.0
	attacker.decide()
	check(attacker.action == Npc.Action.PICK, "Ignore protected rivals when choosing a target")


func test_patrol() -> void:
	var arena := make_arena(7)
	arena.set_physics_process(false)
	var shoppers := arena.contestants
	# Distribute all 20 goods without creating or deleting any inventory.
	for index in arena.items.get_child_count():
		var owner := shoppers[index % shoppers.size()]
		var item: Item = arena.items.get_child(index)
		item.global_position = owner.global_position
		check(owner.cart.try_pick_up(item), "Prepare a sold-out floor")
	var shopper := shoppers[0]
	shopper.active = true
	var start := shopper.global_position
	for tick in 30:
		await physics_frame
	check(shopper.action == Npc.Action.PATROL and shopper.global_position.distance_to(start) > 15.0,
		"Move across the floor when no pickup or opponent is available")
	var waypoint := shopper.patrol_point
	shopper.decide()
	check(shopper.patrol_point == waypoint, "Keep the same destination between decision ticks")
	var count := shopper.cart.held_items.size()
	shoppers[1].global_position = shopper.global_position
	shoppers[1].cart.spill_all()
	for tick in 35:
		await physics_frame
	check(shopper.cart.held_items.size() > count, "Interrupt patrol to collect newly available goods")
	check(round_is_consistent(arena), "Patrolling and returning to shopping conserve all goods")
	arena.queue_free()
	await process_frame
	await process_frame


func run_tests() -> void:
	test_arena_configuration()
	test_attack_preferences()
	var lab := make_arena(851)
	var layout := spawn_signature(lab)
	await test_combat(lab)
	await test_recovery(lab)
	test_opportunistic_combat(lab)
	lab.queue_free()
	await process_frame
	await process_frame
	await test_patrol()
	var arena := make_arena(851)
	check(layout == spawn_signature(arena), "Same seed must reproduce all item types and positions")
	check(arena.contestants.size() == 7 and arena.items.get_child_count() == 20, "Spawn seven shoppers and twenty products")
	var entry: Array[Vector2] = []
	for npc in arena.contestants:
		entry.append(npc.position)
	for tick in 179:
		await physics_frame
	check(arena.phase == Arena.Phase.READY, "Wait three seconds before starting")
	for index in entry.size():
		var npc := arena.contestants[index]
		check(npc.position == entry[index] and npc.cart.held_items.is_empty() and not npc.active, "All shoppers stay still during countdown")
	for tick in 3:
		await physics_frame
	check(arena.phase == Arena.Phase.SHOPPING and arena.remaining > 59.9, "Begin a full sixty-second round")
	var seen := {}
	var consistent := true
	var last_positions: Array[Vector2] = []
	var still_seconds := 0
	var longest_still := 0
	for tick in 3602:
		await physics_frame
		consistent = consistent and round_is_consistent(arena)
		for npc in arena.contestants:
			seen[npc.action] = true
		if tick >= 1800 and tick % 60 == 0:
			var moved := false
			for i in last_positions.size():
				if arena.contestants[i].position.distance_to(last_positions[i]) > 3.0:
					moved = true
			still_seconds = 0 if moved or last_positions.is_empty() else still_seconds + 1
			longest_still = maxi(longest_still, still_seconds)
			last_positions.clear()
			for npc in arena.contestants:
				last_positions.append(npc.position)
	check(longest_still < 3, "Shoppers must not all stand still through the second half")
	check(consistent, "All 20 goods conserved, carts within capacity and weights displayed through the entire round")
	check(seen.has(Npc.Action.PICK) and seen.has(Npc.Action.DASH) and seen.has(Npc.Action.THROW) and seen.has(Npc.Action.STUN), "Seeded match exhibits shopping and both forms of combat")
	check(arena.phase == Arena.Phase.FINISHED and arena.results.visible, "Finish and show standings")
	for npc in arena.contestants:
		var rank := 1
		for rival in arena.contestants:
			if rival.cart.savings_cents() > npc.cart.savings_cents():
				rank += 1
		check(("%d　%s　¥%.2f" % [rank, npc.preference.nickname, npc.cart.savings_cents() / 100.0]) in arena.results.text, "Rank by current cargo, sharing ties")
	var final_goods := spawn_signature(arena)
	for tick in 15:
		await physics_frame
	check(final_goods == spawn_signature(arena), "Freeze the field at closing")
	if failures == 0:
		print("npc_market: seven shoppers, combat fixtures and a full 60-second round passed")
	quit(1 if failures else 0)

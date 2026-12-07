extends "res://tests/gameplay_test.gd"

const Keyboard := preload("res://tests/keyboard_input.gd")

const ARENA := preload("npc_market.tscn")
const Arena := preload("npc_market.gd")
const Npc := preload("res://scripts/characters/npc_grandma/npc_grandma.gd")
const Character := preload("res://scripts/characters/market_character.gd")
const PLAYER := preload("res://scenes/characters/player.tscn")
const Item := preload("res://scripts/items/shop_item/shop_item.gd")
const Data := preload("res://scripts/items/shop_item/shop_item_data.gd")

var failures := 0


func _initialize() -> void:
	run_tests.call_deferred()


func check(ok: bool, description: String) -> void:
	if not ok:
		failures += 1
		push_error(description)


func make_arena(seed_value: int, field_size := Vector2i(1112, 542), count := 20, authored_obstacles := true) -> Arena:
	var arena: Arena = ARENA.instantiate()
	arena.random_seed = seed_value
	arena.arena_size = field_size
	arena.product_count = count
	if not authored_obstacles:
		for block in arena.obstacles.get_children():
			block.free()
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
	if arena.carts:
		for child in arena.carts.get_children():
			var free_cart := child as MarketCart
			if free_cart and not free_cart.is_queued_for_deletion() and not free_cart.is_attached():
				total += free_cart.held_items.size()
	for npc in arena.contestants:
		if not arena.floor_rect.has_point(npc.global_position):
			return false
		var counts := {}
		var own_weight := npc.cart.empty_cart_weight
		var total_weight := npc.cart.empty_cart_weight
		var slots := 0
		if npc.cart.item_rects.size() != npc.cart.held_items.size():
			return false
		total += npc.cart.held_items.size()
		for index in npc.cart.held_items.size():
			var product := npc.cart.held_items[index]
			var rect := npc.cart.item_rects[index]
			var size := Vector2i(product.length, product.width)
			if not Rect2i(Vector2i.ZERO, npc.cart.grid_size).encloses(rect) or (rect.size != size and rect.size != Vector2i(size.y, size.x)):
				return false
			for prior in index:
				if rect.intersects(npc.cart.item_rects[prior]):
					return false
			counts[product.item_name] = counts.get(product.item_name, 0) + 1
			own_weight += product.weight
			total_weight += product.weight
			slots += product.slots
		if npc.cart_train:
			for sub_cart in npc.cart_train.sub_carts:
				if not is_instance_valid(sub_cart) or sub_cart.item_rects.size() != sub_cart.held_items.size():
					return false
				total += sub_cart.held_items.size()
				total_weight += sub_cart.empty_cart_weight * npc.cart_train.trailer_weight_factor
				for index in sub_cart.held_items.size():
					var product := sub_cart.held_items[index]
					var rect := sub_cart.item_rects[index]
					var size := Vector2i(product.length, product.width)
					if not Rect2i(Vector2i.ZERO, sub_cart.grid_size).encloses(rect) or (rect.size != size and rect.size != Vector2i(size.y, size.x)):
						return false
					for prior in index:
						if rect.intersects(sub_cart.item_rects[prior]):
							return false
					counts[product.item_name] = counts.get(product.item_name, 0) + 1
					total_weight += product.weight
					slots += product.slots
		for item_name in counts:
			if not ("%s×%d" % [item_name, counts[item_name]]) in npc.caption.text:
				return false
		if not is_equal_approx(own_weight, npc.mass) or slots > npc.cart.slot_limit or not ("%d/%d格 · 总重 %.2f kg" % [slots, npc.cart.slot_limit, total_weight]) in npc.caption.text:
			return false
	return total == arena.product_count


func check_item_spacing(arena: Arena) -> void:
	var occupied: Array[Rect2] = []
	for item: Item in arena.items.get_children():
		var collider := item.collision_shape
		var bounds := collider.global_transform * collider.shape.get_rect()
		check(arena.spawn_area().encloses(bounds), "Keep the actual product collider inside the scatter area")
		for other in occupied:
			# Allow for rounding when two colliders are exactly two pixels apart.
			check(not bounds.grow(2.0 - 0.0001).intersects(other), "Leave two pixels between product colliders")
		occupied.append(bounds)


func check_full_scatter_grid(collider_size: Vector2) -> void:
	var arena := make_arena(23, Vector2i(224, 128), 0)
	var area := arena.spawn_area()
	var columns := floori(area.size.x / (collider_size.x + 2.0))
	var rows := floori(area.size.y / (collider_size.y + 2.0))
	arena.product_count = columns * rows
	var issue := arena.setup_error()
	check(issue.is_empty(), "Accept a field filled exactly to capacity")
	if issue.is_empty():
		arena.scatter_products()
		check(arena.items.get_child_count() == columns * rows, "Fill every available cell")
		check_item_spacing(arena)
	arena.product_count += 1
	check(not arena.setup_error().is_empty(), "Reject one product beyond capacity")
	arena.free()


func test_obstacles() -> void:
	var arena := make_arena(23, Vector2i(1920, 1080), 0)
	arena.set_physics_process(false)
	check(arena.obstacle_bounds.size() == arena.obstacles.get_child_count(), "Enable the authored static blocks on the full field")
	var block: StaticBody2D = arena.obstacles.get_child(0)
	var collider: CollisionShape2D = block.get_node("CollisionShape2D")
	var blocked := collider.global_transform * collider.shape.get_rect()
	var sprite: Sprite2D = block.get_node("Sprite2D")
	check(blocked.size == Vector2(64, 64) and (sprite.global_transform * sprite.get_rect()) == blocked,
		"The 64-pixel icon matches the obstacle collider")
	var center := block.global_position
	var cart := arena.contestants[0]
	cart.active = true
	cart.set_physics_process(false)
	cart.position = center + Vector2.LEFT * 80
	var item := cart.cart.spawn_item(arena.products[0], center + Vector2.RIGHT * 80)
	await physics_frame
	await physics_frame
	cart.linear_velocity = Vector2.RIGHT * 400
	item.linear_velocity = Vector2.LEFT * 500
	for tick in 25:
		await physics_frame
	var cart_shape: CollisionShape2D = cart.get_node("CollisionShape2D")
	var cart_bounds := cart_shape.global_transform * cart_shape.shape.get_rect()
	check(block.global_position == center and absf(blocked.position.x - cart_bounds.end.x) < 2.0,
		"The moving cart stops at the left face without displacing the static block")
	var item_bounds := item.collision_shape.global_transform * item.collision_shape.shape.get_rect()
	check(absf(item_bounds.position.x - blocked.end.x) < 2.0, "A ground product stops at the opposite face")
	arena.free()

	arena = ARENA.instantiate()
	arena.arena_size = Vector2i(320, 256)
	arena.product_count = 58
	arena.random_seed = 23
	block = arena.obstacles.get_child(0)
	block.position = Vector2(110, 180)
	arena.obstacles.get_child(1).position = Vector2(210, 300) # Partly inside the entrance strip.
	arena.obstacles.get_child(2).position = Vector2(326, 180) # Partly outside the right wall.
	root.add_child(arena)
	check(block.visible and not block.get_node("CollisionShape2D").disabled, "Keep a repositioned block active inside the resized arena")
	for i in range(1, arena.obstacles.get_child_count()):
		var inactive: StaticBody2D = arena.obstacles.get_child(i)
		check(not inactive.visible and inactive.get_node("CollisionShape2D").disabled, "Hide and disable blocks crossing the entrance or a wall")
	collider = block.get_node("CollisionShape2D")
	blocked = collider.global_transform * collider.shape.get_rect()
	check(arena.items.get_child_count() == arena.product_count, "Scatter all requested goods around the block")
	for product: Item in arena.items.get_children():
		var footprint := product.collision_shape.global_transform * product.collision_shape.shape.get_rect()
		check(not footprint.intersects(blocked), "Keep the whole product collider outside the moved block")
	var grid := arena.scatter_grid_limits()
	arena.product_count = grid.x * grid.y
	check(not arena.setup_error().is_empty(), "Occupied cells reduce the field's reported capacity")
	arena.free()


func test_pickup_behind_obstacle() -> void:
	var arena := make_arena(23, Vector2i(1920, 1080), 0)
	arena.set_physics_process(false)
	var npc := arena.contestants[0]
	var block: StaticBody2D = arena.obstacles.get_child(0)
	npc.freeze_mode = RigidBody2D.FREEZE_MODE_STATIC
	npc.position = block.position + Vector2.LEFT * 150
	npc.cart.spawn_item(arena.products[0], block.position + Vector2.RIGHT * 150)
	await physics_frame
	await physics_frame
	npc.active = true
	for tick in 5 * Engine.physics_ticks_per_second:
		await physics_frame
		if not npc.cart.held_items.is_empty():
			break
	check(npc.cart.held_items == [arena.products[0]], "Drive around the block and collect the apple within five seconds")
	arena.free()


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
		var caption_rect := npc.caption.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, npc.caption.size)
		var sprite_rect := npc.icon.get_global_transform_with_canvas() * npc.icon.get_rect()
		check(caption_rect.size.is_equal_approx(npc.caption.size) and not caption_rect.intersects(sprite_rect),
			"The overhead camera keeps inventory captions legible and clear of each shopper")
	check(arena.items.get_child_count() == 87, "Scatter the requested count above the original 60-cell grid")
	check_item_spacing(arena)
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
	var sample: Item = Character.Interaction.ITEM_SCENE.instantiate()
	var shape := sample.collision_shape.shape as RectangleShape2D
	var original_size := shape.size
	check_full_scatter_grid(original_size)
	# Vary the scene's shared shape in memory for one synchronous fixture.
	shape.size = Vector2(38, 10)
	check_full_scatter_grid(shape.size)
	shape.size = original_size
	sample.free()


func give(npc: Character, product: Data) -> bool:
	return npc.cart.try_pick_up(npc.cart.spawn_item(product, npc.global_position))


func test_upgrade_cart(seat: int) -> void:
	var arena := make_arena(23, Vector2i(1112, 542), 0, false)
	var shopper := arena.contestants[seat]
	var rival := arena.contestants[(seat + 1) % arena.contestants.size()]
	shopper.active = true
	var apple := arena.products[0]
	var rice := arena.products[1]
	give(shopper, rice)
	for i in 2:
		give(shopper, apple)
	var before := shopper.cart.savings_cents()
	var item := shopper.cart.spawn_item(rice, shopper.position + Vector2.UP * 100)
	shopper.set_action(Npc.Action.PATROL)
	shopper.decide()
	check(shopper.action == Npc.Action.SWAP and shopper.target == item and "挑货换货" in shopper.caption.text,
		"%s leaves patrol for a profitable upgrade" % shopper.preference.nickname)
	check(not shopper.cart.try_pick_up(item, true) and shopper.cart.used_slots() == 4, "No advance payment for a distant item")
	rival.position = item.position
	rival.cart.try_pick_up(item)
	check(not shopper.cart.try_pick_up(item, true) and shopper.cart.savings_cents() == before,
		"Losing a race never drops the shopper's own cargo")
	var upgrade := shopper.cart.spawn_item(rice, shopper.position)
	shopper._physics_process(1.0 / 60)
	check(upgrade.is_queued_for_deletion() and shopper.cart.used_slots() == 4
		and shopper.cart.savings_cents() == before + 700 and is_equal_approx(shopper.mass, shopper.cart.cart_weight()),
		"Arrival exchanges exactly two apples for rice and updates the physical mass")
	var dropped := 0
	for product: Item in arena.items.get_children():
		if not product.is_queued_for_deletion():
			dropped += 1
			check(product.data == apple and not shopper.cart.try_pick_up(product, true), "Do not buy back a lower-value apple")
	check(dropped == 2, "Both replaced goods remain in play")
	var same_value: Data = apple.duplicate()
	check(shopper.cart.exchange_indices(same_value).is_empty(), "Equal savings never triggers a swap")
	shopper.cart.spill_all()
	rival.cart.spill_all()
	shopper.cart.grid_size = Vector2i(3, 3)
	var box: Data = rice.duplicate()
	box.length = 2
	box.width = 2
	var premium: Data = box.duplicate()
	premium.price = box.price * 2.0
	give(shopper, box)
	give(shopper, apple)
	give(rival, premium)
	var offer := shopper.cart.spawn_item(premium, shopper.position)
	var upgrade_gain := premium.savings_cents() - box.savings_cents()
	check(Npc.Loot.net_gain(shopper.cart, rival.cart, false, 1.0) == upgrade_gain
		and Npc.Loot.net_gain(shopper.cart, rival.cart, true, 1.0) == upgrade_gain - apple.savings_cents(),
		"A grid upgrade counts the displaced square and the thrown apple separately")
	check(shopper.cart.exchange_indices(premium) == PackedInt32Array([0]) and shopper.cart.try_pick_up(offer, true)
		and shopper.cart.held_items == [apple, premium] and Npc.Loot.net_gain(shopper.cart, rival.cart, true, 1.0) == 0,
		"Exchange the obstructing square and keep the apple; throwing the new square merely to recover its equal is unprofitable")
	arena.free()


func test_loaded_defense() -> void:
	var arena := make_arena(23, Vector2i(1112, 542), 0, false)
	arena.set_physics_process(false)
	var guard := arena.contestants[2] # 专挑清静
	var fighter := arena.contestants[3] # 爱凑热闹
	var apple := arena.products[0]
	var rice := arena.products[1]
	for i in 4:
		give(guard, apple)
	for i in 2:
		give(fighter, rice)
	guard.active = true
	fighter.active = true
	fighter.set_physics_process(false)
	guard.position = Vector2(42, 315)
	fighter.position = guard.position + Vector2.RIGHT * 105
	await physics_frame
	await physics_frame
	guard.set_action(Npc.Action.PATROL)
	fighter.linear_velocity = Vector2.LEFT * 180
	guard.decide()
	check(guard.action == Npc.Action.RETREAT and guard.target == fighter and "护货避让" in guard.caption.text,
		"A loaded cautious shopper interrupts patrol for an incoming heavy cart")
	check(guard.cart.ground_bounds.has_point(guard.retreat_point) and absf(guard.retreat_point.y - guard.position.y) > 40,
		"Use a route along the wall when backing straight away would hit it")
	var initial_gap := guard.position.distance_to(fighter.position)
	fighter.linear_velocity = Vector2.ZERO
	for tick in 30:
		await physics_frame
	check(guard.position.distance_to(fighter.position) > initial_gap + 5, "Drive the loaded cart away on the selected route")
	guard.set_physics_process(false)
	guard.position = fighter.position + Vector2.RIGHT * 75
	guard.linear_velocity = Vector2.LEFT * 160
	fighter.decide()
	check(fighter.action == Npc.Action.DASH and fighter.target == guard and "反击" in fighter.caption.text,
		"A full aggressive shopper can counter an approaching opponent without room for loot")
	fighter.set_action(Npc.Action.WAIT)
	fighter.cooldown = 0
	fighter.linear_velocity = Vector2.ZERO
	guard.linear_velocity = Vector2.RIGHT * 160
	fighter.decide()
	check(fighter.action != Npc.Action.CHASE and fighter.action != Npc.Action.DASH and fighter.action != Npc.Action.THROW,
		"A loaded defender leaves a departing cart alone")
	fighter.preference = fighter.preference.duplicate()
	fighter.preference.ram_bias = 0.0
	fighter.preference.throw_bias = 1.0
	guard.position = fighter.position + Vector2(80, -36)
	guard.linear_velocity = guard.position.direction_to(fighter.position) * 160.0
	fighter.decide()
	check(fighter.action == Npc.Action.AIM_THROW and fighter.countering and fighter.cart.used_slots() == 4,
		"The defender commits to a counterthrow while keeping its ammo through windup")
	fighter.advance_throw(fighter.cart.throw_rules.hold_seconds + fighter.cart.throw_rules.charge_seconds)
	check(fighter.action == Npc.Action.THROW and fighter.countering and fighter.cart.used_slots() == 2
		and (arena.items.get_child(-1) as Item).in_flight, "A full defender can also counter with a real aimed throw")
	arena.free()


func test_independent_item_race() -> void:
	var arena := make_arena(23, Vector2i(1112, 542), 0, false)
	arena.set_physics_process(false)
	var first := arena.contestants[0]
	var second := arena.contestants[1]
	for shopper in [first, second]:
		shopper.freeze_mode = RigidBody2D.FREEZE_MODE_STATIC
		shopper.preference = shopper.preference.duplicate()
		shopper.preference.aggression = 0
		shopper.preference.value_bias = 0
		shopper.preference.crowd_bias = 0
		shopper.preference.switch_margin = 0
	first.position = Vector2(320, 300)
	second.position = Vector2(680, 300)
	var apple := first.cart.spawn_item(arena.products[0], Vector2(500, 300))
	var spare := first.cart.spawn_item(arena.products[0], Vector2(500, 500))
	await physics_frame
	await physics_frame
	first.active = true
	second.active = true
	first.decide()
	second.decide()
	check(first.target == apple and second.target == apple, "A later decider can compete for the exact same apple")
	var score := second.best_score
	first.set_action(Npc.Action.PICK, spare)
	second.decide()
	check(second.target == apple and is_equal_approx(second.best_score, score), "Another shopper changing its mind has no effect on my item score")
	first.set_action(Npc.Action.WAIT)
	second.set_action(Npc.Action.WAIT)
	second.decide()
	first.decide()
	check(first.target == apple and second.target == apple, "Reversing decision order does not reserve a product")
	# Give the first selector a head start in choosing, and the second a head start in speed.
	first.set_action(Npc.Action.WAIT)
	second.set_action(Npc.Action.WAIT)
	first.decide()
	second.decide()
	second.linear_velocity = second.position.direction_to(apple.position) * 240.0
	for tick in 120:
		await physics_frame
		if not second.cart.held_items.is_empty():
			break
	check(second.cart.held_items.size() == 1 and first.cart.held_items.is_empty() and (not is_instance_valid(apple) or apple.is_queued_for_deletion()),
		"The shopper arriving first takes the contested item exactly once")
	for tick in 15:
		await physics_frame
		if first.target == spare:
			break
	check(first.target == spare and not spare.is_queued_for_deletion(), "The runner-up retargets the remaining goods")
	arena.free()


func test_independent_combat_observations() -> void:
	var arena := make_arena(23, Vector2i(1112, 542), 0, false)
	var observer := arena.contestants[0]
	var carrier := arena.contestants[1]
	var third := arena.contestants[2]
	for npc in [observer, carrier, third]:
		npc.active = true
	observer.position = Vector2(170, 300)
	carrier.position = Vector2(630, 300)
	third.position = Vector2(960, 300)
	observer.preference = observer.preference.duplicate()
	observer.preference.switch_margin = 0
	observer.preference.ram_bias = 0 # Observe the rival without initiating a ram.
	give(carrier, arena.products[0])
	observer.decide()
	var score := observer.best_score
	third.set_action(Npc.Action.HUNT, carrier)
	observer.decide()
	check(observer.action == Npc.Action.SHADOW and observer.target == carrier and is_equal_approx(observer.best_score, score),
		"A stationary third shopper privately choosing the same raid target cannot affect my assessment")

	observer.preference.aggression = 0
	give(observer, arena.products[0])
	observer.position = Vector2(440, 264)
	carrier.position = Vector2(360, 300)
	carrier.set_action(Npc.Action.THROW, observer)
	observer.decide()
	check(observer.incoming_rival() == null and not observer.recently_fighting(carrier),
		"Selecting a throw target without releasing an item is not observable")
	carrier.set_action(Npc.Action.WAIT)
	carrier.linear_velocity = carrier.position.direction_to(observer.position) * 160.0
	observer.decide()
	check(observer.incoming_rival() == carrier, "A cart physically approaching is a threat regardless of its chosen action")
	carrier.linear_velocity = Vector2.ZERO
	carrier.cart.throw_last(Vector2.LEFT)
	observer.decide()
	check(observer.recently_fighting(carrier) and observer.incoming_rival() == null, "A visible throw going away marks activity but poses no incoming threat")
	give(carrier, arena.products[0])
	carrier.cart.throw_last(Vector2.RIGHT)
	observer.decide()
	check(observer.incoming_rival() == carrier, "Recognize an actual incoming projectile from its flight path")
	observer.position = carrier.position + Vector2(80, 18)
	observer.decide()
	check(observer.incoming_rival() == carrier, "Recognize a grazing projectile travelling over the cart")
	arena.free()


func test_spill_competition() -> void:
	var arena := make_arena(23, Vector2i(1112, 542), 0, false)
	var early := arena.contestants[0]
	var late := arena.contestants[2]
	var victim := arena.contestants[1]
	var incoming := arena.contestants[3]
	var center := Vector2(740, 300)
	for npc in [early, late, victim, incoming]:
		npc.active = true
	victim.position = center
	give(victim, arena.products[1])
	give(victim, arena.products[1])
	victim.stun(1.0)
	var left: Item = arena.items.get_child(-1)
	early.position = left.position + Vector2.UP * 10
	late.position = center + Vector2.LEFT * 300
	incoming.position = center + Vector2.DOWN * 90
	incoming.linear_velocity = Vector2.UP * 80
	var alternative := late.cart.spawn_item(arena.products[0], late.position + Vector2.LEFT * 350)
	early.decide()
	check(early.action == Npc.Action.PICK and early.target == left, "A nearby shopper still takes part in the scramble")
	late.decide()
	check(late.action == Npc.Action.PICK and late.target == alternative, "A late arrival diverts from a contested group of separate goods")
	early._physics_process(1.0 / 60)
	check(early.cart.held_items == [arena.products[1]] and left.is_queued_for_deletion(), "The near shopper actually collects spilled loot")
	arena.free()


func test_pickup_approach(start_near: bool) -> void:
	var arena := make_arena(19, Vector2i(1112, 542), 0, false)
	arena.set_physics_process(false)
	var npc := arena.contestants[0]
	var start := npc.global_position
	var distance := 470.0
	if start_near:
		give(npc, arena.products[1])
		distance = npc.cart.pickup_radius + 0.5 * npc.approach_distance
	var item := npc.cart.spawn_item(arena.products[0], start + Vector2.UP * distance)
	var initial_count := npc.cart.held_items.size()
	var fine_speed := npc.approach_speed * npc.cart.empty_cart_weight / npc.mass
	npc.active = true
	var peak_speed := 0.0
	var near_ticks := 0
	var near_peak := 0.0
	for tick in 360:
		await physics_frame
		if npc.cart.held_items.size() > initial_count:
			break
		if start_near and tick == 3:
			item.linear_velocity = Vector2.RIGHT * 360.0
		var speed := npc.linear_velocity.length()
		peak_speed = maxf(speed, peak_speed)
		if npc.global_position.distance_to(item.global_position) <= npc.cart.pickup_radius + 0.5 * npc.approach_distance:
			near_ticks += 1
			near_peak = maxf(near_peak, speed)
	check(npc.cart.held_items.size() == initial_count + 1 and npc.cart.held_items.back() == arena.products[0],
		"Reach the item and pick it up during the approach")
	check(near_ticks >= 3 and near_peak <= fine_speed + 1.0, "Spend the final approach at the load-adjusted fine speed")
	if start_near:
		check(peak_speed <= fine_speed + 1.0 and npc.position.x > start.x + 10.0,
			"Start nearby in fine approach and steer toward a displaced product")
	else:
		check(peak_speed >= npc.cruise_speed * 0.8, "Sprint toward a distant product before slowing to pick it up")
	arena.free()


func test_long_straight_drive() -> void:
	var arena := make_arena(19, Vector2i(1800, 542), 0, false)
	arena.set_physics_process(false)
	var npc := arena.contestants[0]
	npc.position = Vector2(100, 270)
	npc.cart.spawn_item(arena.products[0], npc.position + Vector2.RIGHT * 1550)
	npc.active = true
	var force_step := npc.drive_force / npc.mass / Engine.physics_ticks_per_second
	var charge_ticks := ceili(npc.charge_seconds * Engine.physics_ticks_per_second)
	var previous_speed := 0.0
	var driving_ticks := 0
	var launches := 0
	for tick in 600:
		await physics_frame
		if not npc.cart.held_items.is_empty():
			break
		var speed := npc.linear_velocity.x
		var gain := speed - previous_speed
		if gain > force_step + 1.0:
			launches += 1
			check(tick >= charge_ticks and speed > npc.cruise_speed, "The travel boost charges while driving and can exceed cruise")
		elif tick < 16 and gain > 1.0:
			driving_ticks += 1
		previous_speed = speed
	check(driving_ticks >= 12, "Ordinary driving applies bounded force on successive physics ticks from rest")
	check(launches == 1 and npc.cart.held_items.size() == 1, "Use one deliberate boost on the long run, brake and collect the item")
	arena.free()


func test_attack_preferences() -> void:
	var arena := make_arena(11, Vector2i(1112, 542), 0, false)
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
	var near_loot: Data = apple.duplicate()
	check(give(near_rival, near_loot) and give(rich_rival, valuable) and give(shopper, arena.products[1]),
		"Prepare equal-weight rivals carrying different savings")
	var nearby_item := shopper.cart.spawn_item(apple, shopper.position + Vector2(32, 0))
	shopper.preference = shopper.preference.duplicate()
	var preference := shopper.preference
	preference.switch_margin = 0
	preference.ram_weight_error = 0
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
	shopper.decide()
	check(shopper.action == Npc.Action.PICK, "Even eager drivers prefer accessible goods to an equally valuable, slower raid")
	near_loot.price = 10
	near_loot.discount_percent = 100
	valuable.price = 20
	valuable.discount_percent = 100
	preference.throw_bias = 0
	shopper.attack_cooldown = 3.0
	shopper.min_attack_score = 8.0
	shopper.decide()
	check(shopper.action == Npc.Action.PICK, "Raising the attack score threshold rules out an otherwise attractive ram")
	shopper.min_attack_score = 0.4
	shopper.dash_distance = 70.0
	shopper.decide()
	check(shopper.action == Npc.Action.CHASE and shopper.target == near_rival, "Chase until the configured dash distance")
	shopper.dash_distance = 124.0
	shopper.dash_seconds = 0.55
	shopper.decide()
	check(shopper.action == Npc.Action.DASH and shopper.best_target == near_rival and is_equal_approx(shopper.lock_left, 0.55),
		"An eager rammer can pass up a pickup for the closer cart")
	check(is_equal_approx(shopper.cooldown, shopper.attack_cooldown), "Ram uses the configured attack interval")
	shopper.set_action(Npc.Action.WAIT)
	shopper.decide()
	check(shopper.action == Npc.Action.PICK, "Shop during attack cooldown")
	shopper.cooldown = 0
	preference.target_value_bias = 1
	shopper.decide()
	check(shopper.action == Npc.Action.DASH and shopper.best_target == rich_rival,
		"Value preference redirects the ram to the more valuable cart")
	shopper.set_action(Npc.Action.WAIT)
	preference.ram_bias = 0
	preference.throw_bias = 1
	valuable.price = 80
	shopper.decide()
	check(shopper.action == Npc.Action.PICK, "Ram cooldown also prevents a throw")
	shopper.cooldown = 0
	shopper.throw_action_seconds = 0.75
	shopper.decide()
	check(shopper.action == Npc.Action.AIM_THROW and shopper.target == rich_rival and not shopper.cart.held_items.is_empty(),
		"Choose the more valuable throw target before releasing")
	shopper.advance_throw(shopper.cart.throw_rules.hold_seconds + shopper.cart.throw_rules.charge_seconds)
	check(shopper.action == Npc.Action.THROW and shopper.target == rich_rival and shopper.cart.held_items.is_empty(),
		"Value preference also selects the more valuable target for an actual throw")
	check(is_equal_approx(shopper.cooldown, shopper.attack_cooldown), "Throw uses the same configured attack interval")
	check(is_equal_approx(shopper.lock_left, 0.75), "Throw uses its own action duration")
	arena.free()


func approach(a: Character, b: Character, separation: Vector2, a_speed: float, b_speed: float, ticks: int) -> void:
	a.global_position = Vector2(400, 300)
	b.global_position = a.global_position + separation
	a.linear_velocity = Vector2.ZERO
	b.linear_velocity = Vector2.ZERO
	await physics_frame
	await physics_frame
	a.linear_velocity = Vector2.RIGHT * a_speed
	b.linear_velocity = Vector2.RIGHT * b_speed
	for tick in ticks:
		await physics_frame


func collect_spilled_item(shopper: Character, floor_items: Node2D, data: Data) -> bool:
	for item: Item in floor_items.get_children():
		if item.data == data and not item.is_queued_for_deletion():
			shopper.global_position = item.global_position + Vector2.UP * shopper.cart.pickup_radius * 0.5
			return shopper.cart.try_pick_up(item)
	return false


func test_cart_contacts(with_player: bool) -> void:
	var arena := make_arena(18, Vector2i(1112, 542), 0, false)
	arena.set_physics_process(false)
	var a: Character = arena.contestants[0]
	var b := arena.contestants[1]
	if with_player:
		a = PLAYER.instantiate()
		a.position = Vector2(400, 300)
		a.cart.items_parent = arena.items
		a.cart.ground_bounds = b.cart.ground_bounds
		arena.add_child(a)
	else:
		arena.contestants[0].active = true
	b.active = true
	# Pause decisions and timers. Real bodies continue to collide and coast.
	a.set_physics_process(false)
	b.set_physics_process(false)
	var apple := arena.products[0]
	a.cart.empty_cart_weight = 5.0 - apple.weight
	b.cart.empty_cart_weight = a.cart.empty_cart_weight
	a.deceleration = 0.0
	b.deceleration = 0.0
	b.cart.inventory_changed.emit()
	give(a, apple)
	check(b.cart.held_items.is_empty() and is_equal_approx(b.mass, b.cart.empty_cart_weight),
		"Loading one character leaves the other character's inventory and mass independent")
	give(b, apple)
	await approach(a, b, Vector2(48, 0), 230, -230, 10)
	check(a.stun_left == 0 and b.stun_left == 0 and a.linear_velocity.y * b.linear_velocity.y < 0
		and a.linear_velocity.x < b.linear_velocity.x, "A balanced head-on contact sends both carts to opposite sides")
	check(a.cart.held_items == [apple] and b.cart.held_items == [apple], "Equal carts keep their cargo")

	var ballast: Data = arena.products[1].duplicate()
	ballast.weight = 5.0
	give(b, ballast)
	check(a.mass == 5.0 and b.mass == 10.0, "Set up the 1:2 weight matchup")
	var sides := {}
	for seed_value in range(1, 9):
		a.cart.spill_rng.seed = seed_value
		b.cart.spill_rng = a.cart.spill_rng
		await approach(a, b, Vector2(36, 0), 190, 0, 7)
		var state_after_contact := a.cart.spill_rng.state
		for tick in 8:
			await physics_frame
		check(a.cart.spill_rng.state == state_after_contact, "A contact only chooses its side once")
		sides[signf(a.linear_velocity.y)] = true
		check(a.stun_left == 0 and b.stun_left == 0 and a.cart.held_items == [apple] and b.cart.held_items == [apple, ballast],
			"An underpowered attacker and its target both keep control and cargo")
		check(absf(a.linear_velocity.y) > 80.0 and a.linear_velocity.x < b.linear_velocity.x,
			"The weaker attacker gets a tangential kick and separates along the normal")
		check(b.linear_velocity.length() < 2.0, "The defender stays stable")
	check(sides.size() == 2, "Centered hits can choose either side")
	for offset_y: float in [-6.0, 6.0]:
		var state_before := a.cart.spill_rng.state
		await approach(a, b, Vector2(36, offset_y), 190, 0, 12)
		check(a.linear_velocity.y * offset_y < 0 and a.cart.spill_rng.state == state_before,
			"Offset hits follow the original passing side without drawing a random direction")
	if with_player:
		# Hold the actual throw input across a losing collision, steer, then release to throw.
		var use := InputEventAction.new()
		use.action = &"use_item"
		use.pressed = true
		root.push_input(use, true)
		check(a.cart.press_started_ms >= 0, "Begin aiming before the contact")
		a.cart.press_started_ms = Time.get_ticks_msec() - ceili(a.cart.throw_rules.hold_seconds * 1000) - 1
		await approach(a, b, Vector2(36, 0), 190, 0, 7)
		var after_hit := a.linear_velocity
		a.set_physics_process(true)
		Keyboard.send_key(KEY_W, true)
		for tick in 4:
			await physics_frame
		Keyboard.send_key(KEY_W, false)
		a.set_physics_process(false)
		use = use.duplicate()
		use.pressed = false
		root.push_input(use, true)
		var thrown := arena.items.get_child(-1) as Item
		check(a.linear_velocity.y < after_hit.y and is_instance_valid(thrown) and thrown.in_flight,
			"The player can steer and complete a held throw while sliding")
		for tick in 90:
			if not is_instance_valid(thrown) or not thrown.in_flight:
				break
			await physics_frame
		check(collect_spilled_item(a, arena.items, apple), "Recover the thrown apple")
		await process_frame
	await approach(a, b, Vector2(32, a.cart_radius() + b.cart_radius() - 0.5), 330, 0, 15)
	check(a.stun_left == 0 and b.stun_left == 0 and a.linear_velocity.x > 0, "Tangential speed cannot turn a graze into a stun")
	await approach(a, b, Vector2(30, 0), 0, -70, 15)
	check(a.position.x < 400 and is_zero_approx(a.linear_velocity.y) and is_zero_approx(b.linear_velocity.y)
		and a.stun_left == 0, "A slow heavy attacker pushes normally without a random kick")
	await approach(a, b, Vector2(36, 0), 450, 310, 15)
	check(a.stun_left == 0 and b.stun_left == 0 and a.cart.held_items == [apple] and b.cart.held_items.size() == 2,
		"A fast rear-end contact with only 140 px/s of closing speed is a graze")
	if with_player:
		Keyboard.send_key(KEY_SPACE, true)
		a.set_physics_process(true)
		for tick in 25:
			await physics_frame
		check(a.pull_indicator.visible, "Player is charging before impact")
		a.set_physics_process(false)
		await approach(a, b, Vector2(36, 0), 150, 0, 30)
		check(a.pull_indicator.visible and a.stun_left == 0 and b.stun_left == 0, "A glancing failure preserves the player's charge")
	await approach(a, b, Vector2(40, 0), -65, -400, 12)
	var expected_stun := 0.5 + 0.55 * log(10.0 * (0.6 + 400.0 / 450.0) / (5.0 * 0.6)) + 0.6 * 335.0 / 450.0
	check(is_equal_approx(a.stun_left, expected_stun) and b.stun_left == 0 and a.cart.held_items.is_empty() and b.cart.held_items.size() == 2,
		"A rear-end hit uses both closing speed and the attacker's inward speed for the stun")
	if with_player:
		for tick in 12:
			await physics_frame
		Keyboard.send_key(KEY_SPACE, false)
		check(not a.pull_indicator.visible and a.camera.zoom.is_equal_approx(a.normal_zoom), "Player stun cancels the charge and restores zoom")
		check(arena.items.get_child_count() == 1 and collect_spilled_item(b, arena.items, apple),
			"The NPC can collect the apple spilled by the player onto the arena floor")
		await process_frame
		await process_frame
		check(arena.items.get_child_count() == 0 and b.cart.held_items == [apple, ballast, apple]
			and a.cart.held_items.is_empty(), "All three products are now in the NPC cart")
	# Repeat the physical impact during the lighter character's recovery window.
	a.stun_left = 0
	a.recovery_left = 1.0
	give(a, apple)
	await approach(a, b, Vector2(55, 0), 250, -250, 12)
	check(a.stun_left == 0 and a.cart.held_items == [apple], "A protected cart keeps its cargo through another physical impact")
	a.recovery_left = 0.0
	await approach(a, b, Vector2(55, 0), 250, -250, 12)
	check(a.stun_left > 0 and a.cart.held_items.is_empty(), "An equal-speed head-on gives priority to the heavier cart after recovery")
	if with_player:
		a.stun_left = 0
		b.cart.spill_all()
		var rice := ballast
		check(collect_spilled_item(a, arena.items, rice), "The player can pick up rice spilled by the NPC")
		await process_frame
		await process_frame
		check(arena.items.get_child_count() == 3 and a.cart.held_items == [rice] and b.cart.held_items.is_empty(),
			"Four products remain across the common floor and both carts")
		# The player is carrying the ballast now. A light NPC can win the reverse matchup.
		await approach(a, b, Vector2(36, 0), 0, -400, 18)
		check(a.stun_left > 0 and a.cart.held_items.is_empty() and b.stun_left == 0,
			"A fast light NPC can stun a heavy player and spill the player's cargo")
	arena.free()


func test_attack_launch() -> void:
	var arena := make_arena(11, Vector2i(1112, 542), 0, false)
	var a := arena.contestants[0]
	var b := arena.contestants[1]
	a.position = Vector2(300, 300)
	b.position = Vector2(365, 300)
	a.active = true
	b.active = true
	a.set_physics_process(false)
	b.set_physics_process(false)
	give(a, arena.products[1])
	give(b, arena.products[0])
	a.preference = a.preference.duplicate()
	a.preference.aggression = 1.0
	a.preference.ram_bias = 1.0
	a.preference.ram_margin = 0.0
	a.preference.throw_bias = 0.0
	await physics_frame
	await physics_frame
	a.decide()
	check(a.action == Npc.Action.DASH, "AI chooses an attack launch against the loaded rival")
	for tick in 16:
		await physics_frame
	check(b.stun_left > 0 and b.cart.held_items.is_empty() and is_equal_approx(b.mass, b.cart.empty_cart_weight),
		"An actual AI dash hits the lighter cart and spilling restores its empty mass")
	arena.free()


func test_ram_boundaries() -> void:
	var rules := Character.RamRules.new()
	var result := Character.RamRules.Outcome
	check(rules.outcome(157.49, 2.0) == result.GRAZE and rules.outcome(157.5, 2.0) == result.STUN,
		"The speed cutoff includes exactly 0.35 of the reference speed")
	check(rules.outcome(250.0, 0.86999) == result.ATTACKER_SLIDES and rules.outcome(250.0, 0.87) == result.BOTH_SLIDE
		and rules.outcome(250.0, 1.14999) == result.BOTH_SLIDE and rules.outcome(250.0, 1.15) == result.STUN,
		"Resolve both power-ratio boundaries inclusively")
	check(is_equal_approx(rules.power_ratio(5, 10, 900, -100), 5.0 * 2.1 / 6.0)
		and is_equal_approx(rules.stun_duration(900, 2.0), 0.5 + 0.55 * log(2.0) + 0.9)
		and rules.stun_duration(900, 100) == 2.5, "Cap the inward and relative speeds and the final stun duration")


func test_empty_cart_cutoff() -> void:
	var arena := make_arena(23, Vector2i(1112, 542), 0, false)
	arena.set_physics_process(false)
	var a := arena.contestants[0]
	var b := arena.contestants[1]
	for npc in [a, b]:
		npc.active = true
		npc.deceleration = 0.0
		npc.set_physics_process(false)
	await approach(a, b, Vector2(36, 0), 157.4, 0, 12)
	check(b.stun_left == 0.0, "A graze just below the cutoff keeps the defender in control")
	await approach(a, b, Vector2(36, 0), 157.5, 0, 12)
	check(b.stun_left > 0.0 and a.stun_left == 0.0 and arena.items.get_child_count() == 0,
		"An equal-mass attacker at the exact cutoff can stun an empty cart without creating goods")
	arena.free()


func test_ram_estimates(seed_value: int, contact_speed: float, expect_attack: bool) -> void:
	var arena := make_arena(seed_value, Vector2i(1112, 542), 0, false)
	arena.set_physics_process(false)
	var attacker := arena.contestants[0]
	var rival := arena.contestants[1]
	for npc in [attacker, rival]:
		npc.active = true
		npc.set_physics_process(false)
		npc.deceleration = 0.0
	attacker.preference = attacker.preference.duplicate()
	attacker.preference.aggression = 1.0
	attacker.preference.ram_bias = 1.0
	attacker.preference.throw_bias = 0.0
	attacker.preference.ram_margin = 0.0
	attacker.launch_speed = contact_speed
	var cargo: Data = arena.products[0].duplicate()
	cargo.weight = attacker.cart.empty_cart_weight * 0.5
	give(rival, cargo)
	give(rival, cargo)
	await approach(attacker, rival, Vector2(70, 0), 0, 0, 2)

	# With exact weights, the attacker needs 351 px/s against a stationary cart of twice its mass.
	attacker.preference.ram_weight_error = 0.0
	var actual_win := contact_speed >= 351.0
	check(attacker.can_raid_by_ram(rival) == actual_win, "An accurate estimate predicts the real hit")
	if actual_win:
		rival.linear_velocity = Vector2.DOWN * 450
		check(not attacker.can_raid_by_ram(rival), "Reject a crossing target outside the predicted contact path")
		rival.linear_velocity = Vector2.ZERO
		attacker.deceleration = 500
		check(not attacker.can_raid_by_ram(rival), "Account for speed lost on the approach")
		attacker.deceleration = 0
		attacker.preference.ram_margin = 0.2
		check(not attacker.can_raid_by_ram(rival), "Cautious drivers reserve speed even with accurate weights")
		attacker.preference.ram_margin = 0.0
	attacker.preference.ram_weight_error = 0.3
	var estimate := attacker.estimated_ram_weight(rival)
	var rng_state := attacker.ram_rng.state
	check(attacker.can_raid_by_ram(rival) == expect_attack and expect_attack != actual_win,
		"A mistaken weight estimate reverses the decision (seed %d, estimate %.2f kg)" % [seed_value, estimate])
	attacker.drive_time += attacker.attack_cooldown - 0.01
	check(attacker.estimated_ram_weight(rival) == estimate, "Retain the estimate for the entire cooldown")
	attacker.set_action(Npc.Action.CHASE, rival)
	attacker.drive_time += 1.0
	check(attacker.estimated_ram_weight(rival) == estimate and attacker.ram_rng.state == rng_state,
		"Re-evaluation during pursuit uses the same estimate after the cooldown")
	attacker.decide()
	check((attacker.action == Npc.Action.DASH) == expect_attack, "The estimate changes the actual dash decision")
	if not expect_attack:
		# Replay the declined opportunity as a real contact to verify that it would have won.
		attacker.linear_velocity = Vector2.RIGHT * contact_speed
	for tick in 30:
		await physics_frame
	check((rival.stun_left > 0.0) == actual_win and attacker.stun_left == 0.0,
		"Real contact resolves with true mass regardless of the estimate")
	if actual_win:
		check(rival.cart.held_items.is_empty() and rival.cart.used_slots() == 0 and is_equal_approx(rival.mass, rival.cart.empty_cart_weight)
			and arena.items.get_child_count() == 2, "A winning hit empties all slots, restores empty mass and drops every piece")
		for item: Item in arena.items.get_children():
			check(item.data == cargo and not item.in_flight, "All spilled cargo becomes ordinary ground goods")
	else:
		check(rival.cart.held_items.size() == 2 and arena.items.get_child_count() == 0 and absf(attacker.linear_velocity.y) > 60,
			"The overconfident attacker slides aside while the defender keeps both items")
	attacker.set_action(Npc.Action.WAIT)
	attacker.estimated_ram_weight(rival)
	check(attacker.ram_rng.state != rng_state, "Refresh an expired estimate after pursuit ends")
	arena.free()


func test_profitable_full_cart_raid() -> void:
	var arena := make_arena(23, Vector2i(1112, 542), 0, false)
	arena.set_physics_process(false)
	var hunter := arena.contestants[3]
	var rival := arena.contestants[1]
	hunter.position = Vector2(240, 300)
	rival.position = Vector2(315, 300)
	hunter.preference = hunter.preference.duplicate()
	hunter.preference.ram_weight_error = 0
	hunter.preference.ram_margin = 0
	hunter.preference.aggression = 1
	hunter.preference.ram_bias = 1
	hunter.preference.throw_bias = 0
	var apple := arena.products[0]
	var rice := arena.products[1]
	for i in 4:
		give(hunter, apple)
	give(rival, rice)
	hunter.active = true
	rival.active = true
	rival.set_physics_process(false)
	var before := hunter.cart.savings_cents()
	hunter.decide()
	check(hunter.action == Npc.Action.DASH and hunter.target == rival and hunter.cart.used_slots() == 4,
		"A full cart can raid an isolated rival whose rice is a profitable upgrade")
	for tick in 180:
		await physics_frame
		if rice in hunter.cart.held_items:
			break
	check(hunter.cart.savings_cents() == before + 700 and rice in hunter.cart.held_items
		and rival.cart.held_items.is_empty(), "After the hit, take the spilled rice in exchange for two apples")
	arena.free()


func test_third_party_choice() -> void:
	var arena := make_arena(23, Vector2i(1112, 542), 0, false)
	var shopper := arena.contestants[3]
	var rival := arena.contestants[1]
	var third := arena.contestants[2]
	for npc in [shopper, rival, third]:
		npc.active = true
		npc.set_physics_process(false)
	shopper.position = Vector2(240, 300)
	rival.position = shopper.position + Vector2.RIGHT * 75
	third.position = rival.position + Vector2.DOWN * 90
	shopper.preference = shopper.preference.duplicate()
	shopper.preference.aggression = 1
	shopper.preference.ram_bias = 1
	shopper.preference.throw_bias = 0
	shopper.preference.ram_weight_error = 0
	shopper.preference.ram_margin = 0
	give(shopper, arena.products[1])
	var premium: Data = arena.products[0].duplicate()
	premium.price = 6
	premium.discount_percent = 100
	give(rival, premium)
	var apple := shopper.cart.spawn_item(arena.products[0], shopper.position + Vector2.UP * 24)
	third.set_action(Npc.Action.HUNT, rival)
	check(shopper.assess_contest(rival).fight_weight == 1, "A passerby's private pursuit is not evidence of a fight")
	shopper.decide()
	check(shopper.action == Npc.Action.DASH and shopper.target == rival, "Take a clearly profitable opportunity beside a passerby")
	shopper.cooldown = 0
	shopper.linear_velocity = Vector2.ZERO
	shopper.set_action(Npc.Action.WAIT)
	third.stun_left = 0.5
	check(is_equal_approx(shopper.assess_contest(rival).fight_weight, 0.5), "One visible third combatant halves the raid score")
	shopper.decide()
	check(shopper.action == Npc.Action.PICK and shopper.target == apple,
		"Pick nearby ground goods instead of joining a fight over the same prize")
	var fourth := arena.contestants[4]
	fourth.active = true
	fourth.position = rival.position + Vector2.UP * 50
	fourth.recovery_left = 0.5
	check(is_equal_approx(shopper.assess_contest(rival).fight_weight, 0.25), "Each additional observed fighter compounds the penalty")
	arena.free()


# 在开阔处贴近两秒，期间正常推进物理时钟，但让各车先观察再决定。
func test_standoff(use_player: bool, throw_only: bool, expensive: bool = false) -> void:
	var arena := make_arena(43, Vector2i(1112, 542), 0)
	arena.set_physics_process(false)
	var attacker := arena.contestants[0]
	var rival: Character = arena.contestants[1]
	var third := arena.contestants[2]
	if use_player:
		rival = PLAYER.instantiate()
		rival.cart.items_parent = arena.items
		arena.add_child(rival)
		arena.shoppers.append(rival)
	for npc in [attacker, third]:
		npc.active = true
		npc.decision_left = 10.0
		npc.preference = npc.preference.duplicate()
		npc.preference.aggression = 1
		npc.preference.guard_bias = 0.1
		npc.preference.ram_weight_error = 0
		npc.preference.ram_margin = 0
		npc.preference.ram_bias = 0 if throw_only else 1
		npc.preference.throw_bias = 1 if throw_only else 0
	if rival is Npc:
		rival.active = true
		rival.decision_left = 10.0
	attacker.position = Vector2(305, 402)
	rival.position = Vector2(388, 402)
	third.position = Vector2(337, 493)
	var apple := arena.products[0]
	var ammo: Data = apple.duplicate()
	var stock: Data = apple.duplicate()
	if expensive:
		ammo.price = 40.0
		ammo.discount_percent = 100
		stock.price = 6.0
		stock.discount_percent = 100
	for i in 4:
		give(attacker, ammo if i == 3 else apple)
		give(rival, stock)
		if i < 3:
			give(third, apple)
	var notional := Npc.Loot.rival_loss(attacker.cart, rival.cart, throw_only, 1.0)
	var net := Npc.Loot.net_gain(attacker.cart, rival.cart, throw_only, 1.0)
	check(is_equal_approx(notional, (2.0 if throw_only else 4.0) * stock.savings_cents()), "Pressure uses the expected fraction of the victim's cargo")
	check(is_equal_approx(Npc.Loot.rival_loss(attacker.cart, rival.cart, throw_only, 0.5), notional * 0.5),
		"Only credit the rival's expected loss on a hit")
	check(net <= 0.0 and (net + 0.5 * notional <= 0.0) == expensive, "Separate opportunity to score from benefit of denial")
	for tick in Engine.physics_ticks_per_second:
		await physics_frame
	check(attacker.crowd.stalled.is_empty(), "A brief encounter is not a standoff")
	for tick in ceili((attacker.crowd_delay - 1.0 + 0.3) * Engine.physics_ticks_per_second):
		await physics_frame
	check(attacker.crowd.stalled.has(rival) and attacker.crowd.stalled.has(third), "Recognize the same neighbours before halftime")
	var upgrade := attacker.cart.spawn_item(arena.products[1], attacker.position)
	attacker.decide()
	check(attacker.action == Npc.Action.SWAP and attacker.target == upgrade, "Prefer the safe upgrade even during a standoff")
	upgrade.queue_free()
	if expensive:
		third.preference.aggression = 0
		attacker.decide()
		third.decide()
		check(attacker.action == Npc.Action.DISPERSE and not attacker.cart.held_items.is_empty(),
			"Keep expensive ammo when the expected score swing is negative")
		check(third.action == Npc.Action.DISPERSE, "A peaceful personality yields instead of provoking")
	else:
		attacker.preference.pressure_weight = 0
		attacker.decide()
		check(attacker.action == Npc.Action.DISPERSE, "Setting pressure weight to zero disables denial-only attacks")
		attacker.set_action(Npc.Action.WAIT)
		attacker.preference.pressure_weight = 0.5
		rival.recovery_left = 0.4
		attacker.decide()
		check(attacker.action != Npc.Action.DASH and attacker.action != Npc.Action.AIM_THROW, "A protected scoring rival is ineligible")
		attacker.set_action(Npc.Action.WAIT)
		rival.recovery_left = 0
		attacker.decide()
		check(attacker.target == rival and attacker.pressing_score and "压分" in attacker.caption.text,
			"Challenge the equally ranked loaded opponent even with a full cart")
		third.decide()
		check(third.action == Npc.Action.DISPERSE and "避开拥堵" in third.caption.text, "A willing third attacker leaves the visible duel")
	var left_group := false
	var saw_hit := false
	for tick in 3 * Engine.physics_ticks_per_second:
		await physics_frame
		saw_hit = saw_hit or rival.stun_left > 0.0
		if third.position.distance_to(attacker.position) >= third.dispersal_distance() and third.position.distance_to(rival.position) >= third.dispersal_distance():
			left_group = true
	check(left_group, "The third cart actually opens a 160 px gap beside the obstacle")
	if not expensive:
		check(saw_hit and rival.cart.held_items.size() < 4, "The pressure attack hits and removes scoring goods")
	arena.free()


func test_throw_windup(distance: float, interrupt: bool) -> void:
	var arena := make_arena(23, Vector2i(1112, 542), 0, false)
	arena.set_physics_process(false)
	var shooter := arena.contestants[0]
	var rival := arena.contestants[1]
	for npc in [shooter, rival]:
		npc.active = true
		npc.set_physics_process(false)
	shooter.preference = shooter.preference.duplicate()
	shooter.preference.ram_bias = 0
	shooter.preference.throw_bias = 1
	shooter.preference.aggression = 1
	shooter.min_attack_score = 0
	var ammo := arena.products[0]
	give(shooter, ammo)
	give(rival, arena.products[1])
	shooter.position = Vector2(250, 300)
	rival.position = shooter.position + Vector2.RIGHT * distance
	await physics_frame
	await physics_frame
	shooter.decide()
	check(shooter.action == Npc.Action.AIM_THROW and "投掷蓄力" in shooter.caption.text
		and shooter.cart.held_items == [ammo], "Announce windup before the chosen projectile leaves the cart")
	var rules := shooter.cart.throw_rules
	shooter.set_physics_process(true)
	for tick in maxi(0, ceili(rules.hold_seconds * Engine.physics_ticks_per_second) - 1):
		await physics_frame
	check(shooter.action == Npc.Action.AIM_THROW and arena.items.get_child_count() == 0, "Even the closest throw waits for the hold threshold")
	if interrupt:
		shooter.hit_by_item(ammo, Vector2.LEFT * rules.base_speed, rules)
		for tick in 20:
			await physics_frame
		check(shooter.action == Npc.Action.STUN and arena.items.get_child_count() == 1 and not (arena.items.get_child(0) as Item).in_flight,
			"Stunning a charging NPC spills the ammo on the ground without a throw")
	else:
		for tick in 60:
			if shooter.action == Npc.Action.THROW:
				break
			await physics_frame
		check(shooter.action == Npc.Action.THROW and shooter.cart.held_items.is_empty(), "Release the actual projectile after charging")
		if shooter.action == Npc.Action.THROW:
			var shot := arena.items.get_child(-1) as Item
			if distance <= 80:
				check(shooter.throw_held_seconds < 0.29, "A nearby target only needs the initial windup")
			else:
				check(shooter.throw_held_seconds > 0.50, "A distant target requires additional charge time")
			check(is_equal_approx(shot.flight_velocity.length(), rules.speed(ammo.weight, rules.charge_at(shooter.throw_held_seconds))),
				"NPC launch speed uses the charge actually accumulated")
			shooter.set_physics_process(false)
			for tick in 30:
				await physics_frame
			check(rival.stun_left > 0.0, "Aimed near and far shots hit a real cart")
	arena.free()


func test_moving_throw_target(target_speed: float) -> void:
	var arena := make_arena(23, Vector2i(1112, 542), 0, false)
	arena.set_physics_process(false)
	var shooter := arena.contestants[0]
	var rival := arena.contestants[1]
	for npc in [shooter, rival]:
		npc.active = true
		npc.deceleration = 0
		npc.set_physics_process(false)
	shooter.position = Vector2(300, 300)
	rival.position = shooter.position + Vector2.RIGHT * 44
	var melon: Data = preload("res://resources/items/watermelon.res")
	give(shooter, melon)
	await physics_frame
	await physics_frame
	rival.linear_velocity = Vector2.RIGHT * target_speed
	var shot := shooter.cart.throw_last(Vector2.RIGHT)
	var base := shooter.cart.throw_rules.base_speed
	var relative := absf(0.75 * base / 1.36 - target_speed) / base
	var expected := (0.35 + 0.75 * log(6.0)) * (0.75 + 0.25 * clampf(relative, 0.3, 1.5))
	for tick in 30:
		await physics_frame
		if not shot.in_flight:
			break
	check(is_equal_approx(rival.stun_left, expected) and arena.items.get_child_count() == 1,
		"The same watermelon uses the empty victim's actual approach or retreat speed at impact")
	arena.free()


func test_airborne_hit(duration: float, drop_count: int) -> void:
	var arena := make_arena(19, Vector2i(1112, 542), 0, false)
	arena.set_physics_process(false)
	var shooter := arena.contestants[0]
	var near_cart := arena.contestants[1]
	var far_cart := arena.contestants[2]
	var bystander := arena.contestants[3]
	for npc in [shooter, near_cart, far_cart, bystander]:
		npc.freeze_mode = RigidBody2D.FREEZE_MODE_STATIC
		npc.set_physics_process(false)
	shooter.position = Vector2(250, 300)
	# The side of the airborne product sweeps this cart while its icon is still high.
	near_cart.position = shooter.position + Vector2(80, 18)
	far_cart.position = shooter.position + Vector2(150, 0)
	bystander.position = shooter.position + Vector2(45, 40)
	await physics_frame
	await physics_frame
	for npc in [shooter, near_cart, far_cart, bystander]:
		npc.active = true
	var apple := arena.products[0]
	var rice := arena.products[1]
	var cargo: Array[Data] = [apple, rice]
	give(shooter, apple)
	for product in cargo:
		give(near_cart, product)
	shooter.cart.throw_rules = shooter.cart.throw_rules.duplicate()
	var rules := shooter.cart.throw_rules
	rules.light_drops = Vector2i(drop_count, drop_count)
	var kept := maxi(0, cargo.size() - drop_count)
	var total_value := apple.savings_cents() + rice.savings_cents()
	var expected_prize := total_value * (float(cargo.size() - kept) / cargo.size()) - apple.savings_cents()
	check(is_equal_approx(Npc.Loot.net_gain(shooter.cart, near_cart.cart, true, 1.0), expected_prize)
		and Npc.Loot.net_gain(shooter.cart, near_cart.cart, false, 1.0) == total_value,
		"Estimate the haul separately for a throw and a ram")
	rules.base_speed *= 200.0 / (rules.speed(apple.weight, 0.0) * duration)
	rules.peak_height = 64.0
	rules.flight_seconds = duration
	var shot := shooter.cart.throw_last(Vector2.RIGHT)
	var airborne_hits: Array[bool] = []
	near_cart.stun_started.connect(func(): airborne_hits.append(shot.in_flight), CONNECT_ONE_SHOT)
	for tick in ceili(duration * Engine.physics_ticks_per_second) + 2:
		await physics_frame
		if not shot.in_flight:
			break
	var remaining := near_cart.cart.held_items.duplicate()
	check(airborne_hits == [true] and remaining.size() == kept,
		"An airborne graze stuns and drops the configured number of pieces (count %d)" % drop_count)
	var rng_state := near_cart.cart.spill_rng.state
	near_cart.hit_by_item(apple, shot.flight_velocity, rules)
	check(near_cart.cart.held_items == remaining and near_cart.cart.spill_rng.state == rng_state,
		"A protected cart skips the drop roll")
	var on_floor: Array[Data] = []
	for item: Item in arena.items.get_children():
		if item != shot and not item.is_queued_for_deletion():
			on_floor.append(item.data)
	var accounted := remaining + on_floor
	check(on_floor.size() == cargo.size() - kept and accounted.count(apple) == 1 and accounted.count(rice) == 1,
		"Each carried piece is either kept or scattered once, independently of its slot size")
	var expected_weight := near_cart.cart.empty_cart_weight
	for product in remaining:
		expected_weight += product.weight
	check(is_equal_approx(near_cart.mass, expected_weight), "The victim keeps the weight of its remaining cargo")
	check(shot.flight_elapsed < duration and not shot.in_flight and is_zero_approx(shot.icon.rotation),
		"The intercepted product drops upright before its intended landing time")
	check(shooter.stun_left == 0.0 and bystander.stun_left == 0.0 and far_cart.stun_left == 0.0,
		"Exclude the thrower, miss the bystander and stop at the first contact")
	arena.free()


func test_random_item_spill(weight: float, minimum: int, maximum: int) -> void:
	var arena := make_arena(39, Vector2i(1112, 542), 0, false)
	var victim := arena.contestants[0]
	var shopper := arena.contestants[1]
	victim.active = true
	var cargo: Array[Data] = []
	for i in 4:
		cargo.append(arena.products[0].duplicate())
	var counts := {}
	var dropped_products := {}
	var ammo: Data = arena.products[0].duplicate()
	ammo.weight = weight
	give(shopper, ammo)
	for trial in 32:
		victim.cart.spill_rng.seed = trial
		victim.stun_left = 0.0
		victim.cart.spill_all()
		for product in cargo:
			give(victim, product)
		for item in arena.items.get_children():
			item.free()
		victim.cart.cycle_selection(1 - victim.cart.selected_index)
		var rng_state := victim.cart.spill_rng.state
		check(Npc.Loot.net_gain(shopper.cart, victim.cart, true, 1.0) == 0.5 * (minimum + maximum) * cargo[0].savings_cents() - ammo.savings_cents() and victim.cart.spill_rng.state == rng_state,
			"Estimate the average haul without rolling the victim's drops")
		victim.hit_by_item(ammo, Vector2.UP * 300, shopper.cart.throw_rules)
		var amount := arena.items.get_child_count()
		counts[amount] = true
		check(amount >= minimum and amount <= maximum, "Use inclusive projectile-weight drop bounds")
		var survivors := cargo.duplicate()
		for item: Item in arena.items.get_children():
			check(item.data in survivors, "Each random drop comes from a different carried piece")
			survivors.erase(item.data)
			dropped_products[item.data] = true
			item.free()
		check(victim.cart.held_items == survivors, "Preserve the order of surviving cargo")
		if cargo[1] in survivors:
			check(victim.cart.selected_index == survivors.find(cargo[1]), "Keep a surviving selection on the same product")
	check(counts.size() == 3 and dropped_products.size() == cargo.size(),
		"Different seeds produce every allowed count and can scatter any pickup, including the oldest")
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
	box.length = 2
	box.width = 1
	a.position = Vector2(280, 400)
	b.position = Vector2(310, 400)
	check(give(a, box) and give(a, apple), "Fit a 2x1 box and an apple in an empty 2x2 cart")
	var rejected := a.cart.spawn_item(rice, a.global_position)
	var loaded_mass := a.mass
	check(not a.cart.try_pick_up(rejected) and not rejected.is_queued_for_deletion() and rejected.visible
		and a.cart.held_items == [box, apple] and a.mass == loaded_mass, "Refuse 3 + 2 without consuming the goods or changing cart mass")
	var last := a.cart.spawn_item(apple, a.global_position)
	check(a.cart.try_pick_up(last) and not b.cart.try_pick_up(last), "Allow 3 + 1 and only one claimant")
	check(a.cart.used_slots() == 4 and "苹果×3" in a.caption.text and ("%.2f kg" % a.total_train_weight()) in a.caption.text, "Pickup updates head label")
	var thrown_apple := a.cart.throw_last(Vector2.UP)
	check(thrown_apple.data == apple and a.cart.used_slots() == 3 and give(a, apple) and a.cart.used_slots() == 4,
		"Throwing from a full NPC cart frees a slot for a new pickup")
	a.cart.spill_all()
	check("空车" in a.caption.text and "10.00 kg" in a.caption.text, "Spill updates head label")
	check(give(a, rice) and give(b, apple), "Prepare unequal carts")
	a.cart.throw_rules = a.cart.throw_rules.duplicate()
	var rules := a.cart.throw_rules
	rules.stun_limits = Vector2.ZERO
	b.hit_by_item(apple, Vector2.RIGHT * 300, rules)
	check(b.vulnerable() and b.action != Npc.Action.STUN and b.cart.held_items == [apple], "Zero throw stun keeps cargo and control")
	rules.stun_limits = Vector2(0.5, 2.5)
	# The projectile follows its configured directional arc, ignoring the thrower.
	a.position = Vector2(320, 270)
	b.position = Vector2(400, 234)
	await physics_frame
	await physics_frame
	check(give(a, apple), "Place a light projectile on top of the rice")
	var thrown := a.cart.throw_last(Vector2.RIGHT)
	check(thrown.data == apple and a.cart.held_items == [rice] and "12.00 kg" in a.caption.text, "LIFO throw updates total weight immediately")
	for tick in 32:
		await physics_frame
		if not thrown.in_flight:
			break
	check(b.action == Npc.Action.STUN and b.cart.held_items.is_empty(), "Actual flight hits and spills the opponent")
	check(not thrown.in_flight and thrown.can_pick_up(thrown.position, 1), "The projectile lands and can be picked up")
	check(thrown.flight_elapsed < thrown.flight_duration and is_zero_approx(thrown.icon.rotation), "Hitting a cart immediately ends the spin")
	check(a.action != Npc.Action.STUN and a.cart.held_items == [rice], "The thrower is excluded")
	check(is_equal_approx(b.stun_left, rules.stun_seconds(apple.weight, thrown.flight_velocity - b.linear_velocity)),
		"Real projectile hits use the projectile velocity and weight")
	# A zero preference disables that action, even when an opponent is in range.
	a.preference = a.preference.duplicate()
	a.preference.ram_bias = 0
	a.preference.throw_bias = 0
	a.cooldown = 0
	a.decide()
	check(a.action == Npc.Action.PICK and a.target is Item, "Zero attack biases still allow shopping")



func test_recovery(arena: Arena) -> void:
	var attacker := arena.contestants[0]
	var victim := arena.contestants[1]
	var rice := arena.products[1]
	attacker.position = Vector2(600, 540)
	victim.position = Vector2(640, 540)
	victim.set_physics_process(true)
	var stun_time := victim.stun_left
	for tick in 8:
		await physics_frame
	victim.hit_by_item(rice, Vector2.RIGHT * 350, attacker.cart.throw_rules)
	check(victim.action == Npc.Action.STUN and victim.stun_left < stun_time - 0.05, "A projectile cannot refresh an existing stun")
	for tick in ceili(stun_time * Engine.physics_ticks_per_second):
		await physics_frame
	check(victim.recovery_left > 0 and victim.action == Npc.Action.RETREAT, "Protection starts on waking and the crowded victim moves away")
	var wake_position := victim.position
	check(give(victim, arena.products[0]), "Can collect goods during recovery")
	victim.hit_by_item(rice, Vector2.RIGHT * 350, attacker.cart.throw_rules)
	check(victim.action != Npc.Action.STUN and not victim.cart.held_items.is_empty(), "Recovery blocks hits and retains cargo")
	for tick in 30:
		await physics_frame
	check(victim.position.distance_to(wake_position) > 20, "Recovering shopper actually leaves the clash")
	for tick in ceili(victim.recovery_seconds * Engine.physics_ticks_per_second):
		await physics_frame
	victim.recovery_seconds = 0.0
	var cargo_before := victim.cart.held_items.size()
	var limits := attacker.cart.throw_rules.drop_range(rice.weight, cargo_before)
	victim.hit_by_item(rice, Vector2.RIGHT * 350, attacker.cart.throw_rules)
	var lost := cargo_before - victim.cart.held_items.size()
	check(victim.action == Npc.Action.STUN and lost >= limits.x and lost <= limits.y and lost > 0,
		"Attacks can stun and spill cargo again after protection expires")
	for tick in ceili(victim.stun_left * Engine.physics_ticks_per_second) + 2:
		await physics_frame
	check(victim.vulnerable(), "Zero recovery makes the target vulnerable as soon as the stun ends")


func test_opportunistic_combat(arena: Arena) -> void:
	var attacker := arena.contestants[0]
	var rival := arena.contestants[1]
	attacker.preference.ram_bias = 1.0
	attacker.preference.ram_margin = 0.0
	attacker.preference.throw_bias = 0.0
	attacker.cooldown = 0
	rival.set_physics_process(false)
	rival.stun_left = 0.0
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


func test_sold_out_pursuit(ranged: bool) -> void:
	var arena := make_arena(39, Vector2i(1112, 542), 0, false)
	arena.set_physics_process(false)
	var attacker := arena.contestants[3]
	var victim := arena.contestants[1]
	for npc in [attacker, victim]:
		npc.freeze_mode = RigidBody2D.FREEZE_MODE_STATIC
	attacker.position = Vector2(170, 300)
	victim.position = Vector2(630, 300)
	attacker.preference = attacker.preference.duplicate()
	attacker.preference.aggression = 0.65
	attacker.preference.ram_bias = 0.0 if ranged else 0.8
	attacker.preference.throw_bias = 0.8 if ranged else 0.0
	attacker.cart.throw_rules = attacker.cart.throw_rules.duplicate()
	attacker.cart.throw_rules.light_drops = Vector2i(2, 2)
	give(attacker, arena.products[0 if ranged else 1])
	var loot := arena.products[1 if ranged else 0]
	give(victim, loot)
	give(victim, loot)
	await physics_frame
	await physics_frame
	attacker.active = true
	victim.active = true
	victim.set_physics_process(false)
	attacker.decide()
	check(attacker.target == victim, "Select a stocked opponent beyond the normal attack radius on an empty floor")
	var attacked := false
	for tick in 8 * Engine.physics_ticks_per_second:
		await physics_frame
		var expected := Npc.Action.THROW if ranged else Npc.Action.DASH
		attacked = attacked or attacker.action == expected
		if attacker.cart.held_items.count(loot) == 2:
			break
	check(attacked and victim.stun_left > 0 and attacker.cart.held_items.count(loot) == 2,
		"Close the gap, land a real attack and collect the victim's goods (throw=%s)" % ranged)
	arena.free()


func test_raid_motivation() -> void:
	var arena := make_arena(17, Vector2i(1112, 542), 0, false)
	var few := arena.contestants[0]
	var many := arena.contestants[1]
	var rival := arena.contestants[2]
	few.preference = few.preference.duplicate()
	many.preference = few.preference.duplicate()
	var apple := arena.products[0]
	var pack: Data = apple.duplicate()
	pack.length = apple.length * 2
	pack.weight = apple.weight * 2
	pack.price = apple.price * 2
	give(few, pack)
	give(many, apple)
	give(many, apple)
	give(rival, apple)
	var mild := few.attack_desire(rival, true)
	check(few.cart.used_slots() == many.cart.used_slots() and is_equal_approx(few.mass, many.mass)
		and few.cart.savings_cents() == many.cart.savings_cents() and mild > many.attack_desire(rival, true),
		"Fewer pieces increase desire even with identical free slots, weight and savings")
	check(mild > few.attack_desire(rival, false), "A sold-out floor raises this same shopper's appetite")
	few.preference.aggression = 1
	var eager := few.attack_desire(rival, true)
	check(eager > mild, "Base personality still changes the live desire")
	var ballast: Data = apple.duplicate()
	ballast.weight = 8.0
	# Same rival stock and value, different mass.
	rival.cart.spill_all()
	give(rival, ballast)
	check(few.attack_desire(rival, true) < eager, "A relative weight disadvantage reduces appetite")
	few.preference.aggression = 0
	check(few.attack_desire(rival, true) == 0, "A non-aggressive personality stays peaceful even at sellout")
	arena.free()


func test_raid_opportunities() -> void:
	var arena := make_arena(39, Vector2i(1112, 542), 0, false)
	var hunter := arena.contestants[3]
	var rival := arena.contestants[1]
	hunter.active = true
	rival.active = true
	hunter.position = Vector2(170, 300)
	rival.position = Vector2(630, 300)
	var apple := arena.products[0]
	var rice := arena.products[1]
	give(rival, apple)
	hunter.decide()
	check(hunter.action == Npc.Action.HUNT and hunter.target == rival and hunter.cooldown == 0,
		"A light cart without ammo can approach a stocked rival for a winnable ram")
	give(hunter, rice)
	var oversized: Data = apple.duplicate()
	oversized.length = 5
	oversized.width = 2
	var ground := hunter.cart.spawn_item(oversized, hunter.position)
	hunter.decide()
	check(hunter.action == Npc.Action.PATROL, "Remaining stock does not trigger a cross-map sellout raid")
	ground.queue_free()
	hunter.cooldown = 1.0
	hunter.decide()
	check(hunter.action == Npc.Action.HUNT and hunter.target == rival and hunter.cooldown == 1.0,
		"A shopper may position for a raid during cooldown without attacking")
	hunter.cooldown = 0
	rival.recovery_left = 1.0
	hunter.decide()
	check(hunter.action == Npc.Action.PATROL, "Skip the only rival while it is protected")
	rival.recovery_left = 0
	hunter.preference = hunter.preference.duplicate()
	hunter.preference.scarcity_pressure = 0
	hunter.decide()
	check(hunter.action == Npc.Action.PATROL, "Switch off sellout pursuit for an individual profile")
	hunter.preference.scarcity_pressure = 1
	var nearby := hunter.cart.spawn_item(apple, hunter.position + Vector2.UP * 20)
	hunter.decide()
	check(hunter.action == Npc.Action.PICK and hunter.target == nearby, "New ground loot immediately competes under normal shopping rules")
	nearby.queue_free()
	for i in 2:
		give(hunter, apple)
	rival.position = hunter.position + Vector2.RIGHT * 100
	hunter.cooldown = 0.0
	hunter.decide()
	check(hunter.cart.used_slots() == 4 and hunter.action == Npc.Action.PATROL, "A full cart leaves an isolated nearby rival alone when its apple cannot upgrade the cargo")
	arena.free()


func test_patrol() -> void:
	var arena := make_arena(7, Vector2i(1112, 542), 0)
	arena.set_physics_process(false)
	var shoppers := arena.contestants
	# Use one-cell goods so all 20 fit, independently of the live product pool.
	arena.product_count = 20
	for index in arena.product_count:
		check(give(shoppers[index % shoppers.size()], preload("res://resources/items/apple.res")), "Prepare a sold-out floor")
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
	# Spill the first apple into pickup range without overlapping the two cart bodies.
	shoppers[1].global_position = shopper.global_position + Vector2.LEFT * 36
	shoppers[1].cart.spill_all()
	for tick in ceili(Npc.DECISION_INTERVAL * Engine.physics_ticks_per_second) + 1:
		await physics_frame
	check(shopper.action == Npc.Action.PICK or shopper.cart.held_items.size() > count, "Switch from patrol to shopping on the next decision")
	for tick in Engine.physics_ticks_per_second:
		if shopper.cart.held_items.size() > count:
			break
		await physics_frame
	check(shopper.cart.held_items.size() > count, "Interrupt patrol to collect newly available goods")
	check(round_is_consistent(arena), "Patrolling and returning to shopping conserve all goods")
	arena.queue_free()
	await process_frame
	await process_frame


func run_tests() -> void:
	test_arena_configuration()
	await test_obstacles()
	await test_pickup_behind_obstacle()
	for seat in Arena.SHOPPERS:
		test_upgrade_cart(seat)
	await test_loaded_defense()
	await test_independent_item_race()
	test_independent_combat_observations()
	test_spill_competition()
	await test_pickup_approach(false)
	await test_pickup_approach(true)
	await test_long_straight_drive()
	await test_cart_contacts(false)
	await test_cart_contacts(true)
	test_attack_preferences()
	await test_profitable_full_cart_raid()
	test_third_party_choice()
	await test_standoff(false, false)
	await test_standoff(true, true)
	await test_standoff(false, true, true)
	await test_attack_launch()
	test_ram_boundaries()
	await test_empty_cart_cutoff()
	await test_ram_estimates(3, 190.0, true)
	await test_ram_estimates(19, 380.0, false)
	await test_throw_windup(80, false)
	await test_throw_windup(180, false)
	await test_throw_windup(180, true)
	await test_moving_throw_target(100)
	await test_moving_throw_target(-100)
	await test_airborne_hit(0.6, 2)
	await test_airborne_hit(0.01, 1)
	await test_airborne_hit(0.6, 0)
	await test_airborne_hit(0.01, 9)
	test_random_item_spill(4.99, 1, 3)
	test_random_item_spill(5.0, 2, 4)
	await test_sold_out_pursuit(false)
	await test_sold_out_pursuit(true)
	test_raid_motivation()
	test_raid_opportunities()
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
	for index in entry.size():
		var npc := arena.contestants[index]
		check(not npc.freeze and npc.position.distance_to(entry[index]) < npc.launch_speed * 3.0 / Engine.physics_ticks_per_second,
			"Release the cart at its entrance position without a phantom collision")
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
	# 排名口径是累计收银收益：给两位老奶记两笔结算后重排，验证名次与并列。
	var leader := arena.contestants[0]
	var runner := arena.contestants[1]
	leader.add_settlement(1000, 1200, 2)
	runner.add_settlement(500, 500, 1)
	arena.finish_round()
	for npc in arena.contestants:
		var rank := 1
		for rival in arena.contestants:
			if rival.settled_score_cents > npc.settled_score_cents:
				rank += 1
		check(("%d　%s　¥%.2f" % [rank, npc.preference.nickname, npc.settled_score_cents / 100.0]) in arena.results.text, "Rank by settled income, sharing ties")
	var final_goods := spawn_signature(arena)
	var final_positions: Array[Vector2] = []
	for npc in arena.contestants:
		final_positions.append(npc.position)
		check(npc.freeze, "Closing freezes every cart body")
	for tick in 15:
		await physics_frame
	for i in final_positions.size():
		check(arena.contestants[i].position == final_positions[i], "Carts stay at their final positions")
	check(final_goods == spawn_signature(arena), "Freeze the field at closing")
	if failures == 0:
		print("npc_market: seven shoppers, combat fixtures and a full 60-second round passed")
	await finish_suite(1 if failures else 0)

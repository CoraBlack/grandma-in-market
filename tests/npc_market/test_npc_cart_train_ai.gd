extends "res://tests/gameplay_test.gd"

const ARENA := preload("res://tests/npc_market/npc_market.tscn")
const Arena := preload("res://tests/npc_market/npc_market.gd")
const Npc := preload("res://scripts/characters/npc_grandma/npc_grandma.gd")
const Data := preload("res://scripts/items/shop_item/shop_item_data.gd")

var failures := 0


func _initialize() -> void:
	run_tests.call_deferred()


func check(ok: bool, description: String) -> void:
	if not ok:
		failures += 1
		push_error(description)


func make_arena(seed_value: int, max_carts := 0, initial_carts := 0, count := 0) -> Arena:
	var arena: Arena = ARENA.instantiate()
	arena.random_seed = seed_value
	arena.arena_size = Vector2i(1112, 542)
	arena.product_count = count
	arena.max_total_carts = max_carts
	arena.initial_free_carts = initial_carts
	arena.max_free_carts = max_carts
	for block in arena.obstacles.get_children():
		block.free()
	root.add_child(arena)
	return arena


func give(npc: Npc, data: Data) -> bool:
	return npc.cart.try_pick_up(npc.cart.spawn_item(data, npc.global_position))


func ticks(count: int) -> void:
	for _i in count:
		await physics_frame


func test_arena_cart_spawning_limits() -> void:
	var arena := make_arena(17, 5, 3, 0)
	arena.cart_spawn_interval = 0.2
	arena.cart_spawn_safe_radius = 40.0
	await ticks(2)
	check(arena.total_cart_count() == 3 and arena.free_cart_count() == 3,
		"Arena spawns initial_free_carts on startup (got %d)" % arena.total_cart_count())
	arena.phase = Arena.Phase.SHOPPING
	arena.remaining = 60.0
	for _i in 45:
		await physics_frame
	check(arena.total_cart_count() == 5 and arena.free_cart_count() == 5,
		"Arena periodically tops up free carts up to max_total_carts (got %d)" % arena.total_cart_count())
	arena.free()


func test_personality_cart_chaining_and_reattach_cooldown() -> void:
	var arena := make_arena(21, 0, 0, 0)
	arena.set_physics_process(false)
	for npc in arena.contestants:
		npc.set_physics_process(false)
		npc.position = Vector2(950, 500)
	var conservative: Npc = arena.contestants[2] # 专挑清静 (guard=0.95)
	var greedy: Npc = arena.contestants[1] # 精打细算 (val=0.95)
	var apple := arena.products[0]
	var rice := arena.products[1]
	conservative.active = true
	greedy.active = true

	check(conservative.preference.effective_max_sub_carts(3) < greedy.preference.effective_max_sub_carts(3),
		"Conservative profile prefers fewer sub-carts than greedy profile")

	# Place both with 1 full main cart + 1 full sub-cart, and leave a tempting rice + empty cart nearby.
	conservative.position = Vector2(220, 260)
	var c_sub := arena.spawn_free_cart(conservative.global_position + Vector2(-24, 0))
	check(conservative.cart_train.try_attach_cart(c_sub), "Attach 1st cart to conservative NPC")
	for _i in 4:
		give(conservative, rice)
	var c_empty := arena.spawn_free_cart(conservative.global_position + Vector2(60, 0))
	conservative.cart.spawn_item(rice, conservative.global_position + Vector2(180, 0))
	conservative.decide()
	check(conservative.action != Npc.Action.ATTACH_CART or conservative.target != c_empty,
		"Conservative NPC at preferred_max=1 declines chaining a 2nd empty cart")

	# Greedy NPC with 1 full sub-cart and ground rice available wants to chain a 2nd empty cart.
	greedy.position = Vector2(560, 260)
	var g_sub := arena.spawn_free_cart(greedy.global_position + Vector2(-24, 0))
	check(greedy.cart_train.try_attach_cart(g_sub), "Attach 1st cart to greedy NPC")
	for _i in 4:
		give(greedy, rice)
	var g_empty := arena.spawn_free_cart(greedy.global_position + Vector2(60, 0))
	greedy.cart.spawn_item(rice, greedy.global_position + Vector2(170, 0))
	greedy.decide()
	check(greedy.action == Npc.Action.ATTACH_CART and greedy.target == g_empty,
		"Greedy NPC with full carts seeks an extra empty cart for remaining valuable goods")

	# Detaching g_sub triggers 1.0s anti-reattach cooldown for former owner, while another NPC can steal it immediately.
	greedy.cart_train.detach_sub_carts_from(g_sub)
	g_sub.global_position = greedy.global_position + Vector2(20, 0)
	check(not g_sub.can_attach_for(greedy) and not greedy.cart_train.try_attach_cart(g_sub),
		"Detached cart enforces former-owner reattach cooldown")
	conservative.position = g_sub.global_position + Vector2(-20, 0)
	check(g_sub.can_attach_for(conservative) and conservative.cart_train.try_attach_cart(g_sub),
		"Rival NPC can immediately steal detached cargo cart during former owner's cooldown")
	arena.free()


func test_trailer_cut_vs_head_ram_decision() -> void:
	var arena := make_arena(31, 0, 0, 0)
	arena.set_physics_process(false)
	for npc in arena.contestants:
		npc.set_physics_process(false)
		npc.position = Vector2(960, 500)
	var attacker: Npc = arena.contestants[3] # 爱凑热闹 (high aggression & ram_bias)
	var victim: Npc = arena.contestants[5] # 认准一件
	var rice := arena.products[1]
	attacker.active = true
	victim.active = true
	attacker.preference = attacker.preference.duplicate()
	attacker.preference.ram_weight_error = 0.0
	attacker.preference.throw_bias = 0.0
	attacker.cooldown = 0.0

	# Case 1: Heavy victim in recovery period (immune to head stun) with valuable cargo in sub-cart -> cut trailer!
	victim.position = Vector2(440, 260)
	victim.travel_heading = Vector2.RIGHT
	var v_sub := arena.spawn_free_cart(victim.global_position + Vector2(-24, 0))
	check(victim.cart_train.try_attach_cart(v_sub), "Attach loaded trailer to victim")
	v_sub.global_position = victim.global_position + Vector2(-42, 0)
	v_sub._finish_reel_in(v_sub.link_max_length)
	give(victim, rice)
	give(victim, rice)
	v_sub.try_add_item(rice)
	v_sub.try_add_item(rice)
	victim.recovery_left = 1.0 # Immune to head stun, NOT immune to trailer cut!

	attacker.position = v_sub.global_position + Vector2(0, 88)
	attacker.decide()
	check(attacker.action == Npc.Action.DASH and attacker.target == victim,
		"Attacker dashes to sever rival's loaded trailer even when rival is heavier and in recovery")
	# Let the dash physics run and confirm trailer actually breaks off.
	attacker.set_physics_process(true)
	victim.set_physics_process(true)
	for _i in 24:
		await physics_frame
		if not v_sub.is_attached():
			break
	check(not v_sub.is_attached(), "NPC dash successfully breaks off rival's sub-cart")

	# Case 2: Victim has no sub-carts, vulnerable, carries valuable rice -> choose head ram.
	attacker.set_physics_process(false)
	victim.set_physics_process(false)
	if is_instance_valid(v_sub):
		v_sub.queue_free()
	await physics_frame
	attacker.linear_velocity = Vector2.ZERO
	victim.linear_velocity = Vector2.ZERO
	attacker.cooldown = 0.0
	attacker.lock_left = 0.0
	attacker.set_action(Npc.Action.WAIT)
	victim.recovery_left = 0.0
	victim.stun_left = 0.0
	victim.position = Vector2(640, 260)
	attacker.position = Vector2(540, 260)
	var ballast: Data = arena.products[0].duplicate()
	ballast.weight = 6.0
	give(attacker, ballast)
	attacker.decide()
	check(attacker.action == Npc.Action.DASH and attacker.target == victim,
		"When rival has no trailers and attacker has ram advantage, NPC dashes for head stun")
	arena.free()


func test_safe_cargo_reorganization_and_jettison() -> void:
	var arena := make_arena(41, 0, 0, 0)
	arena.set_physics_process(false)
	for npc in arena.contestants:
		npc.set_physics_process(false)
		npc.position = Vector2(960, 500)
	var npc: Npc = arena.contestants[1]
	var threat: Npc = arena.contestants[3]
	var apple := arena.products[0]
	var rice := arena.products[1]
	npc.active = true
	threat.active = true
	npc.position = Vector2(300, 260)
	var sub := arena.spawn_free_cart(npc.global_position + Vector2(-24, 0))
	check(npc.cart_train.try_attach_cart(sub), "Attach sub-cart for cargo reorganization")
	# Fill main cart with 4 cheap apples, put valuable rice in sub-cart.
	for _i in 4:
		give(npc, apple)
	check(sub.try_add_item(rice), "Place high-value rice in sub-cart")
	var total_before := npc.cart.all_held_items().size()
	var savings_before := npc.cart.savings_cents()

	# Unsafe: rival closely approaching -> must NOT reorganize.
	threat.position = npc.position + Vector2(40, 0)
	threat.linear_velocity = Vector2.LEFT * 180.0
	npc._reorganize_cooldown = 0.0
	npc.decide()
	check(not (rice in npc.cart.held_items), "NPC does not reorganize cargo while a threat is right next to it")

	# Safe: move threat far away -> NPC moves valuable rice into main cart and displaces apples into sub-cart losslessly.
	threat.position = Vector2(960, 500)
	threat.linear_velocity = Vector2.ZERO
	npc.set_action(Npc.Action.WAIT)
	npc._reorganize_cooldown = 0.0
	npc.decide()
	check(rice in npc.cart.held_items and npc.cart.all_held_items().size() == total_before
		and npc.cart.savings_cents() == savings_before,
		"In safety, NPC losslessly moves high-value rice into main cart and keeps total cargo conserved")

	# Active jettison never drops a loaded trailer, only an empty trailing cart.
	check(not npc._try_jettison_empty_trailer() and npc.cart_train.sub_carts.size() == 1,
		"NPC never jettisons a trailing sub-cart that still holds cargo")
	var empty_tail := arena.spawn_free_cart(npc.global_position + Vector2(-24, 0))
	check(npc.cart_train.try_attach_cart(empty_tail), "Attach empty trailing cart")
	check(npc._try_jettison_empty_trailer() and npc.cart_train.sub_carts.size() == 1 and not empty_tail.is_attached(),
		"NPC can jettison an empty trailing sub-cart to shed weight")
	arena.free()


func run_tests() -> void:
	await test_arena_cart_spawning_limits()
	await test_personality_cart_chaining_and_reattach_cooldown()
	await test_trailer_cut_vs_head_ram_decision()
	await test_safe_cargo_reorganization_and_jettison()
	if failures == 0:
		print("npc_cart_train_ai: all checks passed")
	await finish_suite(1 if failures else 0)

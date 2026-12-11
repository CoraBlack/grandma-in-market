extends "res://tests/gameplay_test.gd"

const MARKET := preload("res://scenes/levels/npc_market.tscn")
const Arena := preload("res://scripts/levels/market_round.gd")
const Npc := preload("res://scripts/characters/npc_grandma/npc_grandma.gd")
const APPLE := preload("res://resources/items/apple.res")
const RICE := preload("res://resources/items/rice.res")

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var arena := MARKET.instantiate() as Arena
	arena.random_seed = 47
	arena.spawner.enable_shelves = false
	var config := arena.spawner.editable_config()
	config.scatter_product_count = 0
	config.initial_free_carts = 0
	root.add_child(arena)
	arena.set_physics_process(false)
	var shooter := arena.contestants[0]
	var victim := arena.contestants[1]
	for npc in arena.contestants:
		npc.position = Vector2(350, 400)
		npc.set_physics_process(false)
	shooter.position = Vector2(1080, 930)
	victim.position = shooter.position + Vector2(145, 0)
	shooter.preference = shooter.preference.duplicate()
	shooter.preference.aggression = 0.8
	shooter.preference.guard_bias = 0.25
	shooter.preference.throw_bias = 0.5
	shooter.preference.ram_bias = 0.0
	shooter.preference.pressure_weight = 0.0
	shooter.checkout_rect = Rect2()
	shooter.active = true
	victim.active = true

	var cheap := APPLE.duplicate() as ShopItemData
	cheap.price = 1.0
	cheap.discount_percent = 100
	var premium := RICE.duplicate() as ShopItemData
	premium.price = 60.0
	premium.discount_percent = 100
	premium.weight = 9.0
	premium.length = 1
	premium.width = 1
	var loot := APPLE.duplicate() as ShopItemData
	loot.price = 16.0
	loot.discount_percent = 100
	_give(shooter, premium)
	_give(shooter, premium)
	for count in 3:
		_give(victim, loot)
	await physics_frame
	await physics_frame

	shooter.decide()
	_check(shooter.action != Npc.Action.AIM_THROW, "Keep expensive stock when a hit cannot cover the ammo cost")
	var heavy_score := shooter.throw_score(victim, cheap, Vector2.RIGHT * 300.0, 145.0, 1.0, 800.0)
	_check(shooter.speed_at_current_load(1.0) < 0.6 and heavy_score > 0.0,
		"The fixture uses a substantially slowed, armed cart")
	shooter.cart.clear_cargo()
	var empty_score := shooter.throw_score(victim, cheap, Vector2.RIGHT * 300.0, 145.0, 1.0, 800.0)
	_check(heavy_score > empty_score * 1.15, "The same feasible shot scores higher when the cart is heavily loaded")

	_give(shooter, cheap)
	_give(shooter, premium)
	_give(shooter, premium)
	victim.position = shooter.position + Vector2(310, 0)
	shooter.decide()
	_check(shooter.action == Npc.Action.HUNT and shooter.raid_ammo == cheap,
		"A pursuit outside throwing range plans around the selected ammunition")
	victim.position = shooter.position + Vector2(145, 0)
	shooter.decide()
	_check(shooter.action == Npc.Action.AIM_THROW and shooter.pending_ammo == cheap,
		"A heavy cart selects the cheap, effective item even though the last two picks were valuable")
	shooter.set_physics_process(true)
	for frame in 2 * Engine.physics_ticks_per_second:
		await physics_frame
		if victim.stun_left > 0.0:
			break
	_check(victim.stun_left > 0.0 and victim.cart.held_items.size() < 3
		and shooter.cart.held_items == [premium, premium],
		"The selected projectile actually hits and the heavy cart keeps both premium goods")
	arena.free()
	if failures == 0:
		print("npc_throw_ai: heavy-load scoring, ammunition selection and real hit passed")
	await finish_suite(1 if failures else 0)


func _give(npc: Npc, cargo: ShopItemData) -> void:
	_check(npc.cart.try_pick_up(npc.cart.spawn_item(cargo, npc.global_position)), "Place cargo in the test cart")


func _check(ok: bool, description: String) -> void:
	if not ok:
		failures += 1
		push_error(description)

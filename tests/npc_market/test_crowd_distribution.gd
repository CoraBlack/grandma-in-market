extends "res://tests/gameplay_test.gd"

const Market := preload("npc_market.tscn")
const Arena := preload("npc_market.gd")
const Npc := preload("res://scripts/characters/npc_grandma/npc_grandma.gd")


# 只把库存净增值且实际腾出商品的拾取计作换货。仅锁定目标不算成交。
class RoundMetrics:
	var swaps := 0
	var idle_upgrade_seconds := 0.0
	var fight_ticks := 0
	var previous_cargo: Dictionary[Npc, Vector2i] = {}
	var previous_action: Dictionary[Npc, int] = {}
	var recent_strikes: Dictionary[Vector2i, int] = {}

	func inventory_changed(npc: Npc) -> void:
		var cargo := Vector2i(npc.cart.held_items.size(), npc.cart.savings_cents())
		var previous := previous_cargo.get(npc, Vector2i.ZERO) as Vector2i
		if npc.action == Npc.Action.SWAP and cargo.x <= previous.x and cargo.y > previous.y:
			swaps += 1
		previous_cargo[npc] = cargo

	func has_upgrade(npc: Npc) -> bool:
		var profitable := {}
		for item: Npc.Item in npc.cart.items_parent.get_children():
			if not npc.valid_item(item) or npc.ignored_until.get(item.get_instance_id(), 0.0) > npc.drive_time:
				continue
			if not profitable.has(item.data):
				profitable[item.data] = not npc.cart.exchange_indices(item.data).is_empty()
			if profitable[item.data] and not is_inf(npc.route_distance(npc.global_position, item.global_position, npc.cart.pickup_radius)):
				return true
		return false

	func sample(arena: Arena, tick: int) -> void:
		var hz := Engine.physics_ticks_per_second
		var stride := maxi(1, roundi(Npc.DECISION_INTERVAL * hz))
		for i in arena.contestants.size():
			var npc := arena.contestants[i]
			if tick % stride == 0 and npc.action == Npc.Action.PATROL and has_upgrade(npc):
				idle_upgrade_seconds += float(stride) / hz
			if npc.action != previous_action.get(npc, -1) and npc.action in [Npc.Action.DASH, Npc.Action.THROW]:
				var j := arena.contestants.find(npc.target)
				if j >= 0:
					recent_strikes[Vector2i(mini(i, j), maxi(i, j))] = tick
			previous_action[npc] = npc.action
		# 至少两组近距攻击共享一个参战者，才算三车混战。普通路过、捡货不计。
		var participants := {}
		for pair: Vector2i in recent_strikes.keys():
			if tick - recent_strikes[pair] >= hz:
				recent_strikes.erase(pair)
				continue
			if arena.contestants[pair.x].position.distance_to(arena.contestants[pair.y].position) > Npc.CONTEST_RADIUS:
				continue
			if participants.has(pair.x) or participants.has(pair.y):
				fight_ticks += 1
				break
			participants[pair.x] = true
			participants[pair.y] = true


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var total_seconds := 0.0
	var total_swaps := 0
	var conserved := true
	var active_rounds := true
	for seed_value in [23, 61, 851]:
		var arena: Arena = Market.instantiate()
		arena.random_seed = seed_value
		arena.arena_size = Vector2i(1920, 1080)
		arena.product_count = 25
		root.add_child(arena)
		var metrics := RoundMetrics.new()
		for npc in arena.contestants:
			npc.cart.inventory_changed.connect(metrics.inventory_changed.bind(npc))
		var shopping_tick := 0
		var crowded_ticks := 0
		var trio_ticks := 0
		var saw_loot := false
		var saw_hit := false
		while arena.phase != Arena.Phase.FINISHED:
			await physics_frame
			if arena.phase != Arena.Phase.SHOPPING:
				continue
			metrics.sample(arena, shopping_tick)
			shopping_tick += 1
			var count := 0
			for item in arena.items.get_children():
				if not item.is_queued_for_deletion():
					count += 1
			if arena.carts:
				for child in arena.carts.get_children():
					var free_cart := child as MarketCart
					if free_cart and not free_cart.is_queued_for_deletion() and not free_cart.is_attached():
						count += free_cart.held_items.size()
			var peak := 0
			for npc: Npc in arena.contestants:
				conserved = conserved and npc.cart.used_slots() <= npc.cart.slot_limit
				count += npc.cart.all_held_items().size()
				if arena.remaining > 40.0001:
					continue
				saw_loot = saw_loot or npc.action in [Npc.Action.PICK, Npc.Action.SWAP]
				saw_hit = saw_hit or npc.stun_left > 0
				var neighbors := 0
				for shopper in arena.contestants:
					if npc.position.distance_squared_to(shopper.position) <= 120.0 * 120.0:
						neighbors += 1
				peak = maxi(peak, neighbors)
			conserved = conserved and count == arena.product_count
			crowded_ticks += int(peak >= 4)
			trio_ticks += int(peak >= 3)
		var seconds := float(crowded_ticks) / Engine.physics_ticks_per_second
		print("Seed %d: 3+ nearby %.2f s, 4+ nearby %.2f s in the last 40 seconds" %
			[seed_value, float(trio_ticks) / Engine.physics_ticks_per_second, seconds])
		print("Seed %d: swaps %d, patrol with upgrade %.2f NPC-s, three-way combat %.2f s" % [
			seed_value, metrics.swaps, metrics.idle_upgrade_seconds, float(metrics.fight_ticks) / Engine.physics_ticks_per_second])
		total_swaps += metrics.swaps
		active_rounds = active_rounds and saw_loot and saw_hit
		total_seconds += seconds
		arena.free()
		await process_frame
	print("Mean crowded time: %.2f s" % (total_seconds / 3.0))
	if total_swaps == 0:
		push_error("Expected at least one completed upgrade across the seeded rounds")
	if not conserved:
		push_error("Goods count or cart capacity changed during play")
	if not active_rounds:
		push_error("Expected both shopping and combat in the last 40 seconds of each round")
	if total_seconds / 3.0 > 16.0:
		push_error("Mean crowded time exceeded 16 seconds")
	await finish_suite(0 if total_swaps > 0 and conserved and active_rounds and total_seconds / 3.0 <= 16.0 else 1)

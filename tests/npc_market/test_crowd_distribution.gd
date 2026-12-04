extends SceneTree

const Market := preload("npc_market.tscn")
const Arena := preload("npc_market.gd")
const Npc := preload("res://scripts/characters/npc_grandma/npc_grandma.gd")


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var total_seconds := 0.0
	var conserved := true
	var active_rounds := true
	for seed_value in [23, 61, 851]:
		var arena: Arena = Market.instantiate()
		arena.random_seed = seed_value
		arena.arena_size = Vector2i(1920, 1080)
		arena.product_count = 25
		root.add_child(arena)
		var crowded_ticks := 0
		var trio_ticks := 0
		var saw_loot := false
		var saw_hit := false
		while arena.phase != Arena.Phase.FINISHED:
			await physics_frame
			if arena.phase != Arena.Phase.SHOPPING:
				continue
			var count := 0
			for item in arena.items.get_children():
				if not item.is_queued_for_deletion():
					count += 1
			var peak := 0
			for npc: Npc in arena.contestants:
				conserved = conserved and npc.cart.used_slots() <= npc.cart.slot_limit
				count += npc.cart.held_items.size()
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
		active_rounds = active_rounds and saw_loot and saw_hit
		total_seconds += seconds
		arena.free()
		await process_frame
	print("Mean crowded time: %.2f s" % (total_seconds / 3.0))
	if not conserved:
		push_error("Goods count or cart capacity changed during play")
	if not active_rounds:
		push_error("Expected both shopping and combat in the last 40 seconds of each round")
	if total_seconds / 3.0 > 16.0:
		push_error("Mean crowded time exceeded 16 seconds")
	quit(0 if conserved and active_rounds and total_seconds / 3.0 <= 16.0 else 1)

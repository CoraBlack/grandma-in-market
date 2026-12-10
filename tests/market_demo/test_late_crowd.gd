extends "res://tests/gameplay_test.gd"

const DEMO := preload("res://scenes/levels/market_demo.tscn")
const Arena := preload("res://scripts/levels/market_round.gd")
const Npc := preload("res://scripts/characters/npc_grandma/npc_grandma.gd")


func _initialize() -> void:
	run.call_deferred()


# 玩家不操作。按车的身份跟踪同一组三车，路过另一群车不会延长原组的计时。
func run() -> void:
	var passed := true
	var hz := Engine.physics_ticks_per_second
	var stride := maxi(1, roundi(0.1 * hz))
	for seed_value in [23, 61, 851]:
		var arena: Arena = DEMO.instantiate()
		arena.random_seed = seed_value
		# 关闭收银清空以便 20 件初始货架商品在后 30 秒仍留在场上供拥堵混战检验。
		arena.checkout_rect = Rect2()
		root.add_child(arena)
		var previous := {}
		var last_fight := {}
		var recent_pairs := {}
		var quiet_ticks := {}
		var longest := 0
		var brawl_ticks := 0
		var rams := 0
		var throws := 0
		var npc_strikes := 0
		var tick := 0
		while arena.phase != Arena.Phase.FINISHED:
			await physics_frame
			if arena.phase != Arena.Phase.SHOPPING or arena.remaining > 30.0:
				continue
			tick += 1
			for i in arena.contestants.size():
				var npc := arena.contestants[i]
				if npc.action != previous.get(i, -1) and npc.action in [Npc.Action.DASH, Npc.Action.THROW]:
					rams += int(npc.action == Npc.Action.DASH)
					throws += int(npc.action == Npc.Action.THROW)
					last_fight[i] = tick
					if npc.target is Npc:
						var j := arena.contestants.find(npc.target)
						last_fight[j] = tick
						recent_pairs[Vector2i(mini(i, j), maxi(i, j))] = tick
						npc_strikes += 1
				previous[i] = npc.action
			if tick % stride != 0:
				continue
			var participants := {}
			var brawl := false
			for pair: Vector2i in recent_pairs.keys():
				if tick - recent_pairs[pair] >= hz:
					recent_pairs.erase(pair)
				elif close(arena, pair.x, pair.y):
					brawl = brawl or participants.has(pair.x) or participants.has(pair.y)
					participants[pair.x] = true
					participants[pair.y] = true
			brawl_ticks += stride * int(brawl)
			for i in arena.contestants.size():
				for j in range(i + 1, arena.contestants.size()):
					for k in range(j + 1, arena.contestants.size()):
						var trio := Vector3i(i, j, k)
						var last := maxi(last_fight.get(i, -hz), maxi(last_fight.get(j, -hz), last_fight.get(k, -hz)))
						if tick - last > stride and close(arena, i, j) and close(arena, i, k) and close(arena, j, k):
							quiet_ticks[trio] = quiet_ticks.get(trio, 0) + stride
							longest = maxi(longest, quiet_ticks[trio])
						else:
							quiet_ticks.erase(trio)
		var seconds := float(longest) / hz
		print("Seed %d, last 30s: longest peaceful trio %.2fs, rams %d, throws %d, NPC vs NPC %d, three-way combat %.2fs" %
			[seed_value, seconds, rams, throws, npc_strikes, float(brawl_ticks) / hz])
		if npc_strikes == 0 or seconds > 5.0 or float(brawl_ticks) / hz > 1.0:
			push_error("Seed %d: expected NPC duels, no peaceful trio over 5 s and at most 1 s of three-way fighting" % seed_value)
			passed = false
		arena.free()
		await process_frame
	await finish_suite(0 if passed else 1)


func close(arena: Arena, i: int, j: int) -> bool:
	return arena.contestants[i].position.distance_squared_to(arena.contestants[j].position) <= Npc.CONTEST_RADIUS ** 2

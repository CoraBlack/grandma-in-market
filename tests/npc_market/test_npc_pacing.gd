extends "res://tests/gameplay_test.gd"
## 验证 NPC 节奏控制：拾取/换货延时、换货重拾冷却、目标防抖锁定、动作停顿与连续弹射冷却。

const ARENA := preload("res://tests/npc_market/npc_market.tscn")
const Arena := preload("res://tests/npc_market/npc_market.gd")
const Npc := preload("res://scripts/characters/npc_grandma/npc_grandma.gd")
const Item := preload("res://scripts/items/shop_item/shop_item.gd")

var failures := 0


func _initialize() -> void:
	run_tests.call_deferred()


func check(ok: bool, description: String) -> void:
	if not ok:
		failures += 1
		push_error(description)


func _make_open_arena(seed_value := 29) -> Arena:
	var arena: Arena = ARENA.instantiate()
	var gen := arena.get_node_or_null("ShelfGenerator") as ShelfGenerator
	if gen:
		gen.generate_on_ready = false
	arena.random_seed = seed_value
	arena.product_count = 0
	arena.max_total_carts = 0
	arena.initial_free_carts = 0
	arena.checkout_rect = Rect2()
	root.add_child(arena)
	arena.set_physics_process(false)
	for npc in arena.contestants:
		npc.active = false
		npc.position = Vector2(3600, 1800)
	return arena


func _ticks(count: int) -> void:
	for _i in count:
		await physics_frame


func test_pickup_and_swap_delays_and_cooldown() -> void:
	var arena := _make_open_arena()
	var npc := arena.contestants[0]
	var rival := arena.contestants[1]
	npc.position = Vector2(1200, 1024)
	rival.position = Vector2(1200, 1200)
	npc.pickup_delay = 0.30
	npc.drop_delay = 0.25
	npc.action_pause_delay = 0.25
	npc.swap_recollect_cooldown = 1.0
	npc.active = true

	var apple := arena.products[0]
	var rice := arena.products[1]
	var watermelon := arena.products[2]

	# 1. 空位 PICK：进入拾取圈后不能秒捡，需等待 pickup_delay 后才拾取并进入 action_pause_delay 停顿。
	var near_apple := npc.cart.spawn_item(apple, npc.position + Vector2.RIGHT * 16.0)
	npc.decide()
	check(npc.action == Npc.Action.PICK and npc.target == near_apple, "先锁定近处苹果")
	await _ticks(10) # ~0.167s < 0.30s
	check(npc.cart.held_items.is_empty() and is_instance_valid(near_apple),
		"空位拾取在 pickup_delay 未满前不能秒捡")
	await _ticks(12) # 合计 ~0.367s > 0.30s
	check(npc.cart.held_items == [apple] and npc.action == Npc.Action.WAIT,
		"满 pickup_delay 后完成拾取并回到 WAIT")
	check(npc.decision_left > 0.0 and npc.decision_left <= npc.action_pause_delay,
		"拾取完成后等待 action_pause_delay 再做下一轮决策")

	# 2. 换货 SWAP：额外叠加 drop_delay，且丢出的旧货在冷却期内对原主不可重拾，对手可立刻拾取。
	while npc.cart.used_slots() < npc.cart.slot_limit:
		npc.cart.try_pick_up(npc.cart.spawn_item(apple, npc.position))
	var before_items := arena.items.get_child_count()
	var near_melon := npc.cart.spawn_item(watermelon, npc.position + Vector2.RIGHT * 16.0)
	npc.set_action(Npc.Action.WAIT)
	npc.decide()
	check(npc.action == Npc.Action.SWAP and npc.target == near_melon, "满车遇到更高价值商品进入 SWAP")
	await _ticks(20) # ~0.333s > pickup_delay (0.30s), 但 < pickup_delay + drop_delay (0.55s)
	check(watermelon not in npc.cart.held_items,
		"换货仅过 pickup_delay 时还不能完成，必须叠加 drop_delay")
	await _ticks(18) # 合计 ~0.633s > 0.55s
	check(watermelon in npc.cart.held_items, "满 pickup_delay + drop_delay 后完成换货")
	var dropped: Item = null
	for child in arena.items.get_children():
		if child is Item and not child.is_queued_for_deletion() and child.data == apple:
			dropped = child as Item
	check(dropped != null and arena.items.get_child_count() >= before_items, "换货后旧苹果掉落在地面")
	if dropped:
		check(dropped.is_pickup_blocked_for(npc) and not npc.valid_item(dropped),
			"换货丢弃的旧货在 swap_recollect_cooldown 内对原主不可选中和重拾")
		check(not dropped.is_pickup_blocked_for(rival) and rival.valid_item(dropped),
			"对手不受原主换货冷却限制")

	# 3. 读条期间被移出拾取圈应重置读条进度。
	npc.cart.clear_cargo()
	var interrupted_item := npc.cart.spawn_item(apple, npc.position + Vector2.RIGHT * 16.0)
	npc.set_action(Npc.Action.PICK, interrupted_item)
	await _ticks(10)
	check(npc._interacting and npc._interact_elapsed > 0.0, "进圈后进入拾取读条状态")
	npc.position += Vector2.LEFT * 200.0
	await _ticks(2)
	check(not npc._interacting and is_zero_approx(npc._interact_elapsed),
		"离开拾取圈后读条状态和进度必须重置")
	arena.free()


func test_commit_lock_and_boost_cooldown() -> void:
	var arena := _make_open_arena()
	var npc := arena.contestants[0]
	npc.position = Vector2(400, 1024)
	npc.decision_interval = 0.40
	npc.min_target_commit_seconds = 0.80
	npc.travel_boost_cooldown = 3.5
	npc.active = true

	var apple := arena.products[0]
	var watermelon := arena.products[2]
	var first := npc.cart.spawn_item(apple, Vector2(900, 1024))
	npc.decide()
	npc.decision_left = npc.decision_interval
	check(npc.action == Npc.Action.PICK and npc.target == first, "初始锁定第一个苹果")

	# 在锁定期内出现更近更高分西瓜，不应立即反复横跳。
	var better := npc.cart.spawn_item(watermelon, Vector2(520, 1024))
	await _ticks(25) # ~0.417s > decision_interval, 但 < min_target_commit_seconds (0.80s)
	check(npc.target == first, "min_target_commit_seconds 锁定期内不因普通评分变化中途改道")

	# 原目标被移除后，锁定期应立即解除并切向新目标。
	first.queue_free()
	await _ticks(2)
	check(npc.target == better, "原目标失效时立即解除锁定切换目标")

	# 验证连续弹射冷却：完成一次赶路弹射后，切换目标也不能立刻再次蓄力弹射。
	npc.set_action(Npc.Action.WAIT)
	npc.position = Vector2(400, 1024)
	npc.linear_velocity = Vector2.RIGHT * 220.0
	npc.travel_boost_cooldown_left = 0.0
	var far_a := npc.cart.spawn_item(apple, Vector2(2400, 1024))
	npc.set_action(Npc.Action.PICK, far_a)
	var launched := false
	for _i in 60:
		await physics_frame
		if npc.travel_boost_used:
			launched = true
			break
	check(launched and npc.travel_boost_cooldown_left > 2.5,
		"首次远距离赶路触发弹射并进入 travel_boost_cooldown")
	var far_b := npc.cart.spawn_item(apple, Vector2(2800, 1024))
	npc.set_action(Npc.Action.PICK, far_b)
	npc.linear_velocity = Vector2.RIGHT * 220.0
	await _ticks(50)
	check(not npc.travel_boost_used and is_zero_approx(npc.travel_charge),
		"在 travel_boost_cooldown 冷却期间切换目标不会连续弹射")
	arena.free()


func test_perception_memory_and_search_pacing() -> void:
	var arena := _make_open_arena(37)
	var local_npc := arena.contestants[0]
	var quiet_npc := arena.contestants[2]
	var quick_npc := arena.contestants[4]
	var apple := arena.products[0]
	local_npc.position = Vector2(800, 600)
	quiet_npc.position = Vector2(800, 1024)
	quick_npc.position = Vector2(800, 1500)
	for npc in arena.contestants:
		if npc not in [local_npc, quiet_npc, quick_npc]:
			npc.position = Vector2(3600, 1800)
	for npc in [local_npc, quiet_npc, quick_npc]:
		npc.active = true

	# 1) 视野半径限制与性格视野差异：780 px 处的商品，本地熟客看得见，偏静老奶看不见而进入巡场。
	var mid_far_local := local_npc.cart.spawn_item(apple, local_npc.position + Vector2.RIGHT * 780.0)
	var mid_far_quiet := quiet_npc.cart.spawn_item(apple, quiet_npc.position + Vector2.RIGHT * 780.0)
	local_npc.decide()
	quiet_npc.decide()
	check(local_npc.action == Npc.Action.PICK and local_npc.target == mid_far_local,
		"本地熟客视野更广，能看见 780 px 处的同通道商品 (action=%d)" % local_npc.action)
	check(quiet_npc.action == Npc.Action.PATROL,
		"偏静老奶视野较窄，不会全图透视远处商品，转而巡场探索 (action=%d)" % quiet_npc.action)

	# 2) 遮挡物阻断中远距视线（模拟货架遮挡）：收银柜台 StaticBody2D 另一侧 420 px 的商品不可直接透视。
	mid_far_local.free()
	mid_far_quiet.free()
	var counter := arena.get_node("Map/Fixtures/StaticBody2D") as StaticBody2D
	local_npc.position = counter.global_position + Vector2.LEFT * 200.0
	local_npc._seen_items.clear()
	local_npc.set_action(Npc.Action.WAIT)
	var occluded := local_npc.cart.spawn_item(apple, counter.global_position + Vector2.RIGHT * 220.0)
	local_npc.decide()
	check(local_npc.action == Npc.Action.PATROL,
		"被柜台/货架遮挡且超出近身察觉距离时，AI 不透视直接抢货 (action=%d)" % local_npc.action)

	# 3) 短期记忆：无遮挡看清过商品后走出视野，记忆有效期内仍记得，过期后遗忘。
	local_npc.position = Vector2(2000, 600)
	occluded.position = Vector2(2500, 600)
	local_npc.set_action(Npc.Action.WAIT)
	local_npc.decide()
	check(local_npc.target == occluded and local_npc._seen_items.has(occluded.get_instance_id()),
		"在同通道看清商品后写入短期记忆")
	local_npc.position = Vector2(800, 600)
	local_npc.set_action(Npc.Action.WAIT)
	local_npc.decide()
	check(local_npc.action == Npc.Action.PICK and local_npc.target == occluded,
		"刚走出视野仍在记忆有效期内时继续记得该商品")
	local_npc.drive_time += local_npc.item_memory_seconds * local_npc.preference.search_memory_scale + 0.5
	local_npc.set_action(Npc.Action.WAIT)
	local_npc.decide()
	check(local_npc.action == Npc.Action.PATROL,
		"超过短期记忆时长后遗忘视野外商品，重新巡场搜索 (action=%d)" % local_npc.action)

	# 4) 寻货节奏与性格速度分化：急性子寻货更快、思考停顿更短；中短距寻货不触发赶路弹射。
	check(quick_npc._effective_browse_speed() > quiet_npc._effective_browse_speed()
		and quiet_npc._effective_decision_interval() > quick_npc._effective_decision_interval()
		and quiet_npc._effective_pause_delay() > quick_npc._effective_pause_delay(),
		"急性子寻货移速更快、决策和动作停顿更短")
	quick_npc.position = Vector2(1000, 1500)
	quick_npc.linear_velocity = Vector2.RIGHT * 180.0
	quick_npc.travel_boost_cooldown_left = 0.0
	var aisle_apple := quick_npc.cart.spawn_item(apple, Vector2(1550, 1500))
	quick_npc.set_action(Npc.Action.PICK, aisle_apple)
	await _ticks(45)
	check(not quick_npc.travel_boost_used and is_zero_approx(quick_npc.travel_charge),
		"中短距普通寻货不触发赶路弹射")

	# 5) 四区平均价值认知 + 跨区赶路冲刺 + 压哨冲收银冲刺。
	var gen := arena.get_node("ShelfGenerator") as ShelfGenerator
	var zones := gen.zone_summaries()
	local_npc._seen_items.clear()
	local_npc.market_zones = zones
	local_npc.target_zone_index = -1
	local_npc.position = Vector2(3560, 1024)
	var bargain_npc := arena.contestants[1]
	bargain_npc.market_zones = zones
	bargain_npc.position = Vector2(3560, 1080)
	bargain_npc.active = true
	bargain_npc.round_time_left = 60.0
	var cheap_near := bargain_npc.cart.spawn_item(apple, Vector2(3180, 1080))
	bargain_npc.decide()
	check(bargain_npc.action == Npc.Action.PATROL and bargain_npc.target_zone_index >= 0
		and zones[bargain_npc.target_zone_index].category == ShopItemData.Category.APPLIANCE,
		"重视价值的性格清楚各区均价，开局越过近处低价货主动前往高价值家电区 (action=%d zone=%d)" % [
			bargain_npc.action, bargain_npc.target_zone_index])
	cheap_near.free()

	# 跨区赴远区赶路时可使用冲刺节省时间。
	bargain_npc.travel_boost_used = false
	bargain_npc.travel_boost_cooldown_left = 0.0
	bargain_npc.linear_velocity = bargain_npc.global_position.direction_to(bargain_npc.patrol_point) * 200.0
	var transit_boosted := false
	for _i in 60:
		await physics_frame
		if bargain_npc.travel_boost_used:
			transit_boosted = true
			break
	check(transit_boosted, "跨区前往远方高价值板块赶路时应触发冲刺")

	# 压哨回程冲收银时也应会用冲刺。
	var rusher := arena.contestants[3]
	rusher.checkout_rect = Rect2(3392, 1120, 416, 320)
	rusher.round_time_left = 4.0
	rusher.active = true
	rusher.position = Vector2(1600, 1260)
	rusher.cart.try_pick_up(rusher.cart.spawn_item(apple, rusher.position))
	rusher.decide()
	rusher.travel_boost_used = false
	rusher.travel_boost_cooldown_left = 0.0
	rusher.linear_velocity = Vector2.RIGHT * 220.0
	var rush_boosted := false
	for _i in 60:
		await physics_frame
		if rusher.travel_boost_used:
			rush_boosted = true
			break
	check(rusher.checkout_rush and rush_boosted, "压哨冲收银在直线通道中应触发冲刺抢时间")
	arena.free()


func run_tests() -> void:
	await test_pickup_and_swap_delays_and_cooldown()
	await test_commit_lock_and_boost_cooldown()
	await test_perception_memory_and_search_pacing()
	if failures == 0:
		print("npc_pacing: pickup/drop delays, swap cooldown, commit lock and boost cooldown passed")
	await finish_suite(1 if failures else 0)

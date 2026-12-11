extends "res://tests/gameplay_test.gd"
## 验证新场景规则下 NPC 的收银运货节奏（保守少量多次 vs 贪心多串一波）、局末冲线与战斗策略分化。

const ARENA := preload("res://scenes/levels/npc_market.tscn")
const Arena := preload("res://scripts/levels/market_round.gd")
const Npc := preload("res://scripts/characters/npc_grandma/npc_grandma.gd")
const CART_SCENE := preload("res://scenes/items/market_cart.tscn")
const QUIET_PREF := preload("res://resources/npc_preferences/quiet.res")
const LOCAL_PREF := preload("res://resources/npc_preferences/local.res")
const BARGAIN_PREF := preload("res://resources/npc_preferences/bargain.res")
const CROWD_PREF := preload("res://resources/npc_preferences/crowd.res")
const OFF_PEAK_PREF := preload("res://resources/npc_preferences/off_peak.res")
const APPLE := preload("res://resources/items/apple.res")
const RICE := preload("res://resources/items/rice.res")

var failures := 0


func _initialize() -> void:
	run_tests.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _make_empty_arena(seed_value := 23, use_market_layout := false) -> Arena:
	var arena: Arena = ARENA.instantiate()
	# 这组行为测试使用固定距离和东侧收银点来比较 NPC 决策。
	if not use_market_layout:
		arena.arena_size = Vector2i(3840, 2048)
		arena.spawn_rect = Rect2(3686, 896, 100, 256)
		arena.checkout_rect = Rect2(3392, 1120, 416, 320)
	arena.spawner.enable_shelves = false
	arena.random_seed = seed_value
	var cfg := arena.spawner.editable_config()
	cfg.scatter_product_count = 0
	cfg.max_total_carts = 0
	cfg.initial_free_carts = 0
	root.add_child(arena)
	arena.set_physics_process(false)
	for npc in arena.contestants:
		npc.active = false
		npc.freeze_mode = RigidBody2D.FREEZE_MODE_STATIC
	return arena


func _give_valuable_cargo(npc: Npc, pieces: int) -> void:
	var valuable := APPLE.duplicate() as ShopItemData
	valuable.price = 10.0
	valuable.discount_percent = 50
	for _i in pieces:
		check(npc.cart.try_pick_up(npc.cart.spawn_item(valuable, npc.global_position)), "把高价货放进测试车")


func test_trip_cadence_and_post_checkout_trim() -> void:
	var arena := _make_empty_arena(31)
	var prudent := arena.contestants[0]
	var greedy := arena.contestants[1]
	prudent.preference = LOCAL_PREF.duplicate()
	greedy.preference = BARGAIN_PREF.duplicate()
	for npc in [prudent, greedy]:
		npc.position = Vector2(2600, 1280)
		npc.round_time_left = 45.0
		_give_valuable_cargo(npc, 1) # 开局前期仅装 1/4 格且身旁有丰富地货：不应全员早退跑收银。
	var rich_apple := APPLE.duplicate() as ShopItemData
	rich_apple.price = 12.0
	rich_apple.discount_percent = 50
	var near_good := prudent.cart.spawn_item(rich_apple, Vector2(2460, 1280))
	prudent.decide()
	greedy.decide()
	check(prudent.action == Npc.Action.PICK and greedy.action == Npc.Action.PICK,
		"开局场上货源充足且自身仍轻装时，连保守型也会优先就近继续装货而非集体早退收银 (prudent=%d greedy=%d)" % [prudent.action, greedy.action])
	near_good.free()

	_give_valuable_cargo(prudent, 2) # 合计 3/4 格，价值 15 元
	_give_valuable_cargo(greedy, 2)
	var far_apple := APPLE.duplicate() as ShopItemData
	far_apple.price = 10.0
	far_apple.discount_percent = 50
	prudent.cart.spawn_item(far_apple, Vector2(2150, 1280))
	var free_cart := arena.spawner.spawn_free_cart(Vector2(2460, 1340))
	check(free_cart != null, "放置可供贪心 AI 串联的空副车")
	for rival in arena.contestants:
		if rival != prudent and rival != greedy:
			rival.position = Vector2(400, 400)

	prudent.decide()
	greedy.decide()
	check(prudent.action == Npc.Action.CHECKOUT,
		"保守少量多次性格载 3/4 格较高价值货物且其余货较远时优先去收银 (got %d)" % prudent.action)
	check(greedy.action in [Npc.Action.PICK, Npc.Action.ATTACH_CART],
		"贪心性格在时间充裕时继续拿货或串车扩大收益 (got %d)" % greedy.action)

	# 验证正在去收银（非压哨）时若路旁新出现顺路可装好货，能灵活中断收银转去拾取。
	prudent.position = Vector2(2600, 1220)
	prudent.set_action(Npc.Action.CHECKOUT)
	var enroute_drop := prudent.cart.spawn_item(rich_apple, Vector2(2760, 1210))
	prudent.decide()
	check(prudent.action == Npc.Action.PICK and prudent.target == enroute_drop,
		"去收银途中（非压哨）遇到顺路高值货且有空位时灵活转去拾取 (got %d)" % prudent.action)
	enroute_drop.free()

	# 验证结算后空拖车清理分化：开局中前期贪心留车扩容，保守甩掉多余空拖。
	var sub_p1 := CART_SCENE.instantiate()
	var sub_p2 := CART_SCENE.instantiate()
	for sub in [sub_p1, sub_p2]:
		sub.position = prudent.global_position
		arena.carts.add_child(sub)
		check(prudent.cart_train.try_attach_cart(sub), "挂载测试副车到保守老奶")
	var sub_g1 := CART_SCENE.instantiate()
	sub_g1.position = greedy.global_position
	arena.carts.add_child(sub_g1)
	check(greedy.cart_train.try_attach_cart(sub_g1), "挂载测试副车到贪心老奶")
	var side_apple := far_apple
	for _i in 4:
		prudent.cart.spawn_item(side_apple, Vector2(1200 + _i * 80, 500))
	prudent.round_time_left = 40.0
	greedy.round_time_left = 40.0
	arena.settle_cart(prudent)
	arena.settle_cart(greedy)
	check(prudent.cart_train.sub_carts.is_empty(),
		"保守少量多次性格结算清空后甩掉多余空拖车轻装再出")
	check(greedy.cart_train.sub_carts.size() == 1,
		"贪心性格在仍有余货和充足时间时保留空拖车冲击下轮高倍率")
	arena.free()


func test_deadline_rush_and_scarce_checkout() -> void:
	var arena := _make_empty_arena(41)
	var npc := arena.contestants[0]
	npc.preference = BARGAIN_PREF.duplicate()
	npc.position = Vector2(2000, 1280)
	for rival in arena.contestants:
		if rival != npc:
			rival.position = Vector2(400, 400)
	_give_valuable_cargo(npc, 2) # 只占 2 格，挂两节空副车拖速。
	var extra1 := CART_SCENE.instantiate()
	var extra2 := CART_SCENE.instantiate()
	for sub in [extra1, extra2]:
		sub.position = npc.global_position
		arena.carts.add_child(sub)
		check(npc.cart_train.try_attach_cart(sub), "挂载局末冲刺测试副车")

	# 1) 场上缺货且载货：不瞎逛 PATROL，立刻去 CHECKOUT。
	npc.round_time_left = 35.0
	npc.decide()
	check(npc.action == Npc.Action.CHECKOUT and not npc.checkout_rush,
		"场上无更好可拾取商品时载货 NPC 主动前往收银台而不巡场闲逛")

	# 2) 放回诱人地货与很紧的倒计时：触发压哨冲刺收银并甩掉冗余空拖车提速。
	var bait := RICE.duplicate() as ShopItemData
	bait.price = 60.0
	bait.discount_percent = 50
	npc.cart.spawn_item(bait, Vector2(1920, 1280))
	var info := npc._checkout_travel_info()
	npc.preference.time_estimate_error = 0.0
	npc.round_time_left = float(info.eta) + npc.preference.deadline_margin() * 0.5
	npc.decide()
	check(npc.action == Npc.Action.CHECKOUT and npc.checkout_rush,
		"进入收银安全截止窗口后强切压哨冲收银，不贪恋额外拾取")
	check(npc.cart_train.sub_carts.is_empty(),
		"压哨冲收银时自动剪断多余空副车以提升移速确保赶上结算")
	arena.free()


func test_survivor_escape_and_aggressor_intercept() -> void:
	var arena := _make_empty_arena(51)
	var survivor := arena.contestants[0]
	var threat := arena.contestants[1]
	survivor.preference = QUIET_PREF.duplicate()
	threat.preference = CROWD_PREF.duplicate()
	survivor.position = Vector2(2500, 1280)
	threat.position = Vector2(2380, 1280)
	threat.freeze = false
	threat.linear_velocity = Vector2.RIGHT * 190.0
	_give_valuable_cargo(survivor, 3)
	for rival in arena.contestants:
		if rival != survivor and rival != threat:
			rival.position = Vector2(300, 300)

	# 1) 求稳型带货被左边追兵逼近时，撤离方向倾向朝东侧收银台突围（x 增大）。
	survivor.decide()
	check(survivor.action == Npc.Action.RETREAT and survivor.retreat_point.x > survivor.global_position.x,
		"求稳型载货遇敌时优先朝收银方向撤离护货 (retreat=%s vs pos=%s)" % [survivor.retreat_point, survivor.global_position])

	# 2) 好战型面对正冲向收银区的高价值肥羊时，拦截权重高于去拿普通地货。
	var bully := arena.contestants[2]
	var carrier := arena.contestants[3]
	bully.preference = CROWD_PREF.duplicate()
	bully.position = Vector2(3050, 1260)
	carrier.position = Vector2(3200, 1260)
	carrier.linear_velocity = Vector2.RIGHT * 160.0
	_give_valuable_cargo(carrier, 4)
	var far_reward := bully.target_reward(carrier, 200.0)
	carrier.position = Vector2(600, 500)
	carrier.linear_velocity = Vector2.LEFT * 160.0
	var away_reward := bully.target_reward(carrier, 200.0)
	check(far_reward > away_reward,
		"好战型对正在奔赴收银区的满载对手拥有更高的拦截目标评分 (%.3f > %.3f)" % [far_reward, away_reward])
	arena.free()


func test_checkout_route_avoids_interceptor(use_market_layout: bool) -> void:
	var arena := _make_empty_arena(79, use_market_layout)
	var shopper := arena.contestants[0]
	var blocker := arena.contestants[1]
	for rival in arena.contestants:
		rival.position = Vector2(400, 400)
	shopper.preference = QUIET_PREF.duplicate()
	shopper.preference.time_estimate_error = 0.0
	shopper.position = arena.checkout_rect.get_center() + (
		Vector2(0, -330) if use_market_layout else Vector2(-480, -55))
	shopper.round_time_left = 20.0
	shopper.freeze = false
	_give_valuable_cargo(shopper, 3)
	var normal_entry := shopper._checkout_target_point()
	var normal_eta := float(shopper._checkout_travel_info().eta)
	blocker.position = shopper.position.lerp(normal_entry, 0.8)
	blocker.freeze = false
	blocker.set_physics_process(false)
	blocker.set_action(Npc.Action.CHECKOUT)
	shopper.decide()
	check(shopper._checkout_travel_info().point == normal_entry,
		"正常排队结账的对手交给会车处理")

	blocker.set_action(Npc.Action.WAIT)
	shopper.round_time_left = normal_eta + 0.05
	shopper.decide()
	check(shopper.action == Npc.Action.CHECKOUT and shopper.checkout_rush
		and float(shopper._checkout_travel_info().eta) <= normal_eta + 0.01,
		"压哨时继续结账，绕行不能让原本来得及的收银超时")

	shopper.round_time_left = 20.0
	shopper.decide()
	var alternate: Vector2 = shopper._checkout_travel_info().point
	check(shopper.action == Npc.Action.CHECKOUT and alternate.distance_to(normal_entry) > 40.0
		and arena.checkout_rect.has_point(alternate),
		"带货 AI 会避开守在直线路线上的对手并选择另一处入口 (%s -> %s)" % [normal_entry, alternate])
	shopper.active = true
	var closest := INF
	for tick in 4 * Engine.physics_ticks_per_second:
		await physics_frame
		closest = minf(closest, shopper.global_position.distance_to(blocker.global_position))
		arena._step_checkout()
		if shopper.checkout_count > 0:
			break
	check(shopper.settled_score_cents == 1500 and closest > shopper.cart_radius() + blocker.cart_radius(),
		"绕行后保住三件货物并实际完成收银 (settled=%d, gap=%.1f)" % [shopper.settled_score_cents, closest])
	arena.free()


func test_personality_crowd_and_checkout_divergence() -> void:
	var arena := _make_empty_arena(61)
	for rival in arena.contestants:
		rival.position = Vector2(300, 300)

	# 1) 避挤型见收银区拥堵且时间充裕时推迟收银、转去拿外围货错峰。
	var off_peak := arena.contestants[0]
	off_peak.preference = OFF_PEAK_PREF.duplicate()
	off_peak.position = Vector2(2600, 1280)
	off_peak.round_time_left = 40.0
	_give_valuable_cargo(off_peak, 3) # 3/4 格
	var alt_item := off_peak.cart.spawn_item(RICE, Vector2(2460, 1280))
	for i in range(4, 7):
		var jammer := arena.contestants[i]
		jammer.position = Vector2(3420 + (i - 4) * 50, 1280)
		jammer.set_action(Npc.Action.CHECKOUT)
	off_peak.decide()
	check(off_peak.action != Npc.Action.CHECKOUT,
		"错峰型发现收银区拥堵且时间充裕时推迟收银避免扎堆 (got action=%d)" % off_peak.action)
	alt_item.free()

	# 2) 选货时避挤型会自动避开已有对手锁定的商品，分散到其他空闲货品。
	var quiet := arena.contestants[1]
	quiet.preference = QUIET_PREF.duplicate()
	quiet.position = Vector2(1800, 1024)
	var claimed := quiet.cart.spawn_item(APPLE, Vector2(1960, 1024))
	var uncontested := quiet.cart.spawn_item(APPLE, Vector2(1630, 1024))
	var claimer := arena.contestants[2]
	claimer.freeze = false
	claimer.position = Vector2(2150, 1024)
	claimer.set_action(Npc.Action.PICK, claimed)
	quiet.decide()
	check(quiet.action == Npc.Action.PICK and quiet.target == uncontested,
		"避挤型发现对手已锁定某商品时优先选空闲商品分散走位 (target=%s vs uncontested=%s)" % [quiet.target, uncontested])
	claimed.free()
	uncontested.free()

	# 3) 好战型（爱凑热闹）即使自己满车且场上仍有余货，也会在收银/拥堵处主动攻击对手打破僵局。
	var brawler := arena.contestants[3]
	brawler.preference = CROWD_PREF.duplicate()
	brawler.freeze = false
	brawler.position = Vector2(3150, 1260)
	brawler.round_time_left = 40.0
	brawler.cooldown = 0.0
	_give_valuable_cargo(brawler, 4)
	var rush_victim := arena.contestants[4]
	rush_victim.freeze = false
	rush_victim.position = Vector2(3230, 1260)
	rush_victim.linear_velocity = Vector2.RIGHT * 160.0
	_give_valuable_cargo(rush_victim, 3)
	var ground_apple := brawler.cart.spawn_item(APPLE, Vector2(2800, 1260))
	brawler.decide()
	check(brawler.action == Npc.Action.DASH and brawler.best_target == rush_victim,
		"爱凑热闹型满车且有余货时也会主动截击奔赴收银或扎堆的对手 (action=%d)" % brawler.action)
	ground_apple.free()

	# 4) 偏静型在非压哨收银途中遇 crowd.stalled 拥堵时触发 DISPERSE 散开让路，不再原地死顶。
	quiet.cart.clear_cargo()
	_give_valuable_cargo(quiet, 4)
	quiet.position = Vector2(2500, 1280)
	quiet.round_time_left = 40.0
	quiet.set_action(Npc.Action.CHECKOUT)
	quiet.crowd.stalled = [arena.contestants[5]]
	quiet.decide()
	check(quiet.action == Npc.Action.DISPERSE,
		"偏静型在收银遇拥堵僵持时触发 DISPERSE 主动避让 (action=%d)" % quiet.action)
	arena.free()


func test_countdown_planning() -> void:
	var arena := _make_empty_arena(61)
	var cautious := arena.contestants[0]
	var greedy := arena.contestants[1]
	cautious.preference = QUIET_PREF.duplicate()
	greedy.preference = CROWD_PREF.duplicate()
	for npc in [cautious, greedy]:
		npc.preference.time_estimate_error = 0.0
		npc.position = Vector2(2000, 1280)
		npc.active = true
		_give_valuable_cargo(npc, 1)
	for rival in arena.contestants:
		if rival != cautious and rival != greedy:
			rival.position = Vector2(400, 400)
	check(cautious.preference.deadline_margin() > greedy.preference.deadline_margin() + 4.0,
		"保守性格的收银余量明显大于贪心性格")

	# 1) 同样的剩余时间：保守者已经该压哨回程，贪心者还能再等。
	var eta := float(cautious._checkout_travel_info().eta)
	var remaining := eta + greedy.preference.deadline_margin() + 3.0
	cautious.round_time_left = remaining
	greedy.round_time_left = remaining
	cautious.decide()
	greedy.decide()
	check(cautious.action == Npc.Action.CHECKOUT and cautious.checkout_rush,
		"保守性格在贪心性格还能等的时刻已经压哨回程 (action=%d)" % cautious.action)
	check(not greedy.checkout_rush, "贪心性格在同一时刻还不压哨")

	# 2) 时间充裕时去捡远离收银台的货，来不及回收银台时就不去。
	var loner := arena.contestants[2]
	loner.preference = CROWD_PREF.duplicate()
	loner.preference.time_estimate_error = 0.0
	loner.position = Vector2(2000, 1280)
	loner.active = true
	var far_good := loner.cart.spawn_item(APPLE, Vector2(1400, 1280))
	loner.round_time_left = 60.0
	loner.decide()
	check(loner.action == Npc.Action.PICK and loner.target == far_good, "时间充裕时去捡远处的货 (action=%d)" % loner.action)
	loner.set_action(Npc.Action.WAIT)
	loner.round_time_left = 3.0
	loner.decide()
	check(loner.action != Npc.Action.PICK, "捡完赶不回收银台时不再去捡 (action=%d)" % loner.action)

	# 3) 估算带误差：偏差在设定范围内，且会随时间重抽。
	var noisy := arena.contestants[3]
	noisy.preference = CROWD_PREF.duplicate()
	noisy.preference.time_estimate_error = 0.3
	var low := INF
	var high := -INF
	for step in 12:
		noisy.drive_time += Npc.TIME_BIAS_SECONDS + 0.1
		var factor := noisy._time_error_factor()
		low = minf(low, factor)
		high = maxf(high, factor)
	check(low >= 0.7 - 0.0001 and high <= 1.3 + 0.0001 and high - low > 0.05,
		"时间估算误差在设定范围内且会重抽 (%.3f..%.3f)" % [low, high])
	arena.free()


func run_tests() -> void:
	test_trip_cadence_and_post_checkout_trim()
	await process_frame
	test_deadline_rush_and_scarce_checkout()
	await process_frame
	test_survivor_escape_and_aggressor_intercept()
	await process_frame
	await test_checkout_route_avoids_interceptor(false)
	await process_frame
	await test_checkout_route_avoids_interceptor(true)
	await process_frame
	test_personality_crowd_and_checkout_divergence()
	await process_frame
	test_countdown_planning()
	if failures == 0:
		print("npc_checkout_ai: trip cadence, deadline rush, survivor retreat, interception and safe checkout routes passed")
	await finish_suite(1 if failures > 0 else 0)

extends "res://tests/gameplay_test.gd"
## 生鲜区积水玩法测试（§8.2）：
## - Puddles 碰撞判定与 sfx_splash.ogg 声效
## - 高载（已占格数 >= 5）踩水加速、不滑倒
## - 低载（已占格数 <= 4）进水 20% 概率滑倒（晕 1.0s + 掉 1 件 + 5.0s 冷却）

const MAP_SCENE := preload("res://scenes/map/market_map.tscn")
const DEMO := preload("res://tests/market_demo/market_demo.tscn")
const Arena := preload("res://tests/npc_market/npc_market.gd")
const PLAYER_SCENE := preload("res://scenes/characters/player.tscn")
const CART_SCENE := preload("res://scenes/items/market_cart.tscn")
const APPLE := preload("res://resources/items/apple.res")
const Sound := preload("res://scripts/characters/character_audio.gd")
const Puddles := preload("res://scripts/map/puddles.gd")

class Recorder extends Sound:
	var cues: Array[Cue] = []
	func play(cue: Cue) -> void:
		cues.append(cue)
		super(cue)

var failures := 0


func _initialize() -> void:
	run_tests.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _give(actor: MarketCharacter, item_data: ShopItemData) -> void:
	var item := actor.cart.spawn_item(item_data, actor.global_position)
	check(actor.cart.try_pick_up(item), "给角色装载商品失败")


func _step_physics(frames: int) -> void:
	for _i in frames:
		await physics_frame


func test_market_splash_audio() -> void:
	var demo: Arena = DEMO.instantiate()
	var player := demo.player
	var sfx := player.cart.sfx
	sfx.set_script(Recorder)
	sfx.local_player = true
	var recorder := sfx as Recorder
	var dry_pos := Vector2(544, 224)
	player.puddle_slip_chance = 0.0
	root.add_child(demo)
	demo._physics_process(demo.remaining)
	demo.round_music.stop()
	demo.set_physics_process(false)
	for npc in demo.contestants:
		npc.active = false
	player.global_position = dry_pos
	await _step_physics(2)
	check(not player.in_puddle and recorder.cues.count(Sound.Cue.SPLASH) == 0, "干地上不播放溅水声")

	var splash_voice := recorder.get_node("SPLASH") as AudioStreamPlayer2D
	var move_voice := recorder.get_node("MOVE_LOOP") as AudioStreamPlayer2D
	recorder.set_motion(400.0)
	check(splash_voice.volume_db >= move_voice.volume_db + 5.0 and splash_voice.max_polyphony == 1,
		"入水声应高于全速车轮声，单辆车的溅水声不叠播")
	for wet_pos in [Vector2(432, 224), Vector2(432, 224), Vector2(752, 352)]:
		recorder.cues.clear()
		player.global_position = wet_pos
		await _step_physics(2)
		check(player.in_puddle and splash_voice.playing, "新版地图的积水应启动实际播放声源")
		await _step_physics(2)
		check(recorder.cues == [Sound.Cue.SPLASH] and player.stun_left == 0.0,
			"每次入水只播放一次，即使不滑倒或很快重新入水")
		player.global_position = dry_pos
		await _step_physics(2)
		check(not player.in_puddle, "驶离积水后应重新允许入水音效")
	demo.queue_free()
	await process_frame


func run_tests() -> void:
	await test_market_splash_audio()
	var world := Node2D.new()
	var map := MAP_SCENE.instantiate() as Node2D
	var map_camera := map.get_node_or_null("Camera2D") as Camera2D
	if map_camera:
		map_camera.enabled = false
	var items := Node2D.new()
	var carts := Node2D.new()
	world.add_child(map)
	world.add_child(items)
	world.add_child(carts)

	var player := PLAYER_SCENE.instantiate() as MarketCharacter
	var sfx_node := player.cart.sfx
	sfx_node.set_script(Recorder)
	sfx_node.local_player = true
	var recorder := sfx_node as Recorder
	player.cart.items_parent = items
	player.cart_train.carts_parent = carts
	player.position = Vector2(200, 200)
	world.add_child(player)
	root.add_child(world)
	await _step_physics(2)

	var puddles := map.get_node_or_null("Puddles") as Puddles
	check(puddles != null and puddles.is_in_group(Puddles.GROUP_NAME),
		"market_map.tscn 的 Puddles 应挂载 MarketPuddles 并加入 puddles 组")
	var splash_voice := recorder.get_node_or_null("SPLASH") as AudioStreamPlayer2D
	check(splash_voice != null and splash_voice.stream != null
		and splash_voice.stream.resource_path == "res://asserts/audio/sfx/sfx_splash.ogg"
		and splash_voice.bus == &"SFX",
		"CharacterAudio 应在 SFX 总线装配 sfx_splash.ogg")

	var wet_pos := Vector2(1136, 640) # 最宽的 128×64 生鲜积水带左侧，留足向右踩水加速行程
	var dry_pos := Vector2(200, 200)
	check(puddles.contains_circle(wet_pos, player.cart_radius()), "积水格中心点应命中圆形检测")
	check(not puddles.contains_circle(dry_pos, player.cart_radius()), "干燥区域不应命中积水检测")

	# 1. 高载（>= 5 格）：踩水加速、不滑倒、播放溅水音效。
	var sub_cart := CART_SCENE.instantiate()
	carts.add_child(sub_cart)
	sub_cart.global_position = player.rear_anchor_global()
	check(player.cart_train.try_attach_cart(sub_cart), "高载测试应成功挂接 1 节副车扩容")
	for _i in 5:
		_give(player, APPLE)
	check(player.cart.used_slots() == 5 and player.is_puddle_high_load(), "已占 5 格判定为高载")
	player.puddle_slip_chance = 1.0 # 即使 100% 滑倒率下高载也不得滑倒

	var dry_limit := player.effective_cruise_speed()
	player.travel_heading = Vector2.RIGHT
	player.global_position = dry_pos
	player.linear_velocity = Vector2.RIGHT * dry_limit
	sub_cart.global_position = dry_pos - Vector2.RIGHT * 30.0
	sub_cart.linear_velocity = Vector2.RIGHT * dry_limit
	await _step_physics(2)
	for _i in 15:
		player.drive(Vector2.RIGHT, 1.0 / 60.0)
		await physics_frame
	var dry_speed := player.linear_velocity.length()

	recorder.cues.clear()
	player.travel_heading = Vector2.RIGHT
	player.global_position = wet_pos
	player.linear_velocity = Vector2.RIGHT * dry_limit
	sub_cart.global_position = wet_pos - Vector2.RIGHT * 30.0
	sub_cart.linear_velocity = Vector2.RIGHT * dry_limit
	await _step_physics(1)
	check(player.in_puddle, "移入积水后 in_puddle 应为 true")
	check(recorder.cues.has(Sound.Cue.SPLASH), "高载踩水应触发 sfx_splash.ogg")
	var wet_limit := player.effective_cruise_speed()
	check(is_equal_approx(wet_limit, dry_limit * player.puddle_speed_multiplier),
		"高载在积水中巡航速度上限应按倍率提升")
	for _i in 15:
		player.drive(Vector2.RIGHT, 1.0 / 60.0)
		await physics_frame
	var wet_speed := player.linear_velocity.length()
	check(player.in_puddle, "15 帧踩水后仍在积水区内")
	check(wet_speed > dry_speed * 1.15,
		"高载踩水实测推进速度应明显高于干地（dry=%.1f wet=%.1f）" % [dry_speed, wet_speed])
	check(player.stun_left == 0.0 and player.cart.held_items.size() == 5,
		"高载经过积水不应滑倒也不应掉货")

	# 2. 低载（<= 4 格）：默认 20% 概率滑倒统计检验。
	player.cart.clear_cargo()
	player.cart_train.cut_all_sub_carts()
	player.global_position = dry_pos
	player.linear_velocity = Vector2.ZERO
	await _step_physics(2)
	player.puddle_slip_chance = 0.2
	player.puddle_rng.seed = 20261209
	var slip_trials := 0
	for _trial in 200:
		player.global_position = dry_pos
		await _step_physics(1)
		player.stun_left = 0.0
		player.recovery_left = 0.0
		player.puddle_slip_cooldown_left = 0.0
		player.global_position = wet_pos
		await _step_physics(1)
		if player.stun_left > 0.0:
			slip_trials += 1
	check(slip_trials >= 20 and slip_trials <= 60,
		"20%% 滑倒率在 200 次入水中应处于合理波动范围（实际 %d/200）" % slip_trials)

	# 3. 低载滑倒结果校验（晕 1s + 掉 1 件 + 5s 冷却 + SPLASH/DROP 音效）。
	player.global_position = dry_pos
	player.stun_left = 0.0
	player.recovery_left = 0.0
	player.puddle_slip_cooldown_left = 0.0
	await _step_physics(1)
	for item_node in items.get_children():
		item_node.queue_free()
	await _step_physics(1)
	for _i in 3:
		_give(player, APPLE)
	check(player.cart.used_slots() == 3 and not player.is_puddle_high_load(), "3 格商品判定为低载")
	player.puddle_slip_chance = 1.0
	var slipped_signals := [0]
	player.puddle_slipped.connect(func() -> void: slipped_signals[0] += 1)
	recorder.cues.clear()
	player.global_position = wet_pos
	await _step_physics(1)
	check(slipped_signals[0] == 1, "滑倒应发出 puddle_slipped 信号")
	check(is_equal_approx(player.stun_left, 1.0) or (player.stun_left > 0.9 and player.stun_left <= 1.0),
		"低载滑倒应触发 1.0s 眩晕（实际 %.3f）" % player.stun_left)
	check(player.cart.held_items.size() == 2, "低载滑倒应只掉落 1 件商品（剩余 2 件）")
	check(items.get_child_count() == 1, "场上应新增 1 件掉落商品")
	check(player.puddle_slip_cooldown_left > 4.8 and player.puddle_slip_cooldown_left <= 5.0,
		"滑倒后应进入 5.0s 冷却（实际 %.3f）" % player.puddle_slip_cooldown_left)
	check(recorder.cues.count(Sound.Cue.SPLASH) == 1 and recorder.cues.has(Sound.Cue.DROP),
		"入水当帧滑倒只播放一次溅水声，并播放掉落音效")

	# 4. 5s 冷却期间再次进入积水不会滑倒，冷却结束后可再次滑倒。
	player.global_position = dry_pos
	player._physics_process(1.0) # 结束 1s 眩晕
	player._physics_process(1.1) # 结束 1s 恢复保护期，总计经过 2.1s（仍在 5s 冷却内）
	check(player.vulnerable() and player.puddle_slip_cooldown_left > 2.5,
		"2.1s 后恢复可受击状态但仍处于 5s 滑倒冷却内")
	player.global_position = wet_pos
	await _step_physics(1)
	check(player.stun_left == 0.0 and player.cart.held_items.size() == 2,
		"5s 冷却期尚未结束时再次进水不得滑倒")

	player.global_position = dry_pos
	await _step_physics(1)
	player._physics_process(3.2) # 超过剩余 5s 冷却
	check(is_zero_approx(player.puddle_slip_cooldown_left), "累计超过 5s 后冷却归零")
	player.global_position = wet_pos
	await _step_physics(1)
	check(player.stun_left > 0.8 and player.cart.held_items.size() == 1,
		"5s 冷却结束后再次低载进水可再次滑倒并掉 1 件")

	world.queue_free()
	await process_frame
	if failures == 0:
		print("puddles: fresh zone high-load boost, low-load 20% slip (1s stun + 1 drop + 5s cooldown) and sfx_splash passed")
	await finish_suite(1 if failures else 0)

extends "res://tests/gameplay_test.gd"
## 新手教学关卡全流程与防误触回归测试。
## 跑法：Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/levels/test_tutorial_level.gd

const TUTORIAL_SCENE := preload("res://scenes/levels/tutorial_level.tscn")
const TUTORIAL_MAP_SCENE := preload("res://scenes/map/tutorial_map.tscn")
const TutorialScript := preload("res://scripts/levels/tutorial_level.gd")
const RecordStore := preload("res://scripts/data/records.gd")
const Keyboard := preload("res://tests/keyboard_input.gd")

var failures := 0


func _initialize() -> void:
	run_tests.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _step_frames(frames: int) -> void:
	for _i in frames:
		await physics_frame
		await process_frame


func _wait_for_step(level: TutorialScript, target: TutorialScript.Step) -> void:
	for _i in range(Engine.physics_ticks_per_second * 6):
		if level.step == target and not level._lesson_pending:
			return
		await _step_frames(1)
	check(false, "等待教程步骤 %s 超时" % TutorialScript.Step.keys()[target])


func _teleport(body: RigidBody2D, pos: Vector2) -> void:
	body.global_position = pos
	body.linear_velocity = Vector2.ZERO
	PhysicsServer2D.body_set_state(body.get_rid(), PhysicsServer2D.BODY_STATE_TRANSFORM, Transform2D(0.0, pos))
	PhysicsServer2D.body_set_state(body.get_rid(), PhysicsServer2D.BODY_STATE_LINEAR_VELOCITY, Vector2.ZERO)


func _throw_selected(level: TutorialScript, aim_point: Vector2) -> void:
	var cart := level.player.cart
	cart.pointer_world_position = aim_point
	cart.begin_use()
	cart.press_started_ms -= ceili((cart.throw_rules.hold_seconds + cart.throw_rules.charge_seconds) * 1000)
	cart.finish_use()


func run_tests() -> void:
	await _test_tutorial_map()
	await _test_tutorial_flow()
	print("教学关卡测试完成，失败 %d 项" % failures)
	await finish_suite(1 if failures > 0 else 0)


func _test_tutorial_map() -> void:
	var map := TUTORIAL_MAP_SCENE.instantiate() as Node2D
	check(map != null, "tutorial_map.tscn 能正常实例化")
	if not map:
		return
	root.add_child(map)
	await process_frame
	var floor_layer := map.get_node_or_null("Floor") as TileMapLayer
	var zones_layer := map.get_node_or_null("Zones") as TileMapLayer
	var wall_layer := map.get_node_or_null("Wall") as TileMapLayer
	var door_layer := map.get_node_or_null("Door") as TileMapLayer
	var fixtures := map.get_node_or_null("Fixtures") as Node2D
	check(floor_layer != null and floor_layer.get_used_cells().size() == 60 * 64, "教学地图地面为原图一半（60×64 格）")
	check(wall_layer != null and wall_layer.get_used_cells().size() > 0, "教学地图包含围墙")
	check(zones_layer != null and zones_layer.get_cell_atlas_coords(Vector2i(10, 10)) == Vector2i(4, 1), "保留日用区")
	check(zones_layer != null and zones_layer.get_cell_atlas_coords(Vector2i(10, 45)) == Vector2i(2, 1), "保留烘焙区")
	check(door_layer != null and door_layer.get_used_cells().size() > 0, "保留入口大门")
	check(fixtures != null and fixtures.get_child_count() >= 2, "保留收银柜台")
	map.free()


func _test_tutorial_flow() -> void:
	var best_before := int(RecordStore.load_best())
	var level := TUTORIAL_SCENE.instantiate() as TutorialScript
	check(level != null, "tutorial_level.tscn 能正常实例化")
	if not level:
		return
	root.add_child(level)
	await _step_frames(3)

	var player := level.player
	check(player != null and not player.freeze, "教学开局玩家可自由移动")
	check(level.arena_size == Vector2i(1920, 2048), "场地尺寸为原地图一半 1920×2048")
	check(level.spawner.shelf_generator.shelves.size() == 8, "开局生成 8 排固定布局货架")
	check(level.spawner.shelf_generator.goods_count() == 0, "开局货架为空（0 件货物）")
	check(level.spawner.total_cart_count() == 0, "开局无散落购物车")
	check(not level.hud.time_box.visible and not level.hud.income_box.visible, "教学前期隐藏倒计时和已收银 HUD")
	check(level.step == TutorialScript.Step.MOVE, "初始步骤为 MOVE")
	var pad_event := InputEventJoypadButton.new()
	pad_event.button_index = JOY_BUTTON_A
	pad_event.pressed = true
	level._input(pad_event)
	check("左摇杆" in level.hud.broadcast_label.text and not "WASD" in level.hud.broadcast_label.text,
		"手柄输入后教程提示切换为手柄专用文案")
	var key_event := InputEventKey.new()
	key_event.physical_keycode = KEY_W
	key_event.pressed = true
	level._input(key_event)
	check("WASD" in level.hud.broadcast_label.text and not "左摇杆" in level.hud.broadcast_label.text,
		"键盘输入后教程提示切回键鼠专用文案")

	# 1. 移动教学（用真实速度推动刚体位移 >=120px）
	player.linear_velocity = Vector2.LEFT * 450.0
	await _step_frames(22)
	player.linear_velocity = Vector2.ZERO
	check(level.step == TutorialScript.Step.MOVE and player.action_input_locked,
		"完成移动后等待成功语音再进入下一步")
	check("恭喜你学会了移动购物车" in level.hud.broadcast_label.text and level.lesson_voice.stream != null,
		"移动成功播放恭喜语音并显示同步文案")
	await _wait_for_step(level, TutorialScript.Step.DASH)
	check(level.step == TutorialScript.Step.DASH, "位移 >=120px 后进入冲刺教学 DASH")

	# 2. 冲刺教学：小蓄力不通过，>=0.3 通过
	player.launch(Vector2.LEFT, 0.1)
	await _step_frames(2)
	check(level.step == TutorialScript.Step.DASH, "蓄力不足 30% 时不会误过关")
	player.launch(Vector2.LEFT, 0.6)
	await _step_frames(2)
	player.linear_velocity = Vector2.ZERO
	await _wait_for_step(level, TutorialScript.Step.PICK_LETTUCE)
	check(level.step == TutorialScript.Step.PICK_LETTUCE, "有效冲刺后进入拾取生菜 PICK_LETTUCE")
	check(is_instance_valid(level.lettuce_item) and level.lettuce_item.data.item_name == "生菜", "在玩家附近生成生菜")

	# 3. 拾取生菜
	var lettuce_position := level.lettuce_item.global_position
	var screen_transform := level.get_viewport().get_canvas_transform()
	var view := level.get_viewport_rect()
	level.lettuce_item.global_position = screen_transform.affine_inverse() * Vector2(-100, view.get_center().y)
	level._update_objective_indicator()
	check(level.objective_indicator.visible and level.objective_label.text == "生菜",
		"生菜离开屏幕后显示边缘指示")
	check(view.has_point(level.objective_indicator.position) and cos(level.objective_arrow.rotation) < -0.9,
		"边缘指示在屏幕内且箭头指向左侧的生菜")
	level.lettuce_item.global_position = screen_transform.affine_inverse() * view.get_center()
	level._update_objective_indicator()
	check(not level.objective_indicator.visible, "生菜进入画面后隐藏指示")
	level.lettuce_item.global_position = lettuce_position
	_teleport(player, level.lettuce_item.global_position)
	check(player.cart.try_pick_up(level.lettuce_item), "拾取生菜成功")
	await _wait_for_step(level, TutorialScript.Step.DROP_LETTUCE)
	check(level.step == TutorialScript.Step.DROP_LETTUCE, "拾取后进入短按丢弃教学 DROP_LETTUCE")

	# 4. 丢弃生菜：长按投掷误触不会过关，短按丢弃才过关
	player.cart.pointer_world_position = player.global_position + Vector2.LEFT * 120.0
	var thrown_wrong := player.cart.throw_at(0, Vector2.LEFT, 0.5)
	if thrown_wrong:
		player.cart.item_thrown.emit(thrown_wrong)
	await _step_frames(35)
	check(level.step == TutorialScript.Step.DROP_LETTUCE, "丢弃阶段长按投掷不会过关")
	check(is_instance_valid(level.lettuce_item), "误扔出的生菜落地后仍可重拾")
	_teleport(player, level.lettuce_item.global_position)
	check(player.cart.try_pick_up(level.lettuce_item), "重新拾取生菜")
	var dropped := player.cart.drop_at(player.cart.held_items[0], player.global_position)
	player.cart.held_items.clear()
	player.cart.item_rects.clear()
	player.cart.inventory_changed.emit()
	player.cart.item_dropped.emit(dropped.data, dropped)
	await _wait_for_step(level, TutorialScript.Step.THROW_HIT_NPC)
	check(level.step == TutorialScript.Step.THROW_HIT_NPC, "短按丢弃后进入投掷 NPC 教学 THROW_HIT_NPC")
	check(is_instance_valid(level.tutorial_npc) and level.tutorial_npc.active, "生成激活但静止的教学 NPC")

	# 5. 投掷砸晕 NPC：确认静止 + 禁止直接撞晕
	var npc := level.tutorial_npc
	var npc_start_pos := npc.global_position
	await _step_frames(15)
	check(npc.global_position.distance_to(npc_start_pos) < 2.0, "教学 NPC 保持原地不动")
	npc.stun(1.0, player)
	await _step_frames(2)
	check(level.step == TutorialScript.Step.THROW_HIT_NPC and npc.stun_left <= 0.0, "投掷阶段不允许用冲撞致晕过关")

	_teleport(player, level.lettuce_item.global_position)
	check(player.cart.try_pick_up(level.lettuce_item), "拾取生菜准备投掷")
	_throw_selected(level, npc.global_position)
	var thrown_lettuce := level.lettuce_item
	await _step_frames(30)
	check(level.step == TutorialScript.Step.WAIT_NPC_RECOVER, "生菜命中 NPC 后进入眩晕等待")

	await _wait_for_step(level, TutorialScript.Step.REPICK_LETTUCE)
	check(npc.stun_left <= 0.0 and level.lettuce_item == thrown_lettuce, "等老奶恢复后，提示捡回实际扔出的生菜")
	var watermelon := level._watermelon_data
	check(watermelon not in player.cart.held_items, "捡回生菜前不会发放西瓜")
	_teleport(player, thrown_lettuce.global_position)
	check(player.cart.try_pick_up(thrown_lettuce), "捡回生菜后发放西瓜")
	check(level.step == TutorialScript.Step.THROW_HEAVY and player.cart.held_items.size() == 2
		and watermelon in player.cart.held_items, "西瓜直接进入背包并保留生菜")
	check("Tab / RB" in level.hud.broadcast_label.text and player.cart.next_use_item() != watermelon,
		"默认投掷模式选中生菜，并提示玩家切换")
	Keyboard.send_key(KEY_TAB, true)
	Keyboard.send_key(KEY_TAB, false)
	check(player.cart.next_use_item() == watermelon and "已选中西瓜" in level.hud.broadcast_label.text,
		"实际按 Tab 切到重物优先，并选中西瓜")
	_teleport(player, npc.global_position + Vector2.RIGHT * 90.0)
	_throw_selected(level, npc.global_position + Vector2.DOWN * 160.0)
	await _step_frames(38)
	check(level.step == TutorialScript.Step.THROW_HEAVY and "捡回西瓜" in level.hud.broadcast_label.text,
		"西瓜未命中时可捡回重试")
	var watermelon_position := level.watermelon_item.global_position
	screen_transform = level.get_viewport().get_canvas_transform()
	level.watermelon_item.global_position = screen_transform.affine_inverse() * Vector2(-100, view.get_center().y)
	level._update_objective_indicator()
	check(level.objective_indicator.visible and level.objective_label.text == "西瓜", "扔偏的西瓜在屏幕外时显示方向")
	level.watermelon_item.global_position = watermelon_position
	_teleport(player, watermelon_position)
	check(player.cart.try_pick_up(level.watermelon_item), "可以捡回扔偏的西瓜")
	_teleport(player, npc.global_position + Vector2.RIGHT * 90.0)
	_throw_selected(level, npc.global_position)
	await _step_frames(20)
	check(level.step == TutorialScript.Step.WAIT_NPC_RECOVER and npc.stun_left > 0
		and "恭喜你学会了重物投掷" in level.hud.broadcast_label.text,
		"重物优先模式下西瓜命中后，播放成功提示并等待 NPC 恢复")

	# 等待西瓜命中后的眩晕结束，进入冲撞教学。
	await _wait_for_step(level, TutorialScript.Step.RAM_NPC)
	check(level.step == TutorialScript.Step.RAM_NPC, "NPC 解晕后直接解除保护并进入冲撞教学 RAM_NPC")
	check(npc.recovery_left <= 0.0 and npc.allow_ram_stun, "教学 NPC 已解除受击保护且允许冲撞致晕")

	# 6. 冲撞再次撞晕 NPC
	_teleport(player, npc.global_position + Vector2.RIGHT * 65.0)
	player.linear_velocity = Vector2.LEFT * 520.0
	PhysicsServer2D.body_set_state(player.get_rid(), PhysicsServer2D.BODY_STATE_LINEAR_VELOCITY, Vector2.LEFT * 520.0)
	await _step_frames(15)
	check(level.step == TutorialScript.Step.WAIT_NPC_RECOVER and is_instance_valid(npc) and npc.stun_left > 0.0,
		"撞晕后保留 NPC 播放眩晕动画")
	npc.stun_left = level._lesson_left + 0.5
	await _step_frames(ceili(level._lesson_left * Engine.physics_ticks_per_second) + 2)
	check(level.step == TutorialScript.Step.WAIT_NPC_RECOVER, "即使语音先播完也要等待老奶恢复")
	await _wait_for_step(level, TutorialScript.Step.LINK_BOTH_FOR_CUT_ALL)
	check(level.step == TutorialScript.Step.LINK_BOTH_FOR_CUT_ALL, "冲撞再次撞晕 NPC 后进入连车与长按全断教学")
	check(not is_instance_valid(level.tutorial_npc) or level.tutorial_npc.is_queued_for_deletion(), "NPC 再次被撞晕后消失")
	check(level.tutorial_carts.size() == 2, "地图上生成了 2 辆购物车")

	# 7. 连车 + 长按断车（误用短按不能过关）
	var cart_positions: Array[Vector2] = []
	screen_transform = level.get_viewport().get_canvas_transform()
	for sub_cart in level.tutorial_carts:
		cart_positions.append(sub_cart.global_position)
		sub_cart.global_position = screen_transform.affine_inverse() * Vector2(view.end.x + 100, view.get_center().y)
	level._update_objective_indicator()
	check(level.objective_indicator.visible and level.objective_label.text == "空车"
		and cos(level.objective_arrow.rotation) > 0.9, "空车离开屏幕后指向右侧")
	for index in level.tutorial_carts.size():
		level.tutorial_carts[index].global_position = cart_positions[index]
	for sub_cart in level.tutorial_carts:
		_teleport(player, sub_cart.global_position)
		check(player.cart_train.try_attach_cart(sub_cart), "连接第一轮教学购物车")
	check(player.cart_train.sub_carts.size() == 2, "已连满 2 辆副车")
	check("恭喜你学会了挂接购物车" in level.hud.broadcast_label.text, "挂满两辆副车后给出成功反馈")
	await _wait_for_step(level, TutorialScript.Step.LINK_BOTH_FOR_CUT_ALL)
	Keyboard.send_key(KEY_Q, true)
	await _step_frames(2)
	Keyboard.send_key(KEY_Q, false)
	await _step_frames(2)
	check(level.step == TutorialScript.Step.LINK_BOTH_FOR_CUT_ALL and player.cart_train.sub_carts.size() == 1,
		"长按教学时短按 Q 只断尾车，继续留在长按教学")

	for sub_cart in level.tutorial_carts:
		if not sub_cart.is_attached():
			_teleport(player, sub_cart.global_position)
			check(player.cart_train.try_attach_cart(sub_cart), "误操作后冷却已清零，可立即重连尾车")
	Keyboard.send_key(KEY_Q, true)
	await _step_frames(ceili(player.cut_all_hold_seconds * Engine.physics_ticks_per_second) + 2)
	Keyboard.send_key(KEY_Q, false)
	await _wait_for_step(level, TutorialScript.Step.LINK_BOTH_FOR_CUT_PART)
	check(level.step == TutorialScript.Step.LINK_BOTH_FOR_CUT_PART and player.cart_train.sub_carts.is_empty(),
		"长按 Q 断全部副车后进入尾断教学")

	# 8. 再连车并短按 Q 断尾车（误用长按不能过关）
	for sub_cart in level.tutorial_carts:
		_teleport(player, sub_cart.global_position)
		check(player.cart_train.try_attach_cart(sub_cart), "连接第二轮教学购物车")
	check("短按 Q" in level.hud.broadcast_label.text, "尾断教学直接提示短按切车键")
	Keyboard.send_key(KEY_Q, true)
	await _step_frames(ceili(player.cut_all_hold_seconds * Engine.physics_ticks_per_second) + 2)
	Keyboard.send_key(KEY_Q, false)
	await _step_frames(2)
	check(level.step == TutorialScript.Step.LINK_BOTH_FOR_CUT_PART, "尾断教学时长按 Q 不能过关")

	for sub_cart in level.tutorial_carts:
		_teleport(player, sub_cart.global_position)
		check(player.cart_train.try_attach_cart(sub_cart), "重连第二轮教学购物车")
	Keyboard.send_key(KEY_Q, true)
	await _step_frames(2)
	Keyboard.send_key(KEY_Q, false)
	await _wait_for_step(level, TutorialScript.Step.PREPARE_CHECKOUT)
	check("3 秒后开始" in level.hud.broadcast_label.text, "短按断尾车后显示 3 秒模拟抢购准备提示")
	check(player.cart_train.sub_carts.size() == 1, "短按切车后保留了 1 节副车")
	await _step_frames(121)
	check(level.step == TutorialScript.Step.PREPARE_CHECKOUT and level.phase == TutorialScript.Phase.TUTORIAL
		and not level.hud.time_box.visible and not is_instance_valid(level.companion_npc)
		and level.spawner.shelf_generator.goods_count() == 0, "准备倒计时结束前不开始模拟抢购")
	check("1 秒后开始" in level.hud.broadcast_label.text, "模拟抢购准备提示更新剩余时间")
	await _wait_for_step(level, TutorialScript.Step.CHECKOUT_ROUND)
	level._update_objective_indicator()
	check(level.objective_indicator.visible and level.objective_label.text == "收银台",
		"模拟抢购一开始就标出收银台位置")

	# 9. 最后阶段：HUD 显示 40s 倒计时/已收银 + 货架生成新货物 + 活动 NPC 陪玩 + 收银
	check(level.hud.time_box.visible and level.hud.income_box.visible, "最后阶段显示倒计时和已收银 HUD")
	check(is_equal_approx(level.remaining, 40.0) or level.remaining > 39.0, "自由搜刮倒计时为 40 秒")
	check(is_instance_valid(level.companion_npc) and level.companion_npc.active and not level.companion_npc.stationary_dummy,
		"最后阶段生成活动陪玩 NPC")
	var companion_start := level.companion_npc.global_position
	await _step_frames(30)
	check(level.companion_npc.global_position.distance_to(companion_start) > 5.0, "活动陪玩 NPC 会自主移动寻货")
	check(level.spawner.shelf_generator.goods_count() > 0, "货架上生成了新的商品")
	var first_item := level.items.get_child(0) as ShopItem
	check(first_item != null, "场上存在可拾取货架商品")
	if first_item:
		_teleport(player, first_item.global_position)
		check(player.cart.try_pick_up(first_item), "无竞争拾取货架商品")
	_teleport(player, level.checkout_rect.get_center())
	await _step_frames(3)
	check(player.settled_score_cents > 0 and player.checkout_count == 1, "驶入收银处完成收银结算")
	level._update_objective_indicator()
	check(not level.objective_indicator.visible, "完成首次结账后隐藏收银台位置指引")
	check("恭喜你学会了结账" in level.hud.broadcast_label.text, "首次结账播放教程成功提示")
	var remaining_after_checkout := level.remaining
	await _wait_for_step(level, TutorialScript.Step.CHECKOUT_ROUND)
	check(level.remaining < remaining_after_checkout, "首次结账语音期间模拟抢购倒计时继续")

	# 10. 倒计时结束结算：不污染正式纪录且重玩指向教学关
	level.remaining = 0.02
	await _step_frames(4)
	check(level.phase == TutorialScript.Phase.FINISHED, "倒计时结束进入 FINISHED")
	check(int(RecordStore.load_best()) == best_before, "教学关不写入正式模式最高纪录")
	var overlays := level.get_children().filter(func(n: Node) -> bool: return n is CanvasLayer and n.layer == 10)
	check(overlays.size() == 1, "弹出结算覆盖层")
	if overlays.size() == 1:
		var overlay := (overlays[0] as CanvasLayer).get_child(0)
		check(overlay != null and overlay.get("replay_scene") == "res://scenes/levels/tutorial_level.tscn",
			"结算界面再来一局指向教学关自身")

	level.free()

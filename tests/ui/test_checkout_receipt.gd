extends "res://tests/gameplay_test.gd"
## 出票小票展示界面测试：checkout 美术资产接线、商品汇总、逐行打印与跳过、0 收益小票及后续结算页流转。

const RECEIPT_SCENE := preload("res://scenes/ui/checkout_receipt.tscn")
const CHARACTER_SCENE := preload("res://scenes/characters/market_character.tscn")
const ItemData := preload("res://scripts/items/shop_item/shop_item_data.gd")

var failures := 0


func _initialize() -> void:
	run_tests.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _make_item(item_name: String, price: float, discount: int) -> ItemData:
	var data := ItemData.new()
	data.item_name = item_name
	data.price = price
	data.discount_percent = discount
	return data


func run_tests() -> void:
	# 1. 验证结算数据汇总与美术资产接线。
	var shopper: MarketCharacter = CHARACTER_SCENE.instantiate()
	var tv := _make_item("电视机", 1300.0, 20) # 260 元 = 26000 分
	var fish := _make_item("臭咸鱼", 30.0, 40) # 12 元 = 1200 分
	shopper.add_settlement(26000, 28600, 1, [tv])
	shopper.add_settlement(2400, 2400, 2, [fish, fish])
	var summary := shopper.settled_item_summary()
	check(summary.size() == 2, "同品类商品应按名称汇总为 2 行，实际 %d" % summary.size())
	check(summary[0].name == "电视机" and summary[0].count == 1 and summary[0].total_cents == 26000,
		"第一行应汇总电视机明细")
	check(summary[1].name == "臭咸鱼" and summary[1].count == 2 and summary[1].total_cents == 2400,
		"第二行应汇总臭咸鱼数量与小计")

	var layer := CanvasLayer.new()
	root.add_child(layer)
	var receipt := RECEIPT_SCENE.instantiate()
	receipt.apply_summary_from_character(shopper)
	receipt.best_cents = 31000
	receipt.new_record = true
	receipt.replay_scene = "res://scenes/levels/tutorial_level.tscn"
	layer.add_child(receipt)
	await process_frame

	var counter := receipt.get_node_or_null("Counter") as TextureRect
	var top_tex := receipt.get_node_or_null("ReceiptClip/ScrollContainer/Paper/ReceiptTop") as TextureRect
	var bottom_tex := receipt.get_node_or_null("ReceiptClip/ScrollContainer/Paper/ReceiptBottom") as TextureRect
	var body_panel := receipt.get_node_or_null("ReceiptClip/ScrollContainer/Paper/BodyPanel") as PanelContainer
	check(counter != null and counter.texture.resource_path.ends_with("ui_checkout_counter.png"),
		"收银台出票机使用 ui_checkout_counter.png")
	check(top_tex != null and top_tex.texture.resource_path.ends_with("ui_receipt_top.png"),
		"小票顶部使用 ui_receipt_top.png")
	check(bottom_tex != null and bottom_tex.texture.resource_path.ends_with("ui_receipt_bottom.png"),
		"小票撕边使用 ui_receipt_bottom.png")
	check(receipt.is_entering(), "初始进入时打票机先从屏幕上方滑入")
	check(not receipt.receipt_clip.visible, "打票机入场期间尚未开始出票")
	check(not receipt.continue_button.visible, "打票机入场期间尚未显示继续按钮")
	check(receipt.backdrop.color.a < 0.25, "入场初期背景尚在渐变中")
	check(receipt.counter.offset_top < 0.0, "入场初期打票机位于屏幕上方")

	# 2. 等待打票机入场完毕后再开始逐行打印，测试跳过与按钮弹入、退出动画与结果页流转。
	await create_timer(0.45).timeout
	check(receipt.is_printing(), "打票机入场完成后进入逐行打印状态")
	check(receipt.receipt_clip.visible, "开始打印后显示小票区域")
	check(not receipt.continue_button.visible, "打印过程中按钮保持隐藏")
	check(is_equal_approx(receipt.counter.offset_top, 32.0), "打票机入场结束后停留在目标高度")
	check(is_equal_approx(receipt.backdrop.color.a, 0.86), "背景渐变到目标暗色")
	await process_frame
	check(body_panel != null and body_panel.size.y > 0.0, "BodyPanel 高度应随内容撑开")

	receipt._process(0.25)
	check(receipt.items_box.get_child(0).visible, "推进一帧后应打印出第一行商品")
	receipt.skip_printing(false)
	check(receipt.is_ready_to_continue(), "跳过打印后进入待继续状态")
	check(receipt.summary_box.visible, "跳过后显示底部汇总区域")
	check(receipt.continue_button.visible, "打印完成后显示继续按钮")
	check(receipt.base_value_label.text == "¥ 284", "基础价值显示 ¥ 284")
	check(receipt.bonus_value_label.text == "+¥ 26", "串车额外加成显示 +¥ 26")
	check(receipt.final_score_label.text == "¥ 310", "最终结算金额显示 ¥ 310")
	check(receipt.checkout_count_label.text == "收银 2 次", "显示有效收银次数")
	check(receipt.continue_label.text == "查看结算", "打印完成后按钮变为查看结算")
	await create_timer(0.40).timeout
	check(is_equal_approx(receipt.continue_button.offset_top, -120.0), "按钮从底部弹至停留位置")

	receipt.proceed(true)
	check(receipt.is_exiting(), "点击按钮后进入退场动画状态")
	await create_timer(0.45).timeout
	check(layer.get_child_count() == 1, "退场动画完成后切换到个人结算页")
	var next_success := layer.get_child(0)
	check(next_success.name == "ResultSuccess" and next_success.score_cents == 31000
		and next_success.best_cents == 31000 and next_success.new_record
		and next_success.replay_scene == "res://scenes/levels/tutorial_level.tscn",
		"正常流转到 result_success 并透传得分、新纪录与 replay_scene")
	next_success.queue_free()
	await process_frame

	# 3. 0 收益短小票 -> result_failure。
	var zero_receipt := RECEIPT_SCENE.instantiate()
	zero_receipt.score_cents = 0
	zero_receipt.base_cents = 0
	zero_receipt.bonus_cents = 0
	zero_receipt.checkout_count = 0
	zero_receipt.unscored_cents = 15000
	zero_receipt.animate_on_ready = false
	layer.add_child(zero_receipt)
	await process_frame
	check(zero_receipt.is_ready_to_continue(), "关闭开局动画时直接完整展开")
	check(zero_receipt.continue_button.visible, "关闭开局动画时直接显示继续按钮")
	check(zero_receipt.items_box.get_child_count() == 2, "0 收益且有未计分商品时显示提示与未计分价值两行")
	zero_receipt.proceed(false)
	await process_frame
	var next_failure := layer.get_child(0)
	check(next_failure.name == "ResultFailure" and next_failure.score_cents == 0
		and next_failure.unscored_cents == 15000,
		"0 收益小票点击继续后进入 result_failure 并透传未计分价值")

	shopper.free()
	layer.free()
	if failures == 0:
		print("checkout_receipt: assets, itemized summary, print/skip and result handoff passed")
	await finish_suite(1 if failures else 0)

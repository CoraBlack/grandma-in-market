extends Control
## 回合结束出票小票展示界面：
## 1. 打票机从屏幕上方滑入，同时背景渐变为目标暗色遮罩；
## 2. 打票机到位后开始逐行打印小票；
## 3. 打印完毕后按钮从屏幕下方弹出；
## 4. 点击按钮后小票断开向下移出屏幕、打票机向上移出屏幕，随后显示结算页。

signal print_finished
signal continued

enum Phase { ENTERING, PRINTING, READY, EXITING }

const LOADING_SCENE := "res://scenes/ui/loading.tscn"
const RESULT_SUCCESS_SCENE := preload("res://scenes/ui/result_success.tscn")
const RESULT_FAILURE_SCENE := preload("res://scenes/ui/result_failure.tscn")
const BEEP_SFX := preload("res://asserts/audio/alts/sfx_checkout_scanner_beep.wav")
const COMPLETE_SFX := preload("res://asserts/audio/sfx/sfx_checkout.ogg")
const UiFocus := preload("res://scripts/ui/ui_focus.gd")
const SCROLL_STEP := 96
const RANK_FRAMES: Array[Texture2D] = [
	preload("res://asserts/texture/ui/hud/ui_frame_rank_1.png"),
	preload("res://asserts/texture/ui/hud/ui_frame_rank_2.png"),
	preload("res://asserts/texture/ui/hud/ui_frame_rank_3.png"),
]

const ENTER_SECONDS := 0.38
const BUTTON_POP_SECONDS := 0.34
const EXIT_SECONDS := 0.36

const INK_DARK := Color(0.0745098, 0.137255, 0.290196, 1)
const INK_MUTED := Color(0.419608, 0.447059, 0.505882, 1)
const INK_ALERT := Color(0.85098, 0.290196, 0.239216, 1)
const INK_BONUS := Color(0.768627, 0.427451, 0.070588, 1)

## 本局累计收银收益（分）。
@export var score_cents := 0
## 本局已收银商品基础总价值（分）。
@export var base_cents := 0
## 串车倍率额外收益（分）。
@export var bonus_cents := 0
var event_adjustment_cents := 0
## 有效收银次数。
@export var checkout_count := 0
## 局末未收银的购物车价值（分）。
@export var unscored_cents := 0
## 历史最高纪录（分）。
@export var best_cents := 0
## 是否刷新历史纪录。
@export var new_record := false
## 下一界面点击「再来一局」时的目标场景。
@export var replay_scene := LOADING_SCENE
## 是否在进入时播放入场与逐行打印动画。
@export var animate_on_ready := true
## 下一结算页场景；留空时按 score_cents > 0 自动选择 result_success 或 result_failure。
@export var next_scene: PackedScene

## 汇总后的商品明细：[{ "name": String, "count": int, "total_cents": int }]。
var item_entries: Array[Dictionary] = []

@export var backdrop: ColorRect
@export var counter: Control
@export var receipt_clip: Control
@export var scroll_container: ScrollContainer
@export var items_box: VBoxContainer
@export var summary_box: VBoxContainer
@export var receipt_title: Label
@export var checkout_count_label: Label
@export var base_value_label: Label
@export var bonus_value_label: Label
@export var bonus_caption_label: Label
@export var final_score_label: Label
@export var continue_button: BaseButton
@export var continue_label: Label
@export var hint_label: Label
@export var beep_player: AudioStreamPlayer
@export var complete_player: AudioStreamPlayer

var phase := Phase.ENTERING
var _item_rows: Array[Control] = []
var _printed_rows := 0
var _step_elapsed := 0.0
var _step_interval := 0.14
var _scroll_to_bottom := false
var _proceeded := false
var _active_tween: Tween
var _ranking_records: Array[Dictionary] = []
var _local_player_id := -1
var _showing_rankings := false
var _ranking_outcome := ""
var _ranking_return_scene := ""
var rankings_completed: Callable
var rankings_complete_text := ""

var _backdrop_target_alpha := 0.86
var _counter_rest_top := 32.0
var _counter_rest_bottom := 320.0
var _receipt_rest_top := 275.0
var _receipt_rest_bottom := 900.0
var _button_rest_top := -120.0
var _button_rest_bottom := -36.0


func _ready() -> void:
	if not counter:
		counter = get_node_or_null("Counter") as Control
	if not receipt_clip:
		receipt_clip = get_node_or_null("ReceiptClip") as Control
	if backdrop:
		_backdrop_target_alpha = backdrop.color.a
		backdrop.gui_input.connect(_on_surface_gui_input)
	if scroll_container:
		scroll_container.gui_input.connect(_on_surface_gui_input)
	if counter:
		_counter_rest_top = counter.offset_top
		_counter_rest_bottom = counter.offset_bottom
	if receipt_clip:
		_receipt_rest_top = receipt_clip.offset_top
		_receipt_rest_bottom = receipt_clip.offset_bottom
	if continue_button:
		_button_rest_top = continue_button.offset_top
		_button_rest_bottom = continue_button.offset_bottom
		continue_button.pressed.connect(_on_continue_pressed)
	UiFocus.setup([continue_button])
	if beep_player and not beep_player.stream:
		beep_player.stream = BEEP_SFX
	if complete_player and not complete_player.stream:
		complete_player.stream = COMPLETE_SFX
	rebuild_receipt()
	if animate_on_ready:
		start_sequence()
	else:
		skip_printing(false, false)


func is_entering() -> bool:
	return phase == Phase.ENTERING


func is_printing() -> bool:
	return phase == Phase.PRINTING


func is_ready_to_continue() -> bool:
	return phase == Phase.READY


func is_exiting() -> bool:
	return phase == Phase.EXITING


func apply_summary_from_character(shopper: MarketCharacter) -> void:
	if not shopper:
		return
	score_cents = shopper.settled_score_cents
	base_cents = shopper.settled_base_cents
	bonus_cents = shopper.settled_score_cents - shopper.settled_base_cents
	event_adjustment_cents = shopper.settled_event_adjustment_cents
	checkout_count = shopper.checkout_count
	unscored_cents = shopper.cart.savings_cents() if shopper.cart else 0
	item_entries = shopper.settled_item_summary()


func set_rankings(records: Array[Dictionary], player_id: int) -> void:
	_ranking_records = records.duplicate(true)
	_local_player_id = player_id


func configure_final_rankings(records: Array[Dictionary], highlighted_id: int, outcome: String, return_scene: String) -> void:
	set_rankings(records, highlighted_id)
	_showing_rankings = true
	_ranking_outcome = outcome
	_ranking_return_scene = return_scene
	animate_on_ready = false


func rebuild_receipt() -> void:
	if items_box:
		for child in items_box.get_children():
			items_box.remove_child(child)
			child.queue_free()
	_item_rows.clear()
	if _showing_rankings:
		receipt_title.text = "老奶超市 · 全场排名" if _ranking_outcome.is_empty() else "老奶超市 · 商品价值榜"
		checkout_count_label.text = "最终金额" if _ranking_outcome.is_empty() else _ranking_outcome
		for index in _ranking_records.size():
			var row := _make_rank_row(_ranking_records[index])
			row.name = "RankRow%d" % (index + 1)
			items_box.add_child(row)
			_item_rows.append(row)
		return
	if checkout_count_label:
		checkout_count_label.text = "收银 %d 次" % checkout_count
	if score_cents <= 0 or item_entries.is_empty():
		var notice := _make_row("未在规定时间内完成结账", "", INK_ALERT)
		items_box.add_child(notice)
		_item_rows.append(notice)
		if unscored_cents > 0:
			var lost := _make_row("未计分购物车", "¥ %s" % format_cents(unscored_cents), INK_MUTED)
			items_box.add_child(lost)
			_item_rows.append(lost)
	else:
		for entry in item_entries:
			var item_name := str(entry.get("name", "商品"))
			var count := int(entry.get("count", 1))
			var total := int(entry.get("total_cents", 0))
			var row := _make_row("%s  ×%d" % [item_name, count], "¥ %s" % format_cents(total), INK_DARK)
			items_box.add_child(row)
			_item_rows.append(row)
	if base_value_label:
		base_value_label.text = "¥ %s" % format_cents(base_cents)
	if bonus_value_label:
		var prefix := "−¥ " if bonus_cents < 0 else "+¥ "
		bonus_value_label.text = prefix + format_cents(absi(bonus_cents))
		var ink := INK_ALERT if bonus_cents < 0 else (INK_BONUS if bonus_cents > 0 else INK_MUTED)
		bonus_value_label.add_theme_color_override("font_color", ink)
	if bonus_caption_label:
		bonus_caption_label.text = "串车与活动调整" if event_adjustment_cents != 0 else "串车倍率加成"
	if final_score_label:
		final_score_label.text = "¥ %s" % format_cents(score_cents)
		final_score_label.add_theme_color_override("font_color", INK_DARK if score_cents > 0 else INK_ALERT)


## 第一阶段：打票机从屏幕上方滑入，背景同步渐变为目标暗色。
func start_sequence() -> void:
	_kill_tween()
	phase = Phase.ENTERING
	_prepare_hidden_receipt()
	_hide_continue_button()
	if backdrop:
		backdrop.color.a = 0.0
	if counter:
		var counter_h := _counter_rest_bottom - _counter_rest_top
		counter.offset_top = -counter_h - 16.0
		counter.offset_bottom = -16.0
	_refresh_controls()
	_active_tween = create_tween().set_parallel(true)
	if backdrop:
		_active_tween.tween_property(backdrop, "color:a", _backdrop_target_alpha, ENTER_SECONDS).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	if counter:
		_active_tween.tween_property(counter, "offset_top", _counter_rest_top, ENTER_SECONDS).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_active_tween.tween_property(counter, "offset_bottom", _counter_rest_bottom, ENTER_SECONDS).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_active_tween.chain().tween_callback(_begin_printing)


func _prepare_hidden_receipt() -> void:
	_printed_rows = 0
	_step_elapsed = 0.0
	_step_interval = clampf(2.2 / maxf(1.0, float(_item_rows.size() + 1)), 0.07, 0.20)
	for row in _item_rows:
		row.visible = false
	if summary_box:
		summary_box.visible = false
	if receipt_clip:
		receipt_clip.visible = false
		receipt_clip.offset_top = _receipt_rest_top
		receipt_clip.offset_bottom = _receipt_rest_bottom
	if scroll_container:
		scroll_container.scroll_vertical = 0


func _hide_continue_button() -> void:
	if not continue_button:
		return
	continue_button.visible = false
	continue_button.disabled = false
	var btn_h := _button_rest_bottom - _button_rest_top
	continue_button.offset_top = 24.0
	continue_button.offset_bottom = 24.0 + btn_h


func _show_continue_button(animate: bool) -> void:
	if not continue_button:
		return
	if continue_label:
		continue_label.text = _continue_text()
	var btn_h := _button_rest_bottom - _button_rest_top
	continue_button.disabled = false
	continue_button.show()
	continue_button.offset_top = 24.0 if animate else _button_rest_top
	continue_button.offset_bottom = 24.0 + btn_h if animate else _button_rest_bottom
	continue_button.grab_focus()
	if not animate:
		return
	_kill_tween()
	_active_tween = create_tween().set_parallel(true)
	_active_tween.tween_property(continue_button, "offset_top", _button_rest_top, BUTTON_POP_SECONDS).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_active_tween.tween_property(continue_button, "offset_bottom", _button_rest_bottom, BUTTON_POP_SECONDS).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _continue_text() -> String:
	if _showing_rankings and rankings_completed.is_valid():
		return rankings_complete_text
	if not _ranking_return_scene.is_empty():
		return "返回主菜单"
	if _showing_rankings:
		return "查看最终结算"
	return "查看结算" if _ranking_records.is_empty() else "查看排名"


## 第二阶段：打票机就位后开始逐行打印小票。
func _begin_printing() -> void:
	if phase != Phase.ENTERING:
		return
	phase = Phase.PRINTING
	if receipt_clip:
		receipt_clip.visible = true
	_refresh_controls()


func skip_printing(play_complete_sfx := true, animate_button := true) -> void:
	if phase == Phase.EXITING:
		return
	_kill_tween()
	var was_active := phase == Phase.ENTERING or phase == Phase.PRINTING
	phase = Phase.READY
	if backdrop:
		backdrop.color.a = _backdrop_target_alpha
	if counter:
		counter.offset_top = _counter_rest_top
		counter.offset_bottom = _counter_rest_bottom
	if receipt_clip:
		receipt_clip.visible = true
		receipt_clip.offset_top = _receipt_rest_top
		receipt_clip.offset_bottom = _receipt_rest_bottom
	_printed_rows = _item_rows.size()
	for row in _item_rows:
		row.visible = true
	if summary_box:
		summary_box.visible = not _showing_rankings
	if beep_player and beep_player.playing:
		beep_player.stop()
	if play_complete_sfx and complete_player:
		complete_player.play()
	_scroll_after_printing()
	_show_continue_button(animate_button)
	_refresh_controls()
	if was_active:
		print_finished.emit()


## 第四阶段：点击按钮后小票断开向下滑出、打票机向上收回、按钮向下退场，结束后显示结算页。
func proceed(animate := true) -> void:
	if _proceeded:
		return
	_proceeded = true
	continued.emit()
	if not animate:
		_finish_proceed()
		return
	_kill_tween()
	phase = Phase.EXITING
	if hint_label:
		hint_label.visible = false
	var viewport_h := maxf(get_viewport_rect().size.y, 1080.0)
	_active_tween = create_tween().set_parallel(true)
	if receipt_clip:
		var clip_h := _receipt_rest_bottom - _receipt_rest_top
		_active_tween.tween_property(receipt_clip, "offset_top", viewport_h + 40.0, EXIT_SECONDS).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		_active_tween.tween_property(receipt_clip, "offset_bottom", viewport_h + 40.0 + clip_h, EXIT_SECONDS).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	if counter:
		var counter_h := _counter_rest_bottom - _counter_rest_top
		_active_tween.tween_property(counter, "offset_top", -counter_h - 24.0, EXIT_SECONDS).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		_active_tween.tween_property(counter, "offset_bottom", -24.0, EXIT_SECONDS).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	if continue_button and continue_button.visible:
		var btn_h := _button_rest_bottom - _button_rest_top
		continue_button.disabled = true
		_active_tween.tween_property(continue_button, "offset_top", 24.0, EXIT_SECONDS * 0.7).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		_active_tween.tween_property(continue_button, "offset_bottom", 24.0 + btn_h, EXIT_SECONDS * 0.7).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_active_tween.chain().tween_callback(_finish_proceed)


func _finish_proceed() -> void:
	if _showing_rankings and rankings_completed.is_valid():
		rankings_completed.call()
		return
	if not _ranking_return_scene.is_empty():
		get_tree().change_scene_to_file(_ranking_return_scene)
		return
	if not _showing_rankings and not _ranking_records.is_empty():
		_showing_rankings = true
		_proceeded = false
		rebuild_receipt()
		if animate_on_ready:
			start_sequence()
		else:
			skip_printing(false, false)
		return
	var packed := _resolve_next_scene()
	if not packed:
		queue_free()
		return
	var next_overlay := packed.instantiate()
	_populate_next_overlay(next_overlay)
	var parent_node := get_parent()
	if parent_node:
		parent_node.add_child(next_overlay)
		queue_free()
	else:
		get_tree().root.add_child(next_overlay)
		queue_free()


func _resolve_next_scene() -> PackedScene:
	if next_scene:
		return next_scene
	return RESULT_SUCCESS_SCENE if score_cents > 0 else RESULT_FAILURE_SCENE


func _populate_next_overlay(overlay: Node) -> void:
	if overlay == null:
		return
	overlay.set("score_cents", score_cents)
	overlay.set("replay_scene", replay_scene)
	if score_cents > 0:
		overlay.set("best_cents", best_cents)
		overlay.set("new_record", new_record)
	else:
		overlay.set("unscored_cents", unscored_cents)


func _process(delta: float) -> void:
	if _scroll_to_bottom and scroll_container:
		var vbar := scroll_container.get_v_scroll_bar()
		if vbar:
			scroll_container.scroll_vertical = int(vbar.max_value)
		_scroll_to_bottom = false
	if phase != Phase.PRINTING:
		return
	_step_elapsed += delta
	while phase == Phase.PRINTING and _step_elapsed >= _step_interval:
		_step_elapsed -= _step_interval
		_advance_print_step()


func _advance_print_step() -> void:
	if _printed_rows < _item_rows.size():
		_item_rows[_printed_rows].visible = true
		_printed_rows += 1
		if beep_player:
			beep_player.pitch_scale = minf(1.8, 1.0 + 0.04 * float(_printed_rows - 1))
			beep_player.play()
		_queue_scroll_to_bottom()
		return
	phase = Phase.READY
	if summary_box:
		summary_box.visible = not _showing_rankings
	if complete_player:
		complete_player.play()
	_scroll_after_printing()
	_show_continue_button(true)
	_refresh_controls()
	print_finished.emit()


func _queue_scroll_to_bottom() -> void:
	_scroll_to_bottom = true


func _scroll_after_printing() -> void:
	if _showing_rankings and scroll_container:
		_scroll_to_bottom = false
		scroll_container.scroll_vertical = 0
	else:
		_queue_scroll_to_bottom()


func _kill_tween() -> void:
	if _active_tween and _active_tween.is_valid():
		_active_tween.kill()
	_active_tween = null


func _refresh_controls() -> void:
	if not hint_label:
		return
	match phase:
		Phase.ENTERING:
			hint_label.text = "正在准备打票机… 鼠标左键或按空格 / A 跳过"
			hint_label.visible = true
		Phase.PRINTING:
			hint_label.text = "正在打印小票… 鼠标左键或按空格 / A 展开"
			hint_label.visible = true
		Phase.READY:
			hint_label.text = "滚轮 / 方向键查看排名" if _showing_rankings else (
				"滚轮 / 方向键查看明细 · 点击按钮或按空格 / A %s" % _continue_text())
			hint_label.visible = true
		Phase.EXITING:
			hint_label.visible = false


func _on_continue_pressed() -> void:
	match phase:
		Phase.ENTERING, Phase.PRINTING:
			skip_printing()
		Phase.READY:
			proceed()


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or phase == Phase.EXITING:
		return
	if event.is_action_pressed(&"ui_accept"):
		get_viewport().set_input_as_handled()
		_on_continue_pressed()
	elif phase == Phase.READY and scroll_container:
		if event.is_action_pressed(&"ui_up"):
			scroll_container.scroll_vertical -= SCROLL_STEP
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed(&"ui_down"):
			scroll_container.scroll_vertical += SCROLL_STEP
			get_viewport().set_input_as_handled()


func _on_surface_gui_input(event: InputEvent) -> void:
	if (phase == Phase.ENTERING or phase == Phase.PRINTING) and event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			get_viewport().set_input_as_handled()
			skip_printing()


func _make_rank_row(record: Dictionary) -> PanelContainer:
	var rank: int = record.rank
	var is_player: bool = record.player_id == _local_player_id
	var row := PanelContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#e5ce91") if is_player else Color.TRANSPARENT
	style.content_margin_left = 10.0
	style.content_margin_right = 10.0
	style.content_margin_top = 4.0
	style.content_margin_bottom = 4.0
	row.add_theme_stylebox_override("panel", style)

	var content := _make_row(str(record.nickname), "¥ %.2f" % (int(record.final_score) / 100.0), INK_DARK)
	content.get_child(0).name = "ShopperName"
	content.get_child(1).name = "Amount"
	for label: Label in content.get_children():
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(content)

	var rank_label := Label.new()
	rank_label.name = "Rank"
	rank_label.custom_minimum_size.x = 42.0
	rank_label.text = str(rank)
	rank_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rank_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	rank_label.add_theme_color_override("font_color", INK_DARK)
	rank_label.add_theme_font_size_override("font_size", 28)
	content.add_child(rank_label)
	content.move_child(rank_label, 0)

	var portrait := TextureRect.new()
	portrait.name = "Portrait"
	portrait.custom_minimum_size = Vector2(52.0, 52.0)
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var portrait_path: String = record.get("portrait_path", "")
	if not portrait_path.is_empty():
		var head := load(portrait_path) as Texture2D
		portrait.texture = head
		var image := head.get_image() if head else null
		if image and image.get_used_rect().has_area():
			var cropped := AtlasTexture.new()
			cropped.atlas = head
			cropped.region = image.get_used_rect()
			portrait.texture = cropped
	content.add_child(portrait)
	content.move_child(portrait, 1)
	if rank >= 1 and rank <= RANK_FRAMES.size():
		var frame := TextureRect.new()
		frame.name = "RankFrame"
		frame.texture = RANK_FRAMES[rank - 1]
		frame.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
		portrait.add_child(frame)
		frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return row


func _make_row(left_text: String, right_text: String, color: Color) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_theme_constant_override("separation", 12)
	var left := Label.new()
	left.text = left_text
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.mouse_filter = Control.MOUSE_FILTER_PASS
	left.add_theme_color_override("font_color", color)
	left.add_theme_font_size_override("font_size", 26)
	row.add_child(left)
	if not right_text.is_empty():
		var right := Label.new()
		right.text = right_text
		right.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		right.mouse_filter = Control.MOUSE_FILTER_PASS
		right.add_theme_color_override("font_color", color)
		right.add_theme_font_size_override("font_size", 26)
		row.add_child(right)
	return row


## 128000 分 → "1,280"（千分位）。
func format_cents(cents: int) -> String:
	var digits := str(roundi(float(cents) / 100.0))
	var out := ""
	while digits.length() > 3:
		out = "," + digits.substr(digits.length() - 3) + out
		digits = digits.substr(0, digits.length() - 3)
	return digits + out

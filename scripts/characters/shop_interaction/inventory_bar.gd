extends Control

const Player := preload("res://scripts/characters/player.gd")
const Interaction := preload("res://scripts/characters/shop_interaction/shop_interaction.gd")

## 要显示的本地玩家。占格、图标、扩容尺寸、丢弃模式与待出手高光均实时跟随其车链状态。
@export var player: Player
## 单个网格单元的屏幕像素尺寸（默认 56 × 56，所有车数共用同一连续网格）。
@export var cell_size := Vector2(56.0, 56.0)
## 容量变化时网格尺寸过渡动画时长（秒）。
@export_range(0.0, 1.0, 0.02, "suffix:s") var slide_seconds := 0.18

var _grid_size := Vector2i(2, 2)
var _target_panel_size := Vector2(112.0, 112.0)
var _cur_panel_size := Vector2(112.0, 112.0)
var _flash_tween: Tween
var _flash_alpha := 0.0:
	set(value):
		_flash_alpha = value
		queue_redraw()


func _ready() -> void:
	clip_contents = false
	player.cart.inventory_changed.connect(_sync_items)
	player.cart.selection_changed.connect(_sync_selection)
	player.cart.throw_mode_changed.connect(_sync_selection)
	player.pickup_capacity_blocked.connect(_flash_capacity_border)
	resized.connect(_layout_slots)
	_sync_items()
	snap_animations()


func _flash_capacity_border() -> void:
	if _flash_tween:
		_flash_tween.kill()
	_flash_alpha = 1.0
	_flash_tween = create_tween()
	_flash_tween.tween_property(self, "_flash_alpha", 0.0, 0.28).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func snap_animations() -> void:
	_cur_panel_size = _target_panel_size
	_layout_slots()
	queue_redraw()


func active_grid_size() -> Vector2i:
	return _grid_size


func panel_rect() -> Rect2:
	return Rect2(size - _cur_panel_size, _cur_panel_size)


func cart_panel_rects() -> Array[Rect2]:
	return [panel_rect()]


func cart_panel_screen_rects() -> Array[Rect2]:
	var base := get_global_rect().position
	var rect := panel_rect()
	return [Rect2(base + rect.position, rect.size)]


func mode_badge_text() -> String:
	if not player or not player.cart:
		return ""
	if player.cart.throw_mode == Interaction.ThrowMode.HEAVIEST:
		return "重击模式 [Tab/RB] · 重量优先"
	return "经济模式 [Tab/RB] · 便宜优先"


func mode_badge_rect() -> Rect2:
	var panel := panel_rect()
	var width := maxf(panel.size.x, 208.0)
	var height := 24.0
	return Rect2(panel.end.x - width, panel.position.y - height - 6.0, width, height)


func _panel_size(grid_size: Vector2i) -> Vector2:
	return Vector2(maxi(1, grid_size.x), maxi(1, grid_size.y)) * cell_size


func _sync_grid_metrics() -> void:
	_grid_size = player.cart.active_grid_size() if (player and player.cart) else Vector2i(2, 2)
	_target_panel_size = _panel_size(_grid_size)
	if slide_seconds <= 0.0:
		_cur_panel_size = _target_panel_size
	offset_left = offset_right - _target_panel_size.x
	offset_top = offset_bottom - _target_panel_size.y


func _cell_rect(panel_origin: Vector2, cells: Rect2i) -> Rect2:
	return Rect2(panel_origin + Vector2(cells.position) * cell_size, Vector2(cells.size) * cell_size).grow(-1.0)


func _draw_mode_badge() -> void:
	var text := mode_badge_text()
	if text.is_empty():
		return
	var rect := mode_badge_rect()
	var is_heavy := player.cart.throw_mode == Interaction.ThrowMode.HEAVIEST
	var bg := Color(0.24, 0.11, 0.08, 0.90) if is_heavy else Color(0.07, 0.17, 0.15, 0.90)
	var border := Color(0.98, 0.62, 0.25, 0.95) if is_heavy else Color(0.32, 0.85, 0.68, 0.95)
	draw_rect(rect, bg)
	draw_rect(rect.grow(-0.5), border, false, 1.5)
	var font := get_theme_default_font()
	if font:
		var font_size := 13
		var ascent := font.get_ascent(font_size)
		var text_pos := Vector2(rect.position.x + 8.0, rect.position.y + (rect.size.y - font.get_height(font_size)) * 0.5 + ascent)
		draw_string(font, text_pos, text, HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 16.0, font_size, Color(0.96, 0.98, 0.98))


func _draw() -> void:
	_draw_mode_badge()
	var origin := size - _target_panel_size
	var border_box := panel_rect()
	draw_rect(border_box, Color(0.05, 0.08, 0.09, 0.72))
	for y in _grid_size.y:
		for x in _grid_size.x:
			var rect := _cell_rect(origin, Rect2i(x, y, 1, 1))
			if rect.end.x < border_box.position.x - 2.0 or rect.end.y < border_box.position.y - 2.0:
				continue
			draw_rect(rect, Color(0.08, 0.11, 0.12, 0.86))
			draw_rect(rect.grow(-0.5), Color(0.40, 0.48, 0.48, 1.0), false, 1.0)
	if _flash_alpha > 0.0:
		draw_rect(border_box.grow(2.0), Color(1.0, 0.25, 0.20, _flash_alpha), false, 3.0)


func _layout_slots() -> void:
	if not player or not player.cart:
		return
	var origin := size - _target_panel_size
	var rects := player.cart.item_rects
	for index in mini(get_child_count(), rects.size()):
		var slot: Button = get_child(index)
		var footprint := _cell_rect(origin, rects[index])
		slot.position = footprint.position
		slot.size = footprint.size


func _process(delta: float) -> void:
	if not _cur_panel_size.is_equal_approx(_target_panel_size):
		var step_rate := 1.0 / maxf(slide_seconds, 0.001)
		var blend := 1.0 if slide_seconds <= 0.0 else 1.0 - exp(-12.0 * step_rate * delta * 0.18)
		_cur_panel_size = _cur_panel_size.lerp(_target_panel_size, blend)
		if _cur_panel_size.distance_to(_target_panel_size) < 0.5:
			_cur_panel_size = _target_panel_size
		queue_redraw()


func _sync_items() -> void:
	_sync_grid_metrics()
	var goods := player.cart.held_items
	while get_child_count() > goods.size():
		var extra := get_child(-1)
		remove_child(extra)
		extra.queue_free()
	for index in goods.size():
		var slot: Button
		if index < get_child_count():
			slot = get_child(index)
		else:
			slot = Button.new()
			slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
			slot.focus_mode = Control.FOCUS_NONE
			slot.toggle_mode = true
			slot.expand_icon = true
			slot.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
			slot.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
			slot.clip_text = true
			slot.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			add_child(slot)
		slot.text = goods[index].item_name
		slot.icon = goods[index].texture
	_layout_slots()
	queue_redraw()
	_sync_selection()


func _sync_selection() -> void:
	var active := player.cart.selected_index
	var is_heavy := player.cart.throw_mode == Interaction.ThrowMode.HEAVIEST
	var highlight := Color(1.0, 0.80, 0.52) if is_heavy else Color(0.68, 1.0, 0.84)
	for index in get_child_count():
		var slot: Button = get_child(index)
		var is_active := index == active
		slot.set_pressed_no_signal(is_active)
		slot.self_modulate = highlight if is_active else Color.WHITE
	queue_redraw()

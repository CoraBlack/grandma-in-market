extends Control

const Player := preload("res://scripts/characters/player.gd")
const DEFAULT_CART_TEXTURE := preload("res://asserts/texture/charactor/parts/cart/cart_01_original.png")

## 要显示队列状态的本地玩家。队列顺序为左主车、右副车。
@export var player: Player
## 队列内购物车图标使用的纹理。
@export var cart_texture: Texture2D = DEFAULT_CART_TEXTURE
## 单个车厢图标底框尺寸（像素）。
@export var icon_box_size := Vector2(44.0, 44.0)
## 相邻车厢图标之间的水平间距（像素）。
@export_range(0.0, 32.0, 1.0, "or_greater", "suffix:px") var icon_gap := 8.0
## 新增/断开车厢时图标插入、偏移与退出的动画时长（秒）。
@export_range(0.0, 1.0, 0.02, "suffix:s") var slide_seconds := 0.22
## 新车厢从右侧插入及断车向右退出时的滑移距离（像素）。
@export_range(16.0, 400.0, 4.0, "suffix:px") var slide_distance := 96.0

var _icons: Array[Dictionary] = []
var _departing: Array[Dictionary] = []
var _last_hold_progress := 0.0


func _ready() -> void:
	clip_contents = false
	if player and player.cart_train:
		player.cart_train.sub_carts_changed.connect(_sync_icons)
		player.cart_train.cart_selection_changed.connect(_on_selection_changed)
	_sync_icons()
	snap_animations()


func snap_animations() -> void:
	_departing.clear()
	for entry in _icons:
		entry.cur_br_offset = entry.target_br_offset
		entry.alpha = 1.0
	queue_redraw()


func cart_icon_rects() -> Array[Rect2]:
	var rects: Array[Rect2] = []
	for entry in _icons:
		rects.append(Rect2(size + entry.cur_br_offset, icon_box_size))
	return rects


func cart_icon_screen_rects() -> Array[Rect2]:
	var rects: Array[Rect2] = []
	var base := get_global_rect().position
	for entry in _icons:
		rects.append(Rect2(base + size + entry.cur_br_offset, icon_box_size))
	return rects


func departing_icon_count() -> int:
	return _departing.size()


func _on_selection_changed() -> void:
	queue_redraw()


func _sync_icons() -> void:
	if not player or not player.cart:
		return
	var old_by_id: Dictionary = {}
	for entry in _icons:
		old_by_id[entry.id] = entry

	var entries: Array[Dictionary] = [{
		"id": player.cart.get_instance_id(),
	}]
	if player.cart_train:
		for sub_cart in player.cart_train.sub_carts:
			if is_instance_valid(sub_cart):
				entries.append({
					"id": sub_cart.get_instance_id(),
				})

	var count := entries.size()
	var total_w := float(count) * icon_box_size.x + maxf(0.0, float(count - 1)) * icon_gap
	var total_h := icon_box_size.y
	var new_ids: Dictionary = {}
	var next_icons: Array[Dictionary] = []
	for index in count:
		var id: int = entries[index].id
		new_ids[id] = true
		var target := Vector2(-total_w + float(index) * (icon_box_size.x + icon_gap), -total_h)
		var prev: Dictionary = old_by_id.get(id, {})
		var cur: Vector2 = prev.cur_br_offset if not prev.is_empty() else (target + Vector2(slide_distance, 0.0))
		var alpha: float = prev.alpha if not prev.is_empty() else (1.0 if slide_seconds <= 0.0 else 0.0)
		if slide_seconds <= 0.0:
			cur = target
			alpha = 1.0
		next_icons.append({
			"id": id,
			"cart_index": index,
			"cur_br_offset": cur,
			"target_br_offset": target,
			"alpha": alpha,
		})

	for entry in _icons:
		if not new_ids.has(entry.id):
			_departing.append({
				"cur_br_offset": entry.cur_br_offset,
				"target_br_offset": entry.cur_br_offset + Vector2(slide_distance, 0.0),
				"alpha": entry.alpha,
			})

	_icons = next_icons
	offset_left = offset_right - total_w
	offset_top = offset_bottom - total_h
	queue_redraw()


func _draw_cart_icon(rect: Rect2, alpha: float, selected: bool, trailing_cut: bool, hold_progress: float, is_sub_cart: bool) -> void:
	if alpha <= 0.01:
		return
	var bg := Color(0.08, 0.11, 0.12, 0.86 * alpha)
	var border := Color(0.40, 0.48, 0.48, alpha)
	var border_width := 1.0
	if selected:
		bg = Color(0.15, 0.32, 0.27, 0.88 * alpha)
		border = Color(0.7, 1.0, 0.84, alpha)
		border_width = 2.5
	elif trailing_cut:
		bg = Color(0.28, 0.12, 0.12, 0.84 * alpha)
		border = Color(0.95, 0.45, 0.35, 0.9 * alpha)
		border_width = 2.0
	draw_rect(rect, bg)
	draw_rect(rect.grow(-border_width * 0.5), border, false, border_width)
	if is_sub_cart and hold_progress > 0.0:
		var bar_h := 5.0
		var bar := Rect2(rect.position.x + 2.0, rect.end.y - bar_h - 2.0, (rect.size.x - 4.0) * hold_progress, bar_h)
		draw_rect(bar, Color(0.95, 0.45, 0.35, 0.85 * alpha))
	if cart_texture:
		var tex_size := cart_texture.get_size()
		var inner := rect.grow(-6.0)
		var fit_scale := minf(inner.size.x / maxf(tex_size.x, 1.0), inner.size.y / maxf(tex_size.y, 1.0))
		var draw_size := tex_size * fit_scale
		var draw_pos := inner.position + (inner.size - draw_size) * 0.5
		draw_texture_rect(cart_texture, Rect2(draw_pos, draw_size), false, Color(1.0, 1.0, 1.0, alpha))


func _draw() -> void:
	var selected_idx := player.cart_train.selected_cart_index if (player and player.cart_train) else 0
	var hold := player.cut_hold_progress() if player else 0.0
	for entry in _departing:
		_draw_cart_icon(Rect2(size + entry.cur_br_offset, icon_box_size), entry.alpha, false, true, 0.0, false)
	for entry in _icons:
		var idx: int = entry.cart_index
		_draw_cart_icon(
			Rect2(size + entry.cur_br_offset, icon_box_size),
			entry.alpha,
			idx == selected_idx,
			idx > selected_idx,
			hold,
			idx > 0
		)


func _process(delta: float) -> void:
	var dirty := false
	var hold := player.cut_hold_progress() if player else 0.0
	if not is_equal_approx(hold, _last_hold_progress):
		_last_hold_progress = hold
		dirty = true
	var step_pos := slide_distance / maxf(slide_seconds, 0.001) * delta if slide_seconds > 0.0 else INF
	var step_alpha := delta / maxf(slide_seconds, 0.001) if slide_seconds > 0.0 else 1.0
	for entry in _icons:
		if not entry.cur_br_offset.is_equal_approx(entry.target_br_offset):
			entry.cur_br_offset = entry.cur_br_offset.move_toward(entry.target_br_offset, step_pos)
			dirty = true
		if entry.alpha < 1.0:
			entry.alpha = minf(1.0, entry.alpha + step_alpha)
			dirty = true
	for index in range(_departing.size() - 1, -1, -1):
		var dep := _departing[index]
		dep.cur_br_offset = dep.cur_br_offset.move_toward(dep.target_br_offset, step_pos)
		dep.alpha = maxf(0.0, dep.alpha - step_alpha)
		dirty = true
		if dep.alpha <= 0.01 and dep.cur_br_offset.is_equal_approx(dep.target_br_offset):
			_departing.remove_at(index)
	if dirty:
		queue_redraw()

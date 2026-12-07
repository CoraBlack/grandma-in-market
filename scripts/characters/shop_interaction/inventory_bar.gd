extends Control

const Player := preload("res://scripts/characters/player.gd")

## 要显示的本地玩家。占格、图标、扩容阵列与选中项均跟随这辆车链实时更新。
@export var player: Player
## 单个网格单元的屏幕像素尺寸（默认 56 × 56，保持与原 3×3 网格单格一致）。
@export var cell_size := Vector2(56.0, 56.0)
## 不同车厢方格阵列之间的明显间距（像素）。
@export_range(0.0, 64.0, 1.0, "or_greater", "suffix:px") var cart_gap := 16.0
## 每行最多并排展示的车厢方格阵列数（默认 2：前 2 辆横排，第 3~4 辆上移并从下方推入）。
@export_range(1, 4, 1) var columns := 2
## 新增/断链车厢时方格阵列的推入、移位与推出动画时长。
@export_range(0.0, 1.0, 0.02, "suffix:s") var slide_seconds := 0.22
## 新车厢推入/推出时的滑移距离。
@export_range(16.0, 400.0, 4.0, "suffix:px") var slide_distance := 140.0

var _panels: Array[Dictionary] = []
var _departing: Array[Dictionary] = []


func _ready() -> void:
	clip_contents = false
	player.cart.inventory_changed.connect(_sync_items)
	player.cart.selection_changed.connect(_sync_selection)
	resized.connect(_layout_slots)
	_sync_items()
	snap_animations()


func snap_animations() -> void:
	_departing.clear()
	for panel in _panels:
		panel.cur_br_offset = panel.target_br_offset
		panel.alpha = 1.0
	_layout_slots()
	queue_redraw()


func cart_panel_rects() -> Array[Rect2]:
	var rects: Array[Rect2] = []
	for panel in _panels:
		var origin: Vector2 = size + panel.cur_br_offset
		rects.append(Rect2(origin, panel.panel_size))
	return rects


func cart_panel_screen_rects() -> Array[Rect2]:
	var rects: Array[Rect2] = []
	var base := get_global_rect().position
	for panel in _panels:
		var origin: Vector2 = base + size + panel.cur_br_offset
		rects.append(Rect2(origin, panel.panel_size))
	return rects


func departing_panel_count() -> int:
	return _departing.size()


func _panel_size(grid_size: Vector2i) -> Vector2:
	return Vector2(maxi(1, grid_size.x), maxi(1, grid_size.y)) * cell_size


func _entry_offset(slot_index: int, total_count: int) -> Vector2:
	if total_count >= 3 and slot_index == 2:
		return Vector2(0.0, slide_distance)
	return Vector2(slide_distance, 0.0)


func _exit_offset(slot_index: int, prev_total: int) -> Vector2:
	if prev_total >= 3 and slot_index == 2:
		return Vector2(0.0, slide_distance)
	return Vector2(slide_distance, 0.0)


func _compute_targets(entries: Array[Dictionary]) -> Array[Vector2]:
	var count := entries.size()
	var targets: Array[Vector2] = []
	targets.resize(count)
	if count == 0:
		return targets
	var cols := mini(columns, count)
	var rows := ceili(float(count) / cols)
	var col_widths: Array[float] = []
	var row_heights: Array[float] = []
	col_widths.resize(cols)
	row_heights.resize(rows)
	for i in count:
		var c := i % cols
		var r := i / cols
		var ps: Vector2 = entries[i].panel_size
		col_widths[c] = maxf(col_widths[c], ps.x)
		row_heights[r] = maxf(row_heights[r], ps.y)
	var total_w := maxf(0.0, float(cols - 1)) * cart_gap
	for w in col_widths:
		total_w += w
	var total_h := maxf(0.0, float(rows - 1)) * cart_gap
	for h in row_heights:
		total_h += h

	var col_x: Array[float] = []
	col_x.resize(cols)
	var cursor_x := -total_w
	for c in cols:
		col_x[c] = cursor_x
		cursor_x += col_widths[c] + cart_gap

	var row_y: Array[float] = []
	row_y.resize(rows)
	var cursor_y := -total_h
	for r in rows:
		row_y[r] = cursor_y
		cursor_y += row_heights[r] + cart_gap

	for i in count:
		var c := i % cols
		var r := i / cols
		targets[i] = Vector2(col_x[c], row_y[r])
	return targets


func _update_container_bounds(entries: Array[Dictionary]) -> void:
	if entries.is_empty():
		return
	var cols := mini(columns, entries.size())
	var rows := ceili(float(entries.size()) / cols)
	var col_widths: Array[float] = []
	var row_heights: Array[float] = []
	col_widths.resize(cols)
	row_heights.resize(rows)
	for i in entries.size():
		var ps: Vector2 = entries[i].panel_size
		col_widths[i % cols] = maxf(col_widths[i % cols], ps.x)
		row_heights[i / cols] = maxf(row_heights[i / cols], ps.y)
	var total_w := maxf(0.0, float(cols - 1)) * cart_gap
	for w in col_widths:
		total_w += w
	var total_h := maxf(0.0, float(rows - 1)) * cart_gap
	for h in row_heights:
		total_h += h
	offset_left = offset_right - total_w
	offset_top = offset_bottom - total_h


func _sync_panels() -> void:
	var old_by_id: Dictionary = {}
	var prev_total := _panels.size()
	for panel in _panels:
		old_by_id[panel.id] = panel

	var entries: Array[Dictionary] = []
	var main_id := player.cart.get_instance_id()
	entries.append({
		"id": main_id,
		"grid_size": player.cart.grid_size,
		"panel_size": _panel_size(player.cart.grid_size),
		"held_items": player.cart.held_items,
		"item_rects": player.cart.item_rects,
	})
	if player.cart_train:
		for sub_cart in player.cart_train.sub_carts:
			if is_instance_valid(sub_cart):
				entries.append({
					"id": sub_cart.get_instance_id(),
					"grid_size": sub_cart.grid_size,
					"panel_size": _panel_size(sub_cart.grid_size),
					"held_items": sub_cart.held_items,
					"item_rects": sub_cart.item_rects,
				})

	var targets := _compute_targets(entries)
	var new_ids: Dictionary = {}
	var next_panels: Array[Dictionary] = []
	for i in entries.size():
		var e := entries[i]
		new_ids[e.id] = true
		var target := targets[i]
		var prev: Dictionary = old_by_id.get(e.id, {})
		var cur: Vector2 = prev.cur_br_offset if not prev.is_empty() else (target + _entry_offset(i, entries.size()))
		var alpha: float = prev.alpha if not prev.is_empty() else (1.0 if slide_seconds <= 0.0 else 0.0)
		if slide_seconds <= 0.0:
			cur = target
			alpha = 1.0
		next_panels.append({
			"id": e.id,
			"slot_index": i,
			"grid_size": e.grid_size,
			"panel_size": e.panel_size,
			"held_items": e.held_items,
			"item_rects": e.item_rects,
			"cur_br_offset": cur,
			"target_br_offset": target,
			"alpha": alpha,
		})

	for panel in _panels:
		if not new_ids.has(panel.id):
			var exit_target: Vector2 = panel.cur_br_offset + _exit_offset(panel.slot_index, prev_total)
			_departing.append({
				"grid_size": panel.grid_size,
				"panel_size": panel.panel_size,
				"cur_br_offset": panel.cur_br_offset,
				"target_br_offset": exit_target,
				"alpha": panel.alpha,
			})

	_panels = next_panels
	_update_container_bounds(entries)


func _cell_rect(panel_origin: Vector2, cells: Rect2i) -> Rect2:
	return Rect2(panel_origin + Vector2(cells.position) * cell_size, Vector2(cells.size) * cell_size).grow(-1.0)


func _draw_cart_grid(origin: Vector2, grid_size: Vector2i, alpha: float) -> void:
	if alpha <= 0.01:
		return
	for y in grid_size.y:
		for x in grid_size.x:
			var rect := _cell_rect(origin, Rect2i(x, y, 1, 1))
			draw_rect(rect, Color(0.08, 0.11, 0.12, 0.86 * alpha))
			draw_rect(rect.grow(-0.5), Color(0.40, 0.48, 0.48, alpha), false, 1.0)


func _draw() -> void:
	for panel in _departing:
		_draw_cart_grid(size + panel.cur_br_offset, panel.grid_size, panel.alpha)
	for panel in _panels:
		_draw_cart_grid(size + panel.cur_br_offset, panel.grid_size, panel.alpha)


func _layout_slots() -> void:
	var child_idx := 0
	for panel in _panels:
		var origin: Vector2 = size + panel.cur_br_offset
		var rects: Array[Rect2i] = panel.item_rects
		for rect in rects:
			if child_idx >= get_child_count():
				break
			var slot: Button = get_child(child_idx)
			var footprint := _cell_rect(origin, rect)
			slot.position = footprint.position
			slot.size = footprint.size
			slot.modulate.a = panel.alpha
			child_idx += 1


func _process(delta: float) -> void:
	var dirty := false
	var step_rate := 1.0 / maxf(slide_seconds, 0.001)
	var blend := 1.0 if slide_seconds <= 0.0 else 1.0 - exp(-12.0 * step_rate * delta * 0.22)
	for panel in _panels:
		if not panel.cur_br_offset.is_equal_approx(panel.target_br_offset) or not is_equal_approx(panel.alpha, 1.0):
			panel.cur_br_offset = panel.cur_br_offset.lerp(panel.target_br_offset, blend)
			panel.alpha = move_toward(panel.alpha, 1.0, step_rate * delta)
			if panel.cur_br_offset.distance_to(panel.target_br_offset) < 0.25:
				panel.cur_br_offset = panel.target_br_offset
			dirty = true
	for index in range(_departing.size() - 1, -1, -1):
		var ghost := _departing[index]
		ghost.cur_br_offset = ghost.cur_br_offset.lerp(ghost.target_br_offset, blend)
		ghost.alpha = move_toward(ghost.alpha, 0.0, step_rate * delta)
		dirty = true
		if ghost.alpha <= 0.01:
			_departing.remove_at(index)
	if dirty:
		_layout_slots()
		queue_redraw()


func _sync_items() -> void:
	_sync_panels()
	var goods := player.cart.all_held_items()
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
	for index in get_child_count():
		var slot: Button = get_child(index)
		slot.set_pressed_no_signal(index == player.cart.selected_index)

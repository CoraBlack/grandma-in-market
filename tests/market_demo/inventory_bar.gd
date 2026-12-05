extends Control

const Player := preload("res://scripts/characters/player.gd")

## 要显示的本地玩家。占格、图标与选中项均跟随这辆购物车实时更新。
@export var player: Player


func _ready() -> void:
	player.cart.inventory_changed.connect(_sync_items)
	player.cart.selection_changed.connect(_sync_selection)
	resized.connect(_sync_items)
	_sync_items()


func _cell_rect(cells: Rect2i) -> Rect2:
	var cell := size / Player.Interaction.Grid.SIDE
	return Rect2(Vector2(cells.position) * cell, Vector2(cells.size) * cell).grow(-1.0)


func _draw() -> void:
	for y in Player.Interaction.Grid.SIDE:
		for x in Player.Interaction.Grid.SIDE:
			var rect := _cell_rect(Rect2i(x, y, 1, 1))
			draw_rect(rect, Color(0.08, 0.11, 0.12, 0.86))
			draw_rect(rect.grow(-0.5), Color(0.40, 0.48, 0.48), false, 1.0)


func _sync_items() -> void:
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
		var footprint := _cell_rect(player.cart.item_rects[index])
		slot.position = footprint.position
		slot.size = footprint.size
	queue_redraw()
	_sync_selection()


func _sync_selection() -> void:
	for index in get_child_count():
		var slot: Button = get_child(index)
		slot.set_pressed_no_signal(index == player.cart.selected_index)

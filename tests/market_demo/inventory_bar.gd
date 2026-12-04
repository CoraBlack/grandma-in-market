extends ScrollContainer

const Player := preload("res://scripts/characters/player.gd")

## 此栏显示并操作的本地玩家购物车。
@export var player: Player
## 按拾取顺序横向排列商品的容器。
@export var row: HBoxContainer


func _ready() -> void:
	player.cart.inventory_changed.connect(_sync_items)
	player.cart.selection_changed.connect(_sync_selection)
	row.sort_children.connect(_reveal_selection, CONNECT_DEFERRED)
	_sync_items()


func _sync_items() -> void:
	var goods := player.cart.held_items
	while row.get_child_count() > goods.size():
		var extra := row.get_child(-1)
		row.remove_child(extra)
		extra.queue_free()
	for index in goods.size():
		var slot: Button
		if index < row.get_child_count():
			slot = row.get_child(index)
		else:
			slot = Button.new()
			slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
			slot.focus_mode = Control.FOCUS_NONE
			slot.toggle_mode = true
			slot.custom_minimum_size = Vector2(86, 68)
			slot.expand_icon = true
			slot.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
			slot.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
			slot.clip_text = true
			slot.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			row.add_child(slot)
		slot.text = goods[index].item_name
		slot.icon = goods[index].texture
	visible = not goods.is_empty()
	_sync_selection()


func _sync_selection() -> void:
	for index in row.get_child_count():
		var slot: Button = row.get_child(index)
		slot.set_pressed_no_signal(index == player.cart.selected_index)
	_reveal_selection()


func _reveal_selection() -> void:
	var index := player.cart.selected_index
	if index >= 0 and index < row.get_child_count():
		ensure_control_visible(row.get_child(index))


func _input(event: InputEvent) -> void:
	if player.freeze or player.stun_left > 0.0 or not visible:
		return
	if event is InputEventMouseButton and event.pressed and not event.is_canceled():
		match event.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				player.cart.cycle_selection(-1)
			MOUSE_BUTTON_WHEEL_DOWN:
				player.cart.cycle_selection(1)
			_:
				return
		get_viewport().set_input_as_handled()

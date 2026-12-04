extends Node2D

const Item := preload("res://scripts/items/shop_item/shop_item.gd")
const ItemData := preload("res://scripts/items/shop_item/shop_item_data.gd")
const ITEM_SCENE := preload("res://scenes/items/shop_item.tscn")
const AIM_DELAY_MS := 250
const PREVIEW_SEGMENTS := 12

## 指定场景中专门存放商品的节点。商品会生成在它下面，拾取也只检查它的直接子节点。
@export var items_parent: Node2D

## 从交互节点中心到商品中心的最大拾取距离，单位为像素。范围内的地面商品会显示信息，可点击拾取。
@export var pickup_radius := 64.0

## 右键短按时，商品相对交互节点的放下位置，单位为像素。X 正值向右，Y 正值向下。
@export var drop_offset := Vector2(0, 24)

var held_items: Array[ItemData] = []
var press_started_ms := -1
var pointer_world_position: Vector2


func _physics_process(_delta: float) -> void:
	for item: Item in items_parent.get_children():
		item.info.visible = item.can_pick_up(global_position, pickup_radius)


func spawn_item(data: ItemData, world_position: Vector2) -> Item:
	var item: Item = ITEM_SCENE.instantiate()
	item.data = data
	item.position = items_parent.to_local(world_position)
	items_parent.add_child(item)
	return item


func try_pick_up_at(world_position: Vector2) -> bool:
	# Overlapping icons are drawn in sibling order. Pick the topmost one.
	for index in range(items_parent.get_child_count() - 1, -1, -1):
		var item: Item = items_parent.get_child(index)
		if item.can_pick_up(global_position, pickup_radius) and item.contains_point(world_position):
			held_items.append(item.data)
			print("拾取 ", item.data.item_name)
			item.hide()
			item.queue_free()
			return true
	return false


func begin_use() -> void:
	if not held_items.is_empty() and press_started_ms < 0:
		press_started_ms = Time.get_ticks_msec()


func finish_use() -> void:
	if press_started_ms < 0:
		return
	var throwing := is_aiming()
	press_started_ms = -1
	queue_redraw()
	var data: ItemData = held_items.pop_back()
	if throwing:
		var item := spawn_item(data, global_position)
		item.launch(aim_direction())
	else:
		spawn_item(data, global_position + drop_offset)


func aim_direction() -> Vector2:
	var direction := global_position.direction_to(pointer_world_position)
	return Vector2.RIGHT if direction.is_zero_approx() else direction


func is_aiming() -> bool:
	return press_started_ms >= 0 and Time.get_ticks_msec() - press_started_ms >= AIM_DELAY_MS


func _process(_delta: float) -> void:
	if is_aiming():
		queue_redraw()


func preview_points() -> PackedVector2Array:
	var points := PackedVector2Array()
	if not is_aiming():
		return points
	var direction := aim_direction()
	for index in range(PREVIEW_SEGMENTS + 1):
		var progress := 0.5 * index / PREVIEW_SEGMENTS
		points.append(to_local(global_position + Item.arc_offset(direction, progress)))
	return points


func _draw() -> void:
	var points := preview_points()
	if not points.is_empty():
		draw_polyline(points, Color.PALE_GOLDENROD, 2.0, true)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		press_started_ms = -1
		queue_redraw()

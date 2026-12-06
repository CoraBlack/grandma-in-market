extends Node2D

signal inventory_changed
## 在已有商品之间切换选中项时发出，库存增减由 inventory_changed 通知。
signal selection_changed

const Sound := preload("res://scripts/characters/character_audio.gd")
const Item := preload("res://scripts/items/shop_item/shop_item.gd")
const ItemData := preload("res://scripts/items/shop_item/shop_item_data.gd")
const Grid := preload("cart_grid.gd")
const ThrowPreview := preload("res://scripts/characters/shop_interaction/throw_preview.gd")
const ITEM_SCENE := preload("res://scenes/items/shop_item.tscn")
const THROW_PREVIEW_SCENE := preload("res://scenes/characters/throw_preview.tscn")
const SPILL_RADIUS := 36.0
const Rules := preload("res://scripts/characters/shop_interaction/throw_rules.gd")

## 指定场景中专门存放商品的节点。商品会生成在它下面，拾取也只检查它的直接子节点。
@export var items_parent: Node2D

## 从交互节点中心到商品中心的最大拾取距离，单位为像素。范围内的地面商品会显示信息，可点击拾取。
@export var pickup_radius := 64.0

## 共用的出手、眩晕与按重量掉落参数。
@export var throw_rules: Rules
## 本车的拾取、掉落与动作声源。
@export var sfx: Sound

## 由本地玩家控制附近商品的悬浮信息。NPC 关闭此项。
@export var show_item_info := true

## 空购物车重量（千克）。碰撞和头顶标签均使用空车加全部商品的总重。
@export_range(0.1, 100.0, 0.1, "or_greater", "suffix:kg") var empty_cart_weight := 10.0

var held_items: Array[ItemData] = []
## 每件商品独立占用一个矩形，下标与 held_items 相同。
var item_rects: Array[Rect2i] = []
var slot_limit: int:
	get: return Grid.CAPACITY
var selected_index := -1
var _follow_pickups := true
var press_started_ms := -1
var pointer_world_position: Vector2
var preview_line: ThrowPreview
var ground_bounds := Rect2()
var spill_rng := RandomNumberGenerator.new()


func _ready() -> void:
	preview_line = THROW_PREVIEW_SCENE.instantiate()
	add_child(preview_line)
	set_physics_process(show_item_info)


func _physics_process(_delta: float) -> void:
	if not items_parent:
		return
	for item: Item in items_parent.get_children():
		item.show_pickup_info(item.can_pick_up(global_position, pickup_radius))


func spawn_item(data: ItemData, world_position: Vector2) -> Item:
	return spawn_in(items_parent, data, world_position)


## 不依赖角色实例的生成入口：把商品挂到 parent 下，供货架生成器等系统复用。
static func spawn_in(parent: Node2D, data: ItemData, world_position: Vector2) -> Item:
	if not parent:
		return null
	var item: Item = ITEM_SCENE.instantiate()
	item.data = data
	item.position = parent.to_local(world_position)
	parent.add_child(item)
	return item


func try_pick_up_at(world_position: Vector2) -> bool:
	if not items_parent:
		return false
	# Overlapping icons are drawn in sibling order. Pick the topmost one.
	for index in range(items_parent.get_child_count() - 1, -1, -1):
		var item: Item = items_parent.get_child(index)
		if item.contains_point(world_position) and try_pick_up(item):
			return true
	return false


func try_pick_up_nearest() -> bool:
	if not items_parent:
		return false
	var nearest: Item
	var best_distance := INF
	for item: Item in items_parent.get_children():
		if not item.can_pick_up(global_position, pickup_radius) or not can_fit(item.data):
			continue
		var distance := global_position.distance_squared_to(item.global_position)
		if distance < best_distance:
			nearest = item
			best_distance = distance
	return try_pick_up(nearest) if nearest else false


func used_slots() -> int:
	var total := 0
	for data in held_items:
		total += data.slots
	return total


func cart_weight() -> float:
	var total := empty_cart_weight
	for data in held_items:
		total += data.weight
	return total


func savings_cents() -> int:
	var total := 0
	for data in held_items:
		total += data.savings_cents()
	return total


func can_fit(data: ItemData) -> bool:
	return not Grid.with_item(held_items, item_rects, data).is_empty()


func row_order() -> Array:
	var order := range(item_rects.size())
	order.sort_custom(func(a: int, b: int) -> bool:
		var first := item_rects[a].position
		var second := item_rects[b].position
		return first.x < second.x if first.y == second.y else first.y < second.y)
	return order


func cycle_selection(step: int) -> void:
	if held_items.size() < 2:
		return
	var order := row_order()
	var next: int = order[posmod(order.find(selected_index) + step, order.size())]
	if next != selected_index:
		selected_index = next
		_follow_pickups = false
		selection_changed.emit()


func _take_at(index: int) -> ItemData:
	if index == selected_index and held_items.size() > 1:
		var order := row_order()
		selected_index = order[(order.find(index) + 1) % order.size()]
	var data: ItemData = held_items.pop_at(index)
	item_rects.remove_at(index)
	if held_items.is_empty():
		selected_index = -1
		_follow_pickups = true
	elif index < selected_index:
		selected_index -= 1
	return data


func exchange_indices(incoming: ItemData) -> PackedInt32Array:
	var offer := Grid.offer(held_items, item_rects, incoming)
	return offer.removed if offer else PackedInt32Array()


func try_pick_up(item: Item, allow_exchange := false) -> bool:
	if not is_instance_valid(item) or item.get_parent() != items_parent:
		return false
	if not item.can_pick_up(global_position, pickup_radius):
		return false
	var offer := Grid.offer(held_items, item_rects, item.data, allow_exchange)
	if not offer:
		return false
	var removed: Array[ItemData] = []
	for i in range(offer.removed.size() - 1, -1, -1):
		removed.append(_take_at(offer.removed[i]))
	held_items.append(item.data)
	item_rects = offer.layout
	if _follow_pickups:
		selected_index = held_items.size() - 1
	item.hide()
	item.queue_free()
	drop_cargo(removed)
	sfx.play(Sound.Cue.PICKUP)
	if show_item_info:
		print("拾取 ", item.data.item_name)
	inventory_changed.emit()
	return true


func throw_last(direction: Vector2, charge := 0.0) -> Item:
	return throw_at(held_items.size() - 1, direction, charge)


func throw_at(index: int, direction: Vector2, charge: float) -> Item:
	if index < 0 or index >= held_items.size() or direction.is_zero_approx():
		return null
	var velocity := throw_velocity(held_items[index], direction, charge)
	var item := spawn_item(_take_at(index), global_position)
	item.thrower = get_parent() as CollisionObject2D
	item.ground_bounds = ground_bounds
	item.launch(velocity, throw_rules)
	sfx.play(Sound.Cue.THROW)
	inventory_changed.emit()
	return item


func throw_velocity(ammo: ItemData, direction: Vector2, charge: float) -> Vector2:
	return throw_rules.velocity(direction, ammo.weight, charge, (get_parent() as RigidBody2D).linear_velocity)


func spill_all() -> void:
	spill_items(held_items.size())


func spill_items(count: int) -> void:
	cancel_use()
	var amount := clampi(count, 0, held_items.size())
	if amount == 0:
		return
	var cargo: Array[ItemData] = []
	if amount == held_items.size():
		cargo = held_items.duplicate()
		held_items.clear()
		item_rects.clear()
		selected_index = -1
		_follow_pickups = true
	else:
		for i in amount:
			cargo.append(_take_at(spill_rng.randi_range(0, held_items.size() - 1)))
	drop_cargo(cargo)
	inventory_changed.emit()


func drop_cargo(cargo: Array[ItemData]) -> void:
	if cargo.is_empty():
		return
	for index in cargo.size():
		var offset := Vector2.RIGHT.rotated(TAU * index / cargo.size()) * SPILL_RADIUS
		drop_at(cargo[index], global_position + offset)
	sfx.play(Sound.Cue.DROP)


func drop_at(data: ItemData, point: Vector2) -> void:
	spawn_item(data, Rules.ground_point(point, ground_bounds))


func cancel_use() -> void:
	sfx.set_charge(Sound.Cue.THROW_CHARGE, false)
	press_started_ms = -1
	preview_line.clear_points()


func begin_use() -> void:
	if not held_items.is_empty() and press_started_ms < 0:
		press_started_ms = Time.get_ticks_msec()


func finish_use() -> void:
	if press_started_ms < 0:
		return
	var held := held_seconds()
	cancel_use()
	if held >= throw_rules.hold_seconds:
		throw_at(selected_index, aim_direction(), throw_rules.charge_at(held))
	elif not held_items.is_empty():
		drop_at(_take_at(selected_index), global_position)
		sfx.play(Sound.Cue.DROP)
		inventory_changed.emit()


func aim_direction() -> Vector2:
	var direction := global_position.direction_to(pointer_world_position)
	return Vector2.RIGHT if direction.is_zero_approx() else direction


func held_seconds() -> float:
	return (Time.get_ticks_msec() - press_started_ms) / 1000.0 if press_started_ms >= 0 else -1.0


func is_aiming() -> bool:
	return held_seconds() >= throw_rules.hold_seconds


func _process(_delta: float) -> void:
	if is_aiming():
		sfx.set_charge(Sound.Cue.THROW_CHARGE, true)
		preview_line.points = preview_points()


func preview_points() -> PackedVector2Array:
	if not is_aiming() or selected_index < 0:
		return PackedVector2Array()
	var velocity := throw_velocity(held_items[selected_index], aim_direction(), throw_rules.charge_at(held_seconds()))
	return preview_line.points_for_throw(global_position, velocity * throw_rules.flight_seconds, throw_rules.peak_height, ground_bounds)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and press_started_ms >= 0:
		cancel_use()

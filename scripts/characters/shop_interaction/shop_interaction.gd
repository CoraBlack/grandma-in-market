extends Node2D

signal inventory_changed
## 切换投掷/丢弃模式或下一件待出手商品变化时发出。
signal selection_changed
signal throw_mode_changed
signal item_picked_up(data: ItemData)
signal item_dropped(data: ItemData, item: Item)
signal item_thrown(item: Item)

enum ThrowMode { CHEAPEST, HEAVIEST }

const OVERFLOW_RECOLLECT_COOLDOWN := 0.5

const Sound := preload("res://scripts/characters/character_audio.gd")
const Item := preload("res://scripts/items/shop_item/shop_item.gd")
const ItemData := preload("res://scripts/items/shop_item/shop_item_data.gd")
const Grid := preload("cart_grid.gd")
const ThrowPreview := preload("res://scripts/characters/shop_interaction/throw_preview.gd")
const ITEM_SCENE := preload("res://scenes/items/shop_item.tscn")
const THROW_PREVIEW_SCENE := preload("res://scenes/characters/throw_preview.tscn")
const SPILL_RADIUS := 36.0
const Rules := preload("res://scripts/characters/shop_interaction/throw_rules.gd")
const Train := preload("res://scripts/characters/cart_train/cart_train.gd")

## 指定场景中专门存放商品的节点。商品会生成在它下面，拾取也只检查它的直接子节点。
@export var items_parent: Node2D

## 从交互节点中心到商品中心的最大拾取距离，单位为像素。范围内的地面商品会显示信息，可点击拾取。
@export var pickup_radius := 64.0

## 共用的出手、眩晕与按重量掉落参数。
@export var throw_rules: Rules
## 本车的拾取、掉落与动作声源。
@export var sfx: Sound
## 可选：关联的车链组件，使存储容量随挂接车数自动扩缩并触发 5.3 断车溢出规则。
@export var cart_train: Train:
	set(value):
		if cart_train == value:
			return
		if cart_train and cart_train.sub_carts_changed.is_connected(_on_train_changed):
			cart_train.sub_carts_changed.disconnect(_on_train_changed)
		if cart_train and cart_train.sub_carts_detached.is_connected(_on_train_detached):
			cart_train.sub_carts_detached.disconnect(_on_train_detached)
		cart_train = value
		if cart_train:
			if not cart_train.sub_carts_changed.is_connected(_on_train_changed):
				cart_train.sub_carts_changed.connect(_on_train_changed)
			if not cart_train.sub_carts_detached.is_connected(_on_train_detached):
				cart_train.sub_carts_detached.connect(_on_train_detached)

## 由本地玩家控制附近商品的悬浮信息。NPC 关闭此项。
@export var show_item_info := true

## 角色自身主车的存储网格行列尺寸（默认 2×2 = 4 格，可配置）。
@export var grid_size := Vector2i(2, 2):
	set(value):
		grid_size = Vector2i(maxi(1, value.x), maxi(1, value.y))

## 空购物车重量（千克）。碰撞和头顶标签均使用空车加全部商品的总重。
@export_range(0.1, 100.0, 0.1, "or_greater", "suffix:kg") var empty_cart_weight := 10.0

var held_items: Array[ItemData] = []
## 每件商品独立占用一个矩形，下标与 held_items 相同。
var item_rects: Array[Rect2i] = []
var slot_limit: int:
	get:
		var active := active_grid_size()
		return active.x * active.y
var throw_mode := ThrowMode.CHEAPEST
## 当前自动模式下即将丢弃/投掷的商品下标（蓄力期间保持为蓄力前锁定的物品下标）。
var selected_index: int:
	get:
		if press_started_ms >= 0:
			return _locked_index
		return next_use_index()
var _locked_index := -1
var _locked_item: ItemData
var press_started_ms := -1
var pointer_world_position: Vector2
var preview_line: ThrowPreview
var ground_bounds := Rect2()
var spill_rng := RandomNumberGenerator.new()
var remote_controlled := false


func _ready() -> void:
	preview_line = THROW_PREVIEW_SCENE.instantiate()
	add_child(preview_line)
	set_physics_process(show_item_info)


func _physics_process(_delta: float) -> void:
	if not items_parent:
		return
	for item: Item in items_parent.get_children():
		item.show_pickup_info(item.can_pick_up(global_position, pickup_radius, get_parent()))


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


func capacity_blocked_item_at(world_position: Vector2) -> Item:
	if not items_parent:
		return null
	for index in range(items_parent.get_child_count() - 1, -1, -1):
		var item: Item = items_parent.get_child(index)
		if item.contains_point(world_position) and item.can_pick_up(global_position, pickup_radius, get_parent()) and not can_fit(item.data):
			return item
	return null


func nearest_pickable_item(search_from := Vector2.INF, search_radius := INF, require_space := true) -> Item:
	if not items_parent:
		return null
	var origin := search_from if search_from.is_finite() else global_position
	var radius_squared := search_radius * search_radius
	var nearest: Item
	var best_distance := INF
	for item: Item in items_parent.get_children():
		var distance := origin.distance_squared_to(item.global_position)
		if distance > radius_squared or distance >= best_distance:
			continue
		if item.can_pick_up(global_position, pickup_radius, get_parent()) and (not require_space or can_fit(item.data)):
			nearest = item
			best_distance = distance
	return nearest


func try_pick_up_nearest() -> bool:
	var nearest := nearest_pickable_item()
	return try_pick_up(nearest) if nearest else false


func active_grid_size() -> Vector2i:
	if not cart_train or cart_train.sub_carts.is_empty():
		return grid_size
	var carts := cart_train.cart_count()
	match carts:
		2:
			return Vector2i(4, 2)
		3:
			return Vector2i(4, 3)
		4:
			return Vector2i(4, 4)
		_:
			var total := own_slot_limit() + cart_train.extra_slots()
			return Vector2i(4, maxi(4, ceili(float(total) / 4.0)))


func own_slot_limit() -> int:
	return grid_size.x * grid_size.y


func all_held_items() -> Array[ItemData]:
	return held_items.duplicate()


func used_slots() -> int:
	var total := 0
	for data in held_items:
		total += data.slots
	return total


func own_cargo_weight() -> float:
	var total := 0.0
	for data in held_items:
		total += data.weight
	return total


func own_cart_weight() -> float:
	return empty_cart_weight + own_cargo_weight()


func cart_weight() -> float:
	return own_cart_weight() + (cart_train.train_weight() if cart_train else 0.0)


func savings_cents() -> int:
	var total := 0
	for data in held_items:
		total += data.savings_cents()
	return total


func can_fit(data: ItemData) -> bool:
	return not Grid.with_item(held_items, item_rects, data, active_grid_size()).is_empty()


func best_offer(data: ItemData, allow_exchange := true) -> Grid.Offer:
	return Grid.offer(held_items, item_rects, data, allow_exchange, active_grid_size())


func row_order() -> Array:
	var order := range(item_rects.size())
	order.sort_custom(func(a: int, b: int) -> bool:
		var first := item_rects[a].position
		var second := item_rects[b].position
		return first.x < second.x if first.y == second.y else first.y < second.y)
	return order


func set_throw_mode(mode: ThrowMode) -> void:
	if throw_mode == mode:
		return
	throw_mode = mode
	throw_mode_changed.emit()
	selection_changed.emit()


func toggle_throw_mode() -> void:
	set_throw_mode(ThrowMode.HEAVIEST if throw_mode == ThrowMode.CHEAPEST else ThrowMode.CHEAPEST)


func next_use_index() -> int:
	if held_items.is_empty():
		return -1
	var best := held_items.size() - 1
	for i in range(held_items.size() - 2, -1, -1):
		var candidate := held_items[i]
		var current := held_items[best]
		if throw_mode == ThrowMode.CHEAPEST:
			if candidate.savings_cents() < current.savings_cents():
				best = i
		elif candidate.weight > current.weight:
			best = i
	return best


func next_use_item() -> ItemData:
	var index := next_use_index()
	return held_items[index] if index >= 0 else null


func _take_at(index: int) -> ItemData:
	if press_started_ms >= 0:
		if index == _locked_index:
			cancel_use()
		elif index < _locked_index:
			_locked_index -= 1
	var data: ItemData = held_items.pop_at(index)
	item_rects.remove_at(index)
	return data


func _on_train_detached(disconnect_position: Vector2) -> void:
	var next_size := active_grid_size()
	var next_limit := next_size.x * next_size.y
	var overflow: Array[ItemData] = []
	while not held_items.is_empty():
		var packed: Array[Rect2i] = []
		if used_slots() <= next_limit:
			packed = Grid.repack(held_items, next_size, item_rects)
		if not packed.is_empty():
			item_rects = packed
			break
		overflow.append(_take_at(held_items.size() - 1))
	if held_items.is_empty():
		item_rects.clear()
	if not overflow.is_empty():
		drop_cargo(overflow, disconnect_position, OVERFLOW_RECOLLECT_COOLDOWN)
	inventory_changed.emit()
	selection_changed.emit()


func _on_train_changed() -> void:
	if not held_items.is_empty():
		var packed := Grid.repack(held_items, active_grid_size(), item_rects)
		if not packed.is_empty():
			item_rects = packed
	inventory_changed.emit()
	selection_changed.emit()


func exchange_indices(incoming: ItemData) -> PackedInt32Array:
	var offer := Grid.offer(held_items, item_rects, incoming, true, active_grid_size())
	return offer.removed if offer else PackedInt32Array()


func try_pick_up(item: Item, allow_exchange := false, drop_recollect_cooldown := 0.0) -> bool:
	if not is_instance_valid(item) or item.get_parent() != items_parent:
		return false
	if not item.can_pick_up(global_position, pickup_radius, get_parent()):
		return false
	var offer := best_offer(item.data, allow_exchange)
	if not offer:
		return false
	var removed: Array[ItemData] = []
	for i in range(offer.removed.size() - 1, -1, -1):
		removed.append(_take_at(offer.removed[i]))
	held_items.append(item.data)
	item_rects = offer.layout
	item.hide()
	item.queue_free()
	drop_cargo(removed, global_position, drop_recollect_cooldown)
	sfx.play(Sound.Cue.PICKUP)
	if show_item_info:
		print("拾取 ", item.data.item_name)
	inventory_changed.emit()
	selection_changed.emit()
	item_picked_up.emit(item.data)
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
	selection_changed.emit()
	return item


func throw_velocity(ammo: ItemData, direction: Vector2, charge: float) -> Vector2:
	return throw_rules.velocity(direction, ammo.weight, charge, (get_parent() as RigidBody2D).linear_velocity)


## 收银结算：清空统一背包商品（不生成地面商品），车链保持挂接。
func clear_cargo() -> void:
	cancel_use()
	held_items.clear()
	item_rects.clear()
	inventory_changed.emit()
	selection_changed.emit()


func spill_all() -> void:
	spill_items(held_items.size())


func spill_items(count: int) -> void:
	cancel_use()
	var total := held_items.size()
	var amount := clampi(count, 0, total)
	if amount == 0:
		return
	var cargo: Array[ItemData] = []
	if amount == total:
		cargo = held_items.duplicate()
		held_items.clear()
		item_rects.clear()
	else:
		for i in amount:
			cargo.append(_take_at(spill_rng.randi_range(0, held_items.size() - 1)))
	drop_cargo(cargo)
	inventory_changed.emit()
	selection_changed.emit()


func drop_cargo(cargo: Array[ItemData], origin := global_position, recollect_cooldown := 0.0) -> void:
	if cargo.is_empty():
		return
	for index in cargo.size():
		var offset := Vector2.RIGHT.rotated(TAU * index / cargo.size()) * SPILL_RADIUS
		var spawned := drop_at(cargo[index], origin + offset)
		if recollect_cooldown > 0.0:
			spawned.set_recollect_cooldown(get_parent(), recollect_cooldown)
	sfx.play(Sound.Cue.DROP)


func drop_at(data: ItemData, point: Vector2) -> Item:
	return spawn_item(data, Rules.ground_point(point, ground_bounds))


func cancel_use() -> void:
	sfx.set_charge(Sound.Cue.THROW_CHARGE, false)
	press_started_ms = -1
	_locked_index = -1
	_locked_item = null
	preview_line.clear_points()


func begin_use() -> void:
	if press_started_ms >= 0:
		return
	var target_index := next_use_index()
	if target_index < 0:
		return
	_locked_index = target_index
	_locked_item = held_items[target_index]
	press_started_ms = Time.get_ticks_msec()


func finish_use() -> void:
	if press_started_ms < 0:
		return
	var target_index := _locked_index
	var target_data := _locked_item
	var held := held_seconds()
	cancel_use()
	if target_index < 0 or target_index >= held_items.size() or held_items[target_index] != target_data:
		return
	if held >= throw_rules.hold_seconds:
		var thrown := throw_at(target_index, aim_direction(), throw_rules.charge_at(held))
		if thrown:
			item_thrown.emit(thrown)
	else:
		var dropped := _take_at(target_index)
		if dropped:
			var spawned := drop_at(dropped, global_position)
			sfx.play(Sound.Cue.DROP)
			inventory_changed.emit()
			selection_changed.emit()
			item_dropped.emit(dropped, spawned)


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
	if not is_aiming() or _locked_index < 0 or _locked_index >= held_items.size():
		return PackedVector2Array()
	if held_items[_locked_index] != _locked_item:
		return PackedVector2Array()
	var velocity := throw_velocity(_locked_item, aim_direction(), throw_rules.charge_at(held_seconds()))
	return preview_line.points_for_throw(global_position, velocity * throw_rules.flight_seconds, throw_rules.peak_height, ground_bounds)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and press_started_ms >= 0 and not remote_controlled:
		cancel_use()

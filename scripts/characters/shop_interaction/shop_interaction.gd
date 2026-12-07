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
const Train := preload("res://scripts/characters/cart_train/cart_train.gd")

## 指定场景中专门存放商品的节点。商品会生成在它下面，拾取也只检查它的直接子节点。
@export var items_parent: Node2D

## 从交互节点中心到商品中心的最大拾取距离，单位为像素。范围内的地面商品会显示信息，可点击拾取。
@export var pickup_radius := 64.0

## 共用的出手、眩晕与按重量掉落参数。
@export var throw_rules: Rules
## 本车的拾取、掉落与动作声源。
@export var sfx: Sound
## 可选：关联的车链组件，使存储容量、选物与重量计算自动覆盖全部尾接子车厢。
@export var cart_train: Train:
	set(value):
		if cart_train == value:
			return
		if cart_train and cart_train.sub_carts_changed.is_connected(_on_train_changed):
			cart_train.sub_carts_changed.disconnect(_on_train_changed)
		if cart_train and cart_train.train_cargo_changed.is_connected(_on_train_cargo_changed):
			cart_train.train_cargo_changed.disconnect(_on_train_cargo_changed)
		cart_train = value
		if cart_train:
			if not cart_train.sub_carts_changed.is_connected(_on_train_changed):
				cart_train.sub_carts_changed.connect(_on_train_changed)
			if not cart_train.train_cargo_changed.is_connected(_on_train_cargo_changed):
				cart_train.train_cargo_changed.connect(_on_train_cargo_changed)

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
	get: return own_slot_limit() + (cart_train.extra_slots() if cart_train else 0)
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


func nearest_pickable_item() -> Item:
	if not items_parent:
		return null
	var nearest: Item
	var best_distance := INF
	for item: Item in items_parent.get_children():
		if not item.can_pick_up(global_position, pickup_radius) or not can_fit(item.data):
			continue
		var distance := global_position.distance_squared_to(item.global_position)
		if distance < best_distance:
			nearest = item
			best_distance = distance
	return nearest


func try_pick_up_nearest() -> bool:
	var nearest := nearest_pickable_item()
	return try_pick_up(nearest) if nearest else false


func own_slot_limit() -> int:
	return grid_size.x * grid_size.y


func all_held_items() -> Array[ItemData]:
	var total := held_items.duplicate()
	if cart_train:
		for sub_cart in cart_train.sub_carts:
			if is_instance_valid(sub_cart):
				total.append_array(sub_cart.held_items)
	return total


func used_slots() -> int:
	var total := 0
	for data in held_items:
		total += data.slots
	if cart_train:
		total += cart_train.train_used_slots()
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
	if cart_train:
		total += cart_train.train_savings_cents()
	return total


func can_fit(data: ItemData) -> bool:
	if not Grid.with_item(held_items, item_rects, data, grid_size).is_empty():
		return true
	if cart_train:
		for sub_cart in cart_train.sub_carts:
			if is_instance_valid(sub_cart) and sub_cart.can_fit(data):
				return true
	return false


func best_offer(data: ItemData, allow_exchange := true) -> Dictionary:
	var main_offer := Grid.offer(held_items, item_rects, data, allow_exchange, grid_size)
	if main_offer and main_offer.removed.is_empty():
		return {"target": self, "offer": main_offer}
	var best_target: Variant = self if main_offer else null
	var chosen_offer: Grid.Offer = main_offer
	if cart_train:
		for sub_cart in cart_train.sub_carts:
			if not is_instance_valid(sub_cart):
				continue
			var sub_offer := Grid.offer(sub_cart.held_items, sub_cart.item_rects, data, allow_exchange, sub_cart.grid_size)
			if not sub_offer:
				continue
			if sub_offer.removed.is_empty():
				return {"target": sub_cart, "offer": sub_offer}
			if (not chosen_offer or sub_offer.gain > chosen_offer.gain
					or (sub_offer.gain == chosen_offer.gain and sub_offer.removed.size() < chosen_offer.removed.size())):
				best_target = sub_cart
				chosen_offer = sub_offer
	if not chosen_offer:
		return {}
	return {"target": best_target, "offer": chosen_offer}


func row_order() -> Array:
	var order := range(item_rects.size())
	order.sort_custom(func(a: int, b: int) -> bool:
		var first := item_rects[a].position
		var second := item_rects[b].position
		return first.x < second.x if first.y == second.y else first.y < second.y)
	return order


func global_row_order() -> Array[int]:
	var result: Array[int] = []
	for local_idx: int in row_order():
		result.append(local_idx)
	var offset := held_items.size()
	if cart_train:
		for sub_cart in cart_train.sub_carts:
			if not is_instance_valid(sub_cart):
				continue
			for local_idx: int in sub_cart.row_order():
				result.append(offset + local_idx)
			offset += sub_cart.held_items.size()
	return result


func cycle_selection(step: int) -> void:
	var total := all_held_items().size()
	if total < 2:
		return
	var order := global_row_order()
	var pos := order.find(selected_index)
	if pos < 0:
		pos = 0
	var next: int = order[posmod(pos + step, order.size())]
	if next != selected_index:
		selected_index = next
		_follow_pickups = false
		selection_changed.emit()


func _take_at(index: int) -> ItemData:
	var total_before := all_held_items().size()
	if index == selected_index and total_before > 1:
		var order := global_row_order()
		var pos := order.find(index)
		selected_index = order[(pos + 1) % order.size()] if pos >= 0 else 0
	var data: ItemData = held_items.pop_at(index)
	item_rects.remove_at(index)
	var total_after := total_before - 1
	if total_after <= 0:
		selected_index = -1
		_follow_pickups = true
	elif index < selected_index:
		selected_index -= 1
	return data


func _take_global_at(global_index: int) -> ItemData:
	if global_index < 0:
		return null
	if global_index < held_items.size():
		return _take_at(global_index)
	if not cart_train:
		return null
	var cursor := held_items.size()
	for sub_cart in cart_train.sub_carts:
		if not is_instance_valid(sub_cart):
			continue
		var count := sub_cart.held_items.size()
		if global_index < cursor + count:
			var local_index := global_index - cursor
			var total_before := all_held_items().size()
			if global_index == selected_index and total_before > 1:
				var order := global_row_order()
				var pos := order.find(global_index)
				selected_index = order[(pos + 1) % order.size()] if pos >= 0 else 0
			var data := sub_cart.pop_item_at(local_index)
			var total_after := total_before - 1
			if total_after <= 0:
				selected_index = -1
				_follow_pickups = true
			elif global_index < selected_index:
				selected_index -= 1
			return data
		cursor += count
	return null


func _on_train_changed() -> void:
	var items := all_held_items()
	if items.is_empty():
		selected_index = -1
		_follow_pickups = true
	elif selected_index < 0 or selected_index >= items.size():
		selected_index = items.size() - 1
	inventory_changed.emit()


func _on_train_cargo_changed() -> void:
	var items := all_held_items()
	if items.is_empty():
		selected_index = -1
		_follow_pickups = true
	elif selected_index >= items.size():
		selected_index = items.size() - 1
	inventory_changed.emit()


func exchange_indices(incoming: ItemData) -> PackedInt32Array:
	var offer := Grid.offer(held_items, item_rects, incoming, true, grid_size)
	return offer.removed if offer else PackedInt32Array()


func try_pick_up(item: Item, allow_exchange := false) -> bool:
	if not is_instance_valid(item) or item.get_parent() != items_parent:
		return false
	if not item.can_pick_up(global_position, pickup_radius):
		return false
	var chosen := best_offer(item.data, allow_exchange)
	if chosen.is_empty():
		return false
	var offer: Grid.Offer = chosen.offer
	var target: Variant = chosen.target
	var removed: Array[ItemData] = []
	var new_global_index := -1
	if target == self:
		for i in range(offer.removed.size() - 1, -1, -1):
			removed.append(_take_at(offer.removed[i]))
		held_items.append(item.data)
		item_rects = offer.layout
		new_global_index = held_items.size() - 1
		if not _follow_pickups and selected_index >= new_global_index:
			selected_index += 1
	else:
		var sub_cart := target as MarketCart
		var sub_offset := held_items.size()
		for sc in cart_train.sub_carts:
			if sc == sub_cart:
				break
			if is_instance_valid(sc):
				sub_offset += sc.held_items.size()
		removed = sub_cart.apply_offer(item.data, offer)
		new_global_index = sub_offset + sub_cart.held_items.size() - 1
		if not _follow_pickups and selected_index >= new_global_index:
			selected_index += 1
	if _follow_pickups:
		selected_index = new_global_index
	item.hide()
	item.queue_free()
	drop_cargo(removed)
	sfx.play(Sound.Cue.PICKUP)
	if show_item_info:
		print("拾取 ", item.data.item_name)
	inventory_changed.emit()
	return true


func throw_last(direction: Vector2, charge := 0.0) -> Item:
	return throw_at(all_held_items().size() - 1, direction, charge)


func throw_at(index: int, direction: Vector2, charge: float) -> Item:
	var items := all_held_items()
	if index < 0 or index >= items.size() or direction.is_zero_approx():
		return null
	var velocity := throw_velocity(items[index], direction, charge)
	var item := spawn_item(_take_global_at(index), global_position)
	item.thrower = get_parent() as CollisionObject2D
	item.ground_bounds = ground_bounds
	item.launch(velocity, throw_rules)
	sfx.play(Sound.Cue.THROW)
	inventory_changed.emit()
	return item


func throw_velocity(ammo: ItemData, direction: Vector2, charge: float) -> Vector2:
	return throw_rules.velocity(direction, ammo.weight, charge, (get_parent() as RigidBody2D).linear_velocity)


## 收银结算：把主车和全部尾接子车厢的商品从背包移除（不生成地面商品），车链保持挂接。
func clear_cargo() -> void:
	cancel_use()
	held_items.clear()
	item_rects.clear()
	selected_index = -1
	_follow_pickups = true
	if cart_train:
		for sub_cart in cart_train.sub_carts:
			if is_instance_valid(sub_cart):
				sub_cart.clear_cargo()
	inventory_changed.emit()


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
		var remaining_all := all_held_items()
		if remaining_all.is_empty():
			selected_index = -1
			_follow_pickups = true
		else:
			selected_index = clampi(selected_index - total, 0, remaining_all.size() - 1)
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
	if not all_held_items().is_empty() and press_started_ms < 0:
		press_started_ms = Time.get_ticks_msec()


func finish_use() -> void:
	if press_started_ms < 0:
		return
	var held := held_seconds()
	cancel_use()
	var items := all_held_items()
	if held >= throw_rules.hold_seconds:
		throw_at(selected_index, aim_direction(), throw_rules.charge_at(held))
	elif not items.is_empty():
		var dropped := _take_global_at(selected_index)
		if dropped:
			drop_at(dropped, global_position)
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
	var items := all_held_items()
	if not is_aiming() or selected_index < 0 or selected_index >= items.size():
		return PackedVector2Array()
	var velocity := throw_velocity(items[selected_index], aim_direction(), throw_rules.charge_at(held_seconds()))
	return preview_line.points_for_throw(global_position, velocity * throw_rules.flight_seconds, throw_rules.peak_height, ground_bounds)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and press_started_ms >= 0:
		cancel_use()


## 将副车厢中价值更高的商品无损搬入主车厢（优先直装空位，其次与主车低价商品对调并放回副车）。
## 单次调用最多完成一轮最有利的搬运；成功返回 true。
func reorganize_valuable_to_main() -> bool:
	if not cart_train or cart_train.sub_carts.is_empty():
		return false
	var candidates: Array[Dictionary] = []
	for sub_cart in cart_train.sub_carts:
		if not is_instance_valid(sub_cart):
			continue
		for local_index in sub_cart.held_items.size():
			var data := sub_cart.held_items[local_index]
			candidates.append({
				"cart": sub_cart,
				"index": local_index,
				"data": data,
				"savings": data.savings_cents(),
				"slots": data.slots,
			})
	if candidates.is_empty():
		return false
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a.savings != b.savings:
			return a.savings > b.savings
		return a.slots > b.slots)

	for entry in candidates:
		var source_cart: MarketCart = entry.cart
		var local_index: int = entry.index
		var data: ItemData = entry.data
		# 1) 主车有空位可直接装入
		var direct_layout := Grid.with_item(held_items, item_rects, data, grid_size)
		if not direct_layout.is_empty():
			var next_sub_items := source_cart.held_items.duplicate()
			var next_sub_rects := source_cart.item_rects.duplicate()
			next_sub_items.remove_at(local_index)
			next_sub_rects.remove_at(local_index)
			source_cart.set_cargo_state(next_sub_items, next_sub_rects, false)
			held_items.append(data)
			item_rects = direct_layout
			_sync_selection_after_reorganize()
			inventory_changed.emit()
			return true
		# 2) 用更值钱的副车商品置换主车内的廉价商品，并将换出商品无损放回副车
		var offer := Grid.offer(held_items, item_rects, data, true, grid_size)
		if not offer or offer.gain <= 0 or offer.removed.is_empty():
			continue
		var displaced: Array[ItemData] = []
		for removed_idx in offer.removed:
			displaced.append(held_items[removed_idx])
		displaced.sort_custom(func(a: ItemData, b: ItemData) -> bool:
			return a.slots > b.slots)
		var sim_items: Dictionary = {}
		var sim_rects: Dictionary = {}
		var order: Array[MarketCart] = [source_cart]
		for sub_cart in cart_train.sub_carts:
			if is_instance_valid(sub_cart):
				sim_items[sub_cart] = sub_cart.held_items.duplicate()
				sim_rects[sub_cart] = sub_cart.item_rects.duplicate()
				if sub_cart != source_cart:
					order.append(sub_cart)
		(sim_items[source_cart] as Array).remove_at(local_index)
		(sim_rects[source_cart] as Array).remove_at(local_index)
		var packed_all := true
		for item_out in displaced:
			var placed := false
			for dest_cart in order:
				var dest_items: Array[ItemData] = sim_items[dest_cart]
				var dest_rects: Array[Rect2i] = sim_rects[dest_cart]
				var next_layout := Grid.with_item(dest_items, dest_rects, item_out, dest_cart.grid_size)
				if not next_layout.is_empty():
					dest_items.append(item_out)
					sim_rects[dest_cart] = next_layout
					placed = true
					break
			if not placed:
				packed_all = false
				break
		if packed_all:
			held_items = offer.goods_after(held_items, data)
			item_rects = offer.layout
			for dest_cart in order:
				dest_cart.set_cargo_state(sim_items[dest_cart], sim_rects[dest_cart], false)
			_sync_selection_after_reorganize()
			inventory_changed.emit()
			return true
	return false


func _sync_selection_after_reorganize() -> void:
	var total := all_held_items().size()
	if total <= 0:
		selected_index = -1
		_follow_pickups = true
	elif selected_index < 0 or selected_index >= total:
		selected_index = total - 1

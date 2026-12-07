extends RefCounted
## 购物车的试排规则。返回的矩形按拾取顺序对应每一件商品；空数组表示放不下。

const DEFAULT_SIZE := Vector2i(2, 2)
const CAPACITY := 4


static func _mask(rect: Rect2i, cols: int) -> int:
	var row := ((1 << rect.size.x) - 1) << (rect.position.y * cols + rect.position.x)
	var mask := 0
	for y in rect.size.y:
		mask |= row << (y * cols)
	return mask


static func _placements(product: ShopItemData, grid_size: Vector2i) -> Array[Rect2i]:
	var result: Array[Rect2i] = []
	var size := Vector2i(product.length, product.width)
	var orientations := [size]
	if size.x != size.y:
		orientations.append(Vector2i(size.y, size.x))
	for y in grid_size.y:
		for x in grid_size.x:
			for extent: Vector2i in orientations:
				if x + extent.x <= grid_size.x and y + extent.y <= grid_size.y:
					result.append(Rect2i(Vector2i(x, y), extent))
	return result


static func _solve_layout(goods: Array[ShopItemData], preferred_rects: Array[Rect2i],
		grid_size: Vector2i) -> Array[Rect2i]:
	if goods.is_empty():
		return []
	var cols := maxi(1, grid_size.x)
	var rows := maxi(1, grid_size.y)
	var normalized := Vector2i(cols, rows)
	var capacity := cols * rows
	var total := 0
	for data in goods:
		total += data.slots
	if total > capacity:
		return []
	var order := range(goods.size())
	order.sort_custom(func(a: int, b: int) -> bool:
		if goods[a].slots == goods[b].slots:
			return a < b
		return goods[a].slots > goods[b].slots)
	var choices: Array[Array] = []
	for index in order:
		var options := _placements(goods[index], normalized)
		if options.is_empty():
			return []
		if index < preferred_rects.size():
			var preferred := preferred_rects[index]
			if options.has(preferred):
				options.erase(preferred)
				options.push_front(preferred)
		choices.append(options)
	var layout: Array[Rect2i] = []
	layout.resize(goods.size())
	if _arrange(order, choices, layout, 0, 0, cols):
		return layout
	return []


static func repack(goods: Array[ShopItemData], grid_size := DEFAULT_SIZE,
		preferred_rects: Array[Rect2i] = []) -> Array[Rect2i]:
	return _solve_layout(goods, preferred_rects, grid_size)


static func with_item(goods: Array[ShopItemData], current: Array[Rect2i], incoming: ShopItemData,
		grid_size := DEFAULT_SIZE) -> Array[Rect2i]:
	var cols := maxi(1, grid_size.x)
	var rows := maxi(1, grid_size.y)
	var normalized := Vector2i(cols, rows)
	var capacity := cols * rows
	var options := _placements(incoming, normalized)
	if options.is_empty():
		return []
	var total := incoming.slots
	var occupied := 0
	for rect in current:
		total += rect.get_area()
		occupied |= _mask(rect, cols)
	if total > capacity:
		return []
	var layout := current.duplicate()
	for rect in options:
		if (_mask(rect, cols) & occupied) == 0:
			layout.append(rect)
			return layout

	# 碎片空位触发整车试排。大件优先，同面积按拾取顺序，原位置和朝向优先。
	var all_goods := goods.duplicate()
	all_goods.append(incoming)
	return _solve_layout(all_goods, current, normalized)


static func _arrange(order: Array, choices: Array[Array], layout: Array[Rect2i],
		depth: int, occupied: int, cols: int) -> bool:
	if depth == order.size():
		return true
	for rect: Rect2i in choices[depth]:
		var mask := _mask(rect, cols)
		if (mask & occupied) == 0:
			layout[order[depth]] = rect
			if _arrange(order, choices, layout, depth + 1, occupied | mask, cols):
				return true
	return false


class Offer:
	var layout: Array[Rect2i]
	var removed := PackedInt32Array()
	var gain: int

	func goods_after(goods: Array[ShopItemData], incoming: ShopItemData) -> Array[ShopItemData]:
		var result := goods.duplicate()
		for i in range(removed.size() - 1, -1, -1):
			result.remove_at(removed[i])
		result.append(incoming)
		return result


## 试排一件商品。换货必须增加整车收益；同收益优先少丢几件。只在真正拾取时修改库存。
static func offer(goods: Array[ShopItemData], current: Array[Rect2i], incoming: ShopItemData,
		allow_exchange := true, grid_size := DEFAULT_SIZE) -> Offer:
	var cols := maxi(1, grid_size.x)
	var rows := maxi(1, grid_size.y)
	var normalized := Vector2i(cols, rows)
	var capacity := cols * rows
	var best := Offer.new()
	best.layout = with_item(goods, current, incoming, normalized)
	best.gain = incoming.savings_cents()
	if not best.layout.is_empty():
		return best
	if not allow_exchange or _placements(incoming, normalized).is_empty():
		return null
	var needed := incoming.slots - capacity
	var expendable := PackedInt32Array()
	var cheapest := -1
	for i in goods.size():
		needed += goods[i].slots
		if goods[i].savings_cents() < incoming.savings_cents():
			expendable.append(i)
			if cheapest < 0 or goods[i].savings_cents() < goods[cheapest].savings_cents():
				cheapest = i
	if cheapest < 0:
		return null
	# 单独腾出最便宜的一件就能放下时，这已经是最低成本，跳过所有其余组合。
	if goods[cheapest].slots >= needed:
		var single := PackedInt32Array([cheapest])
		best.layout = _layout_without(goods, current, incoming, single, normalized)
		if not best.layout.is_empty():
			best.removed = single
			best.gain -= goods[cheapest].savings_cents()
			return best
	best.gain = 0
	for subset in range(1, 1 << expendable.size()):
		var gain := incoming.savings_cents()
		var freed := 0
		var removed := PackedInt32Array()
		for i in expendable.size():
			if subset & (1 << i):
				var index := expendable[i]
				removed.append(index)
				gain -= goods[index].savings_cents()
				freed += goods[index].slots
		if freed < needed or gain < best.gain or (gain == best.gain and removed.size() >= best.removed.size()):
			continue
		var layout := _layout_without(goods, current, incoming, removed, normalized)
		if not layout.is_empty():
			best.layout = layout
			best.removed = removed
			best.gain = gain
	return best if not best.layout.is_empty() else null


static func _layout_without(goods: Array[ShopItemData], current: Array[Rect2i],
		incoming: ShopItemData, removed: PackedInt32Array, grid_size: Vector2i) -> Array[Rect2i]:
	var kept := goods.duplicate()
	var rects := current.duplicate()
	for i in range(removed.size() - 1, -1, -1):
		kept.remove_at(removed[i])
		rects.remove_at(removed[i])
	return with_item(kept, rects, incoming, grid_size)

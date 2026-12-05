extends RefCounted
## 购物车的试排规则。返回的矩形按拾取顺序对应每一件商品；空数组表示放不下。

const SIDE := 3
const CAPACITY := SIDE * SIDE


static func _mask(rect: Rect2i) -> int:
	var row := ((1 << rect.size.x) - 1) << (rect.position.y * SIDE + rect.position.x)
	var mask := 0
	for y in rect.size.y:
		mask |= row << (y * SIDE)
	return mask


static func _placements(product: ShopItemData) -> Array[Rect2i]:
	var result: Array[Rect2i] = []
	var size := Vector2i(product.length, product.width)
	var orientations := [size]
	if size.x != size.y:
		orientations.append(Vector2i(size.y, size.x))
	for y in SIDE:
		for x in SIDE:
			for extent: Vector2i in orientations:
				if x + extent.x <= SIDE and y + extent.y <= SIDE:
					result.append(Rect2i(Vector2i(x, y), extent))
	return result


static func with_item(goods: Array[ShopItemData], current: Array[Rect2i], incoming: ShopItemData) -> Array[Rect2i]:
	if incoming.length > SIDE or incoming.width > SIDE:
		return []
	var total := incoming.slots
	var occupied := 0
	for rect in current:
		total += rect.get_area()
		occupied |= _mask(rect)
	if total > CAPACITY:
		return []
	var options := _placements(incoming)
	var layout := current.duplicate()
	for rect in options:
		if (_mask(rect) & occupied) == 0:
			layout.append(rect)
			return layout

	# 碎片空位触发整车试排。大件优先，同面积按拾取顺序，原位置和朝向优先。
	var all_goods := goods.duplicate()
	all_goods.append(incoming)
	var order := range(all_goods.size())
	order.sort_custom(func(a: int, b: int) -> bool:
		if all_goods[a].slots == all_goods[b].slots:
			return a < b
		return all_goods[a].slots > all_goods[b].slots)
	var choices: Array[Array] = []
	for index in order:
		if index == goods.size():
			choices.append(options)
		else:
			var existing := _placements(goods[index])
			existing.erase(current[index])
			existing.push_front(current[index])
			choices.append(existing)
	layout.resize(all_goods.size())
	if _arrange(order, choices, layout, 0, 0):
		return layout
	return []


static func _arrange(order: Array, choices: Array[Array], layout: Array[Rect2i], depth: int, occupied: int) -> bool:
	if depth == order.size():
		return true
	for rect: Rect2i in choices[depth]:
		var mask := _mask(rect)
		if (mask & occupied) == 0:
			layout[order[depth]] = rect
			if _arrange(order, choices, layout, depth + 1, occupied | mask):
				return true
	return false

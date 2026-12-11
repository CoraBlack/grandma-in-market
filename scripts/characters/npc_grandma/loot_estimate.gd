extends RefCounted
## 只试排当前车队的统一存储网格，不预留商品、不消耗掉落随机数。
const Cart := preload("res://scripts/characters/shop_interaction/shop_interaction.gd")


static func net_gain(cart: Cart, victim: Cart, after_throw: bool, chance: float, ammo_index := -1) -> float:
	var kept_goods := cart.held_items.duplicate()
	var kept_rects := cart.item_rects.duplicate()
	var grid_size := cart.active_grid_size()
	var cargo := victim.held_items.duplicate()
	var limits := Vector2i(cargo.size(), cargo.size())
	var cost := 0
	if after_throw:
		if kept_goods.is_empty():
			return 0
		var index := kept_goods.size() - 1 if ammo_index < 0 else ammo_index
		var ammo: ShopItemData = kept_goods[index]
		kept_goods.remove_at(index)
		kept_rects.remove_at(index)
		cost = ammo.savings_cents()
		limits = cart.throw_rules.drop_range(ammo.weight, cargo.size())
	# 优先试拿每格省钱较多的商品。同款一起计算，避免为等价的掉落组合重复试排。
	cargo.sort_custom(func(a: ShopItemData, b: ShopItemData) -> bool:
		var difference := a.savings_cents() * b.slots - b.savings_cents() * a.slots
		return difference > 0 if difference != 0 else a.get_instance_id() < b.get_instance_id())
	var sum := 0.0
	for count in range(limits.x, limits.y + 1):
		sum += _expected_gain(cargo, 0, count, kept_goods, kept_rects, grid_size)
	return chance * sum / (limits.y - limits.x + 1) - cost


## 掉落按件等概率抽取，所以预期损失等于对手货物价值乘以预计掉落件数占比。
static func rival_loss(cart: Cart, victim: Cart, after_throw: bool, hit_chance: float, ammo_index := -1) -> float:
	if victim.held_items.is_empty():
		return 0.0
	var fraction := 1.0
	if after_throw:
		if cart.held_items.is_empty():
			return 0.0
		var index := cart.held_items.size() - 1 if ammo_index < 0 else ammo_index
		var limits := cart.throw_rules.drop_range(cart.held_items[index].weight, victim.held_items.size())
		fraction = (limits.x + limits.y) * 0.5 / victim.held_items.size()
	return hit_chance * fraction * victim.savings_cents()


static func _combinations(n: int, k: int) -> int:
	var ways := 1
	for i in mini(k, n - k):
		@warning_ignore("integer_division")
		ways = ways * (n - i) / (i + 1)
	return ways


static func _expected_gain(cargo: Array[ShopItemData], start: int, count: int,
		kept: Array[ShopItemData], rects: Array[Rect2i], grid_size: Vector2i) -> float:
	if count == 0:
		return 0.0
	var product := cargo[start]
	var end := start + 1
	while end < cargo.size() and cargo[end] == product:
		end += 1
	var copies := end - start
	var rest := cargo.size() - end
	var ways := _combinations(cargo.size() - start, count)
	var gain := 0
	var total := 0.0
	var next_kept := kept
	var next_rects := rects
	for taken in range(mini(count, copies) + 1):
		if taken > 0:
			var offer := Cart.Grid.offer(next_kept, next_rects, product, true, grid_size)
			if offer and offer.gain > 0:
				gain += offer.gain
				next_kept = offer.goods_after(next_kept, product)
				next_rects = offer.layout
		if count - taken <= rest:
			var frequency := _combinations(copies, taken) * _combinations(rest, count - taken)
			total += frequency * (gain + _expected_gain(cargo, end, count - taken, next_kept, next_rects, grid_size))
	return total / ways

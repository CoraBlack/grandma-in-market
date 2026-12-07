extends RefCounted
## 只试排主车与已挂副车厢的网格，不预留商品、不消耗掉落随机数。
const Cart := preload("res://scripts/characters/shop_interaction/shop_interaction.gd")


static func _build_compartments(cart: Cart) -> Array[Dictionary]:
	var compartments: Array[Dictionary] = [{
		"items": cart.held_items.duplicate(),
		"rects": cart.item_rects.duplicate(),
		"size": cart.grid_size,
	}]
	if cart.cart_train:
		for sub_cart in cart.cart_train.sub_carts:
			if is_instance_valid(sub_cart):
				compartments.append({
					"items": sub_cart.held_items.duplicate(),
					"rects": sub_cart.item_rects.duplicate(),
					"size": sub_cart.grid_size,
				})
	return compartments


static func _best_compartment_offer(compartments: Array[Dictionary], product: ShopItemData) -> Dictionary:
	var best_idx := -1
	var best_offer: Cart.Grid.Offer = null
	for idx in compartments.size():
		var comp := compartments[idx]
		var offer := Cart.Grid.offer(comp.items, comp.rects, product, true, comp.size)
		if not offer or offer.gain <= 0:
			continue
		if offer.removed.is_empty():
			return {"index": idx, "offer": offer}
		if (not best_offer or offer.gain > best_offer.gain
				or (offer.gain == best_offer.gain and offer.removed.size() < best_offer.removed.size())):
			best_idx = idx
			best_offer = offer
	if best_idx < 0:
		return {}
	return {"index": best_idx, "offer": best_offer}


static func _with_compartment_offer(compartments: Array[Dictionary], index: int, product: ShopItemData, offer: Cart.Grid.Offer) -> Array[Dictionary]:
	var next := compartments.duplicate()
	var comp := compartments[index]
	next[index] = {
		"items": offer.goods_after(comp.items, product),
		"rects": offer.layout,
		"size": comp.size,
	}
	return next


static func net_gain(cart: Cart, victim: Cart, after_throw: bool, chance: float) -> float:
	var compartments := _build_compartments(cart)
	var cargo := victim.held_items.duplicate()
	var limits := Vector2i(cargo.size(), cargo.size())
	var cost := 0
	if after_throw:
		var all_goods := cart.all_held_items()
		if all_goods.is_empty():
			return 0
		var ammo: ShopItemData = all_goods.back()
		for idx in range(compartments.size() - 1, -1, -1):
			var items: Array[ShopItemData] = compartments[idx].items
			if not items.is_empty():
				items.pop_back()
				(compartments[idx].rects as Array).pop_back()
				break
		cost = ammo.savings_cents()
		limits = cart.throw_rules.drop_range(ammo.weight, cargo.size())
	# 优先试拿每格省钱较多的商品。同款一起计算，避免为等价的掉落组合重复试排。
	cargo.sort_custom(func(a: ShopItemData, b: ShopItemData) -> bool:
		var difference := a.savings_cents() * b.slots - b.savings_cents() * a.slots
		return difference > 0 if difference != 0 else a.get_instance_id() < b.get_instance_id())
	var sum := 0.0
	for count in range(limits.x, limits.y + 1):
		sum += _expected_gain(cargo, 0, count, compartments)
	return chance * sum / (limits.y - limits.x + 1) - cost


## 掉落按件等概率抽取，所以预期损失等于主车货物价值乘以预计掉落件数占比。
static func rival_loss(cart: Cart, victim: Cart, after_throw: bool, hit_chance: float) -> float:
	if victim.held_items.is_empty():
		return 0.0
	var fraction := 1.0
	if after_throw:
		var all_goods := cart.all_held_items()
		if all_goods.is_empty():
			return 0.0
		var limits := cart.throw_rules.drop_range(all_goods.back().weight, victim.held_items.size())
		fraction = (limits.x + limits.y) * 0.5 / victim.held_items.size()
	var own_cents := 0
	for product in victim.held_items:
		own_cents += product.savings_cents()
	return hit_chance * fraction * own_cents


static func _combinations(n: int, k: int) -> int:
	var ways := 1
	for i in mini(k, n - k):
		@warning_ignore("integer_division")
		ways = ways * (n - i) / (i + 1)
	return ways


static func _expected_gain(cargo: Array[ShopItemData], start: int, count: int,
		compartments: Array[Dictionary]) -> float:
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
	var current_compartments := compartments
	for taken in range(mini(count, copies) + 1):
		if taken > 0:
			var chosen := _best_compartment_offer(current_compartments, product)
			if not chosen.is_empty():
				var offer: Cart.Grid.Offer = chosen.offer
				gain += offer.gain
				current_compartments = _with_compartment_offer(current_compartments, chosen.index, product, offer)
		if count - taken <= rest:
			var frequency := _combinations(copies, taken) * _combinations(rest, count - taken)
			total += frequency * (gain + _expected_gain(cargo, end, count - taken, current_compartments))
	return total / ways

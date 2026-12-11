extends "res://tests/gameplay_test.gd"
## 收银台结算测试：经过收银区清空车链商品并累计收益（策划案 §10.5 / §2.3）。

const DEMO := preload("res://scenes/levels/market_demo.tscn")
const Arena := preload("res://scripts/levels/market_round.gd")
const Cart := preload("res://scenes/items/market_cart.tscn")
const ItemData := preload("res://scripts/items/shop_item/shop_item_data.gd")

## 测试用收银区，放在场地中间的空地上，避免和出生点/角色站位重叠。
const TEST_REGISTER := Rect2(3000, 900, 300, 200)
const OUTSIDE := Vector2(500, 500)

var failures := 0


func _initialize() -> void:
	run_tests.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


## 把玩家放到收银区外/内并推进一次判定，保证每次都在 SHOPPING 阶段。
func move_and_step(arena: Arena, player: MarketCharacter, inside: bool) -> void:
	player.global_position = arena.checkout_rect.get_center() if inside else OUTSIDE
	arena.phase = Arena.Phase.SHOPPING
	arena.remaining = 10.0
	arena._step_checkout()


func find_record(arena: Arena, player_id: int) -> Dictionary:
	for record in arena.results_data:
		if int(record.get("player_id", -1)) == player_id:
			return record
	return {}


## 在角色脚边生成一件商品并立刻拾进主车（spawn_item 只是生成地面商品）。
func give_item(player: MarketCharacter, data: ItemData) -> void:
	var item = player.cart.spawn_item(data, player.global_position)
	check(player.cart.try_pick_up(item), "Pick up the test product")


func run_tests() -> void:
	var arena: Arena = DEMO.instantiate()
	arena.spawner.editable_config().scatter_product_count = 0
	arena.checkout_rect = TEST_REGISTER
	arena.chain_bonus_rate = 0.1
	root.add_child(arena)
	arena.set_physics_process(false)
	arena.phase = Arena.Phase.SHOPPING
	arena.remaining = 10.0
	for npc in arena.contestants:
		npc.active = false
	var player := arena.player
	player.freeze = false
	player.global_position = OUTSIDE
	var apple := arena.products[0].duplicate() as ItemData
	apple.price = 10.0
	apple.discount_percent = 50

	check(is_equal_approx(arena.checkout_multiplier(1), 1.0)
		and is_equal_approx(arena.checkout_multiplier(3), 1.2)
		and is_equal_approx(arena.checkout_multiplier(4), 1.3),
		"1/3/4 carts map to 1.0/1.2/1.3 chain multipliers")

	# 1) 进收银区：清空主车、累计基础价值与收益、HUD 更新。
	give_item(player, apple)
	var base := player.cart.savings_cents()
	check(base > 0, "The test product has a positive base value")
	move_and_step(arena, player, true)
	check(player.cart.held_items.is_empty(), "Clear the main cart when entering the register")
	check(player.checkout_count == 1 and player.settled_score_cents == roundi(float(base) * 1.0),
		"Settle the base value with a single cart")
	check(player.settled_base_cents == base and player.settled_item_count == 1,
		"Record base value and settled item count")
	check(arena.hud.income_label.text == "¥ %s" % arena.hud.format_cents(player.settled_score_cents),
		"HUD shows the cumulative settled income")

	# 2) 停在收银区不重复触发；离开再进入才再次结算。
	give_item(player, apple)
	move_and_step(arena, player, true)
	check(player.checkout_count == 1 and player.cart.held_items.size() == 1,
		"Do not re-trigger while staying inside the register")
	move_and_step(arena, player, false)
	move_and_step(arena, player, true)
	check(player.checkout_count == 2 and player.cart.held_items.is_empty(),
		"Leaving and re-entering settles again")

	# 3) 空车不结算、不改变收益。
	move_and_step(arena, player, false)
	move_and_step(arena, player, true)
	check(player.checkout_count == 2, "An empty cart does not settle")

	# 4) 串车倍率：挂 1 节副车厢，倍率 1.1；清空背包但保留车链。
	var sub: MarketCart = Cart.instantiate()
	sub.freeze = true
	arena.carts.add_child(sub)
	player.cart_train.sub_carts.append(sub)
	give_item(player, apple)
	var before_score: int = player.settled_score_cents
	var before_base: int = player.settled_base_cents
	var train_base := player.cart.savings_cents()
	check(train_base > 0, "The cart chain holds the test product")
	move_and_step(arena, player, false)
	move_and_step(arena, player, true)
	check(player.checkout_count == 3, "The chain cart still triggers a checkout")
	check(player.cart.held_items.is_empty() and player.cart_train.sub_carts.has(sub),
		"Empty the shared cargo but keep the sub cart attached to the chain")
	check(player.settled_score_cents == before_score + roundi(float(train_base) * 1.1),
		"Apply the 1.1 chain multiplier for one sub cart")
	check(player.settled_base_cents == before_base + train_base,
		"Record the shared base value of the chain")

	# 5) 倒计时归零优先结束：不结算、货还留在车上。
	give_item(player, apple)
	var settled_before_close: int = player.settled_score_cents
	var checkouts_before_close: int = player.checkout_count
	arena.phase = Arena.Phase.SHOPPING
	arena.remaining = 0.000001
	arena._physics_process(0.016)
	check(arena.phase == Arena.Phase.FINISHED, "Closing time ends the round")
	check(player.checkout_count == checkouts_before_close and player.settled_score_cents == settled_before_close
		and player.cart.held_items.size() == 1,
		"Do not settle after the timer reaches zero")

	# 6) 局末按累计结算收益排名，未收银的商品不计分。
	var expected_score: int = player.settled_score_cents
	check(not arena.results.visible and arena.results.text.split("\n").size() == 9,
		"The backing standings have one row per shopper and the receipt owns the presentation")
	check(("%d　玩家（你）　¥%.2f" % [1, float(expected_score) / 100.0]) in arena.results.text,
		"Rank the player by settled income")
	check(arena.results_data.size() == arena.shoppers.size(), "Expose one settlement record per shopper")
	var record := find_record(arena, player.get_index())
	check(int(record.get("final_score", -1)) == expected_score
		and int(record.get("total_value", -1)) == player.settled_base_cents
		and int(record.get("bonus_value", -1)) == expected_score - player.settled_base_cents
		and int(record.get("item_count", -1)) == player.settled_item_count
		and int(record.get("checkout_count", -1)) == player.checkout_count,
		"The player record carries totals, chain bonus, item and checkout counts")
	var npc_scores := 0
	for other in arena.results_data:
		if int(other.get("player_id", -1)) != player.get_index():
			npc_scores += int(other.get("final_score", 0))
	check(npc_scores == 0, "NPCs that never visited the register keep zero income")

	arena.free()
	await process_frame
	if failures == 0:
		print("checkout: clear cart, chain multiplier, re-entry and ranking passed")
	await finish_suite(1 if failures else 0)

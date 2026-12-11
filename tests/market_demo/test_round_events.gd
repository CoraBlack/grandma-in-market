extends "res://tests/gameplay_test.gd"

const DEMO := preload("res://scenes/levels/market_demo.tscn")
const Arena := preload("res://scripts/levels/market_round.gd")

var failures := 0


func _initialize() -> void:
	run_tests.call_deferred()


func check(condition: bool, description: String) -> void:
	if not condition:
		failures += 1
		push_error(description)


func run_tests() -> void:
	for event in [Arena.RoundEvent.PROMO_EGGS, Arena.RoundEvent.EMERGENCY_RESTOCK, Arena.RoundEvent.EARLY_CLOSING]:
		test_scheduled_event(event)
	if failures == 0:
		print("round_events: all three random events passed")
	await finish_suite(1 if failures else 0)


func test_scheduled_event(event: Arena.RoundEvent) -> void:
	var arena := DEMO.instantiate() as Arena
	arena.checkout_rect = Rect2()
	arena.random_seed = 57
	root.add_child(arena)
	arena.set_physics_process(false)
	var generator := arena.spawner.shelf_generator
	var opening_goods := generator.goods_count()
	var original := first_shelf_item(arena)
	var vacancy := first_shelf_item(arena, original)
	vacancy.free()
	check(generator.goods_count() == opening_goods - 1, "Prepare a shelf vacancy")
	arena._physics_process(3.0)
	arena._physics_process(30.0)
	check(generator.goods_count() == opening_goods - 1 and arena._round_event == Arena.RoundEvent.NONE,
		"The 30-second mark does not trigger restock or a random event")
	arena._physics_process(9.99)
	check(arena._round_event == Arena.RoundEvent.NONE and not arena.event_alert.playing
		and generator.goods_count() == opening_goods - 1, "The event waits until 20 seconds remain")
	seed_event_draw(arena, event)
	arena._physics_process(0.01)
	check(arena._round_event == event and arena.event_alert.playing and arena.hud.broadcast_box.visible,
		"The selected event plays the alert and displays the broadcast")
	match event:
		Arena.RoundEvent.PROMO_EGGS:
			check_promo_eggs(arena)
			check("EDG 蛋" in arena.hud.broadcast_label.text, "Egg event advertises the promo table")
		Arena.RoundEvent.EMERGENCY_RESTOCK:
			check(generator.goods_count() == opening_goods and is_instance_valid(original)
				and "紧急补货" in arena.hud.broadcast_label.text, "Emergency restock refills the vacancy without replacing existing products")
			first_shelf_item(arena, original).free()
		Arena.RoundEvent.EARLY_CLOSING:
			check_early_closing(arena)
	arena._physics_process(0.1)
	check(arena._round_event == event and generator.goods_count() == opening_goods - 1,
		"The event only fires once in the round")
	if event == Arena.RoundEvent.PROMO_EGGS:
		check(count_promo_eggs(arena) == 3, "The egg event does not spawn a second batch")
	arena.result_scene = null
	arena.failure_scene = null
	arena._physics_process(arena.remaining)
	check(arena.phase == Arena.Phase.FINISHED and not arena.hud.edge_glow.visible and not arena.event_alert.playing,
		"The round ends at zero and clears the event effects")
	arena.free()


func first_shelf_item(arena: Arena, skip: ShopItem = null) -> ShopItem:
	for item: ShopItem in arena.items.get_children():
		if item.shelf_bound and item != skip:
			return item
	return null


func seed_event_draw(arena: Arena, event: Arena.RoundEvent) -> void:
	var probe := RandomNumberGenerator.new()
	for seed_value in range(1, 100):
		probe.seed = seed_value
		if probe.randi_range(Arena.RoundEvent.PROMO_EGGS, Arena.RoundEvent.EARLY_CLOSING) == event:
			arena.rng.seed = seed_value
			return


func count_promo_eggs(arena: Arena) -> int:
	var count := 0
	for item: ShopItem in arena.items.get_children():
		if item.data == Arena.PROMO_EGG:
			count += 1
	return count


func check_promo_eggs(arena: Arena) -> void:
	check(count_promo_eggs(arena) == 3, "Three promo eggs spawn")
	for item: ShopItem in arena.items.get_children():
		if item.data != Arena.PROMO_EGG:
			continue
		check(Arena.MARKET_LAYOUT.promo_rect.has_point(arena.to_local(item.global_position))
			and item.data.savings_cents() == 36000 and item.can_pick_up(item.global_position, 1.0),
			"Promo eggs are high-value and collectible in the promo area")
		check(arena.navigation.clear_segment(item.global_position + Vector2.DOWN * 30.0, item.global_position, false),
			"The table does not block an NPC from picking up an egg")


func check_early_closing(arena: Arena) -> void:
	check(is_equal_approx(arena.remaining, Arena.EARLY_CLOSING_LEFT) and arena.hud.edge_glow.visible
		and arena.hud.time_label.text == "12s", "Early closing shortens the round and lights the red warning")
	check(is_equal_approx(arena.contestants[0].checkout_value_factor, Arena.EARLY_CLOSING_FACTOR)
		and is_equal_approx(arena.contestants[0].round_time_left, arena.remaining),
		"NPCs see the same timer and checkout factor as the player")
	var player := arena.player
	player.add_settlement(1000, 1000, 1)
	var egg := player.cart.spawn_item(Arena.PROMO_EGG, player.cart.global_position)
	check(player.cart.try_pick_up(egg), "Load a high-value item for checkout")
	var checkout := arena.settle_cart(player)
	check(checkout.get("base_cents") == 36000 and checkout.get("score_cents") == 30600
		and player.settled_score_cents == 31600, "Only later checkouts receive the 0.85 adjustment")
	var receipt := arena.receipt_scene.instantiate()
	receipt.apply_summary_from_character(player)
	receipt.rebuild_receipt()
	check(receipt.bonus_cents == -5400 and receipt.bonus_value_label.text.begins_with("−")
		and receipt.bonus_caption_label.text == "串车与活动调整", "Receipt shows the actual discount as a deduction")
	receipt.free()

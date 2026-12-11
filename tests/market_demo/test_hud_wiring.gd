extends "res://tests/gameplay_test.gd"
## 验证对局 HUD、小地图位置和实时数据接线。

const DEMO := preload("res://scenes/levels/market_demo.tscn")
const Arena := preload("res://scripts/levels/market_round.gd")

var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func run() -> void:
	var demo: Arena = DEMO.instantiate()
	root.add_child(demo)
	demo.set_physics_process(false)
	await process_frame
	await process_frame
	check(demo.hud != null and demo.hud is Control, "The new HUD is wired into the arena")
	check(demo.spawner.total_cart_count() == 6, "The round starts with six free carts")
	check(not demo.clock_label.visible, "The old clock label is hidden")
	check(demo.get_node_or_null("Hud/GameHud") != null, "GameHud lives under the HUD layer")
	check(not demo.has_node("Hud/PlayerStatus") and not demo.hud.has_node("ChainLabel"),
		"The old bottom-left status labels are removed")
	var minimap = demo.get_node("MinimapLayer/MarketMinimap")
	var minimap_rect: Rect2 = minimap.get_global_rect()
	check(minimap_rect.position.x == 40.0 and minimap_rect.end.y == root.get_visible_rect().end.y - 40.0
		and minimap_rect.size == Vector2(316, 196), "The minimap is anchored in the bottom-left corner")
	check(minimap.player == demo.player and minimap.checkout_counters.size() == 2,
		"The minimap retains the player and both register markers")
	var background := minimap.get_node("Background") as CanvasGroup
	var original_opacity: float = minimap.background_opacity
	check(is_equal_approx(background.self_modulate.a, original_opacity), "The scene setting controls the minimap background")
	minimap.background_opacity = 0.0
	check(is_zero_approx(background.self_modulate.a) and is_equal_approx(minimap.self_modulate.a, 1.0),
		"The background can be fully transparent while the markers stay opaque")
	minimap.background_opacity = original_opacity
	check(demo.hud.broadcast_label.text == "3s后准备开抢！手慢无！", "Show the opening broadcast immediately")
	for seconds in [2, 1, 0]:
		demo._physics_process(0.8 if seconds == 0 else 1.0)
		check(demo.hud.broadcast_label.text == "%ds后准备开抢！手慢无！" % seconds,
			"Ready broadcast counts down to %d" % seconds)
		check(demo.hud.time_label.text == "60s", "Ready phase shows the full round length")
	demo._physics_process(0.2)
	check(demo.phase == Arena.Phase.SHOPPING and demo.hud.time_label.text == "60s"
		and demo.hud.broadcast_label.text == "今日特价，手慢无！",
		"Switch the broadcast when the full shopping timer starts")
	demo.remaining = 42.0
	demo._sync_hud()
	check(demo.hud.time_label.text == "42s", "HUD time follows the arena countdown")
	demo.player.settled_score_cents = 15000
	demo._sync_hud()
	check(demo.hud.income_label.text == "¥ 150", "HUD income follows the settled score")
	demo.hud.show_income_delta(5000, demo.player.settled_score_cents + 5000)
	check(demo.hud.income_label.text == "¥ 200", "Checkout delta updates the HUD total")
	var zone_label: Label = demo.hud.zone_label
	demo.player.freeze = true
	var zones: Array[ZonePlan] = Arena.MARKET_LAYOUT.zones
	var zone_names := ["生鲜区", "日用区", "烘焙区", "家电区"]
	for index in zones.size():
		demo.player.global_position = demo.to_global(zones[index].rect.get_center())
		demo._physics_process(0.0)
		check(zone_label.visible and zone_label.text == zone_names[index], "Entering a zone shows its name")
	for frame in 80:
		await process_frame
		demo._check_player_zone()
	check(not zone_label.visible, "The zone name fades without restarting while the player stays in the zone")
	demo.player.global_position = demo.to_global(Arena.MARKET_LAYOUT.promo_rect.get_center())
	demo._check_player_zone()
	check(not zone_label.visible, "The central aisle shows no zone name")
	demo.player.global_position = demo.to_global(zones[0].rect.get_center())
	demo._check_player_zone()
	check(zone_label.visible and zone_label.text == "生鲜区", "Returning after visiting another zone shows the zone name again")
	demo.round_music.stop()
	demo.free()
	if failures == 0:
		print("hud_wiring: arena drives the new HUD")
	await finish_suite(1 if failures else 0)

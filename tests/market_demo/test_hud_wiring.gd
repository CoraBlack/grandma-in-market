extends "res://tests/gameplay_test.gd"
## HUD 接线测试：对局里的 GameHud 由剩余时间/收益/推车数量驱动。

const DEMO := preload("res://tests/market_demo/market_demo.tscn")
const Arena := preload("res://tests/npc_market/npc_market.gd")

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
	check(not demo.clock_label.visible, "The old clock label is hidden")
	check(demo.get_node_or_null("Hud/GameHud") != null, "GameHud lives under the HUD layer")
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
	demo.hud.set_cart_chain(2)
	check(demo.hud.chain_label.text == "串联推车 2 节", "Cart chain label updates")
	demo.hud.show_income_delta(5000, demo.player.settled_score_cents + 5000)
	check(demo.hud.income_label.text == "¥ 200", "Checkout delta updates the HUD total")
	demo.round_music.stop()
	demo.free()
	if failures == 0:
		print("hud_wiring: arena drives the new HUD")
	await finish_suite(1 if failures else 0)

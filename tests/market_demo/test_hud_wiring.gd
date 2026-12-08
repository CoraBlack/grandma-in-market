extends SceneTree
## HUD 接线测试：对局里的 GameHud 由剩余时间/收益/推车数量驱动。

const DEMO := preload("res://tests/market_demo/market_demo.tscn")

var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func run() -> void:
	var demo: Node = DEMO.instantiate()
	root.add_child(demo)
	await process_frame
	await process_frame
	check(demo.hud != null and demo.hud is Control, "The new HUD is wired into the arena")
	check(not demo.clock_label.visible, "The old clock label is hidden")
	check(demo.get_node_or_null("Hud/GameHud") != null, "GameHud lives under the HUD layer")
	demo.remaining = 42.0
	demo._sync_hud()
	check(demo.hud.time_label.text == "60s", "Ready phase shows the full round length")
	demo.phase = 1  # Phase.SHOPPING
	demo._sync_hud()
	check(demo.hud.time_label.text == "42s", "HUD time follows the arena countdown")
	demo.player.settled_score_cents = 15000
	demo._sync_hud()
	check(demo.hud.income_label.text == "¥ 150", "HUD income follows the settled score")
	demo.hud.set_cart_chain(2)
	check(demo.hud.chain_label.text == "串联推车 2 节", "Cart chain label updates")
	demo.hud.show_income_delta(5000, demo.player.settled_score_cents + 5000)
	check(demo.hud.income_label.text == "¥ 200", "Checkout delta updates the HUD total")
	demo.free()
	if failures == 0:
		print("hud_wiring: arena drives the new HUD")
	quit(1 if failures else 0)

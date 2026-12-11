extends "res://tests/gameplay_test.gd"

const DEMO := preload("res://scenes/levels/market_demo.tscn")
const Arena := preload("res://scripts/levels/market_round.gd")
const NPC_NAMES := {
	"就近拿货": "老太",
	"精打细算": "老王",
	"专挑清静": "老梅",
	"爱凑热闹": "老野",
	"眼疾脚快": "老海",
	"认准一件": "老水",
	"错峰淘货": "老kie",
}

var failures := 0


func _initialize() -> void:
	run_tests.call_deferred()


func check(condition: bool, description: String) -> void:
	if not condition:
		failures += 1
		push_error(description)


func tap_pad(button: JoyButton) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventJoypadButton.new()
		event.button_index = button
		event.pressed = pressed
		Input.parse_input_event(event)
		Input.flush_buffered_events()


func open_settlement(player_score := 0) -> Control:
	var arena := DEMO.instantiate() as Arena
	root.add_child(arena)
	current_scene = arena
	for index in arena.contestants.size():
		var cents := 7000 - index * 913
		arena.contestants[index].add_settlement(cents, cents, 1)
	if player_score > 0:
		arena.player.add_settlement(player_score, player_score, 1)
	arena.finish_round()
	return arena.find_child("CheckoutReceipt", true, false) as Control


func run_tests() -> void:
	var receipt := open_settlement()
	var arena := current_scene as Arena
	var seen_tags := {}
	for npc in arena.contestants:
		var tag: String = npc.preference.tag
		var nickname: String = npc.display_nickname()
		check(NPC_NAMES.has(tag) and nickname in NPC_NAMES.values() and not seen_tags.has(tag)
			and nickname not in seen_tags.values(),
			"Each NPC draws a unique display name and keeps its internal tag")
		seen_tags[tag] = nickname
		check(npc.caption.text == "%s\n空车\n总重 %.2f kg" % [nickname, npc.cart.cart_weight()],
			"NPC captions show only the display name, cargo and total weight")
	check(seen_tags.size() == NPC_NAMES.size(), "All seven named NPCs play in the round")
	check(receipt != null and receipt.is_entering() and not arena.results.visible,
		"A zero-score player still sees the personal receipt first")
	receipt.skip_printing(false, false)
	check(receipt.continue_label.text == "查看排名", "The personal page links to the rankings")
	receipt.continue_button.pressed.emit()
	check(receipt.is_exiting(), "View rankings plays the personal receipt exit")
	await create_timer(0.42).timeout
	check(receipt.is_entering() and "全场排名" in receipt.receipt_title.text,
		"The same printer begins the ranking receipt")
	await create_timer(2.5).timeout
	check(receipt.is_ready_to_continue() and receipt.items_box.get_child_count() == 8
		and receipt.scroll_container.scroll_vertical == 0,
		"The printed ranking receipt opens with first place in view")
	for index in arena.results_data.size():
		var record := arena.results_data[index]
		var row := receipt.items_box.get_child(index) as PanelContainer
		var portrait := row.find_child("Portrait", true, false) as TextureRect
		var name_label := row.find_child("ShopperName", true, false) as Label
		var rank_label := row.find_child("Rank", true, false) as Label
		var amount := row.find_child("Amount", true, false) as Label
		var style := row.get_theme_stylebox("panel") as StyleBoxFlat
		if record.player_id != arena.player.get_index():
			check(seen_tags.get(record.tag) == record.nickname and record.tag not in name_label.text,
				"NPC settlement records keep the tag while the ranking shows the display name")
		check(name_label.text == record.nickname and rank_label.text == str(record.rank)
			and amount.text == "¥ %.2f" % (int(record.final_score) / 100.0) and portrait.texture != null,
			"Ranking row matches the settlement record including portrait and exact amount")
		check(portrait.has_node("RankFrame") == (int(record.rank) <= 3), "Only the top three ranks get a medal frame")
		check((style.bg_color.a > 0.0) == (record.player_id == arena.player.get_index()),
			"Only the player's own row is highlighted")
	check(receipt.continue_label.text == "查看最终结算" and receipt.continue_button.has_focus()
		and receipt.find_children("*", "BaseButton", true, false).size() == 1
		and is_equal_approx(receipt.continue_button.get_global_rect().get_center().x, root.get_visible_rect().get_center().x),
		"The ranking page offers one centered final settlement button")
	tap_pad(JOY_BUTTON_A)
	await create_timer(0.45).timeout
	var failure = arena.find_child("ResultFailure", true, false)
	check(failure != null and failure.score_cents == 0, "A zero-score round opens the original failure result")
	arena.free()
	await check_success_result()
	if failures == 0:
		print("ranking_receipt: eight rows, medals, highlighted player and final result routes passed")
	await finish_suite(1 if failures else 0)


func check_success_result() -> void:
	var score := 65000
	var receipt := open_settlement(score)
	var arena := current_scene as Arena
	var expected_best: int = receipt.best_cents
	var expected_new_record: bool = receipt.new_record
	receipt.animate_on_ready = false
	receipt.skip_printing(false, false)
	receipt.proceed(false)
	check(receipt.continue_label.text == "查看最终结算" and receipt.continue_button.has_focus(),
		"Final settlement is available from the rankings")
	tap_pad(JOY_BUTTON_A)
	await create_timer(0.45).timeout
	var success = arena.find_child("ResultSuccess", true, false)
	check(success != null and success.score_cents == score and success.best_cents == expected_best
		and success.new_record == expected_new_record and success.stars_clip.size.x == 210.0,
		"Final settlement preserves the score, record and original three-star rating")
	arena.free()

extends "res://tests/gameplay_test.gd"

const MENU := preload("res://scenes/ui/main_menu.tscn")
const NpcMarket := preload("res://scripts/levels/npc_market.gd")
const Npc := preload("res://scripts/characters/npc_grandma/npc_grandma.gd")
const Director := preload("res://scripts/levels/spectator_director.gd")
const RecordStore := preload("res://scripts/data/records.gd")
const APPLE := preload("res://resources/items/apple.res")

var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)


func tap(button: JoyButton) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventJoypadButton.new()
		event.button_index = button
		event.pressed = pressed
		Input.parse_input_event(event)
		Input.flush_buffered_events()


func press_tab(echo := false) -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_TAB
	event.pressed = true
	event.echo = echo
	root.push_input(event, true)


func open_round(seat: int) -> NpcMarket:
	var menu := MENU.instantiate()
	menu.auto_redirect_tutorial = false
	root.add_child(menu)
	current_scene = menu
	menu.start_button.pressed.emit()
	menu.spectator_button.grab_focus()
	root.child_entered_tree.connect(func(child: Node) -> void:
		if child is NpcMarket:
			child.random_seed = 1001, CONNECT_ONE_SHOT)
	tap(JOY_BUTTON_A)
	await scene_changed
	var market := current_scene as NpcMarket
	check(market != null and market.scene_file_path == "res://scenes/levels/npc_market.tscn",
		"Selecting spectator mode opens npc_market before character selection")
	check(market.selection_panel.visible and market.top_row.get_child_count() == 3
		and market.bottom_row.get_child_count() == 4, "The roster shows centered rows of three and four")
	var cards := market.top_row.get_children() + market.bottom_row.get_children()
	for index in cards.size():
		var card := cards[index]
		check(card.get_node("Portrait/Head").texture != null and card.get_node("Portrait").texture != null
			and card.get_node("Name").text == market.contestants[index].display_nickname(),
			"Each portrait uses the NPC's appearance and nickname")
	var ready_time := market.remaining
	for _frame in 5:
		await physics_frame
	check(market.remaining == ready_time and market.selected_npc == null
		and not market.clock_label.visible and not market.spectator_hud.visible,
		"The countdown waits for a character choice")
	check(root.gui_get_focus_owner() == cards[0], "The first card takes focus")
	tap(JOY_BUTTON_DPAD_DOWN)
	check(root.gui_get_focus_owner() == cards[3], "D-pad down reaches the second row")
	tap(JOY_BUTTON_DPAD_UP)
	check(root.gui_get_focus_owner() == cards[0], "D-pad up returns to the first row")
	press_tab()
	check(not market.director_mode and not market.view_hint.visible, "Tab leaves the roster open without enabling the director")
	var button := cards[seat] as BaseButton
	var chosen_name: String = button.get_node("Name").text
	button.grab_focus()
	tap(JOY_BUTTON_A)
	check(market.player == null and market.contestants.size() == 7
		and market.selected_npc.display_nickname() == chosen_name,
		"The selected character is one of seven AI drivers")
	check(not market.selection_panel.visible and market.spectator_hud.visible and market.is_physics_processing()
		and market.spectator_hud.scene_file_path == "res://scenes/ui/hud.tscn"
		and chosen_name in market.spectator_hud.broadcast_label.text,
		"Confirming a card starts the countdown in the standard match HUD")
	check(market.minimap.visible and market.minimap.player == market.selected_npc,
		"The standard minimap follows the chosen NPC")
	return market


func run() -> void:
	var market := await open_round(1)
	check(market.view_hint.visible and "上帝视角" in market.view_hint.text, "The match starts in overview mode")
	var overview_zoom := market.camera.zoom
	var overview_position := market.camera.position
	press_tab()
	check(market.director_mode and "全场俯瞰" in market.view_hint.text, "Tab starts director mode in a wide shot during the countdown")
	press_tab(true)
	check(market.director_mode, "Holding Tab does not switch modes again")
	market._update_director(0.3)
	check(market.camera.zoom == overview_zoom and "导播模式" in market.view_hint.text,
		"The director holds the full view before shopping")
	press_tab()
	check(not market.director_mode and market.camera.zoom == overview_zoom and market.camera.position == overview_position,
		"Tab restores the original overview framing")
	tap(JOY_BUTTON_RIGHT_SHOULDER)
	check(market.director_mode and "Tab / RB" in market.view_hint.text, "RB enables director mode and is listed in the hint")
	tap(JOY_BUTTON_RIGHT_SHOULDER)
	check(not market.director_mode, "Pressing RB again restores the overview")
	var selected_start := market.selected_npc.global_position
	market.remaining = 0
	for _frame in 90:
		await physics_frame
	check(market.phase == NpcMarket.Phase.SHOPPING and market.selected_npc.active
		and selected_start.distance_to(market.selected_npc.global_position) > 5.0,
		"The selected NPC moves on its own during the round")
	check_director_shots(market)
	check(market.minimap.player == market.selected_npc, "Changing cameras preserves the selected NPC")
	market.selected_npc.add_settlement(3000, 3000, 2)
	market.contestants[0].add_settlement(2000, 2000, 1)
	await physics_frame
	await physics_frame
	check(market.spectator_hud.income_label.text == "¥ 30" and market.spectator_hud.time_label.text.ends_with("s"),
		"The existing HUD shows the chosen NPC's settled income and remaining time")
	market.remaining = 0
	for _frame in 2:
		await physics_frame
	var receipt := market.find_child("CheckoutReceipt", true, false) as Control
	press_tab()
	check(not market.director_mode and not market.view_hint.visible, "Results close director mode and ignore Tab")
	check(receipt.is_entering() and receipt.counter.offset_top < 0.0
		and not receipt.receipt_clip.visible and not receipt.continue_button.visible,
		"The spectator ranking starts with the printer sliding in from above")
	var row := receipt.items_box.get_child(0) as PanelContainer
	await create_timer(0.70).timeout
	check(receipt.is_printing() and receipt.receipt_clip.visible and row.visible
		and not receipt.items_box.get_child(6).visible and not receipt.continue_button.visible,
		"The spectator ranking prints one row at a time after the printer enters")
	await create_timer(1.8).timeout
	check(not market.results.visible and receipt.is_ready_to_continue() and receipt.items_box.get_child_count() == 7
		and "你赢了" in receipt.checkout_count_label.text and "商品价值榜" in receipt.receipt_title.text
		and row.find_child("ShopperName", true, false).text == market.selected_npc.display_nickname()
		and row.find_child("Amount", true, false).text == "¥ 30.00"
		and row.get_theme_stylebox("panel").bg_color.a > 0.0,
		"The finished ranking receipt shows the winner, their value and the highlighted row")
	check(market.results_data.size() == 7 and market.results_data[0].final_score == 3000
		and market.results_data[1].final_score == 2000 and receipt.continue_button.has_focus()
		and receipt.continue_label.text == "返回主菜单",
		"The seven results are sorted by settled value and the return button takes focus")
	current_scene = null
	market.free()

	market = await open_round(2)
	market.contestants[0].add_settlement(1000, 1000, 1)
	market.finish_round()
	receipt = market.find_child("CheckoutReceipt", true, false) as Control
	check("你输了" in receipt.checkout_count_label.text and market.selected_npc.display_nickname() in receipt.checkout_count_label.text,
		"A chosen NPC below first place shows a loss")
	current_scene = null
	market.free()

	market = await open_round(4)
	for _frame in ceili((NpcMarket.ROUND_SECONDS + 5.0) * Engine.physics_ticks_per_second):
		if market.phase == NpcMarket.Phase.FINISHED:
			break
		await physics_frame
	receipt = market.find_child("CheckoutReceipt", true, false) as Control
	check(market.phase == NpcMarket.Phase.FINISHED and is_instance_valid(receipt)
		and market.results_data.size() == 7 and market.selected_npc.display_nickname() in receipt.checkout_count_label.text,
		"A complete unattended round automatically shows the chosen character in the final ranking")
	check(market.results_data[0].final_score > 0, "At least one NPC checks out in the unattended round")
	var tutorial_was_completed := RecordStore.is_tutorial_completed()
	RecordStore.mark_tutorial_completed()
	tap(JOY_BUTTON_A)
	check(receipt.is_ready_to_continue() and current_scene == market, "A skips the animation and reveals the ranking")
	tap(JOY_BUTTON_A)
	check(receipt.is_exiting(), "A on the finished ranking starts the exit animation")
	await scene_changed
	check(current_scene.scene_file_path == "res://scenes/ui/main_menu.tscn", "The ranking receipt returns to the main menu")
	RecordStore.mark_tutorial_completed(tutorial_was_completed)
	var menu := current_scene
	current_scene = null
	menu.free()

	if failures == 0:
		print("spectator_mode: roster, autonomous play and animated win/loss ranking passed")
	await finish_suite(1 if failures else 0)


func check_director_shots(market: NpcMarket) -> void:
	var a := market.contestants[0]
	var b := market.contestants[1]
	var c := market.contestants[2]
	var hauler := market.contestants[5]
	var actions: Array[int] = []
	var positions: Array[Vector2] = []
	for npc in market.contestants:
		actions.append(npc.action)
		positions.append(npc.position)
		npc.action = Npc.Action.WAIT
		npc.linear_velocity = Vector2.ZERO
	var director: Director = market._director
	director.advance(Director.EVENT_LIFETIME)
	press_tab()
	market._update_director(0.25)
	check(director.shot.title == "全场俯瞰" and director.shot.anchors.is_empty(), "Calm play does not cycle through individual NPCs")

	var area_title: String = market._director_areas.keys()[0]
	var area: Rect2 = market._director_areas[area_title]
	a.position = area.get_center() + Vector2(-35, 0)
	b.position = area.get_center() + Vector2(35, 0)
	a.action = Npc.Action.PICK
	director.advance(Director.SHOT_SECONDS + 0.01)
	market._update_director(0.4)
	check(director.shot.title == area_title + "动向" and market.camera.zoom.x > market._overview_zoom,
		"When the market is peaceful, show a shopping area with activity")

	c.position = area.get_center() + Vector2(0, 60)
	var targets: Array[Node2D] = [a.target, b.target, c.target]
	a.target = b
	b.target = c
	a.action = Npc.Action.HUNT
	b.action = Npc.Action.AIM_THROW
	director.advance(Director.SHOT_SECONDS + 0.01)
	market._update_director(0.4)
	check(director.shot.title == "多人乱斗" and director.shot.anchors.size() == 3,
		"Simultaneous fights in the same area frame all the combatants")

	b.ram_stunned.emit(a)
	director.advance(0.8)
	market._update_director(0.1)
	check(director.shot.title == "多人乱斗", "Even a high-priority hit cannot cut the current shot short")
	director.advance(Director.SHOT_SECONDS - 0.8 + 0.01)
	market._update_director(0.1)
	check(director.shot.title == "多人乱斗", "A highlight that expired during the shot is skipped")
	director.advance(Director.SHOT_SECONDS - 0.5)
	b.ram_stunned.emit(a)
	director.advance(0.51)
	market._update_director(0.3)
	check(director.shot.title == "撞晕对手" and a in director.shot.anchors and b in director.shot.anchors,
		"A confirmed collision takes priority and frames both drivers")

	a.target = targets[0]
	b.target = targets[1]
	c.target = targets[2]
	for index in market.contestants.size():
		market.contestants[index].position = positions[index]
		market.contestants[index].action = Npc.Action.WAIT
	hauler.action = Npc.Action.CHECKOUT
	check(hauler.cart.try_pick_up(hauler.cart.spawn_item(APPLE, hauler.position)), "Place cargo in the shopper's cart")
	director.advance(Director.SHOT_SECONDS + 0.01)
	market._update_director(0.4)
	check("运货收银" in director.shot.title and hauler in director.shot.anchors, "The director can follow a loaded cart to checkout")
	director.advance(Director.SHOT_SECONDS - 0.4)
	market.settle_cart(hauler)
	market._update_director(0.1)
	check("运货收银" in director.shot.title, "The checkout event waits for the current shot to finish")
	director.advance(0.41)
	market._update_director(0.3)
	check("收银完成" in director.shot.title and director.shot.area == market.checkout_rect, "An actual settlement focuses on the checkout")
	for index in market.contestants.size():
		market.contestants[index].action = actions[index]

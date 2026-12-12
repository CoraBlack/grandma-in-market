extends "res://tests/gameplay_test.gd"

const MENU := preload("res://scenes/ui/main_menu.tscn")
const HUD := preload("res://scenes/ui/hud.tscn")
const RECEIPT := preload("res://scenes/ui/checkout_receipt.tscn")
const RESULTS := [
	preload("res://scenes/ui/result_success.tscn"),
	preload("res://scenes/ui/result_failure.tscn"),
]

var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)


func tap(button: JoyButton) -> void:
	for down in [true, false]:
		var event := InputEventJoypadButton.new()
		event.device = 2
		event.button_index = button
		event.pressed = down
		Input.parse_input_event(event)
		Input.flush_buffered_events()


func move_stick(axis: JoyAxis, value: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.device = 2
	event.axis = axis
	event.axis_value = value
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func focus_is(control: Control, message: String) -> void:
	var focus := root.gui_get_focus_owner()
	check(focus == control, "%s (focus: %s)" % [message, focus])


func test_menu_and_settings() -> void:
	var menu: Control = MENU.instantiate()
	menu.auto_redirect_tutorial = false
	change_scene_to_node(menu)
	await scene_changed
	await process_frame
	focus_is(menu.start_button, "Start has initial focus")
	tap(JOY_BUTTON_A)
	check(menu.info_popup.visible and menu.mode_options.is_visible_in_tree(), "A opens mode selection")
	focus_is(menu.solo_button, "Solo starts focused")
	tap(JOY_BUTTON_A)
	focus_is(menu.solo_four_button, "Four players starts focused in the solo submenu")
	tap(JOY_BUTTON_DPAD_RIGHT)
	focus_is(menu.solo_eight_button, "Right reaches the eight-player choice")
	tap(JOY_BUTTON_DPAD_LEFT)
	focus_is(menu.solo_four_button, "Left returns to the four-player choice")
	tap(JOY_BUTTON_B)
	focus_is(menu.solo_button, "B returns from the player counts to mode selection")
	tap(JOY_BUTTON_DPAD_DOWN)
	focus_is(menu.spectator_button, "Down reaches spectator mode")
	tap(JOY_BUTTON_DPAD_DOWN)
	var disable_lan := OS.get_cmdline_user_args().has("--no_mutiplayer")
	if not disable_lan:
		focus_is(menu.multiplayer_button, "Down reaches LAN multiplayer")
		tap(JOY_BUTTON_DPAD_DOWN)
	focus_is(menu.info_close_button, "Down reaches Back")
	if disable_lan:
		tap(JOY_BUTTON_DPAD_UP)
		focus_is(menu.spectator_button, "Up skips disabled multiplayer")
	tap(JOY_BUTTON_B)
	check(not menu.info_popup.visible, "B closes mode selection")
	focus_is(menu.start_button, "B returns focus to Start")
	tap(JOY_BUTTON_A)
	tap(JOY_BUTTON_DPAD_DOWN)
	tap(JOY_BUTTON_DPAD_DOWN)
	if not disable_lan:
		tap(JOY_BUTTON_DPAD_DOWN)
	tap(JOY_BUTTON_A)
	check(not menu.info_popup.visible, "A activates Back")
	focus_is(menu.start_button, "Back returns focus to Start")
	tap(JOY_BUTTON_DPAD_DOWN)
	focus_is(menu.tutorial_button, "D-pad navigates to Tutorial")
	tap(JOY_BUTTON_DPAD_DOWN)
	focus_is(menu.quit_button, "Down from Tutorial reaches Quit")
	tap(JOY_BUTTON_DPAD_RIGHT)
	focus_is(menu.credits_button, "D-pad reaches Credits")
	tap(JOY_BUTTON_A)
	check(menu.info_popup.visible, "A opens the focused popup")
	focus_is(menu.info_close_button, "The popup owns focus")
	tap(JOY_BUTTON_DPAD_LEFT)
	focus_is(menu.info_close_button, "Focus stays in the popup")
	tap(JOY_BUTTON_B)
	check(not menu.info_popup.visible, "B closes the popup")
	focus_is(menu.credits_button, "Closing the popup restores focus")
	tap(JOY_BUTTON_DPAD_RIGHT)
	focus_is(menu.asset_credits_button, "D-pad reaches Asset Credits")
	tap(JOY_BUTTON_A)
	check(menu.info_popup.visible and menu.info_title.text == "开源素材致谢（Credits）",
		"A opens the asset credits popup")
	focus_is(menu.info_close_button, "The asset credits popup owns focus")
	tap(JOY_BUTTON_B)
	focus_is(menu.asset_credits_button, "Closing asset credits restores focus")
	tap(JOY_BUTTON_DPAD_LEFT)
	tap(JOY_BUTTON_DPAD_LEFT)
	tap(JOY_BUTTON_DPAD_UP)
	move_stick(JOY_AXIS_LEFT_X, 1.0)
	move_stick(JOY_AXIS_LEFT_X, 0.0)
	focus_is(menu.settings_button, "Left stick reaches Settings")
	tap(JOY_BUTTON_A)
	await process_frame
	await process_frame

	var settings := current_scene
	check(settings != null and settings.scene_file_path.ends_with("/settings.tscn"), "A opens Settings")
	if not settings or not settings.scene_file_path.ends_with("/settings.tscn"):
		return
	var menu_music := root.get_node("AudioSettings/MenuMusic") as AudioStreamPlayer
	check(menu_music.playing, "Menu BGM plays in Settings")
	var mode: Control = settings.fullscreen_button if settings.resolution_button.disabled else settings.window_button
	focus_is(mode, "Settings focuses the current display mode")
	for step in range(2):
		if root.gui_get_focus_owner() != settings.audio_button:
			tap(JOY_BUTTON_DPAD_DOWN)
	focus_is(settings.audio_button, "Down reaches Audio even if resolution is disabled")
	tap(JOY_BUTTON_A)
	await process_frame
	await process_frame

	var audio := current_scene
	check(audio != null and audio.scene_file_path.ends_with("/audio_settings.tscn"), "A opens Audio Settings")
	if not audio or not audio.scene_file_path.ends_with("/audio_settings.tscn"):
		return
	check(menu_music.playing, "Menu BGM continues in Audio Settings")
	focus_is(audio.master_slider, "Audio Settings focuses Master Volume")
	# Exercise Slider input without persisting a test value to the player's settings file.
	audio.master_slider.set_block_signals(true)
	audio.master_slider.value = 50
	tap(JOY_BUTTON_DPAD_RIGHT)
	check(audio.master_slider.value == 51, "Right adjusts the focused slider")
	tap(JOY_BUTTON_DPAD_DOWN)
	focus_is(audio.music_slider, "Down moves to the next slider")
	tap(JOY_BUTTON_B)
	await process_frame
	await process_frame
	settings = current_scene
	check(settings != null and settings.scene_file_path.ends_with("/settings.tscn"), "B returns from Audio Settings")
	if not settings or not settings.scene_file_path.ends_with("/settings.tscn"):
		return
	for step in range(3):
		if root.gui_get_focus_owner() != settings.help_button:
			tap(JOY_BUTTON_DPAD_DOWN)
	focus_is(settings.help_button, "Down reaches Controls Help")
	tap(JOY_BUTTON_A)
	await process_frame
	await process_frame
	var help := current_scene
	check(help != null and help.scene_file_path.ends_with("/controls_help.tscn"), "A opens Controls Help")
	if help and help.scene_file_path.ends_with("/controls_help.tscn"):
		check(menu_music.playing, "Menu BGM continues in Controls Help")
		focus_is(help.back_button, "Controls Help focuses Back")
		tap(JOY_BUTTON_B)
		await process_frame
		await process_frame
		check(current_scene != null and current_scene.scene_file_path.ends_with("/settings.tscn"),
			"B returns from Controls Help")


func test_lan_lobby() -> void:
	if OS.has_feature("web"):
		return
	var packed := load("res://scenes/ui/lan_lobby.tscn") as PackedScene
	var lobby := packed.instantiate()
	root.add_child(lobby)
	await process_frame
	if lobby.get_script() == null:
		check(false, "The LAN lobby script is available")
		lobby.free()
		return
	lobby.host_button.grab_focus()
	tap(JOY_BUTTON_DPAD_RIGHT)
	focus_is(lobby.join_button, "D-pad Right moves from Create Room to Join Room")
	tap(JOY_BUTTON_DPAD_LEFT)
	focus_is(lobby.host_button, "D-pad Left moves from Join Room to Create Room")
	move_stick(JOY_AXIS_LEFT_X, 1.0)
	move_stick(JOY_AXIS_LEFT_X, 0.0)
	focus_is(lobby.join_button, "Left stick Right moves from Create Room to Join Room")
	var keyboard: Control = lobby.gamepad_keyboard
	lobby.port.text = "7777"
	lobby.port.grab_focus()
	tap(JOY_BUTTON_A)
	check(keyboard.visible, "A opens the virtual keyboard for the focused port field")
	if keyboard.visible:
		tap(JOY_BUTTON_DPAD_RIGHT)
		tap(JOY_BUTTON_A)
		tap(JOY_BUTTON_A)
		check(keyboard.preview.text == "77772▏" and lobby.port.text == "7777",
			"Virtual digits respect the field length and are committed only on confirmation")
		keyboard.keys.get_node("Confirm").grab_focus()
		tap(JOY_BUTTON_A)
		check(not keyboard.visible and lobby.port.text == "77772", "Confirm applies the edited port")
		focus_is(lobby.port, "Closing the keyboard returns focus to the edited field")
	lobby.ip.text = "2001"
	lobby.ip.grab_focus()
	tap(JOY_BUTTON_A)
	check(keyboard.visible, "The address field opens its virtual keyboard")
	if keyboard.visible:
		var colon: Button = keyboard.keys.get_child(17)
		check(colon.text == ":", "The address keyboard supports IPv6 colons")
		colon.grab_focus()
		tap(JOY_BUTTON_A)
		tap(JOY_BUTTON_B)
		check(not keyboard.visible and lobby.ip.text == "2001", "B discards virtual input without leaving the lobby")
	lobby.username.text = ""
	lobby.username.grab_focus()
	tap(JOY_BUTTON_A)
	check(keyboard.visible, "The username field opens its virtual keyboard")
	if keyboard.visible:
		keyboard.keys.get_child(10).grab_focus()
		tap(JOY_BUTTON_LEFT_SHOULDER)
		tap(JOY_BUTTON_A)
		tap(JOY_BUTTON_A)
		check(keyboard.preview.text == "QQ▏", "LB locks uppercase for subsequent keys")
		tap(JOY_BUTTON_X)
		check(keyboard.preview.text == "Q▏", "X deletes one character")
		tap(JOY_BUTTON_Y)
		check(keyboard.preview.text == "▏", "Y clears the current text")
		tap(JOY_BUTTON_LEFT_SHOULDER)
		tap(JOY_BUTTON_A)
		keyboard.keys.get_node("Confirm").grab_focus()
		tap(JOY_BUTTON_A)
		check(lobby.username.text == "q", "The username keyboard enters letters")
	lobby.free()


func test_pause() -> void:
	var hud := HUD.instantiate()
	root.add_child(hud)
	tap(JOY_BUTTON_START)
	await process_frame
	check(paused, "Start opens pause settings")
	var focus := root.gui_get_focus_owner()
	check(focus != null and focus.name in [&"WindowButton", &"FullscreenButton"], "Pause takes focus")
	tap(JOY_BUTTON_DPAD_DOWN)
	tap(JOY_BUTTON_DPAD_DOWN)
	focus = root.gui_get_focus_owner()
	check(focus != null and focus.name in [&"ResetButton", &"BackButton", &"MenuButton"],
		"Pause navigation skips scene-changing controls")
	tap(JOY_BUTTON_B)
	await process_frame
	check(not paused, "B resumes the round")
	hud.free()


func test_results() -> void:
	var receipt := RECEIPT.instantiate()
	receipt.score_cents = 4000
	receipt.base_cents = 4000
	for i in range(40):
		receipt.item_entries.append({"name": "商品 %d" % i, "count": 1, "total_cents": 100})
	root.add_child(receipt)
	tap(JOY_BUTTON_A)
	await process_frame
	await process_frame
	check(receipt.is_ready_to_continue(), "A skips printing")
	focus_is(receipt.continue_button, "Continue takes focus when the receipt is ready")
	var scroll: ScrollContainer = receipt.scroll_container
	scroll.scroll_vertical = 0
	tap(JOY_BUTTON_DPAD_DOWN)
	check(scroll.scroll_vertical > 0, "D-pad scrolls the long receipt")
	tap(JOY_BUTTON_A)
	check(receipt.is_exiting(), "A advances to the results")
	receipt.free()
	for packed in RESULTS:
		var result: Control = packed.instantiate()
		root.add_child(result)
		await process_frame
		focus_is(result.replay_button, "Results initially focus Replay")
		tap(JOY_BUTTON_DPAD_RIGHT)
		focus_is(result.menu_button, "D-pad reaches Return to Menu")
		result.free()


func run() -> void:
	await test_menu_and_settings()
	(root.get_node("AudioSettings/MenuMusic") as AudioStreamPlayer).stop()
	if current_scene:
		var screen := current_scene
		current_scene = null
		screen.free()
	await test_lan_lobby()
	await test_pause()
	await test_results()
	if failures == 0:
		print("gamepad_navigation: menu, popups, settings, pause, receipt and results passed")
	await finish_suite(1 if failures else 0)

extends SceneTree
## 对局内设置覆盖层测试：暂停打开、返回关闭并继续本局。

const HUD := preload("res://scenes/ui/hud.tscn")
const Keyboard := preload("res://tests/keyboard_input.gd")

var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _tap_start() -> void:
	for pressed_state in [true, false]:
		var event := InputEventJoypadButton.new()
		event.device = 1
		event.button_index = JOY_BUTTON_START
		event.pressed = pressed_state
		Input.parse_input_event(event)
		Input.flush_buffered_events()


func run() -> void:
	var hud: Control = HUD.instantiate()
	root.add_child(hud)
	await process_frame
	hud._on_settings_pressed()
	await process_frame
	check(paused, "Opening settings in-game pauses the round")
	var overlay: CanvasLayer = null
	for child in hud.get_children():
		if child is CanvasLayer:
			overlay = child
	check(overlay != null, "Settings opens as an overlay layer")
	var settings: Control = overlay.get_child(0) if overlay else null
	check(settings != null and settings.overlay_mode, "Settings runs in overlay mode")
	check(settings != null and settings.audio_button.disabled and settings.help_button.disabled,
		"Scene-changing sub-pages are disabled in-game")
	check(settings != null and settings.menu_button != null and settings.menu_button.visible,
		"In-game pause overlay shows return-to-menu button")
	check(settings != null and settings.get_node("Panel/Title").text == "游戏设置", "Shows the settings panel")
	settings.back_button.pressed.emit()
	await process_frame
	await process_frame
	check(not paused, "Back resumes the round")
	check(not is_instance_valid(overlay), "Back closes the settings overlay")

	# ESC 键打开与再次按下关闭设置覆盖层。
	Keyboard.send_key(KEY_ESCAPE, true)
	Keyboard.send_key(KEY_ESCAPE, false)
	await process_frame
	check(paused, "Pressing ESC opens settings overlay and pauses the round")
	Keyboard.send_key(KEY_ESCAPE, true)
	Keyboard.send_key(KEY_ESCAPE, false)
	await process_frame
	await process_frame
	check(not paused, "Pressing ESC again closes settings overlay and resumes")

	# 手柄 Start 键打开与再次按下关闭设置覆盖层。
	_tap_start()
	await process_frame
	check(paused, "Pressing Start opens settings overlay and pauses the round")
	_tap_start()
	await process_frame
	await process_frame
	check(not paused, "Pressing Start again closes settings overlay and resumes")

	# 关闭暂停入口（如局末结算）后，ESC / Start 不再弹出局内设置覆盖层。
	hud.set_pause_enabled(false)
	Keyboard.send_key(KEY_ESCAPE, true)
	Keyboard.send_key(KEY_ESCAPE, false)
	_tap_start()
	await process_frame
	check(not paused, "Disabled pause_enabled ignores ESC and Start")

	hud.free()
	if failures == 0:
		print("hud_settings_overlay: pause, overlay, ESC/Start toggle and back-to-round passed")
	quit(1 if failures else 0)

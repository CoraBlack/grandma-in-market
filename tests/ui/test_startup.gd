extends "res://tests/gameplay_test.gd"

const Startup := preload("res://scripts/ui/startup/startup.gd")
const LoadingScreen := preload("res://scripts/ui/loading/loading.gd")
const RecordStore := preload("res://scripts/data/records.gd")
const STARTUP_PATH := "res://scenes/ui/startup.tscn"
const MENU_PATH := "res://scenes/ui/main_menu.tscn"
const TUTORIAL_PATH := "res://scenes/levels/tutorial_level.tscn"

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_check(ProjectSettings.get_setting("application/run/main_scene") == STARTUP_PATH,
		"The startup sequence is the project entry point")
	_check(Startup.destination_for(true) == MENU_PATH and Startup.destination_for(false) == TUTORIAL_PATH,
		"The stored tutorial flag chooses the menu or the tutorial")
	var target := MENU_PATH if RecordStore.is_tutorial_completed() else TUTORIAL_PATH
	# 加载界面的后台资源读取由 test_loading.gd 单独覆盖。
	var destination := load(target) as PackedScene
	_check(destination != null, "The selected destination is available")
	if change_scene_to_file(STARTUP_PATH) != OK:
		_check(false, "Open the startup scene")
		await finish_suite(1)
		return
	await scene_changed
	var startup := current_scene as Startup
	_check(startup.game_icon.texture.resource_path == "res://icon.png", "The first slide uses the game icon")
	_check(startup.controller_art.texture.resource_path.ends_with("/ui_xbox_controller.png"),
		"The controller slide uses the pixel-art asset")
	_check(startup.controller_hint.text == "本游戏支持控制器游玩，使用控制器会获得更佳的体验",
		"The second slide uses the requested wording")
	await create_timer(0.50).timeout
	_check(is_equal_approx(startup.game_icon.modulate.a, 1.0) and is_zero_approx(startup.controller_hint.modulate.a)
		and is_zero_approx(startup.controller_art.modulate.a),
		"Only the icon is shown first")
	await create_timer(1.0).timeout
	_check(is_zero_approx(startup.game_icon.modulate.a) and is_equal_approx(startup.controller_hint.modulate.a, 1.0)
		and is_zero_approx(startup.controller_art.modulate.a),
		"The controller hint appears after the icon leaves")
	_check(is_zero_approx(startup.continue_hint.modulate.a), "The continue hint stays hidden while only the text is shown")
	var hint_y := startup.controller_hint.position.y
	var art_y := startup.controller_art.position.y
	await create_timer(0.25).timeout
	_check(is_equal_approx(startup.controller_hint.position.y, hint_y) and is_zero_approx(startup.controller_art.modulate.a),
		"The centered hint holds briefly before the controller appears")
	await create_timer(0.23).timeout
	_check(startup.controller_hint.position.y > hint_y and startup.controller_art.position.y < art_y
		and is_equal_approx(startup.controller_hint.modulate.a, 1.0)
		and is_zero_approx(startup.continue_hint.modulate.a)
		and startup.controller_art.modulate.a > 0.0 and startup.controller_art.modulate.a < 1.0,
		"The controller fades in while rising and the hint stays visible as it moves down")
	await create_timer(0.61).timeout
	_check(is_equal_approx(startup.controller_art.modulate.a, 1.0) and is_equal_approx(startup.controller_hint.modulate.a, 1.0)
		and startup.controller_art.get_rect().end.y < startup.controller_hint.position.y,
		"The controller and text hold in separate positions")
	_check(startup.continue_hint.modulate.a > 0.0 and "按任意键" in startup.continue_hint.text,
		"The continue hint appears after the controller animation finishes")
	await create_timer(3.0).timeout
	_check(current_scene == startup and is_instance_valid(startup) and is_equal_approx(startup.continue_hint.modulate.a, 1.0),
		"The controller slide remains visible until a valid press")
	var keyboard := InputEventKey.new()
	keyboard.keycode = KEY_K
	var stick := InputEventJoypadMotion.new()
	stick.axis_value = 1.0
	root.push_input(stick, true)
	root.push_input(InputEventMouseMotion.new(), true)
	root.push_input(keyboard, true)
	await process_frame
	_check(current_scene == startup, "Stick and mouse motion and key release cannot continue")
	keyboard.pressed = true
	root.push_input(keyboard, true)
	await create_timer(0.14).timeout
	_check(current_scene == startup and is_instance_valid(startup)
		and startup.controller_art.modulate.a > 0.0 and startup.controller_art.modulate.a < 1.0
		and is_equal_approx(startup.controller_art.modulate.a, startup.controller_hint.modulate.a)
		and is_equal_approx(startup.controller_art.modulate.a, startup.continue_hint.modulate.a),
		"A valid press fades the controller and both labels out together")
	await create_timer(0.22).timeout
	var loading := current_scene as LoadingScreen
	_check(loading != null and loading.scene_file_path == LoadingScreen.LOADING_SCENE_PATH and loading.next_scene == target,
		"The existing loading scene opens once and targets the stored destination")
	var deadline := Time.get_ticks_msec() + 8000
	while (current_scene == null or current_scene.scene_file_path != target) and Time.get_ticks_msec() < deadline:
		await process_frame
	_check(current_scene != null and current_scene.scene_file_path == target, "Loading reaches the selected destination")
	var controller := InputEventJoypadButton.new()
	controller.button_index = JOY_BUTTON_Y
	var mouse := InputEventMouseButton.new()
	mouse.button_index = MOUSE_BUTTON_LEFT
	for event: InputEvent in [keyboard, controller, mouse]:
		change_scene_to_file(STARTUP_PATH)
		await scene_changed
		await create_timer(2.0).timeout
		var animating_scene := current_scene
		event.pressed = true
		root.push_input(event, true)
		await process_frame
		_check(current_scene == animating_scene, "A press during the controller entrance cannot skip the animation")
		event.pressed = false
		root.push_input(event, true)
		await create_timer(0.58).timeout
		event.pressed = true
		root.push_input(event, true)
		await process_frame
		_check(current_scene == animating_scene, "A valid press starts the exit before changing scenes")
		await create_timer(0.36).timeout
		_check(current_scene is LoadingScreen, "The exit animation leads to the loading screen")
	if current_scene:
		var scene := current_scene
		current_scene = null
		scene.free()
	if failures == 0:
		print("startup: icon, controller hint, existing loader and destination passed")
	await finish_suite(1 if failures else 0)


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)

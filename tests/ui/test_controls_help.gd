extends SceneTree
## 操作说明界面测试：表格行数/内容、返回目标，以及对局里不再有操作说明文字。

const HELP := preload("res://scenes/ui/controls_help.tscn")
const DEMO := preload("res://tests/market_demo/market_demo.tscn")

var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func has_key(action: StringName, key: Key) -> bool:
	for event in InputMap.action_get_events(action):
		if event is InputEventKey and event.physical_keycode == key:
			return true
	return false


func has_mouse(action: StringName, button: MouseButton) -> bool:
	for event in InputMap.action_get_events(action):
		if event is InputEventMouseButton and event.button_index == button:
			return true
	return false


func has_joy(action: StringName, button: JoyButton) -> bool:
	for event in InputMap.action_get_events(action):
		if event is InputEventJoypadButton and event.button_index == button:
			return true
	return false


func run() -> void:
	var scene: Control = HELP.instantiate()
	root.add_child(scene)
	var title: Label = scene.get_node_or_null("Panel/Title")
	check(title != null and title.text == "操作说明", "Shows the controls title")
	var table: VBoxContainer = scene.get_node_or_null("Panel/Content/VBox/Table")
	check(table != null, "The table sits in the panel body")
	var consts: Dictionary = scene.get_script().get_script_constant_map()
	var rows: Array = consts.get("ROWS", [])
	check(table != null and table.get_child_count() == rows.size() + 1,
		"Header plus one row per operation")
	var header_row: HBoxContainer = table.get_child(0).get_child(0) if table and table.get_child_count() > 0 else null
	check(header_row != null and (header_row.get_child(0) as Label).text == "操作", "Header names the operation column")
	check(header_row != null and (header_row.get_child(1) as Label).text == "键鼠"
		and (header_row.get_child(2) as Label).text == "手柄", "Header drops the draft wording")
	var first_row: HBoxContainer = table.get_child(1).get_child(0) if table and table.get_child_count() > 1 else null
	check(first_row != null and (first_row.get_child(0) as Label).text == "移动 / 弹射",
		"First row lists movement")
	check(first_row != null and (first_row.get_child(1) as Label).text.begins_with("WASD"),
		"Keyboard column lists WASD")
	check(first_row != null and (first_row.get_child(2) as Label).text.begins_with("左摇杆"),
		"Gamepad column lists the left stick")
	var back: BaseButton = scene.get_node_or_null("Panel/Content/VBox/Bottom/BackButton")
	check(back is TextureButton, "Back is a TextureButton")
	check(consts.get("SETTINGS_SCENE") == "res://scenes/ui/settings.tscn", "Back returns to the settings screen")
	# 键位以恢复后的操作为准：左键拾取、右键蓄力投掷、Tab/RB 切模式、Q/十字下断车。
	check(has_mouse(&"pick_up", MOUSE_BUTTON_LEFT), "Pickup is bound to the left mouse button")
	check(has_mouse(&"use_item", MOUSE_BUTTON_RIGHT), "Throw is bound to the right mouse button")
	check(has_joy(&"pick_up", JOY_BUTTON_A) and has_joy(&"pick_up", JOY_BUTTON_X), "Pickup uses A / X on a pad")
	check(has_key(&"switch_throw_mode", KEY_TAB), "Throw mode toggles with Tab")
	check(has_joy(&"switch_throw_mode", JOY_BUTTON_RIGHT_SHOULDER), "Throw mode toggles with RB")
	check(has_key(&"cut_cart", KEY_Q), "Cutting uses Q")
	check(has_joy(&"cut_cart", JOY_BUTTON_DPAD_DOWN), "Cutting uses the D-pad Down")
	var demo: Node = DEMO.instantiate()
	check(demo.get_node_or_null("Hud/Controls") == null, "The in-game controls line is gone")
	demo.free()
	scene.free()
	if failures == 0:
		print("controls_help: table rows, settings back and HUD removal passed")
	quit(1 if failures else 0)

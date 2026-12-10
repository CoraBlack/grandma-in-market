extends Control
## 游戏设置界面：显示模式、分辨率、音效入口、操作说明入口、恢复默认与返回。

const MENU_SCENE := "res://scenes/ui/main_menu.tscn"
const AUDIO_SCENE := "res://scenes/ui/audio_settings.tscn"
const HELP_SCENE := "res://scenes/ui/controls_help.tscn"
const TUTORIAL_SCENE := "res://scenes/levels/tutorial_level.tscn"
const AppSettings := preload("res://scripts/data/app_settings.gd")
const RecordStore := preload("res://scripts/data/records.gd")
const UiFocus := preload("res://scripts/ui/ui_focus.gd")
const DIMMED := Color(0.62, 0.68, 0.8)

@export var window_button: BaseButton
@export var fullscreen_button: BaseButton
@export var resolution_button: TextureButton
@export var audio_button: BaseButton
@export var help_button: BaseButton
@export var reset_button: BaseButton
@export var menu_button: BaseButton
@export var back_button: BaseButton
@export var toast: Label
## true 表示对局内以暂停覆盖层打开：返回只关闭设置并恢复游戏，不切场景。
@export var overlay_mode := false

var _settings: Dictionary
var _toast_left := 0.0


func _ready() -> void:
	_settings = AppSettings.load_data()
	if window_button:
		window_button.pressed.connect(_on_window_pressed)
	if fullscreen_button:
		fullscreen_button.pressed.connect(_on_fullscreen_pressed)
	if resolution_button:
		resolution_button.pressed.connect(_on_resolution_pressed)
	if audio_button:
		audio_button.pressed.connect(_on_audio_pressed)
	if help_button:
		help_button.pressed.connect(_on_help_pressed)
	if reset_button:
		reset_button.pressed.connect(_on_reset_pressed)
	if menu_button:
		menu_button.pressed.connect(_on_menu_pressed)
		menu_button.visible = overlay_mode
		if overlay_mode:
			if reset_button:
				reset_button.custom_minimum_size.x = 360.0
			menu_button.custom_minimum_size.x = 360.0
			if back_button:
				back_button.custom_minimum_size.x = 360.0
	if back_button:
		back_button.pressed.connect(_on_back_pressed)
	if toast:
		toast.hide()
	if overlay_mode:
		# 对局内暂停时暂不提供音效/操作说明这两个换场景的入口。
		if audio_button:
			audio_button.disabled = true
		if help_button:
			help_button.disabled = true
	var initial := fullscreen_button if bool(_settings.get("fullscreen", false)) else window_button
	UiFocus.setup([window_button, fullscreen_button, resolution_button, reset_button, menu_button, back_button], initial)
	if not overlay_mode:
		UiFocus.setup([audio_button, help_button])
	_refresh()


func _process(delta: float) -> void:
	if _toast_left > 0.0:
		_toast_left -= delta
		if _toast_left <= 0.0 and toast:
			toast.hide()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel") or (overlay_mode and event.is_action_pressed(&"pause_menu")):
		get_viewport().set_input_as_handled()
		_on_back_pressed()


## 刷新选中态、分辨率文字，以及全屏时禁用的分辨率按钮。
func _refresh() -> void:
	var fullscreen: bool = bool(_settings.get("fullscreen", false))
	if window_button:
		window_button.modulate = DIMMED if fullscreen else Color.WHITE
	if fullscreen_button:
		fullscreen_button.modulate = Color.WHITE if fullscreen else DIMMED
	if resolution_button:
		resolution_button.disabled = fullscreen
		resolution_button.focus_mode = Control.FOCUS_NONE if fullscreen else Control.FOCUS_ALL
		var label := resolution_button.get_node_or_null("Text") as Label
		if label:
			var size := AppSettings.size_for(_settings)
			label.text = "%d × %d" % [size.x, size.y]
	_link_vertical_focus(fullscreen)


func _link_vertical_focus(fullscreen: bool) -> void:
	var rows: Array[Control] = [window_button]
	if not fullscreen:
		rows.append(resolution_button)
	if not overlay_mode:
		rows.append_array([audio_button, help_button])
	rows.append(reset_button)
	rows = rows.filter(func(row: Control) -> bool: return row != null)
	for index in range(1, rows.size()):
		UiFocus.link(rows[index - 1], SIDE_BOTTOM, rows[index])
		UiFocus.link(rows[index], SIDE_TOP, rows[index - 1])
	if rows.size() > 1:
		UiFocus.link(fullscreen_button, SIDE_BOTTOM, rows[1])
		UiFocus.link(back_button, SIDE_TOP, rows[-2])
		if overlay_mode:
			UiFocus.link(menu_button, SIDE_TOP, rows[-2])


func _apply() -> void:
	AppSettings.apply(_settings)
	AppSettings.save_data(_settings)


func _on_window_pressed() -> void:
	_settings["fullscreen"] = false
	_apply()
	_refresh()


func _on_fullscreen_pressed() -> void:
	_settings["fullscreen"] = true
	_apply()
	_refresh()


func _on_resolution_pressed() -> void:
	_settings["preset_index"] = (int(_settings.get("preset_index", AppSettings.DEFAULT_PRESET)) + 1) % AppSettings.PRESETS.size()
	_apply()
	_refresh()


func _on_reset_pressed() -> void:
	_settings = AppSettings.defaults()
	_apply()
	_refresh()
	_show_toast("已恢复默认设置")


func _on_audio_pressed() -> void:
	_open_or_toast(AUDIO_SCENE, "音效设置界面制作中…")


func _on_help_pressed() -> void:
	_open_or_toast(HELP_SCENE, "操作说明界面制作中…")


func _on_menu_pressed() -> void:
	var tree := get_tree()
	if tree == null:
		return
	if tree.current_scene and tree.current_scene.scene_file_path == TUTORIAL_SCENE:
		RecordStore.mark_tutorial_completed()
	tree.paused = false
	tree.change_scene_to_file(MENU_SCENE)


func _on_back_pressed() -> void:
	# 对局内：关闭覆盖层并恢复游戏，对局进度保留。
	if overlay_mode:
		get_tree().paused = false
		var layer := get_parent()
		if layer:
			layer.queue_free()
		else:
			queue_free()
		return
	get_tree().change_scene_to_file(MENU_SCENE)


func _open_or_toast(path: String, message: String) -> void:
	if ResourceLoader.exists(path):
		get_tree().change_scene_to_file(path)
		return
	_show_toast(message)


func _show_toast(message: String) -> void:
	if toast == null:
		return
	toast.text = message
	toast.show()
	_toast_left = 1.8

extends Control
## 音效设置：主音量/背景音乐/游戏音效滑条与静音开关；只有「恢复默认」「返回」是按钮。

const AppSettings := preload("res://scripts/data/app_settings.gd")
const UiFocus := preload("res://scripts/ui/ui_focus.gd")
const SETTINGS_SCENE := "res://scenes/ui/settings.tscn"

@export var master_slider: HSlider
@export var music_slider: HSlider
@export var sfx_slider: HSlider
@export var master_value: Label
@export var music_value: Label
@export var sfx_value: Label
@export var mute_button: BaseButton
@export var reset_button: BaseButton
@export var back_button: BaseButton

var _settings: Dictionary


func _ready() -> void:
	_settings = AppSettings.load_data()
	if master_slider:
		master_slider.set_value_no_signal(int(_settings["master"]))
		master_slider.value_changed.connect(_on_slider_changed.bind("master", master_value))
	if music_slider:
		music_slider.set_value_no_signal(int(_settings["music"]))
		music_slider.value_changed.connect(_on_slider_changed.bind("music", music_value))
	if sfx_slider:
		sfx_slider.set_value_no_signal(int(_settings["sfx"]))
		sfx_slider.value_changed.connect(_on_slider_changed.bind("sfx", sfx_value))
	if mute_button:
		mute_button.set_pressed_no_signal(bool(_settings["muted"]))
		mute_button.toggled.connect(_on_mute_toggled)
	if reset_button:
		reset_button.pressed.connect(_on_reset_pressed)
	if back_button:
		back_button.pressed.connect(_on_back_pressed)
	_update_labels()
	AppSettings.apply_audio(_settings)
	UiFocus.setup([master_slider, music_slider, sfx_slider, mute_button, reset_button, back_button], master_slider)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		_on_back_pressed()


func _on_slider_changed(value: float, key: String, label: Label) -> void:
	_settings[key] = int(value)
	if label:
		label.text = "%d%%" % int(value)
	AppSettings.apply_audio(_settings)
	AppSettings.save_data(_settings)


func _on_mute_toggled(pressed: bool) -> void:
	_settings["muted"] = pressed
	AppSettings.apply_audio(_settings)
	AppSettings.save_data(_settings)


func _on_reset_pressed() -> void:
	var defaults := AppSettings.defaults()
	for key in ["master", "music", "sfx", "muted"]:
		_settings[key] = defaults[key]
	if master_slider:
		master_slider.set_value_no_signal(int(_settings["master"]))
	if music_slider:
		music_slider.set_value_no_signal(int(_settings["music"]))
	if sfx_slider:
		sfx_slider.set_value_no_signal(int(_settings["sfx"]))
	if mute_button:
		mute_button.set_pressed_no_signal(bool(_settings["muted"]))
	_update_labels()
	AppSettings.apply_audio(_settings)
	AppSettings.save_data(_settings)


func _on_back_pressed() -> void:
	get_tree().change_scene_to_file(SETTINGS_SCENE)


func _update_labels() -> void:
	if master_value:
		master_value.text = "%d%%" % int(_settings["master"])
	if music_value:
		music_value.text = "%d%%" % int(_settings["music"])
	if sfx_value:
		sfx_value.text = "%d%%" % int(_settings["sfx"])

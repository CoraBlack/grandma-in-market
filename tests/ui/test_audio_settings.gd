extends SceneTree
## 音效设置界面测试：滑条/百分比/静音/恢复默认与总线音量。

const AUDIO := preload("res://scenes/ui/audio_settings.tscn")
const AppSettings := preload("res://scripts/data/app_settings.gd")

var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func run() -> void:
	var scene: Control = AUDIO.instantiate()
	root.add_child(scene)
	var title: Label = scene.get_node_or_null("Panel/Title")
	check(title != null and title.text == "音效设置", "Shows the audio settings title")
	var master: HSlider = scene.get_node_or_null("Panel/Content/VBox/Rows/MasterRow/MasterSlider")
	var music: HSlider = scene.get_node_or_null("Panel/Content/VBox/Rows/MusicRow/MusicSlider")
	var sfx: HSlider = scene.get_node_or_null("Panel/Content/VBox/Rows/SfxRow/SfxSlider")
	check(master != null and music != null and sfx != null, "Three volume sliders exist")
	check(master.max_value == 100.0 and master.step == 1.0, "Sliders run 0..100 in whole steps")
	var master_value: Label = scene.get_node_or_null("Panel/Content/VBox/Rows/MasterRow/MasterValue")
	check(master_value != null and master_value.text == "%d%%" % int(master.value),
		"Percent label follows the slider")
	var mute: BaseButton = scene.get_node_or_null("Panel/Content/VBox/Rows/MuteRow/MuteToggle")
	check(mute is TextureButton and mute.toggle_mode, "Mute is a texture toggle")
	var reset: BaseButton = scene.get_node_or_null("Panel/Content/VBox/Bottom/ResetButton")
	var back: BaseButton = scene.get_node_or_null("Panel/Content/VBox/Bottom/BackButton")
	check(reset is TextureButton and back is TextureButton, "Reset and back use texture buttons")
	# 拖动主音量：百分比文字与 Master 总线一起变。
	master.value = 50
	check(master_value.text == "50%", "Changing the slider updates its percent label")
	var master_bus := AudioServer.get_bus_index("Master")
	check(master_bus >= 0 and absf(AudioServer.get_bus_volume_db(master_bus) - linear_to_db(0.5)) < 0.01,
		"Master bus volume follows the slider")
	# 静音开关直接控制 Master 总线静音。
	mute.button_pressed = true
	check(AudioServer.is_bus_mute(master_bus), "Mute toggles the master bus mute")
	mute.button_pressed = false
	check(not AudioServer.is_bus_mute(master_bus), "Unmute restores the master bus")
	# 恢复默认回到 78/55/92 且取消静音。
	reset.pressed.emit()
	check(int(master.value) == AppSettings.DEFAULT_MASTER and int(music.value) == AppSettings.DEFAULT_MUSIC
		and int(sfx.value) == AppSettings.DEFAULT_SFX, "Reset restores the default volumes")
	check(master_value.text == "%d%%" % AppSettings.DEFAULT_MASTER, "Reset refreshes the percent label")
	check(not AudioServer.is_bus_mute(master_bus), "Reset clears the mute")
	var consts: Dictionary = scene.get_script().get_script_constant_map()
	check(str(consts.get("SETTINGS_SCENE", "")) == "res://scenes/ui/settings.tscn", "Back returns to the settings screen")
	scene.free()
	if failures == 0:
		print("audio_settings: sliders, mute, reset and back passed")
	quit(1 if failures else 0)

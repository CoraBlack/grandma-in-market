extends SceneTree
## 显示设置存取测试：默认值、分辨率档位、越界收敛与存档往返。

const AppSettings := preload("res://scripts/data/app_settings.gd")
const TEST_PATH := "res://tests/.tmp_settings_test.cfg"

var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func clear() -> void:
	var dir := DirAccess.open("res://tests")
	if dir and dir.file_exists(".tmp_settings_test.cfg"):
		dir.remove(".tmp_settings_test.cfg")


func run() -> void:
	var data := AppSettings.defaults()
	check(not bool(data.get("fullscreen")) and int(data.get("preset_index")) == AppSettings.DEFAULT_PRESET,
		"Defaults are windowed at the default preset")
	check(AppSettings.size_for(data) == Vector2i(1920, 1080), "Default preset is 1920x1080")
	check(AppSettings.PRESETS.size() == 4, "Four resolution presets are available")
	check(AppSettings.size_for({"preset_index": 99}) == Vector2i(2560, 1440),
		"Out-of-range presets clamp to the last preset")
	check(AppSettings.size_for({"preset_index": -5}) == Vector2i(1280, 720),
		"Negative presets clamp to the first preset")
	check(int(data.get("master")) == AppSettings.DEFAULT_MASTER
		and int(data.get("music")) == AppSettings.DEFAULT_MUSIC
		and int(data.get("sfx")) == AppSettings.DEFAULT_SFX
		and not bool(data.get("muted")), "Audio defaults are 78/55/92 and unmuted")
	# 音量/静音直接作用到 Master/BGM/SFX 总线。
	var master_bus := AudioServer.get_bus_index("Master")
	AppSettings.apply_audio({"master": 50, "music": 25, "sfx": 100, "muted": false})
	check(absf(AudioServer.get_bus_volume_db(master_bus) - linear_to_db(0.5)) < 0.01,
		"Master volume applies in dB")
	var music_bus := AudioServer.get_bus_index("BGM")
	check(absf(AudioServer.get_bus_volume_db(music_bus) - linear_to_db(0.25)) < 0.01,
		"Music volume applies to BGM")
	AppSettings.apply_audio({"master": 50, "music": 25, "sfx": 100, "muted": true})
	check(AudioServer.is_bus_mute(master_bus), "Muted settings mute the master bus")
	AppSettings.apply_audio(AppSettings.defaults())
	clear()
	var probe := FileAccess.open(TEST_PATH, FileAccess.WRITE)
	if probe == null:
		print("app_settings: write access unavailable here; save round-trip skipped")
	else:
		probe.close()
		AppSettings.save_data({"fullscreen": true, "preset_index": 0}, TEST_PATH)
		var loaded := AppSettings.load_data(TEST_PATH)
		check(bool(loaded.get("fullscreen")) and int(loaded.get("preset_index")) == 0, "Settings round-trip")
		check(AppSettings.size_for(loaded) == Vector2i(1280, 720), "Loaded preset maps to its size")
		clear()
	if failures == 0:
		print("app_settings: defaults, presets and clamping passed")
	quit(1 if failures else 0)

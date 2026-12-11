extends RefCounted
## 显示设置（窗口模式/分辨率）与音效设置的读写、应用。

const SAVE_PATH := "user://settings.cfg"
const SECTION := "display"
const AUDIO_SECTION := "audio"
const PRESETS: Array[Vector2i] = [
	Vector2i(1280, 720),
	Vector2i(1600, 900),
	Vector2i(1920, 1080),
	Vector2i(2560, 1440),
]
const DEFAULT_PRESET := 2
const DEFAULT_MASTER := 78
const DEFAULT_MUSIC := 55
const DEFAULT_SFX := 92


static func defaults() -> Dictionary:
	return {
		"fullscreen": false,
		"preset_index": DEFAULT_PRESET,
		"master": DEFAULT_MASTER,
		"music": DEFAULT_MUSIC,
		"sfx": DEFAULT_SFX,
		"muted": false,
	}


static func load_data(path := SAVE_PATH) -> Dictionary:
	var data := defaults()
	var config := ConfigFile.new()
	if config.load(path) != OK:
		return data
	data["fullscreen"] = bool(config.get_value(SECTION, "fullscreen", data["fullscreen"]))
	data["preset_index"] = clampi(int(config.get_value(SECTION, "preset_index", data["preset_index"])), 0, PRESETS.size() - 1)
	data["master"] = clampi(int(config.get_value(AUDIO_SECTION, "master", data["master"])), 0, 100)
	data["music"] = clampi(int(config.get_value(AUDIO_SECTION, "music", data["music"])), 0, 100)
	data["sfx"] = clampi(int(config.get_value(AUDIO_SECTION, "sfx", data["sfx"])), 0, 100)
	data["muted"] = bool(config.get_value(AUDIO_SECTION, "muted", data["muted"]))
	return data


static func save_data(data: Dictionary, path := SAVE_PATH) -> void:
	var config := ConfigFile.new()
	config.set_value(SECTION, "fullscreen", bool(data.get("fullscreen", false)))
	config.set_value(SECTION, "preset_index", int(data.get("preset_index", DEFAULT_PRESET)))
	config.set_value(AUDIO_SECTION, "master", int(data.get("master", DEFAULT_MASTER)))
	config.set_value(AUDIO_SECTION, "music", int(data.get("music", DEFAULT_MUSIC)))
	config.set_value(AUDIO_SECTION, "sfx", int(data.get("sfx", DEFAULT_SFX)))
	config.set_value(AUDIO_SECTION, "muted", bool(data.get("muted", false)))
	config.save(path)


static func size_for(data: Dictionary) -> Vector2i:
	var index := clampi(int(data.get("preset_index", DEFAULT_PRESET)), 0, PRESETS.size() - 1)
	return PRESETS[index]


## 立即应用窗口模式与分辨率。
static func apply(data: Dictionary) -> void:
	if DisplayServer.get_name() == "headless":
		return
	if bool(data.get("fullscreen", false)):
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		return
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	var size := size_for(data)
	DisplayServer.window_set_size(size)
	var screen := DisplayServer.screen_get_size()
	# 窗口居中：像素坐标为整数，半像素直接舍去。
	@warning_ignore("integer_division")
	DisplayServer.window_set_position((screen - size) / 2)


## 把主音量/背景音乐/游戏音效与静音应用到对应总线。
static func apply_audio(data: Dictionary) -> void:
	_apply_bus("Master", int(data.get("master", DEFAULT_MASTER)))
	_apply_bus("BGM", int(data.get("music", DEFAULT_MUSIC)))
	_apply_bus("SFX", int(data.get("sfx", DEFAULT_SFX)))
	var master := AudioServer.get_bus_index("Master")
	if master >= 0:
		AudioServer.set_bus_mute(master, bool(data.get("muted", false)))


static func _apply_bus(bus_name: String, percent: int) -> void:
	var index := AudioServer.get_bus_index(bus_name)
	if index < 0:
		return
	var linear := maxf(float(clampi(percent, 0, 100)) / 100.0, 0.0001)
	AudioServer.set_bus_volume_db(index, linear_to_db(linear))

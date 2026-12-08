extends RefCounted
## 显示设置（窗口模式/分辨率）的读写与应用。

const SAVE_PATH := "user://settings.cfg"
const SECTION := "display"
const PRESETS: Array[Vector2i] = [
	Vector2i(1280, 720),
	Vector2i(1600, 900),
	Vector2i(1920, 1080),
	Vector2i(2560, 1440),
]
const DEFAULT_PRESET := 2


static func defaults() -> Dictionary:
	return {"fullscreen": false, "preset_index": DEFAULT_PRESET}


static func load_data(path := SAVE_PATH) -> Dictionary:
	var data := defaults()
	var config := ConfigFile.new()
	if config.load(path) != OK:
		return data
	data["fullscreen"] = bool(config.get_value(SECTION, "fullscreen", data["fullscreen"]))
	data["preset_index"] = clampi(int(config.get_value(SECTION, "preset_index", data["preset_index"])), 0, PRESETS.size() - 1)
	return data


static func save_data(data: Dictionary, path := SAVE_PATH) -> void:
	var config := ConfigFile.new()
	config.set_value(SECTION, "fullscreen", bool(data.get("fullscreen", false)))
	config.set_value(SECTION, "preset_index", int(data.get("preset_index", DEFAULT_PRESET)))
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
	DisplayServer.window_set_position((screen - size) / 2)

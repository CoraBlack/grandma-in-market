extends Node
## 启动时把存档里的音效设置应用到总线，保证音量/静音跨场景生效。

const AppSettings := preload("res://scripts/data/app_settings.gd")


func _ready() -> void:
	AppSettings.apply_audio(AppSettings.load_data())

extends Node
## 跨场景应用音量设置，并在主菜单、设置页和联机大厅之间连续播放音乐。

const AppSettings := preload("res://scripts/data/app_settings.gd")
const MENU_TRACK := preload("res://asserts/audio/bgm/bgm_menu.mp3")
const MENU_SCENES := [
	"res://scenes/ui/main_menu.tscn",
	"res://scenes/ui/settings.tscn",
	"res://scenes/ui/audio_settings.tscn",
	"res://scenes/ui/controls_help.tscn",
	"res://scenes/ui/lan_lobby.tscn",
]

var menu_music: AudioStreamPlayer


func _ready() -> void:
	AppSettings.apply_audio(AppSettings.load_data())
	menu_music = AudioStreamPlayer.new()
	menu_music.name = "MenuMusic"
	menu_music.stream = MENU_TRACK
	menu_music.bus = &"BGM"
	add_child(menu_music)
	get_tree().scene_changed.connect(_sync_menu_music)


func _sync_menu_music() -> void:
	var screen := get_tree().current_scene
	if screen and screen.scene_file_path in MENU_SCENES:
		if not menu_music.playing:
			menu_music.play()
	elif menu_music.playing:
		menu_music.stop()

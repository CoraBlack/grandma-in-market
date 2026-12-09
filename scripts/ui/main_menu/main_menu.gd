extends Control
## 主菜单（开始界面）：窗口缩放交给项目拉伸设置（viewport + keep）等比缩放留边，画面不变形。

## 开始抢购后先进加载界面，由它预加载并进入对局；换正式对局场景时只改 loading.gd 的 NEXT_SCENE。
const LOADING_SCENE := "res://scenes/ui/loading.tscn"
## 设置界面（键位/声音）。做好后放到这个路径，按钮会自动跳转。
const SETTINGS_SCENE := "res://scenes/ui/settings.tscn"

## 三个按钮由场景注入，便于美术/策划在编辑器里调整布局而不改代码。
@export var start_button: BaseButton
@export var settings_button: BaseButton
@export var quit_button: BaseButton
@export var menu_music: AudioStreamPlayer


func _ready() -> void:
	if start_button:
		start_button.pressed.connect(_on_start_pressed)
	if settings_button:
		settings_button.pressed.connect(_on_settings_pressed)
	if quit_button:
		quit_button.pressed.connect(_on_quit_pressed)
	if menu_music and menu_music.stream and not menu_music.playing:
		menu_music.play()


func _on_start_pressed() -> void:
	get_tree().change_scene_to_file(LOADING_SCENE)


## 设置界面（键位/声音）还没实装：做好 settings.tscn 后这里会自动跳转，暂未实装时只给提示。
func _on_settings_pressed() -> void:
	if ResourceLoader.exists(SETTINGS_SCENE):
		get_tree().change_scene_to_file(SETTINGS_SCENE)
	else:
		push_warning("设置界面尚未实装：%s" % SETTINGS_SCENE)


func _on_quit_pressed() -> void:
	get_tree().quit()

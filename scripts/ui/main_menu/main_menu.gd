extends Control
## 主菜单（开始界面）：窗口缩放交给项目拉伸设置（viewport + keep）等比缩放留边，画面不变形。

const LOADING_SCENE := "res://scenes/ui/loading.tscn"
const SETTINGS_SCENE := "res://scenes/ui/settings.tscn"
const TUTORIAL_SCENE := "res://scenes/levels/tutorial_level.tscn"
const MARKET_SCENE := "res://scenes/levels/market_demo.tscn"
const NPC_MARKET_SCENE := "res://scenes/levels/npc_market.tscn"
const NpcMarket := preload("res://scripts/levels/npc_market.gd")
const LoadingScreen := preload("res://scripts/ui/loading/loading.gd")
const RecordStore := preload("res://scripts/data/records.gd")
const UiFocus := preload("res://scripts/ui/ui_focus.gd")
const LanSessionScript := preload("res://scripts/network/lan_session.gd")

const CREDITS_TITLE := "制作成员"
const CREDITS_BODY := "《老奶抢超市》制作团队\n\n策划：E3、呱呱呱\n程序：Cora、Signal^\n美术：Lux\n音效：E3"
const ASSET_CREDITS_TITLE := "开源素材致谢（Credits）"
const ASSET_CREDITS_BODY := (
	"本作品的背景音乐与音效素材采用 CC0 1.0 / Public Domain（公有领域）公开素材，来源为 OpenGameArt.org 和 Wikimedia Commons。\n\n"
	+ "感谢 Kenney、WhataboutGeek、gerardogc2378、frances、rockseller、frosty ham、kikchitov 及相关社区创作者的无偿分享。\n\n"
	+ "游戏内嵌中文字体为思源黑体（Source Han Sans SC，SIL OFL 1.1）。"
)
const GROUP_TITLE := "游戏开发群"
const GROUP_BODY := "欢迎加入《老奶抢超市》玩家与开发交流群！\n\n用 QQ 扫码加入群聊。"

## 首次启动（未完成新手教程时）是否自动跳转至教学关。
@export var auto_redirect_tutorial := true

## 按钮与节点由场景注入，便于美术/策划在编辑器里调整布局而不改代码。
@export var start_button: BaseButton
@export var tutorial_button: BaseButton
@export var settings_button: BaseButton
@export var quit_button: BaseButton
@export var credits_button: BaseButton
@export var asset_credits_button: BaseButton
@export var group_button: BaseButton
@export var info_popup: Control
@export var info_panel: Control
@export var info_title: Label
@export var info_details: Container
@export var info_body: Label
@export var group_card: Control
@export var mode_options: Container
@export var solo_button: BaseButton
@export var spectator_button: TextureButton
@export var multiplayer_button: BaseButton
@export var multiplayer_label: Label
@export var info_close_button: BaseButton
@export var info_close_label: Label
@export var menu_music: AudioStreamPlayer

var _menu_controls: Array[Control]
var _focus_before_popup: Control


func _ready() -> void:
	if _should_auto_start_tutorial():
		_enter_via_loading.call_deferred(TUTORIAL_SCENE)
		return
	if start_button:
		start_button.pressed.connect(_on_start_pressed)
	if tutorial_button:
		tutorial_button.pressed.connect(_on_tutorial_pressed)
	if solo_button:
		solo_button.pressed.connect(_on_solo_pressed)
	spectator_button.pressed.connect(_on_spectator_pressed)
	if multiplayer_button:
		var reason := LanSessionScript.multiplayer_unavailable_reason()
		multiplayer_button.disabled = not reason.is_empty()
		if multiplayer_button.disabled and multiplayer_label:
			multiplayer_label.text = "局域网联机（%s）" % reason
			multiplayer_label.add_theme_color_override("font_color", Color(0.62, 0.68, 0.76))
		multiplayer_button.pressed.connect(_on_multiplayer_pressed)
	if settings_button:
		settings_button.pressed.connect(_on_settings_pressed)
	if quit_button:
		quit_button.pressed.connect(_on_quit_pressed)
	if credits_button:
		credits_button.pressed.connect(_on_credits_pressed)
	if asset_credits_button:
		asset_credits_button.pressed.connect(_on_asset_credits_pressed)
	if group_button:
		group_button.pressed.connect(_on_group_pressed)
	if info_close_button:
		info_close_button.pressed.connect(close_info_popup)
	if info_popup:
		info_popup.hide()
	_menu_controls = [start_button, tutorial_button, settings_button, quit_button, credits_button, asset_credits_button, group_button]
	UiFocus.setup(_menu_controls, start_button)
	UiFocus.setup([solo_button, spectator_button, info_close_button])
	UiFocus.link(solo_button, SIDE_BOTTOM, spectator_button)
	UiFocus.link(spectator_button, SIDE_TOP, solo_button)
	if multiplayer_button and not multiplayer_button.disabled:
		UiFocus.setup([multiplayer_button])
		UiFocus.link(spectator_button, SIDE_BOTTOM, multiplayer_button)
		UiFocus.link(multiplayer_button, SIDE_TOP, spectator_button)
		UiFocus.link(multiplayer_button, SIDE_BOTTOM, info_close_button)
	else:
		UiFocus.link(spectator_button, SIDE_BOTTOM, info_close_button)
	UiFocus.link(start_button, SIDE_TOP, settings_button)
	UiFocus.link(start_button, SIDE_RIGHT, settings_button)
	UiFocus.link(tutorial_button, SIDE_RIGHT, settings_button)
	UiFocus.link(quit_button, SIDE_RIGHT, credits_button)
	UiFocus.link(settings_button, SIDE_LEFT, start_button)
	UiFocus.link(settings_button, SIDE_BOTTOM, group_button)
	UiFocus.link(group_button, SIDE_TOP, settings_button)
	UiFocus.link(credits_button, SIDE_LEFT, quit_button)
	UiFocus.link(credits_button, SIDE_RIGHT, asset_credits_button)
	UiFocus.link(asset_credits_button, SIDE_LEFT, credits_button)
	UiFocus.link(asset_credits_button, SIDE_RIGHT, group_button)
	UiFocus.link(group_button, SIDE_LEFT, asset_credits_button)
	if menu_music and menu_music.stream and not menu_music.playing:
		menu_music.play()


func _should_auto_start_tutorial() -> bool:
	if not auto_redirect_tutorial:
		return false
	var tree := get_tree()
	if tree == null or tree.current_scene != self:
		return false
	return not RecordStore.is_tutorial_completed()


func _enter_via_loading(target_scene: String) -> void:
	LoadingScreen.open_scene(get_tree(), target_scene)


func _on_start_pressed() -> void:
	info_title.text = "选择模式"
	info_details.hide()
	mode_options.show()
	info_close_label.text = "返回"
	var previous_button := multiplayer_button if multiplayer_button and not multiplayer_button.disabled else spectator_button
	UiFocus.link(info_close_button, SIDE_TOP, previous_button)
	_open_info_popup(solo_button, 365.0)


func _on_solo_pressed() -> void:
	_enter_via_loading(MARKET_SCENE)


func _on_multiplayer_pressed() -> void:
	if LanSessionScript.multiplayer_unavailable_reason().is_empty():
		get_tree().change_scene_to_file(LanSessionScript.LOBBY_SCENE)


func _on_spectator_pressed() -> void:
	var scene := load(NPC_MARKET_SCENE) as PackedScene
	var round := scene.instantiate() as NpcMarket
	round.select_before_round = true
	if get_tree().change_scene_to_node(round) != OK:
		round.free()


func _on_tutorial_pressed() -> void:
	_enter_via_loading(TUTORIAL_SCENE)


func _on_settings_pressed() -> void:
	if ResourceLoader.exists(SETTINGS_SCENE):
		get_tree().change_scene_to_file(SETTINGS_SCENE)
	else:
		push_warning("设置界面尚未实装：%s" % SETTINGS_SCENE)


func _on_credits_pressed() -> void:
	show_info_popup(CREDITS_TITLE, CREDITS_BODY)


func _on_asset_credits_pressed() -> void:
	show_info_popup(ASSET_CREDITS_TITLE, ASSET_CREDITS_BODY, false, 365.0)


func _on_group_pressed() -> void:
	show_info_popup(GROUP_TITLE, GROUP_BODY, true, 310.0)


func show_info_popup(title_text: String, body_text: String, show_group_card := false, half_height := 280.0) -> void:
	if info_title:
		info_title.text = title_text
	if info_body:
		info_body.text = body_text
	if group_card:
		group_card.visible = show_group_card
	info_details.show()
	mode_options.hide()
	info_close_label.text = "关闭"
	_open_info_popup(info_close_button, half_height)


func _open_info_popup(initial_focus: BaseButton, half_height: float) -> void:
	if info_panel:
		info_panel.offset_top = -half_height
		info_panel.offset_bottom = half_height
	if info_popup:
		if not info_popup.visible:
			_focus_before_popup = get_viewport().gui_get_focus_owner()
			if initial_focus == solo_button:
				_focus_before_popup = start_button
			for control in _menu_controls:
				if control:
					control.focus_mode = Control.FOCUS_NONE
		info_popup.show()
		if initial_focus:
			initial_focus.grab_focus()


func close_info_popup() -> void:
	if not info_popup or not info_popup.visible:
		return
	info_popup.hide()
	for control in _menu_controls:
		if control:
			control.focus_mode = Control.FOCUS_ALL
	var restore := _focus_before_popup if _focus_before_popup in _menu_controls else start_button
	if restore:
		restore.grab_focus()
	_focus_before_popup = null


func _unhandled_input(event: InputEvent) -> void:
	if info_popup and info_popup.visible and (event.is_action_pressed(&"ui_cancel") or event.is_action_pressed(&"pause_menu")):
		get_viewport().set_input_as_handled()
		close_info_popup()


func _on_quit_pressed() -> void:
	get_tree().quit()

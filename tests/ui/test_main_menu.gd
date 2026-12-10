extends "res://tests/gameplay_test.gd"
## 主菜单结构测试：项目拉伸保持等比留边、菜单在容器里、按钮尺寸与节点路径正确。

const MENU := preload("res://scenes/ui/main_menu.tscn")

var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func run() -> void:
	check(ProjectSettings.get_setting("display/window/stretch/aspect") == "keep",
		"Keep the window stretch aspect so resizing never distorts the picture")
	check(ProjectSettings.get_setting("display/window/stretch/mode") == "viewport",
		"Keep the 1920x1080 viewport stretch mode")
	check(ProjectSettings.get_setting("application/run/main_scene") == "res://scenes/ui/main_menu.tscn",
		"Main scene starts at the main menu")
	var menu: Control = MENU.instantiate()
	root.add_child(menu)
	check(is_equal_approx(menu.anchor_right, 1.0) and is_equal_approx(menu.anchor_bottom, 1.0),
		"Root fills the viewport")
	var background: TextureRect = menu.get_node_or_null("Background")
	check(background != null and background.anchor_right == 1.0 and background.anchor_bottom == 1.0,
		"Background fills the design viewport")
	var box: BoxContainer = menu.get_node_or_null("Content/BoxContainer")
	check(box != null and box is HBoxContainer, "Content is a Control > BoxContainer row")
	var column: VBoxContainer = menu.get_node_or_null("Content/BoxContainer/MenuColumn")
	check(column != null, "MenuColumn is a VBoxContainer inside the BoxContainer")
	var buttons := {
		"StartButton": Vector2(620, 90),
		"TutorialButton": Vector2(620, 90),
		"MultiplayerButton": Vector2(620, 90),
		"QuitButton": Vector2(620, 90),
	}
	for button_name in buttons:
		var button: BaseButton = column.get_node_or_null(button_name) if column else null
		check(button != null and button.custom_minimum_size == buttons[button_name],
			"%s uses the container size instead of fixed offsets" % button_name)
		check(button is TextureButton, "%s is a TextureButton like the button kit" % button_name)
	var mp_btn: BaseButton = column.get_node_or_null("MultiplayerButton") if column else null
	check(mp_btn != null and mp_btn.disabled, "MultiplayerButton is disabled")
	var settings_btn: BaseButton = menu.get_node_or_null("TopRight/SettingsButton")
	check(settings_btn != null and settings_btn is TextureButton, "Settings icon button sits in top-right")
	var credits_btn: BaseButton = menu.get_node_or_null("BottomRight/CreditsButton")
	var group_btn: BaseButton = menu.get_node_or_null("BottomRight/GroupButton")
	check(credits_btn != null and group_btn != null, "Credits and group buttons sit in bottom-right")
	var popup: Control = menu.get_node_or_null("InfoPopup")
	check(popup != null and not popup.visible, "InfoPopup is hidden initially")
	if credits_btn and popup:
		credits_btn.pressed.emit()
		check(popup.visible and menu.info_title.text == "制作成员", "Credits button opens credits popup")
		menu.info_close_button.pressed.emit()
		check(not popup.visible, "Close button hides popup")
	if group_btn and popup:
		group_btn.pressed.emit()
		check(popup.visible and menu.info_title.text == "游戏开发群", "Group button opens group popup")
		menu.close_info_popup()
		check(not popup.visible, "close_info_popup hides popup")
	check(menu.get_node_or_null("Content/BoxContainer/MenuColumn/Version") != null,
		"Version sits in the menu column")
	check(menu.get_node_or_null("Shadows") != null, "Shadows ship with the menu")
	check(menu.get_node_or_null("Grandma") != null, "Grandma ships with the menu")
	var music: AudioStreamPlayer = menu.get("menu_music")
	var track := music.stream as AudioStreamMP3 if music else null
	check(music != null and track != null
		and track.resource_path == "res://asserts/audio/bgm/bgm_menu.mp3" and track.loop,
		"Main menu uses the looping bgm_menu track")
	check(music != null and music.bus == &"BGM" and music.autoplay and music.playing,
		"Main menu BGM plays automatically on the BGM bus")
	var consts: Dictionary = menu.get_script().get_script_constant_map()
	check(consts.get("LOADING_SCENE") == "res://scenes/ui/loading.tscn",
		"Start enters the loading screen before the game")
	check(ResourceLoader.exists("res://scenes/ui/loading.tscn"), "The loading scene exists")
	menu.free()
	if failures == 0:
		print("main_menu: keep-aspect stretch, container layout and button paths passed")
	await finish_suite(1 if failures else 0)

extends "res://tests/gameplay_test.gd"
## 主菜单结构测试：项目拉伸保持等比留边、菜单在容器里、按钮尺寸与节点路径正确。

const MENU := preload("res://scenes/ui/main_menu.tscn")
const Keyboard := preload("res://tests/keyboard_input.gd")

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
	var menu: Control = MENU.instantiate()
	menu.auto_redirect_tutorial = false
	change_scene_to_node(menu)
	await scene_changed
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
		"QuitButton": Vector2(620, 90),
	}
	for button_name in buttons:
		var button: BaseButton = column.get_node_or_null(button_name) if column else null
		check(button != null and button.custom_minimum_size == buttons[button_name],
			"%s uses the container size instead of fixed offsets" % button_name)
		check(button is TextureButton, "%s is a TextureButton like the button kit" % button_name)
	check(column.find_children("*", "BaseButton", true, false).size() == 3,
		"The main column offers only Start, Tutorial and Quit")
	check(menu.start_button.get_node("Text").text == "开始游玩", "Start opens play mode selection")
	var settings_btn: BaseButton = menu.get_node_or_null("TopRight/SettingsButton")
	check(settings_btn != null and settings_btn is TextureButton, "Settings icon button sits in top-right")
	var credits_btn: BaseButton = menu.get_node_or_null("BottomRight/CreditsButton")
	var asset_credits_btn: BaseButton = menu.get_node_or_null("BottomRight/AssetCreditsButton")
	var group_btn: BaseButton = menu.get_node_or_null("BottomRight/GroupButton")
	check(credits_btn != null and asset_credits_btn != null and group_btn != null,
		"Team credits, asset credits and group buttons sit in bottom-right")
	var card := menu.get_node("InfoPopup/Panel/Content/VBox/Details/CommunityCard") as NinePatchRect
	var qr := card.get_node("ScanArea/QRCode") as TextureRect
	var qr_region := qr.texture as AtlasTexture
	var number := card.get_node("GroupNumber") as Label
	check(not card.is_visible_in_tree() and card.texture.resource_path.ends_with("/ui_panel_card_9slice.png"),
		"The QR card uses the nine-slice frame and stays hidden on the main menu")
	check(qr_region != null and qr_region.atlas.get_size() == Vector2(1284, 2280)
		and qr_region.atlas.resource_path.ends_with("/community_group_qr.png")
		and qr_region.region.size == Vector2(964, 964) and qr.size == Vector2(272, 272),
		"Display the original QR image region at a square, readable size")
	check(number.text == "群号 1104658424", "The group card shows the correct number")
	var popup: Control = menu.get_node_or_null("InfoPopup")
	check(popup != null and not popup.visible, "InfoPopup is hidden initially")
	menu.start_button.pressed.emit()
	await process_frame
	await process_frame
	check(popup.visible and menu.info_title.text == "选择模式" and menu.mode_options.is_visible_in_tree()
		and not menu.info_details.is_visible_in_tree() and menu.info_close_label.text == "返回",
		"Start opens the shared popup with three mode choices and a Back button")
	check(menu.mode_options.get_child_count() == 3 and not menu.solo_button.disabled
		and "60 秒限时抢购" in menu.solo_button.get_node("Text").text,
		"Solo is available with its round duration shown")
	var spectator: BaseButton = menu.mode_options.get_node("SpectatorButton")
	var multiplayer: BaseButton = menu.mode_options.get_node("MultiplayerButton")
	var disable_lan := OS.get_cmdline_user_args().has("--no_mutiplayer")
	var multiplayer_text := "局域网联机（正在开发中）" if disable_lan else "局域网联机"
	check(not spectator.disabled and "观看 AI 自主抢购" in spectator.get_node("Text").text
		and multiplayer.disabled == disable_lan and menu.multiplayer_label.text == multiplayer_text,
		"LAN availability and caption follow the build flag")
	check(multiplayer.get_global_rect().end.y <= menu.info_close_button.get_global_rect().position.y,
		"All mode buttons fit above Back")
	for mode_button: BaseButton in menu.mode_options.get_children():
		var label := mode_button.get_node("Text") as Label
		check(label.get_line_count() == label.get_visible_line_count()
			and label.get_global_rect().end.y <= mode_button.get_global_rect().end.y - 16.0,
			"%s fits its text above the button texture's bottom bevel" % mode_button.name)
	Keyboard.send_key(KEY_ESCAPE, true)
	Keyboard.send_key(KEY_ESCAPE, false)
	check(not popup.visible and menu.start_button.has_focus(), "Escape closes mode selection and restores focus")
	if credits_btn and popup:
		credits_btn.pressed.emit()
		check(popup.visible and menu.info_title.text == "制作成员", "Credits button opens credits popup")
		check(not card.is_visible_in_tree(), "Credits do not display the group QR card")
		menu.info_close_button.pressed.emit()
		check(not popup.visible, "Close button hides popup")
	if asset_credits_btn and popup:
		asset_credits_btn.pressed.emit()
		await process_frame
		await process_frame
		check(popup.visible and menu.info_title.text == "开源素材致谢（Credits）",
			"Asset credits button opens the asset acknowledgements")
		var body: Label = menu.info_body
		for entry in ["CC0 1.0", "OpenGameArt.org", "Wikimedia Commons", "Kenney", "WhataboutGeek",
			"gerardogc2378", "frances", "rockseller", "frosty ham", "kikchitov", "Source Han Sans SC", "SIL OFL 1.1"]:
			check(entry in body.text, "Asset credits include %s" % entry)
		check(body.get_line_count() <= body.get_visible_line_count() and
			body.get_global_rect().end.y <= menu.info_close_button.get_global_rect().position.y,
			"The full acknowledgement fits above the close button")
		check(not card.is_visible_in_tree(), "Asset credits hide the group QR card")
		menu.info_close_button.pressed.emit()
	if group_btn and popup:
		group_btn.pressed.emit()
		await process_frame
		await process_frame
		check(popup.visible and menu.info_title.text == "游戏开发群" and card.is_visible_in_tree(),
			"Group button opens the popup with the QR card")
		check(card.get_global_rect().end.y <= menu.info_close_button.get_global_rect().position.y,
			"The QR card fits above the close button")
		menu.close_info_popup()
		check(not popup.visible and not card.is_visible_in_tree(), "Closing the popup hides the QR card")
	var version := str(ProjectSettings.get_setting("application/config/version", "")).strip_edges()
	var version_label := menu.get_node_or_null("Content/BoxContainer/MenuColumn/Version") as Label
	check(not version.is_empty() and version_label != null and version_label.text.begins_with("v%s · " % version),
		"The menu displays the version from Project Settings")
	check(menu.get_node_or_null("Shadows") != null, "Shadows ship with the menu")
	var grandma := menu.get_node("Grandma") as TextureRect
	check(grandma.offset_top == 356.0 and grandma.offset_bottom == 749.0, "Grandma uses the original main-menu placement")
	var music := root.get_node("AudioSettings/MenuMusic") as AudioStreamPlayer
	var track := music.stream as AudioStreamMP3 if music else null
	check(music != null and track != null
		and track.resource_path == "res://asserts/audio/bgm/bgm_menu.mp3" and track.loop,
		"Main menu uses the looping bgm_menu track")
	check(music != null and music.bus == &"BGM" and music.playing,
		"Main menu BGM plays automatically on the BGM bus")
	var consts: Dictionary = menu.get_script().get_script_constant_map()
	current_scene = menu
	menu.start_button.pressed.emit()
	menu.solo_button.pressed.emit()
	await process_frame
	await process_frame
	check(menu.solo_sizes.visible and not menu.mode_options.visible, "Solo opens the four- and eight-player choices")
	var four: Button = menu.solo_four_button
	var eight: Button = menu.solo_eight_button
	var four_heads := four.find_child("Portraits", true, false) as GridContainer
	var eight_heads := eight.find_child("Portraits", true, false) as GridContainer
	check(four_heads.get_child_count() == 4 and four_heads.columns == 4
		and eight_heads.get_child_count() == 8 and eight_heads.columns == 4,
		"Four-player has one row of four portraits and eight-player has two")
	var first_head := eight_heads.get_child(0) as TextureRect
	var second_row := eight_heads.get_child(4) as TextureRect
	check(first_head.size == Vector2(75, 56) and first_head.texture.get_size() == Vector2(15, 11)
		and second_row.position.y > first_head.position.y,
		"The eight-player portraits are larger and wrap into a second row")
	var button_center := four.get_global_rect().get_center().y
	check(is_equal_approx(button_center, eight.get_global_rect().get_center().y)
		and absf(button_center - menu.info_panel.get_global_rect().get_center().y) <= 12.0,
		"Both choices are vertically centered in the panel")
	menu.solo_eight_button.pressed.emit()
	await scene_changed
	check(not music.playing, "Menu BGM stops when leaving for a round")
	check(current_scene.scene_file_path == consts.get("LOADING_SCENE")
		and current_scene.next_scene == consts.get("MARKET_SCENE"),
		"Solo goes straight to the existing game through the loading screen")
	await scene_changed
	check(current_scene.scene_file_path == consts.get("MARKET_SCENE"),
		"Solo enters the market demo without another selection")
	var solo_menu := MENU.instantiate()
	solo_menu.auto_redirect_tutorial = false
	change_scene_to_node(solo_menu)
	await scene_changed
	solo_menu.start_button.pressed.emit()
	solo_menu.solo_button.pressed.emit()
	solo_menu.solo_four_button.pressed.emit()
	await scene_changed
	check(current_scene.scene_file_path == consts.get("LOADING_SCENE")
		and current_scene.next_scene == consts.get("FOUR_PLAYER_SCENE"), "Four-player solo uses the loading screen")
	await scene_changed
	check(current_scene.scene_file_path == consts.get("FOUR_PLAYER_SCENE") and current_scene.shoppers.size() == 4,
		"The four-player solo choice opens the compact market")
	var new_menu := MENU.instantiate()
	new_menu.auto_redirect_tutorial = false
	change_scene_to_node(new_menu)
	await scene_changed
	new_menu.start_button.pressed.emit()
	new_menu.multiplayer_button.pressed.emit()
	var lan := root.get_node("LanSession")
	if disable_lan:
		await process_frame
		check(current_scene == new_menu, "Disabled multiplayer cannot open the lobby")
		lan.host_room("Host", "7777")
		check(lan.state == lan.State.IDLE and lan.status.contains("正在开发中"),
			"The test build blocks creating a room directly")
		lan.join_room("Guest", "127.0.0.1", "7777")
		check(lan.state == lan.State.IDLE and lan.status.contains("正在开发中"),
			"The test build blocks joining a room directly")
	else:
		await scene_changed
		check(current_scene.scene_file_path == lan.LOBBY_SCENE, "LAN multiplayer opens the room form")
		check(music.playing, "Menu BGM continues on the LAN room form")
	music.stop()
	var final_scene := current_scene
	current_scene = null
	final_scene.free()
	if failures == 0:
		print("main_menu: keep-aspect stretch, container layout and button paths passed")
	await finish_suite(1 if failures else 0)

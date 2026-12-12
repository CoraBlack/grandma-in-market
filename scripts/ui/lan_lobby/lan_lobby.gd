extends Control

const MAIN_MENU := "res://scenes/ui/main_menu.tscn"
const UiFocus := preload("res://scripts/ui/ui_focus.gd")
const GamepadKeyboard := preload("res://scripts/ui/lan_lobby/gamepad_keyboard.gd")
@export var username: LineEdit
@export var ip: LineEdit
@export var port: LineEdit
@export var form: Control
@export var room: Control
@export var host_button: Button
@export var join_button: Button
@export var back_button: Button
@export var start_button: Button
@export var roster: ItemList
@export var avatar_picker: PopupMenu
@export var avatar_art: Dictionary[int, Texture2D]
@export var endpoint: Label
@export var room_title: Label
@export var status: Label
@export var gamepad_keyboard: GamepadKeyboard

var _last_state := -1
var avatar_textures: Dictionary[int, Texture2D] = {}


func _ready() -> void:
	back_button.pressed.connect(_back)
	if OS.has_feature("web"):
		form.hide()
		room.hide()
		status.text = "网页版无法进行局域网联机。请使用桌面版创建或加入房间。"
		UiFocus.setup([back_button], back_button)
		return
	username.text = LanSession.preferred_name
	ip.text = LanSession.target_ip
	port.text = LanSession.port_text
	host_button.pressed.connect(_host)
	join_button.pressed.connect(_join)
	start_button.pressed.connect(LanSession.start_round)
	ip.text_submitted.connect(func(_value: String) -> void: _join())
	for avatar in avatar_art:
		var head := _head_texture(avatar_art[avatar])
		avatar_textures[avatar] = head
		avatar_picker.add_icon_radio_check_item(head, "头像%d" % avatar, avatar)
	avatar_picker.id_pressed.connect(LanSession.choose_avatar)
	roster.gui_input.connect(_on_roster_input)
	LanSession.changed.connect(_refresh)
	UiFocus.setup([username, ip, port, host_button, join_button, start_button, back_button])
	UiFocus.link(host_button, SIDE_RIGHT, join_button)
	UiFocus.link(join_button, SIDE_LEFT, host_button)
	_refresh()


func _head_texture(art: Texture2D) -> ImageTexture:
	var head := art.get_image().get_region(Rect2i(27, 6, 45, 33))
	# 沿发梢和下巴裁掉右下角的披风及衣服，保留发髻和表情。
	head.fill_rect(Rect2i(39, 24, 6, 3), Color.TRANSPARENT)
	head.fill_rect(Rect2i(36, 27, 9, 3), Color.TRANSPARENT)
	head.fill_rect(Rect2i(15, 30, 30, 3), Color.TRANSPARENT)
	return ImageTexture.create_from_image(head)


func _display_avatar(peer_id: int) -> int:
	var avatar := LanSession.avatar_for(peer_id)
	return avatar if avatar_textures.has(avatar) else LanSession.Avatar.ANGRY


func _host() -> void:
	LanSession.target_ip = ip.text
	LanSession.host_room(username.text, port.text.strip_edges())


func _join() -> void:
	LanSession.join_room(username.text, ip.text, port.text.strip_edges())


func _back() -> void:
	if LanSession.state == LanSession.State.IDLE:
		get_tree().change_scene_to_file(MAIN_MENU)
	else:
		LanSession.leave_room()


func _input(event: InputEvent) -> void:
	if gamepad_keyboard.visible:
		if gamepad_keyboard.handle_shortcut(event):
			get_viewport().set_input_as_handled()
		return
	if LanSession.hosting and LanSession.state == LanSession.State.LOBBY and event.is_pressed() and not event.is_echo():
		if (event is InputEventKey and event.keycode == KEY_TAB) or (
			event is InputEventJoypadButton and event.button_index == JOY_BUTTON_RIGHT_SHOULDER):
			get_viewport().set_input_as_handled()
			LanSession.toggle_room_size()
			return
	if LanSession.state != LanSession.State.IDLE or not form.is_visible_in_tree() or (
		not event is InputEventJoypadButton or not event.is_action_pressed(&"ui_accept")):
		return
	var field := get_viewport().gui_get_focus_owner()
	if field == username:
		gamepad_keyboard.open(username, "用户名", GamepadKeyboard.Layout.NAME)
	elif field == ip:
		gamepad_keyboard.open(ip, "房主 IP", GamepadKeyboard.Layout.ADDRESS)
	elif field == port:
		gamepad_keyboard.open(port, "UDP 端口", GamepadKeyboard.Layout.PORT)
	else:
		return
	get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		if avatar_picker.visible:
			avatar_picker.hide()
		else:
			_back()


func _on_roster_input(event: InputEvent) -> void:
	if LanSession.state != LanSession.State.LOBBY or not event is InputEventMouse:
		return
	var row := roster.get_item_at_position(event.position, true)
	var own_avatar: bool = (row >= 0 and roster.get_item_metadata(row) == LanSession.local_id()
		and _avatar_rect(row).has_point(event.position))
	if event is InputEventMouseMotion:
		roster.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if own_avatar else Control.CURSOR_ARROW
	elif own_avatar and event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var icon_rect := _avatar_rect(row)
		var anchor := Vector2(icon_rect.position.x, icon_rect.end.y)
		var popup_position := Vector2i(roster.get_screen_transform() * anchor)
		var selected := _display_avatar(LanSession.local_id())
		for index in avatar_picker.item_count:
			avatar_picker.set_item_checked(index, avatar_picker.get_item_id(index) == selected)
		avatar_picker.popup(Rect2i(popup_position, avatar_picker.min_size))
		roster.accept_event()


func _avatar_rect(index: int) -> Rect2:
	var row := roster.get_item_rect(index)
	var icon_size := Vector2(roster.fixed_icon_size)
	var scroll := Vector2(roster.get_h_scroll_bar().value, roster.get_v_scroll_bar().value)
	var top := floorf((row.size.y - icon_size.y) * 0.5)
	return Rect2(row.position - scroll + Vector2(0, top), icon_size)


func _refresh() -> void:
	var state := LanSession.state
	var in_room := state >= LanSession.State.LOBBY
	var available := state == LanSession.State.IDLE
	form.visible = not in_room
	if not available and gamepad_keyboard.visible:
		gamepad_keyboard.close(false)
	room.visible = in_room
	username.editable = available
	ip.editable = available
	port.editable = available
	host_button.disabled = not available
	join_button.disabled = not available
	back_button.text = "取消连接" if state == LanSession.State.CONNECTING else ("离开房间" if in_room else "返回")
	start_button.visible = LanSession.hosting
	start_button.disabled = not LanSession.can_start()
	status.text = LanSession.status
	if state != LanSession.State.LOBBY:
		avatar_picker.hide()
	if in_room:
		endpoint.text = "在 %d 端口上已开放" % LanSession.room_port
		var mode := "四人模式" if LanSession.room_capacity == LanSession.SMALL_ROOM_PLAYERS else "八人模式"
		room_title.text = "%s　%d / %d" % [mode, LanSession.members.size(), LanSession.room_capacity]
		if LanSession.hosting:
			room_title.text += "　Tab / RB 切换"
		roster.clear()
		for id in LanSession.members:
			var name_text := LanSession.members[id]
			if id == LanSession.HOST_ID:
				name_text += "（房主）"
			if id == LanSession.local_id():
				name_text += "（你）"
			var row := roster.add_item(name_text, avatar_textures[_display_avatar(id)], false)
			roster.set_item_metadata(row, id)
			if id == LanSession.local_id():
				roster.set_item_tooltip(row, "点击头像更换")
		if status.text.is_empty():
			status.text = "至少 2 位玩家即可开始。" if LanSession.hosting else "等待房主开始。"
	if _last_state != state or (start_button.disabled and start_button.has_focus()):
		_last_state = state
		var focus: Control = username if available else back_button
		if in_room and not start_button.disabled:
			focus = start_button
		focus.grab_focus()

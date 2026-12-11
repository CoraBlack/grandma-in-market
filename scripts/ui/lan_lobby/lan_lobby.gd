extends Control

const MAIN_MENU := "res://scenes/ui/main_menu.tscn"
const UiFocus := preload("res://scripts/ui/ui_focus.gd")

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
@export var endpoint: Label
@export var room_title: Label
@export var status: Label

var _last_state := -1
var _addresses := ""


func _ready() -> void:
	username.text = LanSession.preferred_name
	ip.text = LanSession.target_ip
	port.text = LanSession.port_text
	host_button.pressed.connect(_host)
	join_button.pressed.connect(_join)
	start_button.pressed.connect(LanSession.start_round)
	back_button.pressed.connect(_back)
	ip.text_submitted.connect(func(_value: String) -> void: _join())
	LanSession.changed.connect(_refresh)
	UiFocus.setup([username, ip, port, host_button, join_button, start_button, back_button])
	_refresh()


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


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		_back()


func _refresh() -> void:
	var state := LanSession.state
	var in_room := state >= LanSession.State.LOBBY
	var available := state == LanSession.State.IDLE
	form.visible = not in_room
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
	if in_room:
		if LanSession.hosting and _addresses.is_empty():
			_addresses = " / ".join(LanSession.local_addresses())
		var address := _addresses if LanSession.hosting else LanSession.target_ip
		endpoint.text = "IP  %s\nUDP 端口  %d" % [address if not address.is_empty() else "请查看本机网络设置", LanSession.room_port]
		room_title.text = "房间玩家  %d / %d" % [LanSession.members.size(), LanSession.MAX_PLAYERS]
		roster.clear()
		for id in LanSession.members:
			var name_text := LanSession.members[id]
			if id == LanSession.HOST_ID:
				name_text += "（房主）"
			if id == LanSession.local_id():
				name_text += "（你）"
			roster.add_item(name_text, null, false)
		if status.text.is_empty():
			status.text = "至少 2 位玩家即可开始。" if LanSession.hosting else "等待房主开始。"
	if _last_state != state or (start_button.disabled and start_button.has_focus()):
		_last_state = state
		var focus: Control = username if available else back_button
		if in_room and not start_button.disabled:
			focus = start_button
		focus.grab_focus()

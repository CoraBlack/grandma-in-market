extends "res://scripts/characters/market_character.gd"

signal world_clicked(world_position: Vector2)
signal pickup_capacity_blocked

enum NetworkAction { CHARGE, LAUNCH, PICK_AT, PICK_NEAREST, AIM_ITEM, USE_ITEM, CUT, RELEASE_CUT, MODE, CANCEL }

const AIM_ACTIONS := [&"aim_left", &"aim_right", &"aim_up", &"aim_down"]
const CLICK_ASSIST_RADIUS := 42.0
const PULL_INDICATOR_START_DISTANCE := 42.0
const PULL_INDICATOR_SCREEN_SCALE := 2.0
const CHARGE_PER_EXTRA_CHEVRON := 0.4

@export_group("蓄力弹射")
## 满力时箭标中心距离车头的屏幕像素数。
@export_range(1.0, 512.0, 1.0, "or_greater", "suffix:px") var max_pull_length := 120.0
## 满力时相对正常视角的缩放。设为 0.9 时，半力缩至 95%，满力缩至 90%。
@export_range(0.5, 1.0, 0.01) var pull_zoom := 0.9
## 镜头从零蓄力过渡到满力视角所需的秒数，松开后以相同速度恢复。
@export_range(0.01, 1.0, 0.01, "suffix:s") var zoom_seconds := 0.15

@export_group("切车")
## 按住切车键达到此时长时断开全部副车，提前松手时只断开最后一节副车。
@export_range(0.05, 2.0, 0.05, "or_greater", "suffix:s") var cut_all_hold_seconds := 0.4

@export_group("场景节点")
## 指向鼠标或瞄准摇杆方向的箭标，随蓄力向前移动。
@export var pull_indicator: Sprite2D
## 蓄力增加时依次显示在主箭标后方的箭头。
@export var extra_pull_chevrons: Array[Sprite2D]
## 跟随角色并在蓄力时拉远的镜头。
@export var camera: Camera2D
## 以屏幕像素绘制在车头上方的拾取反馈。
@export var pickup_hint: Label

var allow_ready_charge := false
var action_input_locked := false:
	set(value):
		action_input_locked = value
		if value:
			cancel_charge()
			cancel_cut()
			cart.cancel_use()
			_item_input = null
var charging := false
var charge_progress := 0.0
var launch_direction := Vector2.UP
var pointer_screen: Vector2
var normal_zoom: Vector2
var zoom_progress := 0.0
var _directional_aim := false
var _stick_heading := Vector2.UP
var _aim_device := -1
var _charge_input: InputEvent
var _item_input: InputEvent
var _cutting := false
var _cut_held_seconds := 0.0
var _cut_input: InputEvent
var _pickup_hint_tween: Tween
var remote_controlled := false
var network_input: Node
var network_menu_open := false
var network_shopping := false
var network_can_charge := false
var _remote_drive := Vector2.ZERO
var _last_remote_drive := 0


func _ready() -> void:
	super()
	stun_started.connect(cancel_charge)
	stun_started.connect(cancel_cut)
	stun_started.connect(cart.sfx.play.bind(Sound.Cue.STUN))
	world_clicked.connect(_on_world_clicked)
	Input.joy_connection_changed.connect(_on_joy_connection_changed)
	pointer_screen = get_viewport().get_mouse_position()
	normal_zoom = camera.zoom


func pointer_world_position() -> Vector2:
	return get_canvas_transform().affine_inverse() * pointer_screen


func update_launch_aim() -> void:
	var offset := pointer_screen - get_global_transform_with_canvas().origin
	if _directional_aim:
		offset = _stick_heading
	# 鼠标位于车中心或摇杆回中时保留上次方向。
	if offset.length_squared() > 0.25:
		launch_direction = get_canvas_transform().affine_inverse().basis_xform(offset).normalized()
	cart.pointer_world_position = cart.global_position + launch_direction if _directional_aim else pointer_world_position()


func _input(event: InputEvent) -> void:
	if event is InputEventMouse:
		if event is InputEventMouseMotion and (event.position != pointer_screen or not event.relative.is_zero_approx()):
			_directional_aim = false
			_aim_device = -1
		pointer_screen = event.position
		update_launch_aim()
	elif AIM_ACTIONS.any(func(action: StringName) -> bool: return event.is_action(action)):
		var aim := Input.get_vector(&"aim_left", &"aim_right", &"aim_up", &"aim_down")
		if not aim.is_zero_approx():
			_stick_heading = aim.normalized()
			_directional_aim = true
			_aim_device = _joy_device(event)
			update_launch_aim()
	if network_input:
		_network_release(event)
		return
	if charging and _released(event, &"charge_launch", _charge_input):
		if not event.is_canceled() and not freeze and stun_left <= 0.0:
			update_launch_aim()
			launch(launch_direction, charge_progress)
		cancel_charge()
		get_viewport().set_input_as_handled()
	elif _released(event, &"use_item", _item_input):
		_item_input = null
		if event.is_canceled() or freeze or stun_left > 0.0:
			cart.cancel_use()
		else:
			update_launch_aim()
			cart.finish_use()
		get_viewport().set_input_as_handled()
	elif _cutting and _released(event, &"cut_cart", _cut_input):
		if not event.is_canceled() and not freeze and stun_left <= 0.0 and cart_train:
			cart_train.cut_last_sub_cart()
		cancel_cut()
		get_viewport().set_input_as_handled()


func _released(event: InputEvent, action: StringName, started_by: InputEvent) -> bool:
	if started_by == null or event.device != started_by.device or not started_by.is_match(event, false):
		return false
	return event.is_action_released(action) or event.is_canceled()


func _joy_device(event: InputEvent) -> int:
	return event.device if event is InputEventJoypadButton or event is InputEventJoypadMotion else -1


func _use_device_aim(event: InputEvent) -> void:
	var device := _joy_device(event)
	if device >= 0:
		_directional_aim = true
		_aim_device = device
	elif event is InputEventMouse:
		_directional_aim = false
		_aim_device = -1
	update_launch_aim()


func _unhandled_input(event: InputEvent) -> void:
	if network_input:
		_network_press(event)
		return
	if action_input_locked or stun_left > 0.0 or (freeze and not allow_ready_charge) or event.is_canceled():
		return
	if event.is_action_pressed(&"charge_launch"):
		if not charging:
			_use_device_aim(event)
			_start_charge()
			_charge_input = event
	elif freeze:
		return
	elif event.is_action_pressed(&"pick_up"):
		if event is InputEventMouse:
			_use_device_aim(event)
			world_clicked.emit(pointer_world_position())
		else:
			try_interact_nearest()
	elif event.is_action_pressed(&"use_item"):
		if cart.press_started_ms < 0:
			_use_device_aim(event)
			cart.begin_use()
			if cart.press_started_ms >= 0:
				_item_input = event
	elif event.is_action_pressed(&"cut_cart"):
		if not _cutting:
			_cutting = true
			_cut_held_seconds = 0.0
			_cut_input = event
	elif event.is_action_pressed(&"switch_throw_mode"):
		cart.toggle_throw_mode()
	else:
		return
	get_viewport().set_input_as_handled()


func _start_charge() -> void:
	charging = true
	cart.sfx.set_charge(Sound.Cue.DRIVE_CHARGE, true)
	if not remote_controlled:
		pull_indicator.show()


func cancel_charge() -> void:
	cart.sfx.set_charge(Sound.Cue.DRIVE_CHARGE, false)
	_charge_input = null
	charging = false
	charge_progress = 0.0
	pull_indicator.hide()


func cancel_cut() -> void:
	_cutting = false
	_cut_held_seconds = 0.0
	_cut_input = null


func cut_hold_progress() -> float:
	if not _cutting:
		return 0.0
	return clampf(_cut_held_seconds / maxf(cut_all_hold_seconds, 0.01), 0.0, 1.0)


func _notification(what: int) -> void:
	if remote_controlled or not is_node_ready():
		return
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		if network_input:
			_cancel_network_action()
			return
		if charging:
			cancel_charge()
		cancel_cut()
		_item_input = null
	elif what == NOTIFICATION_PAUSED:
		cancel_cut()


func _on_joy_connection_changed(device: int, connected: bool) -> void:
	if connected or remote_controlled:
		return
	if device == _aim_device:
		_directional_aim = false
		_aim_device = -1
	if network_input and device in [_joy_device(_charge_input), _joy_device(_cut_input), _joy_device(_item_input)]:
		_cancel_network_action()
		return
	if _joy_device(_charge_input) == device:
		cancel_charge()
	if _joy_device(_cut_input) == device:
		cancel_cut()
	if _joy_device(_item_input) == device:
		_item_input = null
		cart.cancel_use()


func _on_world_clicked(world_position: Vector2) -> void:
	if cart_train.try_attach_cart_at(world_position) or cart.try_pick_up_at(world_position):
		return
	var blocked_item := cart.capacity_blocked_item_at(world_position)
	if not blocked_item:
		if try_interact_nearest(world_position, CLICK_ASSIST_RADIUS):
			return
		blocked_item = cart.nearest_pickable_item(world_position, CLICK_ASSIST_RADIUS, false)
	if blocked_item:
		_show_pickup_capacity_feedback()


func _show_pickup_capacity_feedback() -> void:
	if pickup_hint:
		if _pickup_hint_tween:
			_pickup_hint_tween.kill()
		var grid_size := cart.active_grid_size()
		pickup_hint.text = "车满了！" if cart.used_slots() >= grid_size.x * grid_size.y else "装不下大件！"
		pickup_hint.reset_size()
		pickup_hint.modulate.a = 1.0
		pickup_hint.show()
		_update_pickup_hint_position()
		_pickup_hint_tween = create_tween()
		_pickup_hint_tween.tween_property(pickup_hint, "modulate:a", 0.0, 0.72).set_delay(0.18)
		_pickup_hint_tween.tween_callback(pickup_hint.hide)
	cart.sfx.play(Sound.Cue.PICKUP_BLOCKED)
	pickup_capacity_blocked.emit()


func _update_pickup_hint_position() -> void:
	var head := head_sprite.get_global_transform_with_canvas().origin
	var rise := (1.0 - pickup_hint.modulate.a) * 22.0
	pickup_hint.position = head - Vector2(pickup_hint.size.x * 0.5, pickup_hint.size.y + 16.0 + rise)


## 手柄从车头查找最近目标，鼠标点空时从落点查找。
func try_interact_nearest(search_from := Vector2.INF, search_radius := INF) -> bool:
	var origin := search_from if search_from.is_finite() else cart.global_position
	var nearest_cart := cart_train.nearest_attachable_cart(origin, search_radius)
	var nearest_item := cart.nearest_pickable_item(origin, search_radius)
	if nearest_cart and nearest_item:
		var cart_dist := origin.distance_squared_to(nearest_cart.global_position)
		var item_dist := origin.distance_squared_to(nearest_item.global_position)
		if cart_dist <= item_dist:
			return cart_train.try_attach_cart(nearest_cart)
		return cart.try_pick_up(nearest_item)
	if nearest_cart:
		return cart_train.try_attach_cart(nearest_cart)
	return cart.try_pick_up(nearest_item) if nearest_item else false


func _physics_process(delta: float) -> void:
	super(delta)
	if stun_left > 0.0 or (freeze and not allow_ready_charge):
		cancel_cut()
		return
	if _cutting:
		if freeze or stun_left > 0.0:
			cancel_cut()
		else:
			_cut_held_seconds += delta
			if _cut_held_seconds >= cut_all_hold_seconds:
				if cart_train:
					cart_train.cut_all_sub_carts()
				cancel_cut()
	var direction := Input.get_vector(&"drive_left", &"drive_right", &"drive_up", &"drive_down")
	if remote_controlled:
		direction = _remote_drive if Time.get_ticks_msec() - _last_remote_drive < 450 else Vector2.ZERO
	elif network_menu_open:
		direction = Vector2.ZERO
	drive(direction, delta)
	if charging:
		charge_progress = minf(1.0, charge_progress + delta / charge_seconds)


func _process(delta: float) -> void:
	if network_input and charging:
		charge_progress = minf(1.0, charge_progress + delta / charge_seconds)
	if network_input and _cutting:
		_cut_held_seconds += delta
	if pickup_hint and pickup_hint.visible:
		_update_pickup_hint_position()
	if zoom_progress != charge_progress:
		zoom_progress = move_toward(zoom_progress, charge_progress, delta / zoom_seconds)
		camera.zoom = normal_zoom * lerpf(1.0, pull_zoom, zoom_progress)
	update_launch_aim()
	if charging:
		var screen_transform := get_global_transform_with_canvas()
		var screen_direction := get_canvas_transform().basis_xform(launch_direction).normalized()
		var local_direction := screen_transform.affine_inverse().basis_xform(screen_direction)
		var distance := lerpf(minf(PULL_INDICATOR_START_DISTANCE, max_pull_length), max_pull_length, charge_progress)
		pull_indicator.position = local_direction * distance
		pull_indicator.rotation = local_direction.angle()
		pull_indicator.scale = Vector2.ONE * PULL_INDICATOR_SCREEN_SCALE / screen_transform.get_scale()
		for index in extra_pull_chevrons.size():
			extra_pull_chevrons[index].visible = charge_progress >= CHARGE_PER_EXTRA_CHEVRON * (index + 1)


func set_network_menu(open: bool) -> void:
	network_menu_open = open
	action_input_locked = open
	if open and network_input:
		_cancel_network_action()


func network_drive(direction: Vector2) -> void:
	_remote_drive = direction
	_last_remote_drive = Time.get_ticks_msec()


## 访客输入最终在房主进程中调用现有的角色与购物交互。
func network_action(action: int, aim: Vector2, point: Vector2) -> void:
	if action == NetworkAction.CANCEL:
		network_drive(Vector2.ZERO)
		cancel_charge()
		cancel_cut()
		cart.cancel_use()
		return
	if stun_left > 0.0 or action_input_locked or (freeze and not allow_ready_charge):
		return
	if action == NetworkAction.CHARGE and not charging:
		_start_charge()
		return
	if action == NetworkAction.LAUNCH:
		if charging:
			launch(aim, charge_progress)
			cancel_charge()
		return
	if freeze:
		return
	cart.pointer_world_position = cart.global_position + aim
	match action:
		NetworkAction.PICK_AT: world_clicked.emit(point)
		NetworkAction.PICK_NEAREST: try_interact_nearest()
		NetworkAction.AIM_ITEM: cart.begin_use()
		NetworkAction.USE_ITEM: cart.finish_use()
		NetworkAction.CUT:
			if not _cutting:
				_cutting = true
				_cut_held_seconds = 0.0
		NetworkAction.RELEASE_CUT:
			if _cutting:
				cart_train.cut_last_sub_cart()
				cancel_cut()
		NetworkAction.MODE: cart.toggle_throw_mode()


func _send_network_action(action: NetworkAction) -> void:
	update_launch_aim()
	network_input.send_action(action, cart.aim_direction() if action == NetworkAction.USE_ITEM else launch_direction, pointer_world_position())


func _network_press(event: InputEvent) -> void:
	if action_input_locked or event.is_canceled() or event.is_echo():
		return
	if event.is_action_pressed(&"charge_launch") and network_can_charge and not charging:
		_use_device_aim(event)
		_start_charge()
		_charge_input = event
		_send_network_action(NetworkAction.CHARGE)
	elif not network_shopping:
		return
	elif event.is_action_pressed(&"pick_up"):
		_use_device_aim(event)
		_send_network_action(NetworkAction.PICK_AT if event is InputEventMouse else NetworkAction.PICK_NEAREST)
	elif event.is_action_pressed(&"use_item") and _item_input == null:
		_use_device_aim(event)
		cart.begin_use()
		_item_input = event
		_send_network_action(NetworkAction.AIM_ITEM)
	elif event.is_action_pressed(&"cut_cart") and not _cutting:
		_cutting = true
		_cut_input = event
		_send_network_action(NetworkAction.CUT)
	elif event.is_action_pressed(&"switch_throw_mode"):
		_send_network_action(NetworkAction.MODE)
	else:
		return
	get_viewport().set_input_as_handled()


func _network_release(event: InputEvent) -> void:
	var command: NetworkAction
	if _released(event, &"charge_launch", _charge_input):
		command = NetworkAction.LAUNCH
		cancel_charge()
	elif _released(event, &"use_item", _item_input):
		command = NetworkAction.USE_ITEM
		_item_input = null
		cart.cancel_use()
	elif _released(event, &"cut_cart", _cut_input):
		command = NetworkAction.RELEASE_CUT
		cancel_cut()
	else:
		return
	if event.is_canceled():
		_cancel_network_action()
	else:
		_send_network_action(command)
	get_viewport().set_input_as_handled()


func _cancel_network_action() -> void:
	_send_network_action(NetworkAction.CANCEL)
	cancel_charge()
	cancel_cut()
	cart.cancel_use()
	_item_input = null

extends "res://scripts/characters/market_character.gd"

signal world_clicked(world_position: Vector2)

const AIM_ACTIONS := [&"aim_left", &"aim_right", &"aim_up", &"aim_down"]

@export_group("蓄力弹射")
## 满力时方向指示条的屏幕长度。
@export_range(1.0, 512.0, 1.0, "or_greater", "suffix:px") var max_pull_length := 120.0
## 满力时相对正常视角的缩放。设为 0.9 时，半力缩至 95%，满力缩至 90%。
@export_range(0.5, 1.0, 0.01) var pull_zoom := 0.9
## 镜头从零蓄力过渡到满力视角所需的秒数，松开后以相同速度恢复。
@export_range(0.01, 1.0, 0.01, "suffix:s") var zoom_seconds := 0.15

@export_group("切车")
## 长按切车键触发“断开全部副车”（规则二）所需的按住秒数；在此之前松手触发规则一。
@export_range(0.05, 2.0, 0.05, "or_greater", "suffix:s") var cut_all_hold_seconds := 0.4

@export_group("场景节点")
## 从角色中心指向鼠标或瞄准摇杆方向的指示条。长度由蓄力时间决定。
@export var pull_indicator: Line2D
## 跟随角色并在蓄力时拉远的镜头。
@export var camera: Camera2D

var allow_ready_charge := false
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
			cart_train.cut_selected_cart_trailing()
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
	if stun_left > 0.0 or (freeze and not allow_ready_charge) or event.is_canceled():
		return
	if event.is_action_pressed(&"charge_launch"):
		if not charging:
			_use_device_aim(event)
			charging = true
			cart.sfx.set_charge(Sound.Cue.DRIVE_CHARGE, true)
			_charge_input = event
			pull_indicator.show()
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
	elif event.is_action_pressed(&"cart_previous"):
		if cart_train:
			cart_train.cycle_selected_cart(-1)
	elif event.is_action_pressed(&"cart_next"):
		if cart_train:
			cart_train.cycle_selected_cart(1)
	elif event.is_action_pressed(&"cut_cart"):
		if not _cutting:
			_cutting = true
			_cut_held_seconds = 0.0
			_cut_input = event
	elif event.is_action_pressed(&"inventory_previous"):
		cart.cycle_selection(-1)
	elif event.is_action_pressed(&"inventory_next"):
		cart.cycle_selection(1)
	else:
		return
	get_viewport().set_input_as_handled()


func cancel_charge() -> void:
	cart.sfx.set_charge(Sound.Cue.DRIVE_CHARGE, false)
	_charge_input = null
	charging = false
	charge_progress = 0.0
	pull_indicator.hide()
	pull_indicator.clear_points()


func cancel_cut() -> void:
	_cutting = false
	_cut_held_seconds = 0.0
	_cut_input = null


func cut_hold_progress() -> float:
	if not _cutting:
		return 0.0
	return clampf(_cut_held_seconds / maxf(cut_all_hold_seconds, 0.01), 0.0, 1.0)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		if charging:
			cancel_charge()
		cancel_cut()
		_item_input = null


func _on_joy_connection_changed(device: int, connected: bool) -> void:
	if connected:
		return
	if device == _aim_device:
		_directional_aim = false
		_aim_device = -1
	if _joy_device(_charge_input) == device:
		cancel_charge()
	if _joy_device(_cut_input) == device:
		cancel_cut()
	if _joy_device(_item_input) == device:
		_item_input = null
		cart.cancel_use()


func _on_world_clicked(world_position: Vector2) -> void:
	if not cart_train.try_attach_cart_at(world_position):
		cart.try_pick_up_at(world_position)


## 手柄 A：在拾取范围内最近的商品与散落车厢之间择近交互，车链已满时只拾取商品。
func try_interact_nearest() -> bool:
	var nearest_cart := cart_train.nearest_attachable_cart()
	var nearest_item := cart.nearest_pickable_item()
	if nearest_cart and nearest_item:
		var cart_dist := cart.global_position.distance_squared_to(nearest_cart.global_position)
		var item_dist := cart.global_position.distance_squared_to(nearest_item.global_position)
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
	drive(direction, delta)
	if charging:
		charge_progress = minf(1.0, charge_progress + delta / charge_seconds)


func _process(delta: float) -> void:
	if zoom_progress != charge_progress:
		zoom_progress = move_toward(zoom_progress, charge_progress, delta / zoom_seconds)
		camera.zoom = normal_zoom * lerpf(1.0, pull_zoom, zoom_progress)
	update_launch_aim()
	if charging:
		pull_indicator.scale = Vector2.ONE / get_global_transform_with_canvas().get_scale()
		var screen_direction := get_canvas_transform().basis_xform(launch_direction).normalized()
		var screen_tip := screen_direction * (max_pull_length * charge_progress)
		var tip := pull_indicator.get_global_transform_with_canvas().affine_inverse().basis_xform(screen_tip)
		pull_indicator.points = PackedVector2Array([Vector2.ZERO, tip])

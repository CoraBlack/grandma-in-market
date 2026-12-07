extends "res://scripts/characters/market_character.gd"

signal world_clicked(world_position: Vector2)
signal sub_carts_changed

const SubCart := preload("res://scripts/items/market_cart/market_cart.gd")
const AIM_ACTIONS := [&"aim_left", &"aim_right", &"aim_up", &"aim_down"]
const CHAIN_CONSTRAINT_ITERATIONS := 6

@export_group("蓄力弹射")
## 满力时方向指示条的屏幕长度。
@export_range(1.0, 512.0, 1.0, "or_greater", "suffix:px") var max_pull_length := 120.0
## 满力时相对正常视角的缩放。设为 0.9 时，半力缩至 95%，满力缩至 90%。
@export_range(0.5, 1.0, 0.01) var pull_zoom := 0.9
## 镜头从零蓄力过渡到满力视角所需的秒数，松开后以相同速度恢复。
@export_range(0.01, 1.0, 0.01, "suffix:s") var zoom_seconds := 0.15

@export_group("购物车串联")
## 玩家身后最多可同时尾接的子购物车车厢数量。
@export_range(0, 16, 1, "or_greater") var max_sub_carts := 3
## 可选：指定场景中存放子购物车的父节点；未指定时自动在同物理世界中检索散落车厢。
@export var carts_parent: Node2D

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
var sub_carts: Array[SubCart] = []
var _directional_aim := false
var _stick_heading := Vector2.UP
var _aim_device := -1
var _charge_input: InputEvent
var _item_input: InputEvent


func _ready() -> void:
	super()
	stun_started.connect(cancel_charge)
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


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		if charging:
			cancel_charge()
		_item_input = null


func _on_joy_connection_changed(device: int, connected: bool) -> void:
	if connected:
		return
	if device == _aim_device:
		_directional_aim = false
		_aim_device = -1
	if _joy_device(_charge_input) == device:
		cancel_charge()
	if _joy_device(_item_input) == device:
		_item_input = null
		cart.cancel_use()


func _on_world_clicked(world_position: Vector2) -> void:
	if not try_attach_cart_at(world_position):
		cart.try_pick_up_at(world_position)


func can_attach_more_carts() -> bool:
	return sub_carts.size() < max_sub_carts


func _available_ground_carts() -> Array[SubCart]:
	var available: Array[SubCart] = []
	if carts_parent:
		for child in carts_parent.get_children():
			var sub_cart := child as SubCart
			if sub_cart and not sub_cart.is_attached() and not sub_cart.is_queued_for_deletion():
				available.append(sub_cart)
	var own_world := get_world_2d()
	for node in get_tree().get_nodes_in_group(SubCart.GROUP_NAME):
		var sub_cart := node as SubCart
		if (sub_cart and sub_cart.get_world_2d() == own_world
				and not sub_cart.is_attached() and not sub_cart.is_queued_for_deletion()
				and not available.has(sub_cart)):
			available.append(sub_cart)
	return available


func try_attach_cart(candidate: SubCart) -> bool:
	if not can_attach_more_carts() or not is_instance_valid(candidate):
		return false
	if not candidate.can_interact(cart.global_position, cart.pickup_radius):
		return false
	var lead: RigidBody2D = self if sub_carts.is_empty() else sub_carts[-1]
	if not candidate.broken_off.is_connected(detach_sub_carts_from):
		candidate.broken_off.connect(detach_sub_carts_from)
	sub_carts.append(candidate)
	candidate.attach_to(lead, self)
	cart.sfx.play(Sound.Cue.PICKUP)
	sub_carts_changed.emit()
	return true


func try_attach_cart_at(world_position: Vector2) -> bool:
	if not can_attach_more_carts():
		return false
	var candidates := _available_ground_carts()
	for index in range(candidates.size() - 1, -1, -1):
		var candidate := candidates[index]
		if candidate.contains_point(world_position) and try_attach_cart(candidate):
			return true
	return false


func nearest_attachable_cart() -> SubCart:
	if not can_attach_more_carts():
		return null
	var nearest: SubCart
	var best_distance := INF
	for candidate in _available_ground_carts():
		if not candidate.can_interact(cart.global_position, cart.pickup_radius):
			continue
		var distance := cart.global_position.distance_squared_to(candidate.global_position)
		if distance < best_distance:
			nearest = candidate
			best_distance = distance
	return nearest


func try_interact_nearest() -> bool:
	var nearest_cart := nearest_attachable_cart()
	var nearest_item := cart.nearest_pickable_item()
	if nearest_cart and nearest_item:
		var cart_dist := cart.global_position.distance_squared_to(nearest_cart.global_position)
		var item_dist := cart.global_position.distance_squared_to(nearest_item.global_position)
		if cart_dist <= item_dist:
			return try_attach_cart(nearest_cart)
		return cart.try_pick_up(nearest_item)
	if nearest_cart:
		return try_attach_cart(nearest_cart)
	return cart.try_pick_up(nearest_item) if nearest_item else false


func detach_sub_carts_from(from_cart: SubCart) -> void:
	var start_index := sub_carts.find(from_cart)
	if start_index >= 0:
		detach_sub_carts_at(start_index)


func detach_sub_carts_at(start_index: int) -> void:
	if start_index < 0 or start_index >= sub_carts.size():
		return
	for index in range(sub_carts.size() - 1, start_index - 1, -1):
		var detached: SubCart = sub_carts.pop_at(index)
		if is_instance_valid(detached):
			if detached.broken_off.is_connected(detach_sub_carts_from):
				detached.broken_off.disconnect(detach_sub_carts_from)
			detached.detach()
	cart.sfx.play(Sound.Cue.DROP)
	sub_carts_changed.emit()


func _step_sub_carts(delta: float) -> void:
	if sub_carts.is_empty():
		return
	for index in sub_carts.size():
		var sub_cart := sub_carts[index]
		if not is_instance_valid(sub_cart) or not sub_cart.is_inside_tree():
			detach_sub_carts_at(index)
			break
		if not sub_cart.step_link_physics(delta):
			detach_sub_carts_at(index)
			break
	_solve_chain_constraints(delta)
	for sub_cart in sub_carts:
		if is_instance_valid(sub_cart):
			sub_cart.update_link_visual()


func _solve_chain_constraints(delta: float) -> void:
	if sub_carts.is_empty():
		return
	var link_count := sub_carts.size()
	var constraints: Array[Dictionary] = []
	constraints.resize(link_count)
	var any_active := false
	for index in link_count:
		var sub_cart := sub_carts[index]
		if sub_cart.is_constraint_active():
			var data := sub_cart.constraint_data()
			if not data.is_empty():
				constraints[index] = data
				any_active = true
	if not any_active:
		return

	var bodies: Array[RigidBody2D] = [self]
	for sub_cart in sub_carts:
		bodies.append(sub_cart)
	var body_count := bodies.size()
	var initial_velocities: Array[Vector2] = []
	var velocities: Array[Vector2] = []
	var inv_masses: Array[float] = []
	initial_velocities.resize(body_count)
	velocities.resize(body_count)
	inv_masses.resize(body_count)
	for index in body_count:
		var body := bodies[index]
		initial_velocities[index] = body.linear_velocity
		velocities[index] = body.linear_velocity
		inv_masses[index] = 0.0 if body.freeze else 1.0 / maxf(body.mass, 0.001)

	var accumulated := PackedFloat32Array()
	accumulated.resize(link_count)
	var inv_dt := 1.0 / maxf(delta, 0.001)
	for _iter in CHAIN_CONSTRAINT_ITERATIONS:
		for index in link_count:
			var data := constraints[index]
			if data.is_empty():
				continue
			var pull_dir: Vector2 = data.pull_dir
			var excess: float = data.excess
			var inv_mass_sum := inv_masses[index] + inv_masses[index + 1]
			if inv_mass_sum <= 0.0:
				continue
			var sep_speed := (velocities[index] - velocities[index + 1]).dot(pull_dir)
			var bias := excess * (SubCart.BAUMGARTE_FACTOR if excess > 0.0 else 1.0) * inv_dt
			var delta_j := (sep_speed + bias) / inv_mass_sum
			var old_j := accumulated[index]
			var new_j := maxf(0.0, old_j + delta_j)
			var applied_j := new_j - old_j
			if is_zero_approx(applied_j):
				continue
			accumulated[index] = new_j
			velocities[index] -= pull_dir * (applied_j * inv_masses[index])
			velocities[index + 1] += pull_dir * (applied_j * inv_masses[index + 1])

	for index in body_count:
		var dv := velocities[index] - initial_velocities[index]
		if not dv.is_zero_approx():
			bodies[index].apply_central_impulse(dv * bodies[index].mass)


func _exit_tree() -> void:
	for sub_cart in sub_carts:
		if is_instance_valid(sub_cart):
			if sub_cart.broken_off.is_connected(detach_sub_carts_from):
				sub_cart.broken_off.disconnect(detach_sub_carts_from)
			sub_cart.detach()
	sub_carts.clear()


func _physics_process(delta: float) -> void:
	super(delta)
	if not freeze:
		_step_sub_carts(delta)
	if stun_left > 0.0 or (freeze and not allow_ready_charge):
		return
	var direction := Input.get_vector(&"drive_left", &"drive_right", &"drive_up", &"drive_down")
	drive(direction, delta)
	if charging:
		charge_progress = minf(1.0, charge_progress + delta / charge_seconds)


func _process(delta: float) -> void:
	for sub_cart in sub_carts:
		if is_instance_valid(sub_cart):
			sub_cart.update_link_visual()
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

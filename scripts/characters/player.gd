extends "res://scripts/characters/market_character.gd"

signal world_clicked(world_position: Vector2)

@export_group("蓄力弹射")
## 满力时方向指示条的屏幕长度。
@export_range(1.0, 512.0, 1.0, "or_greater", "suffix:px") var max_pull_length := 120.0
## 满力时相对正常视角的缩放。设为 0.9 时，半力缩至 95%，满力缩至 90%。
@export_range(0.5, 1.0, 0.01) var pull_zoom := 0.9
## 镜头从零蓄力过渡到满力视角所需的秒数，松开后以相同速度恢复。
@export_range(0.01, 1.0, 0.01, "suffix:s") var zoom_seconds := 0.15

@export_group("场景节点")
## 从角色中心指向鼠标的蓄力指示条。长度由蓄力时间决定。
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


func _ready() -> void:
	super()
	stun_started.connect(cancel_charge)
	world_clicked.connect(cart.try_pick_up_at)
	pointer_screen = get_viewport().get_mouse_position()
	normal_zoom = camera.zoom


func pointer_world_position() -> Vector2:
	return get_canvas_transform().affine_inverse() * pointer_screen


func update_launch_aim() -> void:
	var offset := pointer_screen - get_global_transform_with_canvas().origin
	# 指针压在角色中心时保留上一次瞄准方向，避免缩放产生的亚像素抖动。
	if offset.length_squared() > 0.25:
		launch_direction = get_canvas_transform().affine_inverse().basis_xform(offset).normalized()


func _input(event: InputEvent) -> void:
	if event is InputEventMouse:
		pointer_screen = event.position
		cart.pointer_world_position = pointer_world_position()
	if charging and event.is_action(&"charge_launch") and not event.is_pressed():
		if not event.is_canceled():
			update_launch_aim()
			launch(launch_direction, charge_progress)
		cancel_charge()
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if stun_left > 0.0 or (freeze and not allow_ready_charge) or event.is_canceled():
		return
	if event.is_action_pressed(&"charge_launch"):
		update_launch_aim()
		charging = true
		pull_indicator.show()
		get_viewport().set_input_as_handled()
	elif not freeze and event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			world_clicked.emit(pointer_world_position())
			get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			if event.pressed:
				cart.begin_use()
			else:
				cart.finish_use()
			get_viewport().set_input_as_handled()


func cancel_charge() -> void:
	charging = false
	charge_progress = 0.0
	pull_indicator.hide()
	pull_indicator.clear_points()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and charging:
		cancel_charge()


func _physics_process(delta: float) -> void:
	super(delta)
	if stun_left > 0.0 or (freeze and not allow_ready_charge):
		return
	var direction := Input.get_vector(&"drive_left", &"drive_right", &"drive_up", &"drive_down")
	drive(direction, delta)
	if charging:
		charge_progress = minf(1.0, charge_progress + delta / charge_seconds)


func _process(delta: float) -> void:
	if zoom_progress != charge_progress:
		zoom_progress = move_toward(zoom_progress, charge_progress, delta / zoom_seconds)
		camera.zoom = normal_zoom * lerpf(1.0, pull_zoom, zoom_progress)
	if charging:
		update_launch_aim()
		pull_indicator.scale = Vector2.ONE / get_global_transform_with_canvas().get_scale()
		var screen_direction := get_canvas_transform().basis_xform(launch_direction).normalized()
		var screen_tip := screen_direction * (max_pull_length * charge_progress)
		var tip := pull_indicator.get_global_transform_with_canvas().affine_inverse().basis_xform(screen_tip)
		pull_indicator.points = PackedVector2Array([Vector2.ZERO, tip])
	cart.pointer_world_position = pointer_world_position()

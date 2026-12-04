extends "res://scripts/characters/market_character.gd"

signal world_clicked(world_position: Vector2)

enum Gesture { IDLE, TAP, PRESS_ON_PLAYER, PULL }

@export_group("拖拽弹射")
## 在角色图标上按住左键多少秒后可以开始拉拽。
@export_range(0.01, 1.0, 0.01, "suffix:s") var hold_seconds := 0.2
## 鼠标离开按下位置至少多少屏幕像素才算拖动，用于区分短点和拉拽。
@export_range(1.0, 32.0, 1.0, "suffix:px") var drag_threshold := 6.0
## 指示条达到满力时的屏幕长度。继续向外拖动只会改变方向。
@export_range(1.0, 512.0, 1.0, "or_greater", "suffix:px") var max_pull_length := 120.0

@export_group("拉拽镜头")
## 满力时相对正常视角的缩放。按拉力比例线性变化，例如设为 0.9 时，半力缩至 95%，满力缩至 90%。
@export_range(0.5, 1.0, 0.01) var pull_zoom := 0.9
## 镜头从零拉力过渡到满力视角所需的秒数。收力和松手时以相同速度拉近。
@export_range(0.01, 1.0, 0.01, "suffix:s") var zoom_seconds := 0.15

@export_group("场景节点")
## 从角色中心指向鼠标的拉力指示条。
@export var pull_indicator: Line2D
## 跟随角色并在拉拽时拉远的镜头。
@export var camera: Camera2D

var gesture := Gesture.IDLE
var allow_ready_pull := false
var pointer_screen: Vector2
var press_position: Vector2
var press_seconds := 0.0
var pointer_moved := false
var normal_zoom: Vector2
var zoom_progress := 0.0


func _ready() -> void:
	super()
	stun_started.connect(end_gesture)
	world_clicked.connect(cart.try_pick_up_at)
	pointer_screen = get_viewport().get_mouse_position()
	normal_zoom = camera.zoom


func pointer_world_position() -> Vector2:
	return get_canvas_transform().affine_inverse() * pointer_screen


func _unhandled_input(event: InputEvent) -> void:
	if stun_left > 0.0 or (freeze and not allow_ready_pull):
		return
	if not event is InputEventMouseButton or event.canceled:
		return
	if event.button_index == MOUSE_BUTTON_RIGHT and not freeze:
		if event.pressed:
			cart.begin_use()
		else:
			cart.finish_use()
		get_viewport().set_input_as_handled()
	elif event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		var on_player := icon.get_rect().has_point(icon.to_local(pointer_world_position()))
		if freeze and not on_player:
			return
		press_position = event.position
		press_seconds = 0.0
		pointer_moved = false
		gesture = Gesture.PRESS_ON_PLAYER if on_player else Gesture.TAP
		get_viewport().set_input_as_handled()


func _input(event: InputEvent) -> void:
	if not event is InputEventMouse:
		return
	pointer_screen = event.position
	cart.pointer_world_position = pointer_world_position()
	if gesture == Gesture.IDLE:
		return
	update_gesture()
	if not event is InputEventMouseButton or event.button_index != MOUSE_BUTTON_LEFT or event.pressed:
		return
	if not event.canceled and not freeze:
		if gesture == Gesture.PULL:
			launch(pointer_world_position().direction_to(global_position), pull_strength())
		elif not pointer_moved and press_seconds < hold_seconds:
			world_clicked.emit(pointer_world_position())
	end_gesture()
	get_viewport().set_input_as_handled()


func update_gesture() -> void:
	pointer_moved = pointer_moved or pointer_screen.distance_to(press_position) >= drag_threshold
	if gesture == Gesture.PRESS_ON_PLAYER and pointer_moved and press_seconds >= hold_seconds:
		gesture = Gesture.PULL
		pull_indicator.show()


func screen_pull() -> Vector2:
	return (pointer_screen - get_global_transform_with_canvas().origin).limit_length(max_pull_length)


func pull_strength() -> float:
	return minf(screen_pull().length() / max_pull_length, 1.0)


func end_gesture() -> void:
	gesture = Gesture.IDLE
	pull_indicator.hide()
	pull_indicator.clear_points()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and gesture != Gesture.IDLE:
		end_gesture()


func _process(delta: float) -> void:
	var target_zoom_progress := pull_strength() if gesture == Gesture.PULL else 0.0
	if zoom_progress != target_zoom_progress:
		zoom_progress = move_toward(zoom_progress, target_zoom_progress, delta / zoom_seconds)
		camera.zoom = normal_zoom * lerpf(1.0, pull_zoom, zoom_progress)
	if gesture == Gesture.PULL:
		var transform_to_screen := get_global_transform_with_canvas()
		var tip := transform_to_screen.affine_inverse() * (transform_to_screen.origin + screen_pull())
		pull_indicator.points = PackedVector2Array([Vector2.ZERO, tip])

	cart.pointer_world_position = pointer_world_position()


func _physics_process(delta: float) -> void:
	super(delta)
	if gesture == Gesture.PRESS_ON_PLAYER or gesture == Gesture.TAP:
		press_seconds += delta
		update_gesture()

@tool
extends RigidBody2D

const ItemData := preload("res://scripts/items/shop_item/shop_item_data.gd")
const THROW_DISTANCE := 160.0
const THROW_HEIGHT := 36.0
const FLIGHT_SECONDS := 0.45

## 为此商品指定属性资源。拾取、放下和投掷时都会沿用这份数据。
@export var data: ItemData:
	set(value):
		if data and data.changed.is_connected(_update_icon):
			data.changed.disconnect(_update_icon)
		data = value
		if data:
			data.changed.connect(_update_icon)
		if is_node_ready():
			_update_icon()

## 商品图标，用于判断鼠标是否点中商品，并在投掷时显示抛物线运动。
@export var icon: Sprite2D

## 角色进入拾取范围时，在商品上方显示属性的标签。
@export var info: Label

## 商品在地面上受推挤时使用的碰撞形状，投掷期间会暂时禁用。
@export var collision_shape: CollisionShape2D

var in_flight := false
var flight_origin: Vector2
var flight_direction: Vector2
var flight_elapsed := 0.0
var flight_distance: float
var flight_height: float
var flight_duration: float


func _ready() -> void:
	_update_icon()
	set_physics_process(false)
	if Engine.is_editor_hint():
		return
	mass = data.weight
	info.text = "%s  ¥%.2f  省%d%%  %.2f kg  %d格" % [
		data.item_name, data.price, data.discount_percent, data.weight, data.slots,
	]


func _update_icon() -> void:
	if not icon:
		return
	icon.texture = data.texture if data else null
	if not icon.texture or not collision_shape or not collision_shape.shape:
		return
	var fit := collision_shape.shape.get_rect().size / icon.texture.get_size().max(Vector2.ONE)
	icon.scale = Vector2.ONE * minf(fit.x, fit.y)
	icon.self_modulate = Color(1, 0.78, 0.42) if icon.texture == ItemData.DEFAULT_TEXTURE else Color.WHITE


func can_pick_up(from: Vector2, radius: float) -> bool:
	return (not in_flight and not is_queued_for_deletion()
		and global_position.distance_squared_to(from) <= radius * radius)


func contains_point(world_point: Vector2) -> bool:
	return icon.get_rect().has_point(icon.to_local(world_point))


static func arc_offset(direction: Vector2, progress: float, distance := THROW_DISTANCE, peak_height := THROW_HEIGHT) -> Vector2:
	var height := 4.0 * peak_height * progress * (1.0 - progress)
	return direction * distance * progress + Vector2.UP * height


func launch(direction: Vector2, distance := THROW_DISTANCE, peak_height := THROW_HEIGHT, duration := FLIGHT_SECONDS) -> void:
	in_flight = true
	freeze = true
	collision_shape.disabled = true
	info.hide()
	flight_origin = global_position
	flight_direction = direction
	flight_distance = distance
	flight_height = peak_height
	flight_duration = maxf(duration, 0.001)
	flight_elapsed = 0.0
	set_physics_process(true)


func _physics_process(delta: float) -> void:
	flight_elapsed += delta
	var progress := minf(flight_elapsed / flight_duration, 1.0)
	global_position = flight_origin + flight_direction * flight_distance * progress
	icon.global_position = flight_origin + arc_offset(flight_direction, progress, flight_distance, flight_height)
	if progress >= 1.0:
		in_flight = false
		collision_shape.disabled = false
		freeze = false
		set_physics_process(false)

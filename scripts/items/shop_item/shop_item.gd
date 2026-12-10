@tool
class_name ShopItem
extends RigidBody2D

const ItemData := preload("res://scripts/items/shop_item/shop_item_data.gd")
const Rules := preload("res://scripts/characters/shop_interaction/throw_rules.gd")
## 玩家与 NPC 购物车共用第 3 物理层。
const TARGET_MASK := 1 << 2
## 高货架占用第 4 物理层挡住投掷物。低矮货柜（烘焙区）不占这一层，所以投掷物可以飞越。
const THROW_BLOCKER_MASK := 1 << 3
## 飞行中的商品检测角色和高货架。
const FLIGHT_MASK := TARGET_MASK | THROW_BLOCKER_MASK
## 落地时给碰撞形状留一点间隙，避免恢复刚体后被重叠的货架弹开。
const LANDING_CLEARANCE := 0.25

## 为此商品指定属性资源。拾取、放下和投掷时都会沿用这份数据。
@export var data: ItemData:
	set(value):
		if data and data.changed.is_connected(_update_display):
			data.changed.disconnect(_update_display)
		data = value
		if data:
			data.changed.connect(_update_display)
		if is_node_ready():
			_update_display()

## 商品图标，用于判断鼠标是否点中商品，并在投掷时显示抛物线运动。
@export var icon: Sprite2D

## 角色进入拾取范围时，在商品上方显示属性的标签。
@export var info: Label

## 地面刚体和空中命中检测共用的商品形状。飞行时关闭地面物理响应，沿飞行路线扫掠此形状。
@export var collision_shape: CollisionShape2D

var in_flight := false
## 由货架生成器标记：摆在货架上的商品不参与车轮"拨开商品"的检测，推车经过不会把它们蹭出货架。
var shelf_bound := false
var flight_origin: Vector2
var flight_velocity: Vector2
var flight_rules: Rules
var flight_elapsed := 0.0
var flight_height: float
var flight_duration: float
var thrower: CollisionObject2D
var ground_bounds := Rect2()
var _landing_time := 0.0
var _hit_query := PhysicsShapeQueryParameters2D.new()
var _recollect_owner: Node
var _recollect_cooldown := 0.0


func _ready() -> void:
	_update_display()
	set_physics_process(false)
	if Engine.is_editor_hint():
		return
	mass = data.weight


func _update_display() -> void:
	if info and data:
		info.text = "%s  ¥%.2f  省%d%%  %.2f kg  体积 %d × %d = %d 格" % [
			data.item_name, data.price, data.discount_percent, data.weight, data.length, data.width, data.slots,
		]
		# 提前把中文排版算一遍并缓存。否则第一次进入拾取范围、标签变可见时才排版，
		# 货架商品多的时候会在游玩过程中一顿一顿的。
		info.get_minimum_size()
	if not icon:
		return
	icon.texture = data.texture if data else null
	var uses_placeholder := icon.texture == ItemData.DEFAULT_TEXTURE
	icon.scale = Vector2.ONE
	if uses_placeholder and collision_shape and collision_shape.shape:
		var fit := collision_shape.shape.get_rect().size / icon.texture.get_size().max(Vector2.ONE)
		icon.scale *= minf(fit.x, fit.y)
	icon.self_modulate = _category_tint() if uses_placeholder else Color.WHITE


## 没有美术图时，用板块颜色区分四类商品。
func _category_tint() -> Color:
	if not data:
		return Color.WHITE
	match data.category:
		ItemData.Category.APPLIANCE:
			return Color(0.62, 0.78, 1.0)
		ItemData.Category.DAILY:
			return Color(0.86, 0.86, 0.9)
		ItemData.Category.BAKERY:
			return Color(0.98, 0.76, 0.48)
		_:
			return Color(0.55, 0.9, 0.6)


func set_recollect_cooldown(former_owner: Node, seconds := 0.5) -> void:
	if former_owner == null or seconds <= 0.0:
		_recollect_owner = null
		_recollect_cooldown = 0.0
		return
	_recollect_owner = former_owner
	_recollect_cooldown = seconds
	if not in_flight:
		set_physics_process(true)


func is_pickup_blocked_for(claimant: Node) -> bool:
	return claimant != null and claimant == _recollect_owner and _recollect_cooldown > 0.0


func can_pick_up(from: Vector2, radius: float, claimant: Node = null) -> bool:
	if is_pickup_blocked_for(claimant):
		return false
	return (not in_flight and not is_queued_for_deletion()
		and global_position.distance_squared_to(from) <= radius * radius)


func show_pickup_info(in_range: bool) -> void:
	info.visible = in_range
	if not in_range:
		return
	var bounds := icon.get_global_transform_with_canvas() * icon.get_rect()
	var transform := get_global_transform_with_canvas()
	info.scale = Vector2.ONE / transform.get_scale()
	var origin := Vector2(bounds.get_center().x - info.size.x * 0.5, bounds.position.y - info.size.y - 4)
	var view := get_viewport_rect()
	if origin.y < view.position.y:
		origin.y = bounds.end.y + 4
	info.position = transform.affine_inverse() * origin.clamp(view.position, (view.end - info.size).max(view.position))


func contains_point(world_point: Vector2) -> bool:
	return icon.get_rect().has_point(icon.to_local(world_point))


func launch(velocity: Vector2, rules: Rules) -> void:
	in_flight = true
	freeze = true
	collision_shape.disabled = true
	info.hide()
	icon.rotation = 0.0
	flight_origin = Rules.ground_point(global_position, ground_bounds)
	global_position = flight_origin
	flight_velocity = velocity
	flight_rules = rules
	flight_height = rules.peak_height
	flight_duration = rules.flight_seconds
	_landing_time = flight_duration * Rules.ground_travel_fraction(
		flight_origin, flight_velocity * flight_duration, ground_bounds)
	flight_elapsed = 0.0
	_hit_query.shape = collision_shape.shape
	_hit_query.collision_mask = FLIGHT_MASK
	_hit_query.exclude = [thrower.get_rid()] if is_instance_valid(thrower) else []
	set_physics_process(true)


func flight_position(progress: float, height: float) -> Vector2:
	var point := flight_origin + Rules.arc_offset(flight_velocity * flight_duration, progress, height)
	return Rules.ground_point(point, ground_bounds)


# 使用商品自身的形状。cast_motion 会略过起点已重叠的物体，所以先检查一次起点。
# 命中角色或高货架都返回，由调用方决定要不要触发受击。
func _sweep_flight(start: Vector2, end: Vector2) -> Dictionary:
	var space := get_world_2d().direct_space_state
	var pose := collision_shape.global_transform
	pose.origin += start - global_position
	_hit_query.transform = pose
	_hit_query.motion = Vector2.ZERO
	var overlaps := space.intersect_shape(_hit_query, 1)
	var fraction := 0.0
	var safe_fraction := 0.0
	if overlaps.is_empty():
		var motion := end - start
		if motion.is_zero_approx():
			return {}
		_hit_query.motion = motion
		var sweep := space.cast_motion(_hit_query)
		if sweep[0] >= 1.0:
			return {}
		fraction = sweep[1]
		safe_fraction = maxf(0.0, sweep[0] - LANDING_CLEARANCE / motion.length())
		pose.origin += motion * fraction
		_hit_query.transform = pose
		_hit_query.motion = Vector2.ZERO
		# 扫掠已确认有阻挡。贴边误差可能让接触点的查询返回空，仍应停在安全位置。
		_hit_query.margin = LANDING_CLEARANCE
		overlaps = space.intersect_shape(_hit_query, 1)
		_hit_query.margin = 0.0
	var target: Object = overlaps[0].collider if not overlaps.is_empty() else null
	return {"target": target, "fraction": fraction, "position": start.lerp(end, safe_fraction)}


func _physics_process(delta: float) -> void:
	if not in_flight:
		if _recollect_cooldown > 0.0:
			_recollect_cooldown = maxf(0.0, _recollect_cooldown - delta)
			if _recollect_cooldown <= 0.0:
				_recollect_owner = null
				set_physics_process(false)
		else:
			set_physics_process(false)
		return
	var start := flight_elapsed / flight_duration
	var elapsed := minf(flight_elapsed + delta, _landing_time)
	var end := elapsed / flight_duration
	# 快速投掷可能在一帧内飞完整条抛物线。将每段弦与弧的最大偏差限制在 1 px。
	var steps := maxi(1, ceili((end - start) * sqrt(absf(flight_height))))
	var previous := start
	for step in range(1, steps + 1):
		var next := lerpf(start, end, float(step) / steps)
		# 经过投掷方向上的车、或撞上高货架都算命中，优先处理最早的接触。
		var hit := _sweep_flight(flight_position(previous, 0.0), flight_position(next, 0.0))
		if flight_height != 0.0:
			var arc_hit := _sweep_flight(flight_position(previous, flight_height), flight_position(next, flight_height))
			if not arc_hit.is_empty() and (hit.is_empty() or arc_hit.fraction < hit.fraction):
				hit = arc_hit
		if not hit.is_empty():
			flight_elapsed = lerpf(previous, next, hit.fraction) * flight_duration
			global_position = hit.position
			# 命中角色才砸晕；撞上高货架只是落地。
			if is_instance_valid(hit.target) and hit.target.has_method(&"hit_by_item"):
				hit.target.hit_by_item(data, flight_velocity, flight_rules)
			land()
			return
		previous = next
	flight_elapsed = elapsed
	global_position = flight_position(end, 0.0)
	icon.global_position = flight_position(end, flight_height)
	icon.rotate(deg_to_rad(data.throw_spin_speed) * delta)
	if elapsed >= _landing_time:
		land()


func land() -> void:
	global_position = Rules.ground_point(global_position, ground_bounds)
	icon.position = Vector2.ZERO
	icon.rotation = 0.0
	icon.reset_physics_interpolation()
	in_flight = false
	collision_shape.disabled = false
	freeze = false
	set_physics_process(false)

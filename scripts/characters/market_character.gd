class_name MarketCharacter
extends RigidBody2D

signal stun_started
signal stun_ended
signal recovery_ended

const Interaction := preload("res://scripts/characters/shop_interaction/shop_interaction.gd")
const Item := preload("res://scripts/items/shop_item/shop_item.gd")
const ItemData := preload("res://scripts/items/shop_item/shop_item_data.gd")
const CRUISE_RESPONSE_SECONDS := 0.12

## 老奶与购物车的像素贴图。头顶标记按此节点的可见矩形定位。
@export var icon: Sprite2D
## 角色自带的物品交互组件。空车和车内商品的总重就是这个角色的物理质量。
@export var cart: Interaction
## 购物车的实际圆形碰撞体，用于检测地面商品、计算会车间距和寻路。
@export var body_shape: CollisionShape2D
@export_group("角色物理")
## 持续驾驶时沿输入方向施加的最大力（kg·px/s²）。相同推力下，购物车越重，加速和制动越慢。
@export_range(1.0, 20000.0, 50.0, "or_greater") var drive_force := 6000.0
## 持续驱动的巡航速度上限。接近上限会逐渐收力，弹射和碰撞仍可使车短时超速。
@export_range(1.0, 2000.0, 5.0, "or_greater", "suffix:px/s") var cruise_speed := 480.0
## 玩家按住弹射键或 NPC 向远处商品直线行驶时，蓄满一次弹射所需的秒数。
@export_range(0.01, 3.0, 0.01, "or_greater", "suffix:s") var charge_seconds := 0.6
## 空车满力弹射一次增加的速度。相同拉力下，总重翻倍，获得的速度增量减半。
@export_range(1.0, 2000.0, 1.0, "or_greater", "suffix:px/s") var launch_speed := 600.0
## 每秒自然滑行减少的速度，越小滑得越远。
@export_range(1.0, 3000.0, 1.0, "or_greater", "suffix:px/s²") var deceleration := 450.0

@export_group("穿过地面商品")
## 接触商品期间的速度衰减系数（每秒），按接触商品总重与车重之比缩放。设为 0 关闭额外减速。
@export_range(0.0, 20.0, 0.1, "or_greater") var goods_drag := 4.0
## 同时穿过多件商品时，速度衰减系数的每秒上限，避免货堆把车锁住。
@export_range(0.0, 8.0, 0.1, "or_greater") var max_goods_drag := 2.0
## 以巡航速度经过时给单件商品的横向冲量（kg·px/s）。一次接触只拨一次，越轻的商品滑得越远。
@export_range(0.0, 500.0, 5.0, "or_greater") var goods_side_impulse := 150.0

@export_group("冲撞攻击")
## 主动撞击较轻目标时所需的法向接近速度。等重相撞达到双方门槛时相互弹开。
@export_range(0.0, 2000.0, 5.0, "or_greater", "suffix:px/s") var ram_min_closing_speed: float = ProjectSettings.get_setting("market/cart/stun_closing_speed", 180.0)
## 目标重达本车两倍时的撞晕门槛。按重量比线性插值或外推，最低使用基础门槛。
@export_range(0.0, 2000.0, 5.0, "or_greater", "suffix:px/s") var ram_double_mass_speed := 200.0
## 轻车主动冲撞失败后保留的前向速度比例。正面受阻时先沿车身滑开，再回到出射方向。
@export_range(0.0, 1.0, 0.01) var ram_forward_retention := 0.85
## 侧滑速度与法向接近速度之比的下限。每次接触只抽取一次方向和强度。
@export_range(0.0, 1.0, 0.01) var ram_side_ratio_min := 0.4
## 侧滑速度与法向接近速度之比的上限。
@export_range(0.0, 1.0, 0.01) var ram_side_ratio_max := 0.6
## 本车作为重车排挤轻车时，自身向反方向偏移的速度与轻车侧滑速度之比。
@export_range(0.0, 1.0, 0.01) var ram_heavy_drift := 0.1

@export_group("受击")
## 本车被成功冲撞后的眩晕时长。设为 0 时，冲撞不会使本车眩晕或散落商品。
@export_range(0.0, 10.0, 0.05, "or_greater", "suffix:s") var ram_stun_seconds := 1.0
## 被投掷商品击中时的基础眩晕时间。商品重量带来的额外时间在此基础上累加。
@export_range(0.0, 10.0, 0.05, "or_greater", "suffix:s") var item_stun_base_seconds := 0.4
## 投掷商品每重 1 千克，本车额外眩晕多少秒。
@export_range(0.0, 10.0, 0.01, "or_greater", "suffix:s/kg") var item_stun_seconds_per_kg := 0.35
## 本车被单件商品击中时的眩晕时长上限。设为 0 时，投掷命中不会导致眩晕或散落商品。
@export_range(0.0, 10.0, 0.05, "or_greater", "suffix:s") var item_stun_max_seconds := 2.5
## 本车被投掷商品击晕时，随机掉落件数的下限（含）。库存不足时以实际件数为限。
@export_range(0, 9, 1, "or_greater", "suffix:件") var item_hit_drop_min := 1
## 随机掉落件数的上限（含）。每件库存商品都有同等机会掉落；两端均设为 0 时只眩晕。
@export_range(0, 9, 1, "or_greater", "suffix:件") var item_hit_drop_max := 3
## 解晕后免于再次击晕的秒数。保护期间可以移动和拾取，设为 0 即可在解晕后立刻再次受击。
@export_range(0.0, 10.0, 0.1, "or_greater", "suffix:s") var recovery_seconds := 2.5

var stun_left := 0.0
var recovery_left := 0.0
# 旧场景保存的固定件数按相同的上下限加载。
var item_hit_drop_count: int:
	get: return item_hit_drop_max
	set(value):
		item_hit_drop_min = maxi(0, value)
		item_hit_drop_max = item_hit_drop_min
var _previous_contacts: Array[int] = []
var _slide_past: MarketCharacter
var _slide_exit := Vector2.ZERO
var _slide_course := Vector2.ZERO
var _slide_speed := 0.0
var _shoved_goods: Dictionary[int, bool] = {}
var _next_center_side := 1.0
var _previous_center := Vector2.INF
var _previous_speed := 0.0
var _goods_query := PhysicsShapeQueryParameters2D.new()


func _ready() -> void:
	_goods_query.collision_mask = 2 # 地面商品层
	_goods_query.shape = body_shape.shape
	cart.inventory_changed.connect(_update_mass)
	_update_mass()


func _update_mass() -> void:
	mass = cart.cart_weight()


func speed_at_current_load(empty_cart_speed: float) -> float:
	return empty_cart_speed * cart.empty_cart_weight / mass


func cart_radius() -> float:
	var axes := body_shape.global_transform.get_scale().abs()
	return (body_shape.shape as CircleShape2D).radius * maxf(axes.x, axes.y)


func _cross_ground_goods(state: PhysicsDirectBodyState2D) -> void:
	var pose := state.transform * body_shape.transform
	var center := pose.origin
	var speed := state.linear_velocity.length()
	var start := _previous_center
	# 开局布置或测试传送不应拨开沿途商品。
	if not start.is_finite() or start.distance_to(center) > maxf(speed, _previous_speed) * state.step * 2.0 + 2.0:
		start = center
		_shoved_goods.clear()
	_previous_center = center
	_previous_speed = speed
	var steps := maxi(1, ceili(start.distance_to(center) / cart_radius()))
	var heading := state.linear_velocity.normalized()
	for i in range(1, steps + 1):
		pose.origin = start.lerp(center, float(i) / steps)
		var touching: Dictionary[int, bool] = {}
		var combined_mass := 0.0
		for item in _ground_goods_at(state.get_space_state(), pose):
			var id := item.get_instance_id()
			combined_mass += item.mass
			var shoved: bool = _shoved_goods.get(id, false)
			if not shoved and speed > 1.0 and not pending_pickup(item):
				_brush_aside(item, pose.origin, heading, speed)
				shoved = true
			touching[id] = shoved
		_shoved_goods = touching
		var drag := minf(max_goods_drag, goods_drag * combined_mass / mass)
		state.linear_velocity *= exp(-drag * state.step / steps)


func _ground_goods_at(space: PhysicsDirectSpaceState2D, pose: Transform2D) -> Array[Item]:
	_goods_query.transform = pose
	var goods: Array[Item] = []
	var excluded: Array[RID] = []
	while true:
		_goods_query.exclude = excluded
		var hits := space.intersect_shape(_goods_query, 32)
		for hit in hits:
			var item := hit.collider as Item
			if hit.rid in excluded:
				continue
			excluded.append(hit.rid)
			if item and not item.in_flight and not item.is_queued_for_deletion() and not item.shelf_bound:
				goods.append(item)
		if hits.size() < 32:
			break
	return goods


func _brush_aside(item: Item, center: Vector2, heading: Vector2, speed: float) -> void:
	var side := Vector2(-heading.y, heading.x)
	var offset := side.dot(item.global_position - center)
	var sign_side := signf(offset)
	if absf(offset) < 0.5:
		sign_side = _next_center_side
		_next_center_side *= -1
	item.apply_central_impulse(side * sign_side * goods_side_impulse * minf(speed / cruise_speed, 2.0))


func pending_pickup(_item: Item) -> bool:
	return false


## 输入向量指定这一帧唯一的推力方向和油门大小，较低的速度目标用于巡场和接近商品。
func drive(input: Vector2, delta: float, target_speed := INF) -> void:
	if freeze or stun_left > 0.0 or input.is_zero_approx():
		return
	var force := input.limit_length(1.0) * drive_force
	var speed := linear_velocity.length()
	var speed_gain := (linear_velocity + force * (delta / mass)).length() - speed
	# 巡航时只补偿滑行阻力；反向制动仍可用满推力。
	var limit := minf(cruise_speed, target_speed)
	var allowed_gain := maxf(0.0, deceleration + (limit - speed) / CRUISE_RESPONSE_SECONDS) * delta
	if speed_gain > allowed_gain:
		force *= allowed_gain / speed_gain
	apply_central_force(force)


func launch(direction: Vector2, strength: float) -> void:
	if not freeze and stun_left <= 0.0:
		var speed_change := speed_at_current_load(launch_speed) * clampf(strength, 0.0, 1.0)
		apply_central_impulse(direction.normalized() * speed_change * mass)


func _integrate_forces(state: PhysicsDirectBodyState2D) -> void:
	_follow_slide(state)
	_cross_ground_goods(state)
	state.linear_velocity = state.linear_velocity.move_toward(Vector2.ZERO, deceleration * state.step)
	if state.get_contact_count() == 0:
		_previous_contacts.clear()
		return
	var contacts: Array[int] = []
	for index in state.get_contact_count():
		var other := state.get_contact_collider_object(index) as MarketCharacter
		if not other or get_instance_id() >= other.get_instance_id():
			continue
		var id := other.get_instance_id()
		if id in contacts:
			continue
		contacts.append(id)
		if id in _previous_contacts or not vulnerable() or not other.vulnerable():
			continue
		# Contact velocities describe the impact before the solver equalizes the speeds.
		var normal := state.get_contact_local_normal(index)
		_resolve_ram(other, -normal, state.get_contact_local_velocity_at_position(index),
			state.get_contact_collider_velocity_at_position(index))
	_previous_contacts = contacts


func ram_speed_required(target_mass: float) -> float:
	var excess_weight := maxf(0.0, target_mass / mass - 1.0)
	return ram_min_closing_speed + excess_weight * maxf(0.0, ram_double_mass_speed - ram_min_closing_speed)


func leads_impact(other: MarketCharacter, own_approach: float, other_approach: float) -> bool:
	if is_equal_approx(own_approach, other_approach):
		return mass > other.mass
	return own_approach > other_approach


func _resolve_ram(other: MarketCharacter, axis: Vector2, own_before: Vector2, other_before: Vector2) -> void:
	var own_approach := own_before.dot(axis)
	var other_approach := other_before.dot(-axis)
	var closing := own_approach + other_approach
	if closing <= 0.0:
		return
	if is_equal_approx(mass, other.mass):
		if closing >= maxf(ram_min_closing_speed, other.ram_min_closing_speed):
			_repel_pair.call_deferred(other, -axis * mass * minf(closing * 0.25, 160.0))
		return
	if leads_impact(other, own_approach, other_approach):
		_ram_into(other, axis, own_before, other_before, closing)
	else:
		other._ram_into(self, -axis, other_before, own_before, closing)


func _ram_into(defender: MarketCharacter, axis: Vector2, before: Vector2, defender_before: Vector2, closing: float) -> void:
	if closing >= ram_speed_required(defender.mass):
		defender.stun.call_deferred(defender.ram_stun_seconds)
	elif mass < defender.mass:
		_slide_by.call_deferred(defender, axis, before, defender_before, closing)


func _slide_by(heavy: MarketCharacter, axis: Vector2, before: Vector2, heavy_before: Vector2, closing: float) -> void:
	if not is_instance_valid(heavy) or not vulnerable() or not heavy.vulnerable():
		return
	var rng := cart.spill_rng
	var ratio := rng.randf_range(minf(ram_side_ratio_min, ram_side_ratio_max), maxf(ram_side_ratio_min, ram_side_ratio_max))
	var side := before.normalized().orthogonal() * (1.0 if rng.randi_range(0, 1) else -1.0)
	var side_speed := side * closing * ratio
	var heavy_delta := -side_speed * heavy.ram_heavy_drift
	var relative_exit := before * ram_forward_retention + side_speed - (heavy_before + heavy_delta)
	# 从两车实测速度变化中取共同的法向、切向冲量，只撤回这一对车传递的动量。
	var tangent_axis := (before - heavy_before).slide(axis).normalized()
	var given := (before - linear_velocity) * mass
	var received := (heavy.linear_velocity - heavy_before) * heavy.mass
	var normal_impulse := minf(closing / (1.0 / mass + 1.0 / heavy.mass), minf(given.dot(axis), received.dot(axis)))
	var friction_impulse := minf(given.dot(tangent_axis), received.dot(tangent_axis))
	var transfer := axis * maxf(0.0, normal_impulse) + tangent_axis * maxf(0.0, friction_impulse)
	heavy.apply_central_impulse(heavy_delta * heavy.mass - transfer)
	_slide_past = null
	var course := relative_exit
	if relative_exit.dot(axis) > 0.0:
		course = relative_exit.slide(axis)
		if not side_speed.is_zero_approx():
			var tangent := axis.orthogonal()
			if tangent.dot(relative_exit) < 0.0:
				tangent = -tangent
			_slide_past = heavy
			_slide_exit = relative_exit.normalized()
			_slide_course = tangent
			_slide_speed = relative_exit.length()
			course = tangent * _slide_speed
	apply_central_impulse((heavy_before + heavy_delta + course - before) * mass + transfer)


func _follow_slide(state: PhysicsDirectBodyState2D) -> void:
	if not is_instance_valid(_slide_past):
		return
	var offset := state.transform.origin - _slide_past.global_position
	var along := (state.linear_velocity - _slide_past.linear_velocity).dot(_slide_course)
	var reach := cart_radius() + _slide_past.cart_radius() + 2.0
	if not vulnerable() or _slide_past.freeze or along <= 0.0:
		_slide_past = null
		return
	# 只有被车身挡住的这一小段沿圆形碰撞体转向，绕开后恢复带侧向分量的出射方向。
	var direction := _slide_exit
	if offset.dot(_slide_exit) < 0.0 and offset.length_squared() <= reach * reach:
		direction = offset.normalized().orthogonal()
		if direction.dot(_slide_course) < 0.0:
			direction = -direction
	else:
		_slide_past = null
	state.linear_velocity += (direction - _slide_course) * minf(along, _slide_speed)
	_slide_course = direction


func _repel_pair(other: MarketCharacter, impulse: Vector2) -> void:
	if is_instance_valid(other) and vulnerable() and other.vulnerable():
		apply_central_impulse(impulse)
		other.apply_central_impulse(-impulse)


func vulnerable() -> bool:
	return not freeze and stun_left <= 0.0 and recovery_left <= 0.0


func stun_seconds(weight: float) -> float:
	return minf(item_stun_base_seconds + item_stun_seconds_per_kg * maxf(weight, 0.0), item_stun_max_seconds)


func item_hit_drop_range() -> Vector2i:
	var count := cart.held_items.size()
	return Vector2i(clampi(mini(item_hit_drop_min, item_hit_drop_max), 0, count),
		clampi(maxi(item_hit_drop_min, item_hit_drop_max), 0, count))


func hit_by_item(data: ItemData) -> void:
	if _start_stun(stun_seconds(data.weight)):
		var limits := item_hit_drop_range()
		var count := limits.x if limits.x == limits.y else cart.spill_rng.randi_range(limits.x, limits.y)
		cart.spill_items(count)


func stun(seconds: float) -> void:
	if _start_stun(seconds):
		cart.spill_all()


func _start_stun(seconds: float) -> bool:
	if seconds <= 0.0 or not vulnerable():
		return false
	_slide_past = null
	stun_left = seconds
	stun_started.emit()
	return true


func _physics_process(delta: float) -> void:
	if freeze:
		return
	if stun_left > 0.0:
		stun_left = maxf(0.0, stun_left - delta)
		if stun_left == 0.0:
			recovery_left = recovery_seconds
			stun_ended.emit()
	elif recovery_left > 0.0:
		recovery_left = maxf(0.0, recovery_left - delta)
		if recovery_left == 0.0:
			recovery_ended.emit()

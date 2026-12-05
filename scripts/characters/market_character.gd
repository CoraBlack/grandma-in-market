class_name MarketCharacter
extends RigidBody2D

signal stun_started
signal stun_ended
signal recovery_ended

const Interaction := preload("res://scripts/characters/shop_interaction/shop_interaction.gd")
const Item := preload("res://scripts/items/shop_item/shop_item.gd")
const ItemData := preload("res://scripts/items/shop_item/shop_item_data.gd")
const RamRules := preload("res://scripts/characters/cart_ram_rules.gd")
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
## 玩家与 NPC 共用的冲击力、眩晕和侧滑参数。
@export var ram_rules: RamRules

@export_group("受击")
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
			if item and not item.in_flight and not item.is_queued_for_deletion():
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


func _resolve_ram(other: MarketCharacter, axis: Vector2, own_before: Vector2, other_before: Vector2) -> void:
	var own_approach := own_before.dot(axis)
	var other_approach := other_before.dot(-axis)
	if ram_rules.leads(mass, other.mass, own_approach, other_approach):
		_ram_into(other, axis, own_before, other_before)
	else:
		other._ram_into(self, -axis, other_before, own_before)


func _ram_into(defender: MarketCharacter, axis: Vector2, before: Vector2, defender_before: Vector2) -> void:
	var own_approach := before.dot(axis)
	var other_approach := defender_before.dot(-axis)
	var closing := own_approach + other_approach
	var ratio := ram_rules.power_ratio(mass, defender.mass, own_approach, other_approach)
	var result := ram_rules.outcome(closing, ratio)
	match result:
		RamRules.Outcome.STUN:
			defender.stun.call_deferred(ram_rules.stun_duration(closing, ratio))
		RamRules.Outcome.BOTH_SLIDE, RamRules.Outcome.ATTACKER_SLIDES:
			_slide_apart.call_deferred(defender, axis, before, defender_before, closing, result)


func _slide_apart(other: MarketCharacter, axis: Vector2, before: Vector2, other_before: Vector2,
		closing: float, result: RamRules.Outcome) -> void:
	if not is_instance_valid(other) or not vulnerable() or not other.vulnerable():
		return
	var tangent := axis.orthogonal()
	var sideways := (before - other_before).dot(tangent)
	if absf(sideways) < 0.01:
		if cart.spill_rng.randi_range(0, 1) == 0:
			tangent = -tangent
	elif sideways < 0.0:
		tangent = -tangent
	var separation := -axis * closing * ram_rules.separation_ratio
	var reduced_mass := mass * other.mass / (mass + other.mass)
	if result == RamRules.Outcome.BOTH_SLIDE:
		var impulse := (tangent * closing * ram_rules.mutual_slide_ratio + separation) * reduced_mass
		apply_central_impulse(impulse)
		other.apply_central_impulse(-impulse)
		return

	# 撤回本次碰撞已经传给守方的冲量，保留同时来自墙或第三辆车的推力。
	var given := (before - linear_velocity) * mass
	var received := (other.linear_velocity - other_before) * other.mass
	var normal_impulse := clampf(minf(given.dot(axis), received.dot(axis)), 0.0, closing * reduced_mass)
	var friction_impulse := maxf(0.0, minf(given.dot(tangent), received.dot(tangent)))
	var transfer := axis * normal_impulse + tangent * friction_impulse
	other.apply_central_impulse(-transfer)
	var deflection := tangent * closing * ram_rules.weak_slide_ratio + separation - axis * closing
	apply_central_impulse(transfer + deflection * mass)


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

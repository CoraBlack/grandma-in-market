class_name MarketCharacter
extends RigidBody2D

signal stun_started
signal stun_ended
signal recovery_ended

const Interaction := preload("res://scripts/characters/shop_interaction/shop_interaction.gd")
const ItemData := preload("res://scripts/items/shop_item/shop_item_data.gd")
const CRUISE_RESPONSE_SECONDS := 0.12

## 老奶与购物车的像素贴图。头顶标记按此节点的可见矩形定位。
@export var icon: Sprite2D
## 角色自带的物品交互组件。空车和车内商品的总重就是这个角色的物理质量。
@export var cart: Interaction
@export_group("角色物理")
## 持续驾驶时沿输入方向施加的最大力（kg·px/s²）。相同推力下，购物车越重，加速和制动越慢。
@export_range(1.0, 20000.0, 50.0, "or_greater") var drive_force := 6000.0
## 持续驱动的巡航速度上限。接近上限会逐渐收力，弹射和碰撞仍可使车短时超速。
@export_range(1.0, 2000.0, 5.0, "or_greater", "suffix:px/s") var cruise_speed := 480.0
## 玩家按住空格或 NPC 向远处商品直线行驶时，蓄满一次弹射所需的秒数。
@export_range(0.01, 3.0, 0.01, "or_greater", "suffix:s") var charge_seconds := 0.6
## 空车满力弹射一次增加的速度。相同拉力下，总重翻倍，获得的速度增量减半。
@export_range(1.0, 2000.0, 1.0, "or_greater", "suffix:px/s") var launch_speed := 600.0
## 每秒自然滑行减少的速度，越小滑得越远。
@export_range(1.0, 3000.0, 1.0, "or_greater", "suffix:px/s²") var deceleration := 450.0

@export_group("冲撞攻击")
## 本车较重时，能撞晕轻车所需的最低法向相对速度。两车等重时，达到双方门槛才会相互弹开。
@export_range(0.0, 2000.0, 5.0, "or_greater", "suffix:px/s") var ram_min_closing_speed: float = ProjectSettings.get_setting("market/cart/stun_closing_speed", 180.0)

@export_group("受击")
## 本车被更重的购物车撞晕的时长。设为 0 时，此类碰撞不会导致眩晕或散落商品。
@export_range(0.0, 10.0, 0.05, "or_greater", "suffix:s") var ram_stun_seconds := 1.0
## 被投掷商品击中时的基础眩晕时间。商品重量带来的额外时间在此基础上累加。
@export_range(0.0, 10.0, 0.05, "or_greater", "suffix:s") var item_stun_base_seconds := 0.4
## 投掷商品每重 1 千克，本车额外眩晕多少秒。
@export_range(0.0, 10.0, 0.01, "or_greater", "suffix:s/kg") var item_stun_seconds_per_kg := 0.35
## 本车被单件商品击中时的眩晕时长上限。设为 0 时，投掷命中不会导致眩晕或散落商品。
@export_range(0.0, 10.0, 0.05, "or_greater", "suffix:s") var item_stun_max_seconds := 2.5
## 解晕后免于再次击晕的秒数。保护期间可以移动和拾取，设为 0 即可在解晕后立刻再次受击。
@export_range(0.0, 10.0, 0.1, "or_greater", "suffix:s") var recovery_seconds := 2.5

var stun_left := 0.0
var recovery_left := 0.0
var _previous_contacts: Array[int] = []


func _ready() -> void:
	cart.inventory_changed.connect(_update_mass)
	_update_mass()


func _update_mass() -> void:
	mass = cart.cart_weight()


func speed_at_current_load(empty_cart_speed: float) -> float:
	return empty_cart_speed * cart.empty_cart_weight / mass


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
		var relative := state.get_contact_collider_velocity_at_position(index) - state.get_contact_local_velocity_at_position(index)
		var closing_speed := relative.dot(normal)
		if closing_speed <= 0.0:
			continue
		# Spilling cargo creates physics bodies; finish the physics callback first.
		if is_equal_approx(mass, other.mass):
			if closing_speed >= maxf(ram_min_closing_speed, other.ram_min_closing_speed):
				var impulse := normal * mass * minf(closing_speed * 0.25, 160.0)
				_repel_pair.call_deferred(other, impulse)
		else:
			var heavier := self if mass > other.mass else other
			var lighter := other if heavier == self else self
			if closing_speed >= heavier.ram_min_closing_speed:
				lighter.stun.call_deferred(lighter.ram_stun_seconds)
	_previous_contacts = contacts


func _repel_pair(other: MarketCharacter, impulse: Vector2) -> void:
	if is_instance_valid(other) and vulnerable() and other.vulnerable():
		apply_central_impulse(impulse)
		other.apply_central_impulse(-impulse)


func vulnerable() -> bool:
	return not freeze and stun_left <= 0.0 and recovery_left <= 0.0


func stun_seconds(weight: float) -> float:
	return minf(item_stun_base_seconds + item_stun_seconds_per_kg * maxf(weight, 0.0), item_stun_max_seconds)


func hit_by_item(data: ItemData) -> void:
	stun(stun_seconds(data.weight))


func stun(seconds: float) -> void:
	if seconds > 0.0 and vulnerable():
		stun_left = seconds
		stun_started.emit()
		cart.spill_all()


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

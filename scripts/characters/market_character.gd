class_name MarketCharacter
extends RigidBody2D

signal stun_started
signal stun_ended
signal recovery_ended
signal launched(direction: Vector2, strength: float)
signal hit_stunned(data: ItemData)
signal ram_stunned(rammer: MarketCharacter)
signal ram_slid(other: MarketCharacter)
signal puddle_slipped

const Sound := preload("res://scripts/characters/character_audio.gd")
const Interaction := preload("res://scripts/characters/shop_interaction/shop_interaction.gd")
const Train := preload("res://scripts/characters/cart_train/cart_train.gd")
const Item := preload("res://scripts/items/shop_item/shop_item.gd")
const ItemData := preload("res://scripts/items/shop_item/shop_item_data.gd")
const RamRules := preload("res://scripts/characters/cart_ram_rules.gd")
const Puddles := preload("res://scripts/map/puddles.gd")
const PUSHABLE_PROPS := &"pushable_props"
const CRUISE_RESPONSE_SECONDS := 0.12
const HEADING_TURN_SPEED := 18.0
const STUNNED_HEAD_FRAMES: Array[Texture2D] = [
	preload("res://asserts/texture/charactor/parts/shared/stunned/head_stunned_01.png"),
	preload("res://asserts/texture/charactor/parts/shared/stunned/head_stunned_02.png"),
	preload("res://asserts/texture/charactor/parts/shared/stunned/head_stunned_03.png"),
	preload("res://asserts/texture/charactor/parts/shared/stunned/head_stunned_04.png"),
]

## 四层共用的镜像中心。
@export var visual_root: Node2D
## 购物车是最底层，它的 32 × 32 画布也用于定位头顶标记。
@export var icon: Sprite2D
@export var outfit_sprite: Sprite2D
## 共享头部精灵：正常时显示原画，眩晕期间循环切换 4 帧晕眩贴图。
@export var head_sprite: Sprite2D
## 角色自带的物品交互组件。空车和车内商品的总重就是这个角色的物理质量。
@export var cart: Interaction
## 角色身后的链式购物车车厢组件，玩家与 NPC 共用。
@export var cart_train: Train
## 购物车的实际圆形碰撞体，用于检测地面商品、计算会车间距和寻路。
@export var body_shape: CollisionShape2D
## 水平实速超过此值才更新朝向，静止或竖直滑行时保留朝向。
@export_range(0.0, 50.0, 0.1, "or_greater", "suffix:px/s") var facing_deadzone := 1.0
@export_group("角色物理")
## 持续驾驶时沿输入方向施加的最大力（kg·px/s²）。相同推力下，购物车越重，加速和制动越慢。
@export_range(1.0, 20000.0, 50.0, "or_greater") var drive_force := 8000.0
## 持续驱动的巡航速度上限。接近上限会逐渐收力，弹射和碰撞仍可使车短时超速。
@export_range(1.0, 2000.0, 5.0, "or_greater", "suffix:px/s") var cruise_speed := 480.0
## 玩家按住弹射键或 NPC 向远处商品直线行驶时，蓄满一次弹射所需的秒数。
@export_range(0.01, 3.0, 0.01, "or_greater", "suffix:s") var charge_seconds := 0.6
## 空车满力弹射一次增加的速度。相同拉力下，总重翻倍，获得的速度增量减半。
@export_range(1.0, 2000.0, 1.0, "or_greater", "suffix:px/s") var launch_speed := 600.0
## 每秒自然滑行减少的速度，越小滑得越远。
@export_range(1.0, 3000.0, 1.0, "or_greater", "suffix:px/s²") var deceleration := 450.0

## 额外总重（子车厢 + 全部货物）对巡航速度上限的衰减系数。
@export_range(0.0, 5.0, 0.05, "or_greater") var load_slowdown_factor := 0.22
## 挂满车厢与重物时的巡航移速保底比例，避免重车完全走不动。
@export_range(0.1, 1.0, 0.05) var min_load_speed_ratio := 0.55
## 极重负载下弹射增量的保底比例（相对于空车弹射速度）。
@export_range(0.1, 1.0, 0.05) var min_launch_speed_ratio := 0.35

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
## 解晕后免于再次击晕的秒数。保护期间可以移动和拾取，设为 0 即可在解晕后立刻再次受击。
@export_range(0.0, 10.0, 0.1, "or_greater", "suffix:s") var recovery_seconds := 2.5
## 是否允许被投掷商品砸晕（教学分步防误触用，默认开启）。
@export var allow_item_stun := true
## 是否允许被其他角色冲撞撞晕（教学分步防误触用，默认开启）。
@export var allow_ram_stun := true
## 眩晕期间头部四帧动画的播放帧率。
@export_range(1.0, 30.0, 0.5, "or_greater", "suffix:fps") var stun_anim_fps := 8.0

@export_group("生鲜区积水")
## 触发积水踩水加速所需的已占背包格数阈值（< 此值进水按低载判定滑倒）。
@export_range(1, 32, 1) var puddle_high_load_slots := 5
## 高载踩水时的移速与推力倍率。
@export_range(1.0, 3.0, 0.05) var puddle_speed_multiplier := 1.35
## 低载进水时每次经过的滑倒概率（0..1）。
@export_range(0.0, 1.0, 0.05) var puddle_slip_chance := 0.2
## 低载进水滑倒的眩晕秒数。
@export_range(0.0, 5.0, 0.1, "or_greater", "suffix:s") var puddle_slip_stun_seconds := 1.0
## 低载进水滑倒掉落的背包商品件数。
@export_range(0, 8, 1) var puddle_slip_drop_count := 1
## 滑倒后的免滑倒冷却秒数。
@export_range(0.0, 15.0, 0.5, "or_greater", "suffix:s") var puddle_slip_cooldown := 5.0

var stun_left := 0.0
var recovery_left := 0.0
var in_puddle := false
var puddle_slip_cooldown_left := 0.0
var puddle_rng := RandomNumberGenerator.new()
var travel_heading := Vector2.LEFT
## 收银台结算累计（局内可多次收银，金额单位：分）。
var settled_base_cents := 0
var settled_score_cents := 0
var settled_event_adjustment_cents := 0
var settled_item_count := 0
var checkout_count := 0
var settled_items: Array[ItemData] = []
var _previous_contacts: Array[int] = []
var _shoved_goods: Dictionary[int, bool] = {}
var _next_center_side := 1.0
var _previous_center := Vector2.INF
var _previous_speed := 0.0
var _goods_query := PhysicsShapeQueryParameters2D.new()
var _normal_head_texture: Texture2D
var _stun_anim_elapsed := 0.0
var _stun_frame_index := -1
var _puddle_roll_done := false


func _ready() -> void:
	puddle_rng.randomize()
	_goods_query.collision_mask = 2 # 地面商品层
	_goods_query.shape = body_shape.shape
	if head_sprite:
		_normal_head_texture = head_sprite.texture
	if cart_train and not cart.cart_train:
		cart.cart_train = cart_train
	cart.inventory_changed.connect(_update_mass)
	_update_mass()


## 可只传入服装或购物车贴图。共享的头和手始终沿用角色原画。
func set_appearance(outfit_texture: Texture2D = null, cart_texture: Texture2D = null) -> void:
	if outfit_texture:
		outfit_sprite.texture = outfit_texture
	if cart_texture:
		icon.texture = cart_texture


## 记一次有效收银：累计基础价值、最终收益、件数、次数与商品明细。
func add_settlement(base_cents: int, score_cents: int, item_count: int, items: Array[ItemData] = [],
		event_adjustment_cents := 0) -> void:
	settled_base_cents += base_cents
	settled_score_cents += score_cents
	settled_event_adjustment_cents += event_adjustment_cents
	settled_item_count += item_count
	checkout_count += 1
	for data in items:
		if data:
			settled_items.append(data)


## 按商品名汇总已收银商品明细，保留首次出现顺序，供小票展示。
func settled_item_summary() -> Array[Dictionary]:
	var order: Array[String] = []
	var grouped: Dictionary = {}
	for data in settled_items:
		if not data:
			continue
		var key := data.item_name
		var cents := data.savings_cents()
		if not grouped.has(key):
			order.append(key)
			grouped[key] = {
				"name": key,
				"count": 0,
				"total_cents": 0,
			}
		grouped[key]["count"] = int(grouped[key]["count"]) + 1
		grouped[key]["total_cents"] = int(grouped[key]["total_cents"]) + cents
	var summary: Array[Dictionary] = []
	for key in order:
		summary.append(grouped[key])
	return summary


## 局末/联机使用的结算记录，字段与策划案 §2.4.3 对齐。
func settlement_record(player_id: int) -> Dictionary:
	return {
		"player_id": player_id,
		"portrait_path": _normal_head_texture.resource_path if _normal_head_texture else "",
		"total_value": settled_base_cents,
		"bonus_value": settled_score_cents - settled_base_cents,
		"final_score": settled_score_cents,
		"item_count": settled_item_count,
		"checkout_count": checkout_count,
	}


func _update_mass() -> void:
	mass = cart.own_cart_weight()


func total_train_weight() -> float:
	return cart.cart_weight()


func is_puddle_high_load() -> bool:
	return cart != null and cart.used_slots() >= puddle_high_load_slots


func puddle_speed_factor() -> float:
	return puddle_speed_multiplier if (in_puddle and is_puddle_high_load()) else 1.0


func effective_cruise_speed() -> float:
	var base := maxf(cart.empty_cart_weight, 0.1)
	var extra_ratio := maxf(0.0, total_train_weight() - base) / base
	var ratio := maxf(min_load_speed_ratio, 1.0 / (1.0 + load_slowdown_factor * extra_ratio))
	return cruise_speed * ratio * puddle_speed_factor()


func speed_at_current_load(empty_cart_speed: float) -> float:
	var ratio := maxf(min_launch_speed_ratio, cart.empty_cart_weight / maxf(total_train_weight(), 0.1))
	return empty_cart_speed * ratio


func cart_radius() -> float:
	var axes := body_shape.global_transform.get_scale().abs()
	return (body_shape.shape as CircleShape2D).radius * maxf(axes.x, axes.y)


func front_anchor_global() -> Vector2:
	return body_shape.global_position + travel_heading * cart_radius()


func rear_anchor_global() -> Vector2:
	return body_shape.global_position - travel_heading * cart_radius()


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
		for item in ground_goods_at(state.get_space_state(), _goods_query, pose):
			var id := item.get_instance_id()
			combined_mass += item.mass
			var shoved: bool = _shoved_goods.get(id, false)
			if not shoved and speed > 1.0 and not (item is Item and pending_pickup(item as Item)):
				_brush_aside(item, pose.origin, heading, speed)
				shoved = true
			touching[id] = shoved
		_shoved_goods = touching
		var drag := minf(max_goods_drag, goods_drag * combined_mass / mass)
		state.linear_velocity *= exp(-drag * state.step / steps)


## 商品和地面摆件共用可穿过的物理层，由车头和副车读取重叠并施加阻力。
static func ground_goods_at(space: PhysicsDirectSpaceState2D, query: PhysicsShapeQueryParameters2D,
		pose: Transform2D) -> Array[RigidBody2D]:
	query.transform = pose
	var goods: Array[RigidBody2D] = []
	var excluded: Array[RID] = []
	while true:
		query.exclude = excluded
		var hits := space.intersect_shape(query, 32)
		for hit in hits:
			if hit.rid in excluded:
				continue
			excluded.append(hit.rid)
			var body := hit.collider as RigidBody2D
			if not body or body.is_queued_for_deletion():
				continue
			var item := body as Item
			if body.is_in_group(PUSHABLE_PROPS) or (item and not item.in_flight and not item.shelf_bound):
				goods.append(body)
		if hits.size() < 32:
			break
	return goods


func _brush_aside(item: RigidBody2D, center: Vector2, heading: Vector2, speed: float) -> void:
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
	var desired_angle := input.angle()
	if linear_velocity.length() > facing_deadzone * 4.0 and linear_velocity.dot(input) > 0.0:
		desired_angle = linear_velocity.angle()
	travel_heading = Vector2.from_angle(
		rotate_toward(travel_heading.angle(), desired_angle, HEADING_TURN_SPEED * delta)
	)
	var boost := puddle_speed_factor()
	var compensation := maxf(0.0, mass - cart.empty_cart_weight) * deceleration
	var force := input.limit_length(1.0) * (drive_force * boost + compensation)
	var speed := linear_velocity.length()
	var speed_gain := (linear_velocity + force * (delta / mass)).length() - speed
	# 巡航时只补偿滑行阻力；反向制动仍可用满推力。
	var limit := minf(effective_cruise_speed(), target_speed)
	var extra_drag := (cart_train.attached_drag_force() / mass) if cart_train else 0.0
	var allowed_gain := maxf(0.0, deceleration + extra_drag + (limit - speed) / CRUISE_RESPONSE_SECONDS) * delta
	if speed_gain > allowed_gain:
		force *= allowed_gain / speed_gain
	apply_central_force(force)


func launch(direction: Vector2, strength: float) -> void:
	if not freeze and stun_left <= 0.0:
		var speed_change := speed_at_current_load(launch_speed) * clampf(strength, 0.0, 1.0)
		if speed_change > 0.0 and not direction.is_zero_approx():
			travel_heading = direction.normalized()
			var velocity_boost := travel_heading * speed_change
			apply_central_impulse(velocity_boost * mass)
			# 同步为尾接子车厢施加等速度冲量，避免重车弹射时因牵引分摊出现二次减速。
			if cart_train:
				for sub_cart in cart_train.sub_carts:
					if is_instance_valid(sub_cart) and not sub_cart.freeze:
						sub_cart.apply_central_impulse(velocity_boost * sub_cart.mass)
			cart.sfx.play(Sound.Cue.DASH)
			launched.emit(travel_heading, clampf(strength, 0.0, 1.0))


func _update_facing(horizontal_speed: float) -> void:
	if freeze or stun_left > 0.0 or absf(horizontal_speed) <= facing_deadzone:
		return
	if (horizontal_speed > 0.0) != (visual_root.transform.determinant() < 0.0):
		visual_root.transform = visual_root.transform * Transform2D.FLIP_X


func _integrate_forces(state: PhysicsDirectBodyState2D) -> void:
	_cross_ground_goods(state)
	state.linear_velocity = state.linear_velocity.move_toward(Vector2.ZERO, deceleration * state.step)
	# 仅在前向滑行时微调朝向，避免停车或被后车轻拉时朝向 180° 翻转。
	if (not freeze and stun_left <= 0.0 and state.linear_velocity.length() > facing_deadzone * 10.0
			and state.linear_velocity.dot(travel_heading) > 0.0):
		travel_heading = Vector2.from_angle(
			rotate_toward(travel_heading.angle(), state.linear_velocity.angle(), HEADING_TURN_SPEED * state.step)
		)
	_update_facing(state.linear_velocity.x)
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
	if not ram_rules or not other.ram_rules:
		return
	var own_approach := own_before.dot(axis)
	var other_approach := other_before.dot(-axis)
	if ram_rules.leads(total_train_weight(), other.total_train_weight(), own_approach, other_approach):
		_ram_into(other, axis, own_before, other_before)
	else:
		other._ram_into(self, -axis, other_before, own_before)


func _ram_into(defender: MarketCharacter, axis: Vector2, before: Vector2, defender_before: Vector2) -> void:
	var own_approach := before.dot(axis)
	var other_approach := defender_before.dot(-axis)
	var closing := own_approach + other_approach
	var ratio := ram_rules.power_ratio(total_train_weight(), defender.total_train_weight(), own_approach, other_approach)
	var result := ram_rules.outcome(closing, ratio)
	match result:
		RamRules.Outcome.STUN:
			defender.stun.call_deferred(ram_rules.stun_duration(closing, ratio), self)
		RamRules.Outcome.BOTH_SLIDE, RamRules.Outcome.ATTACKER_SLIDES:
			_slide_apart.call_deferred(defender, axis, before, defender_before, closing, result)


func _slide_apart(other: MarketCharacter, axis: Vector2, before: Vector2, other_before: Vector2,
		closing: float, result: RamRules.Outcome) -> void:
	if not is_instance_valid(other) or not vulnerable() or not other.vulnerable():
		return
	_play_contact(other, Sound.Cue.SIDE_PUSH)
	ram_slid.emit(other)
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


func hit_by_item(data: ItemData, item_velocity: Vector2, rules: Interaction.Rules) -> void:
	if not allow_item_stun:
		return
	if _start_stun(rules.stun_seconds(data.weight, item_velocity - linear_velocity)):
		var limits := rules.drop_range(data.weight, cart.held_items.size())
		var count := limits.x if limits.x == limits.y else cart.spill_rng.randi_range(limits.x, limits.y)
		cart.spill_items(count)
		hit_stunned.emit(data)


func _play_contact(other: MarketCharacter, cue: Sound.Cue) -> void:
	var source := other.cart.sfx if other.cart.sfx.local_player else cart.sfx
	source.play(cue)


func stun(seconds: float, rammer: MarketCharacter = null) -> void:
	if rammer != null and not allow_ram_stun:
		return
	if _start_stun(seconds):
		if is_instance_valid(rammer):
			_play_contact(rammer, Sound.Cue.RAM_HIT)
			ram_stunned.emit(rammer)
		cart.spill_all()


func _start_stun(seconds: float) -> bool:
	if seconds <= 0.0 or not vulnerable():
		return false
	stun_left = seconds
	_stun_anim_elapsed = 0.0
	_apply_stun_head_visual(true)
	stun_started.emit()
	return true


func _apply_stun_head_visual(stunned: bool) -> void:
	if not head_sprite:
		return
	if not stunned:
		if _stun_frame_index != -1:
			head_sprite.texture = _normal_head_texture
			_stun_frame_index = -1
		return
	var frame := posmod(int(floor(_stun_anim_elapsed * stun_anim_fps)), STUNNED_HEAD_FRAMES.size())
	if frame != _stun_frame_index:
		_stun_frame_index = frame
		head_sprite.texture = STUNNED_HEAD_FRAMES[frame]


func _physics_process(delta: float) -> void:
	if freeze or stun_left > 0.0:
		cart.sfx.set_motion(0.0)
	else:
		cart.sfx.set_motion(linear_velocity.length())
	if freeze:
		in_puddle = false
		_puddle_roll_done = false
		return
	if stun_left > 0.0:
		stun_left = maxf(0.0, stun_left - delta)
		if stun_left == 0.0:
			_apply_stun_head_visual(false)
			recovery_left = recovery_seconds
			stun_ended.emit()
		else:
			_stun_anim_elapsed += delta
			_apply_stun_head_visual(true)
	elif recovery_left > 0.0:
		recovery_left = maxf(0.0, recovery_left - delta)
		if recovery_left == 0.0:
			recovery_ended.emit()
	_update_puddle(delta)


func _is_touching_puddle() -> bool:
	if not is_inside_tree():
		return false
	var radius := cart_radius()
	for node in get_tree().get_nodes_in_group(Puddles.GROUP_NAME):
		var puddle := node as Puddles
		if puddle and puddle.is_visible_in_tree() and puddle.contains_circle(global_position, radius):
			return true
	return false


func _update_puddle(delta: float) -> void:
	if puddle_slip_cooldown_left > 0.0:
		puddle_slip_cooldown_left = maxf(0.0, puddle_slip_cooldown_left - delta)
		if puddle_slip_cooldown_left == 0.0:
			_puddle_roll_done = false
	var was_in_puddle := in_puddle
	in_puddle = _is_touching_puddle()
	if not in_puddle:
		_puddle_roll_done = false
		return
	if not was_in_puddle:
		cart.sfx.play(Sound.Cue.SPLASH)
	if is_puddle_high_load():
		return
	if not _puddle_roll_done and puddle_slip_cooldown_left <= 0.0 and vulnerable():
		_puddle_roll_done = true
		var slips := puddle_slip_chance >= 1.0 or (puddle_slip_chance > 0.0 and puddle_rng.randf() < puddle_slip_chance)
		if slips and _start_stun(puddle_slip_stun_seconds):
			if puddle_slip_drop_count > 0:
				cart.spill_items(puddle_slip_drop_count)
			puddle_slip_cooldown_left = puddle_slip_cooldown
			# 进水当帧已经有一声溅水，只补播发生在水中的滑倒。
			if was_in_puddle:
				cart.sfx.play(Sound.Cue.SPLASH)
			puddle_slipped.emit()

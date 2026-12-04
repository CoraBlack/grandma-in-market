class_name MarketGrandma
extends CharacterBody2D

const Profile := preload("res://scripts/characters/npc_grandma/npc_preference.gd")
const Interaction := preload("res://scripts/characters/shop_interaction/shop_interaction.gd")
const Item := preload("res://scripts/items/shop_item/shop_item.gd")
const ItemData := preload("res://scripts/items/shop_item/shop_item_data.gd")

enum Action { WAIT, PICK, CHASE, DASH, THROW, STUN, DONE, RETREAT, PATROL }
const DECISION_INTERVAL := 0.2
const WALK_SPEED := 140.0
const DASH_SPEED := 400.0
const DASH_DISTANCE := 124.0
const PERSONAL_SPACE := 80.0
const RETREAT_DISTANCE := 120.0
const MIN_ATTACK_SCORE := 0.4

## 此角色使用的抢货、对撞和投掷偏好。
@export var preference: Profile
## 购物车库存及拾取、投掷组件。
@export var cart: Interaction
## 用识别色显示老奶的占位图标。
@export var icon: Sprite2D
## 实时显示行动、商品清单、占用格数和总车重。
@export var caption: Label
## 标签为避免重叠而移开时，连接标签和角色。
@export var leader: Line2D

@export_group("交战节奏")
## 每次主动冲撞或投掷后，到下次可以攻击的间隔（秒）。两种攻击共享冷却，期间仍可抢货。
@export_range(0.1, 20.0, 0.1, "or_greater", "suffix:s") var attack_cooldown := 4.0
## 解晕后的保护时间。角色可以移动和拾取，期间不会被再次击晕，也不会主动攻击。
@export_range(0.1, 10.0, 0.1, "or_greater", "suffix:s") var recovery_seconds := 2.5

@export_group("巡场")
## 没有可拾取商品或合适对手时的巡场速度，单位为像素/秒。巡场中仍会定期重新决策。
@export_range(10.0, 200.0, 1.0, "or_greater", "suffix:px/s") var patrol_speed := 84.0

var rivals: Array[MarketGrandma]
var active := false
var action := Action.WAIT
var target: Node2D
var decision_left := 0.0
var lock_left := 0.0
var cooldown := 0.0
var recovery_left := 0.0
var retreat_point: Vector2
var patrol_leg := 0
var patrol_point: Vector2
var patrol_time_left := 0.0
var dash_direction: Vector2
var shove_velocity := Vector2.ZERO
var best_action: Action
var best_target: Node2D
var best_score: float
var best_throw_direction: Vector2


func _ready() -> void:
	icon.modulate = preference.color
	caption.modulate = preference.color
	leader.default_color = preference.color.darkened(0.25)
	cart.inventory_changed.connect(refresh_caption)
	refresh_caption()


func set_action(next: Action, next_target: Node2D = null) -> void:
	action = next
	target = next_target
	refresh_caption()


func refresh_caption() -> void:
	var verb := "等候"
	match action:
		Action.PICK:
			if is_instance_valid(target):
				verb = "追" + (target as Item).data.item_name
		Action.CHASE: verb = "追车"
		Action.DASH: verb = "冲撞"
		Action.THROW: verb = "投掷"
		Action.STUN: verb = "眩晕"
		Action.RETREAT: verb = "拉开距离"
		Action.PATROL: verb = "巡场找货" if cart.used_slots() < cart.slot_limit or cart.slot_limit == 0 else "护货巡场"
		Action.DONE: verb = "结束"
	if recovery_left > 0 and active:
		verb += "（保护）"
	var counts := {}
	for product in cart.held_items:
		counts[product.item_name] = counts.get(product.item_name, 0) + 1
	var rows := PackedStringArray()
	var row := PackedStringArray()
	for product_name in counts:
		row.append("%s×%d" % [product_name, counts[product_name]])
		if row.size() == 3:
			rows.append(" ".join(row))
			row.clear()
	if not row.is_empty():
		rows.append(" ".join(row))
	caption.text = "%s · %s\n%s\n%d/%d格 · 总重 %.2f kg" % [
		preference.nickname, verb, "空车" if rows.is_empty() else "\n".join(rows),
		cart.used_slots(), cart.slot_limit, cart.cart_weight()]
	caption.reset_size()


func _physics_process(delta: float) -> void:
	if not active:
		return
	cooldown = maxf(0, cooldown - delta)
	if recovery_left > 0:
		recovery_left = maxf(0, recovery_left - delta)
		if recovery_left == 0:
			refresh_caption()
	if action == Action.STUN or action == Action.THROW:
		lock_left -= delta
		if lock_left > 0:
			return
		var waking := action == Action.STUN
		set_action(Action.WAIT)
		decision_left = 0
		if waking:
			recovery_left = recovery_seconds
			make_space()
	if action == Action.RETREAT:
		lock_left -= delta
		velocity = (retreat_point - global_position).limit_length(WALK_SPEED * delta) / delta
		move_and_slide()
		if global_position.distance_to(retreat_point) < 5.0 or lock_left <= 0:
			set_action(Action.WAIT)
			decision_left = 0
		return
	if action == Action.DASH:
		advance_dash(delta)
		return
	decision_left -= delta
	if decision_left <= 0 or (action == Action.PICK and (not is_instance_valid(target) or not valid_item(target as Item))):
		decide()
		decision_left = DECISION_INTERVAL
	if action == Action.DASH or action == Action.THROW or action == Action.RETREAT:
		return
	var walk := Vector2.ZERO
	var speed := WALK_SPEED
	if action == Action.PICK and is_instance_valid(target):
		if cart.try_pick_up(target as Item):
			set_action(Action.WAIT)
			decision_left = 0
		else:
			walk = global_position.direction_to(target.global_position)
	elif action == Action.CHASE and is_instance_valid(target):
		walk = global_position.direction_to(target.global_position)
	elif action == Action.PATROL:
		patrol_time_left -= delta
		if patrol_time_left <= 0 or global_position.distance_to(patrol_point) < 8.0:
			next_patrol_point()
		walk = global_position.direction_to(patrol_point)
		speed = patrol_speed
	velocity = walk * speed + shove_velocity
	shove_velocity = shove_velocity.move_toward(Vector2.ZERO, 600.0 * delta)
	move_and_slide()
	for index in get_slide_collision_count():
		var collision := get_slide_collision(index)
		var other := collision.get_collider()
		if other is MarketGrandma:
			other.shove_velocity = -collision.get_normal() * 55.0
		elif other is RigidBody2D:
			other.apply_central_impulse(-collision.get_normal() * 450.0 * delta)


func valid_item(item: Item) -> bool:
	return is_instance_valid(item) and not item.is_queued_for_deletion() and not item.in_flight and cart.can_fit(item.data)


func vulnerable() -> bool:
	return active and action != Action.STUN and recovery_left <= 0.0


func nearest_rival_distance(point: Vector2) -> float:
	var nearest := INF
	for rival in rivals:
		if rival != self and rival.active:
			nearest = minf(nearest, point.distance_to(rival.global_position))
	return nearest


func make_space() -> void:
	var initial_gap := nearest_rival_distance(global_position)
	if initial_gap >= PERSONAL_SPACE:
		return
	var best_gap := initial_gap
	retreat_point = global_position
	for index in 12:
		var point := global_position + Vector2.RIGHT.rotated(index * TAU / 12.0) * RETREAT_DISTANCE
		if cart.ground_bounds.has_area():
			point = point.clamp(cart.ground_bounds.position, cart.ground_bounds.end)
		# Check the first steps too, so a shopper boxed against a wall can leave sideways.
		var gap := nearest_rival_distance(point)
		if gap > best_gap and nearest_rival_distance(global_position.lerp(point, 0.25)) >= minf(initial_gap, 27.0):
			best_gap = gap
			retreat_point = point
	if retreat_point != global_position:
		lock_left = RETREAT_DISTANCE / WALK_SPEED + 0.2
		set_action(Action.RETREAT)


func next_patrol_point() -> void:
	# Stagger the seven routes and alternate direction so the shoppers can meet again.
	var seat := maxi(0, rivals.find(self))
	var stride := 1 if seat % 2 == 0 else -1
	var sector := posmod(seat + patrol_leg * stride, 8)
	var bounds := cart.ground_bounds
	patrol_point = bounds.get_center() + Vector2.RIGHT.rotated(TAU * sector / 8.0) * bounds.size * 0.38
	patrol_leg += 1
	# A blocked shopper can leave for the next sector without reaching this one.
	patrol_time_left = global_position.distance_to(patrol_point) / patrol_speed + 0.75


func consider(candidate_action: Action, candidate: Node2D, score: float) -> bool:
	if is_instance_valid(target) and candidate == target and action == candidate_action:
		score += preference.switch_margin
	if score <= best_score:
		return false
	best_score = score
	best_target = candidate
	best_action = candidate_action
	return true


func decide() -> void:
	best_action = Action.WAIT
	best_target = null
	best_score = 0.0
	for item: Item in cart.items_parent.get_children():
		if not valid_item(item):
			continue
		var distance := global_position.distance_to(item.global_position)
		var near := 1.0 / (1.0 + distance / WALK_SPEED)
		var value := minf(item.data.savings_cents() / 1000.0, 1.0)
		var crowd := 0
		var claimed := false
		for rival in rivals:
			if rival == self or not rival.active:
				continue
			var rival_distance := rival.global_position.distance_to(item.global_position)
			if rival_distance < 90.0:
				crowd += 1
			if rival.action == Action.PICK and rival.target == item and rival_distance <= distance:
				claimed = true
		var score := lerpf(near, value, preference.value_bias) + 0.5 * preference.crowd_bias * minf(crowd / 3.0, 1.0)
		if distance <= cart.pickup_radius:
			score += 0.6
		elif claimed:
			score -= 0.35
		consider(Action.PICK, item, maxf(0.01, score))
	if preference.aggression > 0 and cooldown <= 0 and vulnerable():
		for rival in rivals:
			if rival != self and rival.vulnerable() and not rival.cart.held_items.is_empty():
				consider_opponent(rival)
	if best_action == Action.CHASE and global_position.distance_to(best_target.global_position) <= DASH_DISTANCE:
		begin_dash(global_position.direction_to(best_target.global_position))
	elif best_action == Action.THROW:
		set_action(Action.THROW)
		velocity = Vector2.ZERO
		lock_left = 0.35
		cooldown = attack_cooldown
		cart.throw_last(best_throw_direction)
	elif best_action != Action.WAIT:
		set_action(best_action, best_target)
	elif action != Action.PATROL:
		set_action(Action.WAIT)
		make_space()
		if action == Action.WAIT and cart.ground_bounds.has_area():
			next_patrol_point()
			set_action(Action.PATROL)


func consider_opponent(rival: MarketGrandma) -> void:
	var distance := global_position.distance_to(rival.global_position)
	var proximity := 1.0 / (1.0 + distance / DASH_DISTANCE)
	var loot := clampf(rival.cart.savings_cents() / 1500.0, 0.0, 1.0)
	var target_value := lerpf(proximity, loot, preference.target_value_bias)
	var advantage := cart.cart_weight() / rival.cart.cart_weight() - 1.0
	if distance <= DASH_DISTANCE * 1.5 and preference.ram_bias > 0 and advantage > 0 and advantage + 0.00001 >= preference.ram_margin:
		var approach := maxf(0.0, distance - DASH_DISTANCE) / WALK_SPEED
		var score := preference.ram_bias * (0.45 + target_value + minf(advantage, 0.5)) / (1.0 + approach)
		if rival.cart.held_items.any(cart.can_fit):
			consider_attack(Action.CHASE, rival, score)
	if preference.throw_bias <= 0 or cart.held_items.is_empty():
		return
	var line := cart.preview_line
	if distance > line.throw_distance + line.throw_height + 24:
		return
	# Match the sprite's flight path against the opponent's predicted position.
	var miss := INF
	var direction := Vector2.ZERO
	for step in range(1, 17):
		var t := step / 16.0
		var predicted := rival.global_position + rival.velocity * line.flight_seconds * t
		var offset := predicted - global_position - Item.arc_offset(Vector2.ZERO, t, 0, line.throw_height)
		var error := absf(offset.length() - line.throw_distance * t)
		if error < miss:
			miss = error
			direction = offset.normalized()
	if miss > 14 or direction.is_zero_approx():
		return
	var ammo: ItemData = cart.held_items.back()
	var chance := 1.0 - miss / 28.0
	var benefit := (0.35 + target_value + stun_seconds(ammo.weight) * 0.3) * chance
	var cost := preference.throw_cost_aversion * ammo.savings_cents() / 850.0
	var throw_score := preference.throw_bias * (benefit - cost)
	if consider_attack(Action.THROW, rival, throw_score):
		best_throw_direction = direction


func consider_attack(candidate_action: Action, rival: MarketGrandma, base_score: float) -> bool:
	var score := base_score * (2.0 * preference.aggression)
	return score > MIN_ATTACK_SCORE and consider(candidate_action, rival, score)


func begin_dash(direction: Vector2) -> void:
	dash_direction = direction.normalized()
	set_action(Action.DASH)
	lock_left = DASH_DISTANCE / DASH_SPEED
	cooldown = attack_cooldown


func advance_dash(delta: float) -> void:
	var step := minf(delta, lock_left)
	velocity = dash_direction * DASH_SPEED
	var contact := move_and_collide(velocity * step)
	lock_left -= step
	if contact and contact.get_collider() is MarketGrandma:
		resolve_ram(contact.get_collider())
	elif contact or lock_left <= 0.00001:
		end_dash()


func end_dash() -> void:
	velocity = Vector2.ZERO
	decision_left = 0
	set_action(Action.WAIT)


func resolve_ram(other: MarketGrandma) -> void:
	if action != Action.DASH:
		return
	end_dash()
	if other.action == Action.DASH:
		other.end_dash()
	var own := cart.cart_weight()
	var theirs := other.cart.cart_weight()
	if is_equal_approx(own, theirs):
		var away := other.global_position.direction_to(global_position)
		away = -dash_direction if away.is_zero_approx() else away
		shove_velocity = away * 160.0
		other.shove_velocity = -shove_velocity
	elif own > theirs:
		other.stun(1.0)
	else:
		stun(1.0)


static func stun_seconds(weight: float) -> float:
	return clampf(0.4 + 0.35 * weight, 0.4, 2.5)


func hit_by_item(data: ItemData) -> void:
	stun(stun_seconds(data.weight))


func stun(seconds: float) -> void:
	if not vulnerable():
		return
	lock_left = seconds
	set_action(Action.STUN)
	velocity = Vector2.ZERO
	shove_velocity = Vector2.ZERO
	cart.spill_all()

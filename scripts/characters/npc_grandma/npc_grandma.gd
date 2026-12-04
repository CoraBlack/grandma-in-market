class_name MarketGrandma
extends "res://scripts/characters/market_character.gd"

const Profile := preload("res://scripts/characters/npc_grandma/npc_preference.gd")
const Item := preload("res://scripts/items/shop_item/shop_item.gd")
const Navigation := preload("res://scripts/characters/npc_grandma/market_navigation.gd")

enum Action { WAIT, PICK, CHASE, DASH, THROW, STUN, DONE, RETREAT, PATROL, SWAP }
const DECISION_INTERVAL := 0.2
const REFERENCE_SPEED := 140.0
const WAYPOINT_RADIUS := 8.0
const PERSONAL_SPACE := 80.0
const RETREAT_DISTANCE := 120.0
const CONTEST_RADIUS := 120.0
const SWAP_VALUE_BIAS := 0.7

## 此角色使用的抢货、对撞和投掷偏好。
@export var preference: Profile
## 实时显示行动、商品清单、占用格数和总车重。
@export var caption: Label
## 标签为避免重叠而移开时，连接标签和角色。
@export var leader: Line2D
## 购物车的圆形碰撞体。场地按实际半径为寻路和冲撞预留通行空间。
@export var body_shape: CollisionShape2D

@export_group("交战节奏")
## 每次主动冲撞或投掷后，到下次可以攻击的间隔（秒）。两种攻击共享冷却，期间仍可抢货。
@export_range(0.1, 20.0, 0.1, "or_greater", "suffix:s") var attack_cooldown := 4.0
## 冲撞或投掷的评分超过此值，才会与抢货竞争。数值越高，NPC 越挑剔。
@export_range(0.0, 3.0, 0.05, "or_greater") var min_attack_score := 0.4
## 距对手多少像素时发动冲撞。最远从此距离的 1.5 倍开始追车。
@export_range(1.0, 500.0, 1.0, "or_greater", "suffix:px") var dash_distance := 124.0
## 冲撞起步后保持当前动作多少秒，再决定下一步。
@export_range(0.0, 5.0, 0.01, "or_greater", "suffix:s") var dash_seconds := 0.31
## 投出商品后保持当前动作多少秒，再决定下一步。商品的飞行时间由投掷轨迹设置。
@export_range(0.0, 5.0, 0.01, "or_greater", "suffix:s") var throw_action_seconds := 0.35

@export_group("AI 驾驶")
## 距到达范围的边缘还剩多少像素时进入慢速微调。寻货时从商品的拾取范围边缘算起。
@export_range(1.0, 300.0, 1.0, "or_greater", "suffix:px") var approach_distance := 80.0
## 空车在微调区内修正方向时的目标速度。越低越平稳，抵达目标所需的时间也越长。
@export_range(5.0, 200.0, 1.0, "or_greater", "suffix:px/s") var approach_speed := 70.0
## 空车巡场时的目标速度，单位为像素/秒。实际速度受角色的巡航上限约束。
@export_range(10.0, 200.0, 1.0, "or_greater", "suffix:px/s") var patrol_speed := 84.0
## 发出驾驶指令后，累计这么多秒再检查沿路线的前进量。
@export_range(0.1, 3.0, 0.05, "or_greater", "suffix:s") var stall_window := 0.8
## 每次受阻检查至少应沿路线开出的距离。低于此值先退让一次，重试仍失败则换目标。
@export_range(1.0, 64.0, 1.0, "or_greater", "suffix:px") var minimum_progress := 8.0
## 放弃连续受阻的目标后，等待多少秒才允许再次选择它。
@export_range(0.1, 10.0, 0.1, "or_greater", "suffix:s") var failed_goal_delay := 2.0

# 旧场景保存的远距离速度覆盖值迁移到共享的巡航参数。
var sprint_speed: float:
	get: return cruise_speed
	set(value): cruise_speed = value

var rivals: Array[MarketCharacter]
var active := false:
	set(value):
		active = value
		freeze = not value
		if not value:
			linear_velocity = Vector2.ZERO
var action := Action.WAIT
var target: Node2D
var decision_left := 0.0
var lock_left := 0.0
var cooldown := 0.0
var travel_charge := 0.0
var travel_boost_used := false
var retreat_point: Vector2
var patrol_leg := 0
var patrol_point: Vector2
var patrol_time_left := 0.0
var best_action: Action
var best_target: Node2D
var best_score: float
var best_throw_direction: Vector2
var countering := false
var navigation: Navigation
var waypoints := PackedVector2Array()
var routed_goal := Vector2.INF
var route_key: Variant
var drive_time := 0.0
var stalled_time := 0.0
var progress := 0.0
var previous_position: Vector2
var previous_heading := Vector2.ZERO
var failed_routes := 0
var retry_goal: Vector2
var retry_distance := INF
var backoff_left := 0.0
var backoff_point: Vector2
var ignored_until := {}


func _ready() -> void:
	super()
	stun_started.connect(set_action.bind(Action.STUN))
	stun_ended.connect(_resume_after_stun)
	recovery_ended.connect(refresh_caption)
	caption.modulate = preference.color
	leader.default_color = preference.color.darkened(0.25)
	cart.inventory_changed.connect(refresh_caption)
	refresh_caption()


func set_action(next: Action, next_target: Node2D = null, counter := false) -> void:
	if next != action or next_target != target:
		travel_charge = 0.0
		travel_boost_used = false
		reset_route()
	action = next
	target = next_target
	countering = counter
	refresh_caption()


func refresh_caption() -> void:
	var verb := "等候"
	match action:
		Action.PICK:
			if is_instance_valid(target):
				verb = "追" + (target as Item).data.item_name
		Action.CHASE: verb = "追车"
		Action.SWAP: verb = "挑货换货"
		Action.DASH: verb = "反击（冲撞）" if countering else "冲撞"
		Action.THROW: verb = "反击（投掷）" if countering else "投掷"
		Action.STUN: verb = "眩晕"
		Action.RETREAT: verb = "护货避让" if is_instance_valid(target) else "拉开距离"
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
	super(delta)
	drive_time += delta
	cooldown = maxf(0, cooldown - delta)
	if action == Action.STUN:
		return
	if action == Action.THROW or action == Action.DASH:
		lock_left -= delta
		if lock_left > 0:
			return
		set_action(Action.WAIT)
		decision_left = 0
	if action == Action.RETREAT:
		lock_left -= delta
		drive_towards(retreat_point, cruise_speed, WAYPOINT_RADIUS, delta)
		var safe := is_instance_valid(target) and global_position.distance_to(target.global_position) > guard_distance() + 48.0
		if safe or global_position.distance_to(retreat_point) < WAYPOINT_RADIUS or (not navigation and lock_left <= 0):
			set_action(Action.WAIT)
			decision_left = 0
		return
	decision_left -= delta
	if decision_left <= 0 or (action in [Action.PICK, Action.SWAP] and (not is_instance_valid(target) or not valid_item(target))):
		decide()
		decision_left = DECISION_INTERVAL
	if action == Action.DASH or action == Action.THROW or action == Action.RETREAT:
		return
	if action in [Action.PICK, Action.SWAP] and is_instance_valid(target):
		var in_reach := global_position.distance_to(target.global_position) <= cart.pickup_radius
		if in_reach and (not navigation or navigation.clear_segment(global_position, target.global_position, false)) and cart.try_pick_up(target as Item, action == Action.SWAP):
			set_action(Action.WAIT)
			decision_left = 0
		else:
			drive_towards(target.global_position, cruise_speed, cart.pickup_radius, delta)
	elif action == Action.CHASE and is_instance_valid(target):
		drive_towards(target.global_position, cruise_speed, 0.0, delta)
	elif action == Action.PATROL:
		patrol_time_left -= delta
		if (not navigation and patrol_time_left <= 0) or global_position.distance_to(patrol_point) < WAYPOINT_RADIUS:
			if not next_patrol_point():
				set_action(Action.WAIT)
				return
		drive_towards(patrol_point, patrol_speed, WAYPOINT_RADIUS, delta)


func reset_route() -> void:
	waypoints.clear()
	routed_goal = Vector2.INF
	route_key = null
	stalled_time = 0.0
	progress = 0.0
	previous_heading = Vector2.ZERO
	failed_routes = 0
	backoff_left = 0.0


func abandon_route() -> void:
	for key: Variant in ignored_until.keys():
		if ignored_until[key] <= drive_time:
			ignored_until.erase(key)
	ignored_until[route_key] = drive_time + failed_goal_delay
	set_action(Action.WAIT)
	decision_left = 0.0


func route_distance(from: Vector2, to: Vector2, reach := 0.0) -> float:
	if navigation:
		return navigation.distance(from, to, reach)
	return maxf(0.0, from.distance_to(to) - reach)


func start_backoff() -> void:
	backoff_left = 0.4
	backoff_point = global_position
	var best := -INF
	for angle in [PI * 0.65, -PI * 0.65, PI]:
		var next := global_position + previous_heading.rotated(angle) * 36.0
		if navigation.clear_segment(global_position, next):
			var gap := minf(nearest_rival_distance(next), PERSONAL_SPACE)
			if gap > best:
				best = gap
				backoff_point = next
	waypoints.clear()
	travel_charge = 0.0
	previous_heading = Vector2.ZERO


func drive_towards(point: Vector2, travel_speed: float, arrival_radius: float, delta: float) -> void:
	if not navigation:
		steer(point, travel_speed, arrival_radius, delta)
		return
	var key: Variant = navigation.cell(point)
	if action in [Action.PICK, Action.SWAP, Action.CHASE] and is_instance_valid(target):
		key = target.get_instance_id()
	if not is_same(route_key, key):
		reset_route()
		route_key = key

	if not previous_heading.is_zero_approx():
		progress += (global_position - previous_position).dot(previous_heading)
		stalled_time += delta
		if stalled_time >= stall_window:
			# 退让后重新开回同一堵点不算前进。用第一次受阻时的目的地作固定参照。
			var stalled := progress < minimum_progress
			if failed_routes > 0:
				stalled = stalled or route_distance(global_position, retry_goal, arrival_radius) > retry_distance - minimum_progress
			if stalled:
				failed_routes += 1
				if failed_routes >= 2:
					abandon_route()
					return
				retry_goal = point
				retry_distance = route_distance(global_position, point, arrival_radius)
				start_backoff()
			else:
				failed_routes = 0
			stalled_time = 0.0
			progress = 0.0
	if backoff_left > 0:
		backoff_left -= delta
		steer(backoff_point, approach_speed, 0.0, delta, true)
		return

	var next := point
	var reach := arrival_radius
	var corner := false
	if navigation.direct(global_position, point, reach):
		waypoints.clear()
	else:
		if waypoints.is_empty() or routed_goal.distance_to(point) >= Navigation.CELL or not navigation.clear_segment(global_position, waypoints[0]):
			waypoints = navigation.path(global_position, point, reach)
			routed_goal = point
		if waypoints.is_empty():
			abandon_route()
			return
		while waypoints.size() > 1 and navigation.clear_segment(global_position, waypoints[1]):
			waypoints.remove_at(0)
		next = waypoints[0]
		corner = waypoints.size() > 1
		reach = 0.0
		if not corner and global_position.distance_to(next) < WAYPOINT_RADIUS:
			waypoints.clear()
	previous_position = global_position
	previous_heading = global_position.direction_to(next)
	steer(next, travel_speed, reach, delta, corner)


func steer(point: Vector2, travel_speed: float, arrival_radius: float, delta: float, corner := false) -> void:
	var offset := point - global_position
	var braking_distance := maxf(0.0, offset.length() - arrival_radius - approach_distance)
	var acceleration := drive_force / mass
	var fine_speed := speed_at_current_load(approach_speed)
	if corner:
		fine_speed = minf(fine_speed, sqrt(2.0 * acceleration * WAYPOINT_RADIUS))
	# 按当前车重提前刹车，进入微调区时已经降到接近速度。
	var safe_speed := sqrt(fine_speed * fine_speed + 2.0 * acceleration * braking_distance)
	var speed_limit := minf(cruise_speed, speed_at_current_load(travel_speed))
	var heading := offset.normalized()
	if action in [Action.PICK, Action.SWAP] and not travel_boost_used and backoff_left <= 0:
		var boosted_velocity := linear_velocity + heading * speed_at_current_load(launch_speed)
		var aligned := linear_velocity.dot(heading) > 0.9 * linear_velocity.length()
		var stop := global_position + boosted_velocity * boosted_velocity.length() / (2.0 * acceleration)
		if aligned and braking_distance > 0.0 and boosted_velocity.length() <= safe_speed and (not navigation or navigation.clear_segment(global_position, stop)):
			travel_charge += delta
			if travel_charge >= charge_seconds:
				launch(heading, 1.0)
				travel_boost_used = true
				return
		else:
			travel_charge = 0.0
	# 路够长时允许弹射的余速自然消退，进入制动距离后再反向施力。
	var desired_speed := minf(safe_speed, maxf(speed_limit, linear_velocity.dot(heading)))
	var desired_velocity := heading * desired_speed
	var coasting_velocity := linear_velocity.move_toward(Vector2.ZERO, deceleration * delta)
	drive((desired_velocity - coasting_velocity) / (acceleration * delta), delta, minf(speed_limit, safe_speed))


func _resume_after_stun() -> void:
	set_action(Action.WAIT)
	decision_left = 0.0
	make_space()


func valid_item(item: Node2D) -> bool:
	return is_instance_valid(item) and item is Item and not item.is_queued_for_deletion() and not item.in_flight


func guard_distance() -> float:
	return lerpf(PERSONAL_SPACE, CONTEST_RADIUS * 1.5, preference.guard_bias)


func incoming_rival() -> MarketCharacter:
	var threat: MarketCharacter
	var nearest := guard_distance()
	for rival in rivals:
		if rival == self or not rival.vulnerable():
			continue
		var offset := global_position - rival.global_position
		var distance := offset.length()
		if distance >= nearest:
			continue
		var aim := offset.normalized()
		var approaching := rival.linear_velocity.dot(aim)
		var targeting_us: bool = rival is MarketGrandma and rival.target == self and rival.action in [Action.CHASE, Action.DASH, Action.THROW]
		# Ignore cross traffic: predict the closest point of the two carts' current paths.
		var relative := rival.linear_velocity - linear_velocity
		var t := clampf(offset.dot(relative) / maxf(relative.length_squared(), 1.0), 0.0, 0.8)
		if (targeting_us and approaching >= 0.0) or (approaching >= 60.0 and t > 0.0 and (offset - relative * t).length() <= 40.0):
			var throwing_at_us: bool = targeting_us and rival.action == Action.THROW
			if not throwing_at_us and navigation and not navigation.clear_segment(global_position, rival.global_position):
				continue
			threat = rival
			nearest = distance
	return threat


func recently_fighting(rival: MarketCharacter) -> bool:
	return rival.stun_left > 0 or rival.recovery_left > 0 or (rival is MarketGrandma and rival.action in [Action.DASH, Action.THROW])


func conflict_ahead() -> MarketCharacter:
	var ahead := global_position + linear_velocity.normalized() * PERSONAL_SPACE
	for rival in rivals:
		if rival == self or rival.freeze or not recently_fighting(rival) or ahead.distance_to(rival.global_position) >= PERSONAL_SPACE:
			continue
		for other in rivals:
			if other != self and other != rival and not other.freeze and other.global_position.distance_to(rival.global_position) < CONTEST_RADIUS:
				return rival
	return null


func nearest_rival_distance(point: Vector2) -> float:
	var nearest := INF
	for rival in rivals:
		if rival != self and not rival.freeze:
			nearest = minf(nearest, point.distance_to(rival.global_position))
	return nearest


func make_space(threat: MarketCharacter = null) -> void:
	var initial_gap := nearest_rival_distance(global_position)
	if not threat and initial_gap >= PERSONAL_SPACE:
		return
	var best_gap := initial_gap
	var escape_length := 0.0
	retreat_point = global_position
	for index in 12:
		var point := global_position + Vector2.RIGHT.rotated(index * TAU / 12.0) * RETREAT_DISTANCE
		if cart.ground_bounds.has_area():
			point = point.clamp(cart.ground_bounds.position, cart.ground_bounds.end)
		# Check the first steps too, so a shopper boxed against a wall can leave sideways.
		var gap := nearest_rival_distance(point)
		if threat:
			var gained_distance := point.distance_to(threat.global_position) - global_position.distance_to(threat.global_position)
			if gained_distance <= 0.0:
				continue
			gap += gained_distance
		if gap <= best_gap or (navigation and ignored_until.get(navigation.cell(point), 0.0) > drive_time):
			continue
		var first_step := point
		var length := global_position.distance_to(point)
		if navigation:
			var escape := navigation.path(global_position, point)
			if escape.is_empty():
				continue
			first_step = escape[0]
			length = Navigation.path_length(global_position, escape)
		if nearest_rival_distance(global_position.move_toward(first_step, RETREAT_DISTANCE * 0.25)) >= minf(initial_gap, 27.0):
			best_gap = gap
			retreat_point = point
			escape_length = length
	if retreat_point != global_position:
		lock_left = escape_length / minf(speed_at_current_load(cruise_speed), REFERENCE_SPEED) + 0.2
		set_action(Action.RETREAT, threat)


func next_patrol_point() -> bool:
	# Stagger the seven routes and alternate direction so the shoppers can meet again.
	var seat := maxi(0, rivals.find(self))
	var stride := 1 if seat % 2 == 0 else -1
	var bounds := cart.ground_bounds
	var best_clearance := -INF
	var leg_length := 0.0
	for step in 8:
		var sector := posmod(seat + (patrol_leg + step) * stride, 8)
		var point := bounds.get_center() + Vector2.RIGHT.rotated(TAU * sector / 8.0) * bounds.size * 0.38
		if global_position.distance_to(point) < WAYPOINT_RADIUS:
			continue
		if navigation and ignored_until.get(navigation.cell(point), 0.0) > drive_time:
			continue
		# Prefer the next sector on this shopper's route whenever the destination is clear.
		var clearance := minf(nearest_rival_distance(point), CONTEST_RADIUS)
		if clearance > best_clearance:
			var length := route_distance(global_position, point)
			if is_inf(length):
				continue
			best_clearance = clearance
			patrol_point = point
			leg_length = length
			if clearance >= CONTEST_RADIUS:
				break
	patrol_leg += 1
	if best_clearance == -INF:
		return false
	patrol_time_left = leg_length / speed_at_current_load(patrol_speed) + 0.75
	return true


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
	var threat: MarketCharacter
	if not cart.held_items.is_empty() and recovery_left <= 0:
		threat = incoming_rival()
	if threat:
		if preference.aggression > preference.guard_bias and cooldown <= 0:
			consider_opponent(threat, true)
		if best_action == Action.WAIT:
			make_space(threat)
			if action == Action.RETREAT:
				return
	elif not cart.held_items.is_empty() and preference.guard_bias > preference.aggression:
		var conflict := conflict_ahead()
		if conflict:
			make_space(conflict)
			if action == Action.RETREAT:
				return
	var counter := best_action != Action.WAIT
	if not counter:
		consider_goods()
		if preference.aggression > 0 and cooldown <= 0 and vulnerable() and (cart.slot_limit == 0 or cart.used_slots() < cart.slot_limit):
			for rival in rivals:
				if rival != self and rival.vulnerable() and not rival.cart.held_items.is_empty():
					consider_opponent(rival)
	if best_action == Action.CHASE and global_position.distance_to(best_target.global_position) <= dash_distance and (not navigation or navigation.clear_segment(global_position, best_target.global_position)):
		begin_dash(global_position.direction_to(best_target.global_position), best_target, counter)
	elif best_action == Action.THROW:
		set_action(Action.THROW, best_target, counter)
		lock_left = throw_action_seconds
		cooldown = attack_cooldown
		cart.throw_last(best_throw_direction)
	elif best_action != Action.WAIT:
		set_action(best_action, best_target)
	elif action != Action.PATROL:
		set_action(Action.WAIT)
		make_space()
		if action == Action.WAIT and cart.ground_bounds.has_area() and next_patrol_point():
			set_action(Action.PATROL)
	elif not cart.held_items.is_empty() and preference.guard_bias > preference.aggression:
		var ahead := global_position.move_toward(patrol_point, PERSONAL_SPACE)
		if nearest_rival_distance(ahead) < 35.0:
			make_space()


func consider_goods() -> void:
	var cargo_value := clampf(cart.savings_cents() / 1500.0, 0.0, 1.0)
	for item: Item in cart.items_parent.get_children():
		if not valid_item(item) or ignored_until.get(item.get_instance_id(), 0.0) > drive_time:
			continue
		var pick := Action.PICK
		var gain := item.data.savings_cents()
		if not cart.can_fit(item.data):
			if preference.value_bias < SWAP_VALUE_BIAS:
				continue
			var indices := cart.exchange_indices(item.data)
			if indices.is_empty():
				continue
			pick = Action.SWAP
			for index in indices:
				gain -= cart.held_items[index].savings_cents()
		var travel := route_distance(global_position, item.global_position, cart.pickup_radius)
		if is_inf(travel):
			continue
		var distance := travel + minf(cart.pickup_radius, global_position.distance_to(item.global_position))
		var near := 1.0 / (1.0 + distance / REFERENCE_SPEED)
		var value := minf(gain / 1000.0, 1.0)
		var crowd := 0
		var contenders := 0
		var claimed := false
		var fighting := false
		var arrival := travel / speed_at_current_load(cruise_speed)
		for rival in rivals:
			if rival == self or rival.freeze:
				continue
			var rival_distance := rival.global_position.distance_to(item.global_position)
			var nearby := rival_distance <= CONTEST_RADIUS
			if nearby and navigation:
				nearby = route_distance(rival.global_position, item.global_position, rival.cart.pickup_radius) <= CONTEST_RADIUS - rival.cart.pickup_radius
			if nearby:
				crowd += 1
				contenders += 1
				fighting = fighting or recently_fighting(rival)
			if rival is MarketGrandma and rival.action in [Action.PICK, Action.SWAP] and is_instance_valid(rival.target):
				if rival.target.global_position.distance_to(item.global_position) > CONTEST_RADIUS:
					continue
				var rival_eta := route_distance(rival.global_position, item.global_position, rival.cart.pickup_radius) / rival.speed_at_current_load(rival.cruise_speed)
				if rival_eta <= arrival:
					claimed = claimed or rival.target == item
					if not nearby:
						contenders += 1
		var score := lerpf(near, value, preference.value_bias) + 0.5 * preference.crowd_bias * minf(crowd / 3.0, 1.0)
		if distance <= cart.pickup_radius:
			score += 0.6
		else:
			if claimed:
				score -= 0.35
			var exposure := clampf((distance - cart.pickup_radius) / CONTEST_RADIUS, 0.0, 1.0)
			score -= exposure * maxi(0, contenders - 1) * (0.6 - 0.2 * preference.crowd_bias)
			if fighting:
				score -= exposure * (0.4 + preference.guard_bias * cargo_value)
		consider(pick, item, score)


func consider_opponent(rival: MarketCharacter, defending := false) -> void:
	var distance := global_position.distance_to(rival.global_position)
	var proximity := 1.0 / (1.0 + distance / dash_distance)
	var loot := clampf(rival.cart.savings_cents() / 1500.0, 0.0, 1.0)
	var target_value := lerpf(proximity, loot, preference.target_value_bias)
	var advantage := cart.cart_weight() / rival.cart.cart_weight() - 1.0
	if distance <= dash_distance * 1.5 and preference.ram_bias > 0 and rival.ram_stun_seconds > 0 and advantage > 0 and advantage + 0.00001 >= preference.ram_margin:
		var road := route_distance(global_position, rival.global_position)
		var approach := maxf(0.0, road - dash_distance) / REFERENCE_SPEED
		var ram_value := lerpf(1.0 / (1.0 + road / dash_distance), loot, preference.target_value_bias)
		var score := preference.ram_bias * (0.45 + ram_value + minf(advantage, 0.5)) / (1.0 + approach)
		if road <= dash_distance * 1.5 and ignored_until.get(rival.get_instance_id(), 0.0) <= drive_time:
			if (defending and road <= dash_distance and (not navigation or navigation.clear_segment(global_position, rival.global_position))) or (not defending and rival.cart.held_items.any(cart.can_fit)):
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
		var predicted := rival.global_position + rival.linear_velocity * line.flight_seconds * t
		var offset := predicted - global_position - Item.arc_offset(Vector2.ZERO, t, 0, line.throw_height)
		var error := absf(offset.length() - line.throw_distance * t)
		if error < miss:
			miss = error
			direction = offset.normalized()
	if miss > 14 or direction.is_zero_approx():
		return
	var ammo: ItemData = cart.held_items.back()
	var stun_time := rival.stun_seconds(ammo.weight)
	if stun_time <= 0.0:
		return
	var chance := 1.0 - miss / 28.0
	var benefit := (0.35 + target_value + stun_time * 0.3) * chance
	var cost := preference.throw_cost_aversion * ammo.savings_cents() / 850.0
	var throw_score := preference.throw_bias * (benefit - cost)
	if consider_attack(Action.THROW, rival, throw_score):
		best_throw_direction = direction


func consider_attack(candidate_action: Action, rival: MarketCharacter, base_score: float) -> bool:
	var score := base_score * (2.0 * preference.aggression)
	return score > min_attack_score and consider(candidate_action, rival, score)


func begin_dash(direction: Vector2, opponent: MarketCharacter = null, counter := false) -> void:
	set_action(Action.DASH, opponent, counter)
	launch(direction, 1.0)
	lock_left = dash_seconds
	cooldown = attack_cooldown

class_name MarketGrandma
extends "res://scripts/characters/market_character.gd"

const Profile := preload("res://scripts/characters/npc_grandma/npc_preference.gd")
const Navigation := preload("res://scripts/characters/npc_grandma/market_navigation.gd")
const Crowd := preload("res://scripts/characters/npc_grandma/crowd_encounter.gd")
const Traffic := preload("res://scripts/characters/npc_grandma/cart_traffic.gd")

enum Action { WAIT, PICK, CHASE, DASH, THROW, STUN, DONE, RETREAT, PATROL, SWAP, HUNT, SHADOW, AIM_THROW, DISPERSE }
const DECISION_INTERVAL := 0.2
const REFERENCE_SPEED := 140.0
const WAYPOINT_RADIUS := 8.0
const PERSONAL_SPACE := 80.0
const RETREAT_DISTANCE := 120.0
const CONTEST_RADIUS := 120.0
const Loot := preload("res://scripts/characters/npc_grandma/loot_estimate.gd")

## 此角色使用的抢货、对撞和投掷偏好。
@export var preference: Profile
## 实时显示行动、商品清单、占用格数和总车重。
@export var caption: Label
## 标签为避免重叠而移开时，连接标签和角色。
@export var leader: Line2D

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
## 攻击性高于护货倾向时，一次遇到同一前车最多低速挤位多少秒。设为 0 直接选择超车或让行。
@export_range(0.0, 2.0, 0.05, "or_greater", "suffix:s") var squeeze_seconds := 0.5

@export_group("拥堵避让")
## 同一辆可见购物车持续停留在此范围内，才累计僵持时间。
@export_range(1.0, 400.0, 1.0, "or_greater", "suffix:px") var crowd_radius := 120.0
## 持续靠近且没有拿货、换货或交锋多少秒后，选择压分或驶离。
@export_range(0.2, 10.0, 0.1, "or_greater", "suffix:s") var crowd_delay := 2.0
## 要与原来那组车拉开的距离，实际使用值至少为拥堵判定半径。
@export_range(1.0, 500.0, 1.0, "or_greater", "suffix:px") var crowd_clearance := 160.0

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
			travel_charge = 0.0
			linear_velocity = Vector2.ZERO
			if action == Action.AIM_THROW:
				set_action(Action.WAIT)
var action := Action.WAIT
var target: Node2D
var decision_left := 0.0
var lock_left := 0.0
var cooldown := 0.0
var travel_charge := 0.0:
	set(value):
		if is_node_ready() and (travel_charge > 0.0) != (value > 0.0):
			cart.sfx.set_charge(Sound.Cue.DRIVE_CHARGE, value > 0.0)
		travel_charge = value
var travel_boost_used := false
var retreat_point: Vector2
var patrol_leg := 0
var patrol_point: Vector2
var patrol_time_left := 0.0
var best_action: Action
var best_target: Node2D
var best_score: float
var throw_held_seconds := 0.0
var pending_ammo: ItemData
var countering := false
var pressing_score := false
var _best_pressure := false
var crowd := Crowd.new()
var raid_reach := 0.0
var raid_by_throw := false
var navigation: Navigation
var traffic := Traffic.new()
var waypoints := PackedVector2Array()
var routed_goal := Vector2.INF
var route_key: Variant
var drive_time := 0.0
var stalled_time := 0.0
var progress_origin := Vector2.INF
var previous_heading := Vector2.ZERO
var failed_routes := 0
var retry_goal: Vector2
var retry_distance := INF
var backoff_left := 0.0
var backoff_point: Vector2
var ignored_until := {}
var _visible_throwers: Dictionary[int, bool] = {}
var _incoming_thrower: MarketCharacter
var ram_rng := RandomNumberGenerator.new()
var _weight_estimates: Dictionary[int, WeightEstimate] = {}


class ThrowAim:
	var charge := INF
	var miss := INF
	var direction: Vector2


class RaidContest:
	var fight_weight := 1.0
	var collectors := 1 # 包括自己


class WeightEstimate:
	var weight: float
	var expires_at: float


func _ready() -> void:
	super()
	set_appearance(preference.outfit_texture, preference.cart_texture)
	stun_started.connect(set_action.bind(Action.STUN))
	stun_ended.connect(_resume_after_stun)
	recovery_ended.connect(refresh_caption)
	caption.modulate = preference.color
	leader.default_color = preference.color.darkened(0.25)
	cart.inventory_changed.connect(_on_inventory_changed)
	refresh_caption()


func _on_inventory_changed() -> void:
	crowd.reset_observation()
	if action == Action.AIM_THROW and pending_ammo not in cart.all_held_items():
		set_action(Action.WAIT)
		decision_left = 0.0
	else:
		refresh_caption()


func set_action(next: Action, next_target: Node2D = null, counter := false, pressure := false) -> void:
	if next != action or next_target != target:
		travel_charge = 0.0
		travel_boost_used = false
		reset_route()
	if action == Action.AIM_THROW and next != action:
		if next != Action.THROW:
			crowd.opponent = null
		cart.sfx.set_charge(Sound.Cue.THROW_CHARGE, false)
	if action == Action.DASH and next != action:
		crowd.opponent = null
	if next != Action.AIM_THROW:
		pending_ammo = null
	if next == Action.STUN or next == Action.DONE:
		crowd.reset_observation()
		crowd.opponent = null
	if next != Action.DISPERSE:
		crowd.leaving.clear()
	pressing_score = pressure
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
		Action.HUNT: verb = "寻找抢货机会"
		Action.SHADOW: verb = "跟车等散货"
		Action.SWAP: verb = "挑货换货"
		Action.DASH: verb = "反击（冲撞）" if countering else "冲撞"
		Action.AIM_THROW: verb = "反击（投掷蓄力）" if countering else "投掷蓄力"
		Action.THROW: verb = "反击（投掷）" if countering else "投掷"
		Action.DISPERSE: verb = "避开拥堵"
		Action.STUN: verb = "眩晕"
		Action.RETREAT: verb = "护货避让" if is_instance_valid(target) else "拉开距离"
		Action.PATROL: verb = "巡场找货" if cart.used_slots() < cart.slot_limit else "护货巡场"
		Action.DONE: verb = "结束"
	if pressing_score:
		match action:
			Action.DASH: verb = "压分冲撞"
			Action.AIM_THROW: verb = "压分投掷蓄力"
			Action.THROW: verb = "压分投掷"
	if recovery_left > 0 and active:
		verb += "（保护）"
	var counts := {}
	for product in cart.all_held_items():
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
	crowd.sample(self)
	if action == Action.AIM_THROW:
		advance_throw(delta)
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
		if safe or global_position.distance_to(retreat_point) < WAYPOINT_RADIUS or (lock_left <= 0 and (
				not navigation or (not crowd.stalled.is_empty() and not traffic.in_lane_encounter()))):
			set_action(Action.WAIT)
			decision_left = 0
		return
	decision_left -= delta
	if decision_left <= 0 or (action in [Action.PICK, Action.SWAP] and (not is_instance_valid(target) or not valid_item(target))):
		decide()
		decision_left = DECISION_INTERVAL
	if action in [Action.DASH, Action.AIM_THROW, Action.THROW, Action.RETREAT]:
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
	elif action in [Action.HUNT, Action.SHADOW] and is_instance_valid(target):
		follow_raid_target(target as MarketCharacter, delta)
	elif action == Action.DISPERSE:
		lock_left -= delta
		if Crowd.clear_of(crowd.leaving, global_position, dispersal_distance()):
			set_action(Action.WAIT)
			decision_left = 0.0
		elif lock_left <= 0.0:
			make_space(null, true)
		elif global_position.distance_to(retreat_point) >= WAYPOINT_RADIUS:
			drive_towards(retreat_point, cruise_speed, WAYPOINT_RADIUS, delta)
		else:
			drive_velocity(Vector2.ZERO, delta)
			lock_left = minf(lock_left, DECISION_INTERVAL)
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
	progress_origin = Vector2.INF
	previous_heading = Vector2.ZERO
	failed_routes = 0
	backoff_left = 0.0


func abandon_route() -> void:
	for key: Variant in ignored_until.keys():
		if ignored_until[key] <= drive_time:
			ignored_until.erase(key)
	ignored_until[route_key] = drive_time + failed_goal_delay
	if action == Action.DISPERSE:
		reset_route()
		lock_left = 0.0
		return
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
		if (not navigation or navigation.clear_segment(global_position, next)) and (not cart.ground_bounds.has_area() or cart.ground_bounds.has_point(next)):
			var gap := minf(nearest_rival_distance(next), PERSONAL_SPACE)
			if gap > best:
				best = gap
				backoff_point = next
	waypoints.clear()
	travel_charge = 0.0
	previous_heading = Vector2.ZERO


func drive_towards(point: Vector2, travel_speed: float, arrival_radius: float, delta: float) -> void:
	var key: Variant = navigation.cell(point) if navigation else Vector2i(point.round())
	if action in [Action.PICK, Action.SWAP, Action.CHASE, Action.HUNT, Action.SHADOW] and is_instance_valid(target):
		key = target.get_instance_id()
	if not is_same(route_key, key):
		reset_route()
		route_key = key

	if not progress_origin.is_finite():
		progress_origin = global_position
	stalled_time += delta
	if stalled_time >= stall_window:
		# 统一使用同一目的地比较路程：沿前车横移并不等于接近目的地。
		var remaining := route_distance(global_position, point, arrival_radius)
		var advanced := route_distance(progress_origin, point, arrival_radius) - remaining
		var stalled := remaining > WAYPOINT_RADIUS and advanced < minimum_progress
		if failed_routes > 0:
			stalled = stalled or route_distance(global_position, retry_goal, arrival_radius) > retry_distance - minimum_progress
		if stalled and not traffic.in_lane_encounter():
			traffic.release_pass()
			failed_routes += 1
			if failed_routes >= 2:
				abandon_route()
				return
			retry_goal = point
			retry_distance = remaining
			start_backoff()
		else:
			failed_routes = 0
		stalled_time = 0.0
		progress_origin = global_position
	if backoff_left > 0:
		backoff_left -= delta
		steer(backoff_point, approach_speed, 0.0, delta, true)
		return

	var next := point
	var reach := arrival_radius
	var corner := false
	if not navigation or navigation.direct(global_position, point, reach):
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
	previous_heading = global_position.direction_to(next)
	if traffic.guide(self, next, travel_speed, reach, delta):
		return
	steer(next, travel_speed, reach, delta, corner)


func steer(point: Vector2, travel_speed: float, arrival_radius: float, delta: float, corner := false, allow_boost := true) -> void:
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
	if allow_boost and action in [Action.PICK, Action.SWAP, Action.HUNT] and not travel_boost_used and backoff_left <= 0:
		var boosted_velocity := linear_velocity + heading * speed_at_current_load(launch_speed)
		var aligned := linear_velocity.dot(heading) > 0.9 * linear_velocity.length()
		var stop := global_position + boosted_velocity * boosted_velocity.length() / (2.0 * acceleration)
		if aligned and braking_distance > 0.0 and boosted_velocity.length() <= safe_speed and (not navigation or navigation.clear_segment(global_position, stop)):
			travel_charge += delta
			if travel_charge >= charge_seconds:
				travel_charge = 0.0
				launch(heading, 1.0)
				travel_boost_used = true
				return
		else:
			travel_charge = 0.0
	# 路够长时允许弹射的余速自然消退，进入制动距离后再反向施力。
	var desired_speed := minf(safe_speed, maxf(speed_limit, linear_velocity.dot(heading)))
	drive_velocity(heading * desired_speed, delta, minf(speed_limit, safe_speed))


func drive_velocity(desired_velocity: Vector2, delta: float, speed_limit := INF) -> void:
	var coasting_velocity := linear_velocity.move_toward(Vector2.ZERO, deceleration * delta)
	drive((desired_velocity - coasting_velocity) / (drive_force / mass * delta), delta, speed_limit)


func _resume_after_stun() -> void:
	set_action(Action.WAIT)
	decision_left = 0.0
	make_space()


func valid_item(item: Node2D) -> bool:
	return is_instance_valid(item) and item is Item and not item.is_queued_for_deletion() and not item.in_flight


func pending_pickup(item: Item) -> bool:
	if not active or target != item or action not in [Action.PICK, Action.SWAP]:
		return false
	return item.can_pick_up(global_position, cart.pickup_radius) and (not navigation or navigation.clear_segment(global_position, item.global_position, false))


func guard_distance() -> float:
	return lerpf(PERSONAL_SPACE, CONTEST_RADIUS * 1.5, preference.guard_bias)


# 用已经飞出的商品预测下一小段轨迹，不需要知道投掷者当时瞄准了谁。
func _observe_throws() -> void:
	_visible_throwers.clear()
	_incoming_thrower = null
	var soonest := INF
	for item: Item in cart.items_parent.get_children():
		if not item.in_flight or item.is_queued_for_deletion() or not is_instance_valid(item.thrower):
			continue
		var shooter := item.thrower as MarketCharacter
		if not shooter or shooter == self:
			continue
		_visible_throwers[shooter.get_instance_id()] = true
		var arrival := _incoming_hit_time(item, 0.0)
		if item.flight_height != 0.0:
			arrival = minf(arrival, _incoming_hit_time(item, item.flight_height))
		if arrival < soonest:
			_incoming_thrower = shooter
			soonest = arrival


func _incoming_hit_time(item: Item, height: float) -> float:
	var horizon := minf(0.35, item.flight_duration - item.flight_elapsed)
	var dt := horizon / 4.0
	var fraction := item.flight_elapsed / item.flight_duration
	var point := item.flight_position(fraction, height)
	var item_pose := item.collision_shape.global_transform
	item_pose.origin += point - item.global_position
	var cart_pose := body_shape.global_transform
	for step in range(1, 5):
		var time := dt * step
		var next := item.flight_position((item.flight_elapsed + time) / item.flight_duration, height)
		var motion := next - point
		if item.collision_shape.shape.collide_with_motion(item_pose, motion, body_shape.shape, cart_pose, linear_velocity * dt):
			return time
		item_pose.origin += motion
		cart_pose.origin += linear_velocity * dt
		point = next
	return INF


func approaching_cart(driver: MarketCharacter, other: MarketCharacter) -> bool:
	var offset := other.global_position - driver.global_position
	var relative := driver.linear_velocity - other.linear_velocity
	var path := relative.normalized()
	var along := offset.dot(path)
	var radii := driver.cart_radius() + other.cart_radius()
	var chord_squared := radii * radii - offset.cross(path) ** 2
	if along <= 0.0 or chord_squared < 0.0:
		return false
	var travel := maxf(0.0, along - sqrt(chord_squared))
	var normal := (offset - path * travel).normalized()
	var own_in := driver.linear_velocity.dot(normal)
	var other_in := -other.linear_velocity.dot(normal)
	return travel <= relative.length() * 0.8 and own_in > 0.0 and own_in >= other_in and (
		ram_rules.normalized_speed(own_in + other_in) >= ram_rules.minimum_speed_ratio)



func incoming_rival() -> MarketCharacter:
	if is_instance_valid(_incoming_thrower):
		return _incoming_thrower
	var threat: MarketCharacter
	var nearest := guard_distance()
	for rival in rivals:
		if rival == self or not rival.vulnerable():
			continue
		var offset := global_position - rival.global_position
		var distance := offset.length()
		if distance >= nearest:
			continue
		if approaching_cart(rival, self) and (not navigation or navigation.clear_segment(global_position, rival.global_position)):
			threat = rival
			nearest = distance
	return threat


func recently_fighting(rival: MarketCharacter) -> bool:
	return rival.stun_left > 0 or rival.recovery_left > 0 or _visible_throwers.has(rival.get_instance_id())


func conflict_ahead() -> MarketCharacter:
	var ahead := global_position + linear_velocity.normalized() * PERSONAL_SPACE
	for rival in rivals:
		if rival == self or rival.freeze or not recently_fighting(rival) or ahead.distance_to(rival.global_position) >= PERSONAL_SPACE:
			continue
		for other in rivals:
			if other != self and other != rival and not other.freeze and other.global_position.distance_to(rival.global_position) < CONTEST_RADIUS:
				return rival
	return null


func nearest_rival_distance(point: Vector2, lookahead := 0.0) -> float:
	var nearest := INF
	for rival in rivals:
		if rival != self and not rival.freeze:
			nearest = minf(nearest, point.distance_to(rival.global_position + rival.linear_velocity * lookahead))
	return nearest


func dispersal_distance() -> float:
	return maxf(crowd_radius, crowd_clearance)


func make_space(threat: MarketCharacter = null, separate := false) -> void:
	var initial_gap := nearest_rival_distance(global_position)
	if not separate and not threat and initial_gap >= PERSONAL_SPACE:
		return
	var best_gap := initial_gap
	var escape_length := 0.0
	retreat_point = global_position
	var offset := maxi(0, rivals.find(self)) if separate else 0
	var radius := dispersal_distance() + PERSONAL_SPACE if separate else RETREAT_DISTANCE
	for index in 12:
		var point := global_position + Vector2.RIGHT.rotated((index + offset) * TAU / 12.0) * radius
		if cart.ground_bounds.has_area():
			point = point.clamp(cart.ground_bounds.position, cart.ground_bounds.end)
		# Check the first steps too, so a shopper boxed against a wall can leave sideways.
		var gap := nearest_rival_distance(point)
		if threat:
			var gained_distance := point.distance_to(threat.global_position) - global_position.distance_to(threat.global_position)
			if gained_distance <= 0.0:
				continue
			gap += gained_distance
		if gap <= initial_gap or (not separate and gap <= best_gap) or (navigation and ignored_until.get(navigation.cell(point), 0.0) > drive_time):
			continue
		var first_step := point
		var length := global_position.distance_to(point)
		if navigation:
			var escape := navigation.path(global_position, point)
			if escape.is_empty():
				continue
			first_step = escape[0]
			length = Navigation.path_length(global_position, escape)
		var first := global_position.move_toward(first_step, RETREAT_DISTANCE * 0.25)
		if separate:
			gap += nearest_rival_distance(first, Traffic.LOOKAHEAD)
		if gap > best_gap and nearest_rival_distance(first) >= minf(initial_gap, 27.0):
			best_gap = gap
			retreat_point = point
			escape_length = length
	if retreat_point != global_position:
		lock_left = escape_length / minf(speed_at_current_load(cruise_speed), REFERENCE_SPEED) + 0.2
		set_action(Action.DISPERSE if separate else Action.RETREAT, threat)
	elif separate:
		# 靠墙时等到下一次决策再探路，继续遵守单车道让行权。
		lock_left = DECISION_INTERVAL
		set_action(Action.DISPERSE)


func next_patrol_point() -> bool:
	# Stagger the seven routes and alternate direction so the shoppers can meet again.
	var seat := maxi(0, rivals.find(self))
	var stride := 1 if seat % 2 == 0 else -1
	var bounds := cart.ground_bounds
	var best_clearance := -INF
	var leg_length := 0.0
	var nearby := nearest_rival_distance(global_position) < crowd_radius
	for step in 8:
		var sector := posmod(seat + (patrol_leg + step) * stride, 8)
		var point := bounds.get_center() + Vector2.RIGHT.rotated(TAU * sector / 8.0) * bounds.size * 0.38
		if global_position.distance_to(point) < WAYPOINT_RADIUS:
			continue
		if navigation and ignored_until.get(navigation.cell(point), 0.0) > drive_time:
			continue
		var clearance := minf(nearest_rival_distance(point), CONTEST_RADIUS)
		var path := navigation.path(global_position, point) if navigation else PackedVector2Array([point])
		if path.is_empty():
			continue
		if nearby:
			clearance += minf(nearest_rival_distance(global_position.move_toward(path[0], PERSONAL_SPACE), Traffic.LOOKAHEAD), dispersal_distance())
		if clearance > best_clearance:
			best_clearance = clearance
			patrol_point = point
			leg_length = Navigation.path_length(global_position, path)
			if not nearby and clearance >= CONTEST_RADIUS:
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
	_observe_throws()
	best_action = Action.WAIT
	best_target = null
	best_score = 0.0
	_best_pressure = false
	var all_goods := cart.all_held_items()
	var threat: MarketCharacter
	if not all_goods.is_empty() and recovery_left <= 0:
		threat = incoming_rival()
	if threat:
		if preference.aggression > preference.guard_bias and cooldown <= 0 and threat.vulnerable():
			consider_opponent(threat, true)
		if best_action == Action.WAIT:
			make_space(threat)
			if action == Action.RETREAT:
				return
	var counter := best_action != Action.WAIT
	if not counter:
		var duel := crowd.nearby_duel(self)
		var avoid := crowd.leaving
		var partner: MarketCharacter
		if duel.has(self):
			partner = duel[1] if duel[0] == self else duel[0]
		elif not duel.is_empty():
			avoid = duel
		var goods_rate := consider_goods(avoid)
		if not avoid.is_empty():
			if best_action == Action.WAIT and (action == Action.DISPERSE or not traffic.in_lane_encounter()) and not Crowd.clear_of(avoid, global_position, dispersal_distance()):
				_disperse(avoid)
				return
		elif preference.aggression > 0 and vulnerable():
			var scarce := goods_rate <= 0.0 and cart.used_slots() < cart.slot_limit and not cart.items_parent.get_children().any(valid_item)
			var opponents: Array[MarketCharacter] = []
			for rival in rivals:
				if partner and rival != partner:
					continue
				if rival != self and rival.vulnerable() and not rival.cart.held_items.is_empty():
					opponents.append(rival)
					if cooldown <= 0:
						consider_opponent(rival, false, goods_rate, scarce)
			if scarce and not partner and preference.scarcity_pressure > 0 and best_action == Action.WAIT and crowd.stalled.is_empty():
				for rival in opponents:
					consider_raid(rival)
		if best_action == Action.WAIT and not crowd.stalled.is_empty() and not traffic.in_lane_encounter():
			_disperse(crowd.stalled)
			return
		if best_action == Action.WAIT and not all_goods.is_empty() and preference.guard_bias > preference.aggression:
			var conflict := conflict_ahead()
			if conflict:
				make_space(conflict)
				if action == Action.RETREAT:
					return
	if best_action == Action.CHASE and global_position.distance_to(best_target.global_position) <= dash_distance and (not navigation or navigation.clear_segment(global_position, best_target.global_position)):
		begin_dash(global_position.direction_to(best_target.global_position), best_target, counter, _best_pressure)
	elif best_action == Action.THROW:
		throw_held_seconds = 0.0
		pending_ammo = all_goods.back()
		crowd.announce(best_target, cart.throw_rules.hold_seconds + cart.throw_rules.charge_seconds + DECISION_INTERVAL)
		set_action(Action.AIM_THROW, best_target, counter, _best_pressure)
	elif best_action != Action.WAIT:
		set_action(best_action, best_target)
	elif action != Action.PATROL:
		set_action(Action.WAIT)
		make_space()
		if action == Action.WAIT and cart.ground_bounds.has_area() and next_patrol_point():
			set_action(Action.PATROL)
	elif not all_goods.is_empty() and preference.guard_bias > preference.aggression:
		var ahead := global_position.move_toward(patrol_point, PERSONAL_SPACE)
		if nearest_rival_distance(ahead) < 35.0:
			make_space()


func _disperse(neighbours: Array[MarketCharacter]) -> void:
	var replan := action != Action.DISPERSE
	for car in neighbours:
		if not crowd.leaving.has(car):
			crowd.leaving.append(car)
			replan = true
	if replan:
		traffic.release_pass()
		make_space(null, true)


func consider_goods(avoid: Array[MarketCharacter] = []) -> float:
	var best_rate := 0.0
	var cargo_value := clampf(cart.savings_cents() / 1500.0, 0.0, 1.0)
	# 同一轮决策中，地上同款商品的换货组合相同。
	var offers: Dictionary[ItemData, Interaction.Grid.Offer] = {}
	for item: Item in cart.items_parent.get_children():
		if not valid_item(item):
			continue
		if ignored_until.get(item.get_instance_id(), 0.0) > drive_time:
			continue
		if not offers.has(item.data):
			var chosen := cart.best_offer(item.data)
			offers[item.data] = chosen.offer if not chosen.is_empty() else null
		var offer := offers[item.data]
		if not offer or offer.gain <= 0:
			continue
		var pick := Action.PICK if offer.removed.is_empty() else Action.SWAP
		var travel := route_distance(global_position, item.global_position, cart.pickup_radius)
		if is_inf(travel):
			continue
		var distance := travel + minf(cart.pickup_radius, global_position.distance_to(item.global_position))
		if distance > cart.pickup_radius and not Crowd.clear_of(avoid, item.global_position, crowd_radius):
			continue
		var near := 1.0 / (1.0 + distance / REFERENCE_SPEED)
		var rate := offer.gain / (DECISION_INTERVAL + travel / speed_at_current_load(cruise_speed))
		var value := rate / (rate + 100.0)
		var nearby_carts := 0
		var fighting := false
		var rival_in_reach := false
		for rival in rivals:
			if rival == self or rival.freeze:
				continue
			var rival_distance := rival.global_position.distance_to(item.global_position)
			var nearby := rival_distance <= CONTEST_RADIUS
			if nearby and navigation:
				nearby = route_distance(rival.global_position, item.global_position, rival.cart.pickup_radius) <= CONTEST_RADIUS - rival.cart.pickup_radius
			if nearby:
				nearby_carts += 1
				rival_in_reach = rival_in_reach or (rival.stun_left <= 0.0 and rival_distance <= rival.cart.pickup_radius)
				fighting = fighting or recently_fighting(rival)
		# 靠近自己的散货优先抢。赶到时别人早已能拾取且现场正在混战，则放弃这件货。
		if rival_in_reach and fighting and nearby_carts >= 2 and travel > speed_at_current_load(cruise_speed) * DECISION_INTERVAL:
			continue
		best_rate = maxf(best_rate, rate)
		var score := lerpf(near, value, preference.value_bias) + 0.5 * preference.crowd_bias * minf(nearby_carts / 3.0, 1.0)
		if distance <= cart.pickup_radius:
			score += 0.6
		else:
			var exposure := clampf((distance - cart.pickup_radius) / CONTEST_RADIUS, 0.0, 1.0)
			var risk := maxi(0, nearby_carts - 1) * (0.6 - 0.2 * preference.crowd_bias)
			if fighting:
				risk += 0.4 + preference.guard_bias * cargo_value
			# 人多会影响相对吸引力，最后一件可拿的货仍然可以争抢。
			score = maxf(0.01 * near, score) / (1.0 + exposure * risk)
		consider(pick, item, score)
	return best_rate


## 针对一辆对手车实时计算；件数衡量缺货程度，空格衡量还能带走多少，车重优势和已持有的收益影响风险。
func attack_desire(rival: MarketCharacter, sold_out: bool, by_ram := false) -> float:
	var mine := cart.all_held_items().size()
	var theirs := rival.cart.held_items.size()
	var stock_gap := float(theirs - mine) / maxi(1, theirs + mine)
	var own_weight := total_train_weight()
	var other_mass := estimated_ram_weight(rival) if by_ram else rival.total_train_weight()
	var weight_edge := (own_weight - other_mass) / maxf(own_weight, other_mass)
	var at_risk := preference.guard_bias * clampf(cart.savings_cents() / 1500.0, 0.0, 1.0)
	var incentive := 1.0 + 0.15 * stock_gap + 0.35 * weight_edge - 0.2 * at_risk
	if sold_out:
		var room := clampf(1.0 - float(cart.used_slots()) / cart.slot_limit, 0.0, 1.0)
		var shortage := (room + 1.0 / (1.0 + 0.3 * mine)) * 0.5
		incentive += preference.scarcity_pressure * shortage * (1.5 + 0.5 * stock_gap)
	return 2.0 * preference.aggression * maxf(0.0, incentive)


func estimated_ram_weight(rival: MarketCharacter) -> float:
	var rival_weight := rival.total_train_weight()
	if preference.ram_weight_error <= 0.0:
		return rival_weight
	var id := rival.get_instance_id()
	var estimate: WeightEstimate = _weight_estimates.get(id)
	var pursuing := target == rival and (action in [Action.CHASE, Action.DASH] or (action == Action.HUNT and not raid_by_throw))
	if estimate and (drive_time < estimate.expires_at or pursuing):
		return estimate.weight
	estimate = WeightEstimate.new()
	var error := ram_rng.randf_range(-preference.ram_weight_error, preference.ram_weight_error)
	estimate.weight = rival_weight * (1.0 + error)
	estimate.expires_at = drive_time + attack_cooldown
	_weight_estimates[id] = estimate
	return estimate.weight


func can_raid_by_ram(rival: MarketCharacter) -> bool:
	if preference.ram_bias <= 0.0:
		return false
	# 远处的抢货目标从冲刺距离估算，进入射程后按实距和此刻双方的速度重新判断。
	var offset := (rival.global_position - global_position).limit_length(dash_distance)
	var heading := offset.normalized()
	var launch_velocity := linear_velocity + heading * speed_at_current_load(launch_speed)
	var relative := launch_velocity - rival.linear_velocity
	var path := relative.normalized()
	var along := offset.dot(path)
	var radii := cart_radius() + rival.cart_radius()
	var chord_squared := radii * radii - offset.cross(path) ** 2
	if along <= 0.0 or chord_squared < 0.0:
		return false
	var travel := maxf(0.0, along - sqrt(chord_squared))
	var seconds := travel / relative.length()
	var normal := (offset - path * travel).normalized()
	var own_approach := launch_velocity.move_toward(Vector2.ZERO, deceleration * seconds).dot(normal)
	var other_approach := -rival.linear_velocity.move_toward(Vector2.ZERO, rival.deceleration * seconds).dot(normal)
	if own_approach <= 0.0:
		return false
	own_approach /= 1.0 + preference.ram_margin
	var own_weight := total_train_weight()
	var other_mass := estimated_ram_weight(rival)
	if not ram_rules.leads(own_weight, other_mass, own_approach, other_approach):
		return false
	var closing := own_approach + other_approach
	var ratio := ram_rules.power_ratio(own_weight, other_mass, own_approach, other_approach)
	return ram_rules.outcome(closing, ratio) == RamRules.Outcome.STUN and ram_rules.stun_duration(closing, ratio) > 0.0


func follow_raid_target(rival: MarketCharacter, delta: float) -> void:
	var distance := global_position.distance_to(rival.global_position)
	if distance > raid_reach or (navigation and not navigation.clear_segment(global_position, rival.global_position, false)):
		drive_towards(rival.global_position, cruise_speed, raid_reach, delta)
		return
	var point := global_position
	if action == Action.SHADOW and distance < raid_reach * 0.65:
		point = rival.global_position + rival.global_position.direction_to(global_position) * raid_reach
	elif action == Action.HUNT and raid_by_throw and cooldown <= 0 and not cart.all_held_items().is_empty():
		# 已经接近却还没有合适的出手角度，移动到能在抛物线中点命中的位置。
		var rules := cart.throw_rules
		var center := rival.global_position + rival.linear_velocity * (0.5 * rules.flight_seconds)
		point = center + center.direction_to(global_position) * (0.5 * full_throw_reach(cart.all_held_items().back()))
	if global_position.distance_to(point) > WAYPOINT_RADIUS and (not navigation or navigation.clear_segment(global_position, point)):
		drive_towards(point, approach_speed, 0.0, delta)
	else:
		drive_velocity(Vector2.ZERO, delta)


## 分别估计能先拿到散货的车辆和确有交战迹象的第三方，只依据可见的运动、投掷和受击。
func assess_contest(rival: MarketCharacter) -> RaidContest:
	var contest := RaidContest.new()
	var distance := global_position.distance_to(rival.global_position)
	for other in rivals:
		if other == self or other == rival or other.freeze or other.global_position.distance_to(rival.global_position) > CONTEST_RADIUS:
			continue
		if navigation and not navigation.clear_segment(other.global_position, rival.global_position, false):
			continue
		var other_distance := other.global_position.distance_to(rival.global_position)
		if other.stun_left <= 0.0 and other_distance <= minf(distance, Interaction.SPILL_RADIUS + other.cart.pickup_radius):
			contest.collectors += 1
		if recently_fighting(other) or approaching_cart(other, rival) or approaching_cart(rival, other):
			contest.fight_weight *= preference.third_party_factor
	return contest


func target_reward(rival: MarketCharacter, distance: float) -> float:
	var proximity := 1.0 / (1.0 + distance / dash_distance)
	var loot := clampf(rival.cart.savings_cents() / 1500.0, 0.0, 1.0)
	return lerpf(proximity, loot, preference.target_value_bias)


func ram_score(rival: MarketCharacter, road: float, prize: float) -> float:
	var advantage := clampf(mass / estimated_ram_weight(rival) - 1.0, -0.25, 0.5)
	var approach := maxf(0.0, road - dash_distance) / REFERENCE_SPEED
	var haul_bonus := 0.35 * preference.scarcity_pressure * preference.target_value_bias * minf(prize / 1000.0, 2.0)
	return preference.ram_bias * (0.45 + target_reward(rival, road) + advantage + haul_bonus) / (1.0 + approach)


func full_throw_reach(ammo: ItemData) -> float:
	return cart.throw_rules.speed(ammo.weight, 1.0) * cart.throw_rules.flight_seconds


func throw_score(rival: MarketCharacter, ammo: ItemData, velocity: Vector2, distance: float, chance: float, prize: float) -> float:
	var haul_bonus := 0.35 * preference.scarcity_pressure * preference.target_value_bias * minf(prize / 1000.0, 2.0)
	var benefit := (0.35 + target_reward(rival, distance) + cart.throw_rules.stun_seconds(ammo.weight, velocity - rival.linear_velocity) * 0.3 + haul_bonus) * chance
	var cost := preference.throw_cost_aversion * ammo.savings_cents() / 850.0
	return preference.throw_bias * (benefit - cost)


# 没有可达且能增值的地货时，才考虑到远处抢货或等散货。
func consider_raid(rival: MarketCharacter) -> void:
	if ignored_until.get(rival.get_instance_id(), 0.0) > drive_time or (preference.ram_bias <= 0 and preference.throw_bias <= 0):
		return
	var road := route_distance(global_position, rival.global_position, cart.pickup_radius)
	if is_inf(road):
		return
	var contest := assess_contest(rival)
	var share := 1.0 / contest.collectors
	var prize := Loot.net_gain(cart, rival.cart, false, share)
	var opportunity := 0.0
	var by_throw := false
	if prize > 0 and can_raid_by_ram(rival):
		opportunity = ram_score(rival, dash_distance * 0.7, prize)
	var all_goods := cart.all_held_items()
	if preference.throw_bias > 0 and not all_goods.is_empty():
		var ammo: ItemData = all_goods.back()
		var after_throw := Loot.net_gain(cart, rival.cart, true, share)
		var velocity := cart.throw_velocity(ammo, global_position.direction_to(rival.global_position), 1.0)
		if after_throw > 0 and cart.throw_rules.stun_seconds(ammo.weight, velocity - rival.linear_velocity) > 0:
			var shot := throw_score(rival, ammo, velocity, full_throw_reach(ammo) * 0.6, 1.0, after_throw)
			if shot > opportunity:
				opportunity = shot
				by_throw = true
				prize = after_throw
	if prize == 0:
		return
	var desire := attack_desire(rival, true, not by_throw and preference.ram_bias > 0.0)
	var weight := contest.fight_weight
	# 路途和自身货物的风险都会降低为小额升级专程追车的吸引力。
	var seconds := DECISION_INTERVAL + road / speed_at_current_load(cruise_speed)
	var return_factor := raid_return_factor(prize, seconds)
	var shadow := opportunity * desire * weight * return_factor <= min_attack_score
	if shadow and (weight < 1.0 or (opportunity > 0.0 and preference.guard_bias >= preference.aggression)):
		return
	var reward := 0.5 + target_reward(rival, road) + 0.15 * minf(prize / 1000.0, 2.0)
	var score := desire * reward * weight * return_factor / (1.0 + road / speed_at_current_load(cruise_speed))
	if shadow:
		score *= 0.45 if recently_fighting(rival) else 0.15
	else:
		score *= 1.0 + opportunity
	if consider(Action.SHADOW if shadow else Action.HUNT, rival, score):
		raid_by_throw = by_throw
		raid_reach = full_throw_reach(all_goods.back()) * 0.6 if by_throw else dash_distance * 0.7
		if shadow:
			raid_reach = maxf(PERSONAL_SPACE * 1.5, dash_distance)


func consider_opponent(rival: MarketCharacter, defending := false, goods_rate := 0.0, scarce := false) -> void:
	var distance := global_position.distance_to(rival.global_position)
	var ram_reach := dash_distance * (1.0 if defending else 1.5)
	var road := route_distance(global_position, rival.global_position, cart.pickup_radius)
	if not defending and is_inf(road):
		return
	var contest := RaidContest.new() if defending else assess_contest(rival)
	var weight := contest.fight_weight
	var collect_seconds := DECISION_INTERVAL + road / speed_at_current_load(cruise_speed)
	var pressure := not defending and goods_rate <= 0.0 and rival in crowd.stalled and (
		preference.aggression > preference.guard_bias and preference.pressure_weight > 0.0 and
		rival.cart.savings_cents() >= cart.savings_cents() and rival.cart.savings_cents() > 0)
	if distance <= ram_reach and can_raid_by_ram(rival):
		var ram_road := route_distance(global_position, rival.global_position)
		if ram_road <= ram_reach and ignored_until.get(rival.get_instance_id(), 0.0) <= drive_time:
			var gain := 0.0 if defending else Loot.net_gain(cart, rival.cart, false, 1.0 / contest.collectors)
			var ram_pressure := pressure and distance <= dash_distance and (not navigation or navigation.clear_segment(global_position, rival.global_position))
			if ram_pressure:
				gain += preference.pressure_weight * Loot.rival_loss(cart, rival.cart, false, 1.0)
			if (defending and (not navigation or navigation.clear_segment(global_position, rival.global_position))) or (
					not defending and worth_raiding(gain, collect_seconds + dash_seconds, weight, goods_rate)):
				var score := ram_score(rival, ram_road, gain) * weight
				if not defending:
					score *= raid_return_factor(gain, collect_seconds + dash_seconds)
				if consider_attack(Action.CHASE, rival, score, attack_desire(rival, scarce, true)):
					_best_pressure = ram_pressure
	var all_goods := cart.all_held_items()
	if preference.throw_bias <= 0 or all_goods.is_empty():
		return
	var ammo: ItemData = all_goods.back()
	var aim := throw_solution(rival, ammo, 0.0)
	if not aim:
		return
	var velocity := cart.throw_velocity(ammo, aim.direction, aim.charge)
	if cart.throw_rules.stun_seconds(ammo.weight, velocity - rival.linear_velocity) <= 0.0:
		return
	var chance := 1.0 - 0.5 * aim.miss / rival.cart_radius()
	var gain := 0.0
	var factor := weight
	if not defending:
		gain = Loot.net_gain(cart, rival.cart, true, chance / contest.collectors)
		if pressure:
			gain += preference.pressure_weight * Loot.rival_loss(cart, rival.cart, true, chance)
		var rules := cart.throw_rules
		var seconds := collect_seconds + rules.hold_seconds + rules.charge_seconds * aim.charge + rules.flight_seconds
		if not worth_raiding(gain, seconds, weight, goods_rate):
			return
		factor *= raid_return_factor(gain, seconds)
	var score := throw_score(rival, ammo, velocity, distance, chance, gain) * factor
	if consider_attack(Action.THROW, rival, score, attack_desire(rival, scarce)):
		_best_pressure = pressure


# 抢夺净收益与追车耗时、现有货物的风险比较。时间成本取每秒 1 元促销价值。
func raid_return_factor(gain: float, seconds: float) -> float:
	var stake := cart.savings_cents() * preference.guard_bias * (1.0 - preference.aggression)
	return gain / (gain + 100.0 * seconds + stake)


func worth_raiding(gain: float, seconds: float, fight_factor: float, goods_rate: float) -> bool:
	return gain > 0.0 and gain * fight_factor / seconds >= preference.raid_goods_ratio * goods_rate


func throw_solution(rival: MarketCharacter, ammo: ItemData, charge: float) -> ThrowAim:
	var rules := cart.throw_rules
	var relative := rival.global_position - global_position
	var drift := rival.linear_velocity - rules.cart_inertia * linear_velocity
	var low := rules.speed(ammo.weight, 0.0)
	var gain := rules.speed(ammo.weight, 1.0) - low
	var radius := rival.cart_radius()
	if relative.length() > (low + gain + drift.length()) * rules.flight_seconds + rules.peak_height + radius:
		return null
	var best := ThrowAim.new()
	# 同时预测地面投影和可见抛物线。先选可命中的最低蓄力，同档选最接近目标中心的方向。
	for step in range(1, 25):
		var progress := step / 24.0
		var seconds := progress * rules.flight_seconds
		var ground := relative + drift * seconds
		for height: float in [0.0, rules.peak_height]:
			var offset := ground - Interaction.Rules.arc_offset(Vector2.ZERO, progress, height)
			var distance := offset.length()
			var needed := charge
			if gain > 0.0:
				needed = clampf(((distance - radius) / seconds - low) / gain, charge, 1.0)
			var miss := absf(distance - (low + gain * needed) * seconds)
			if miss > radius + 0.0001 or needed > best.charge or (needed == best.charge and miss >= best.miss):
				continue
			best.charge = needed
			best.miss = miss
			best.direction = offset.normalized() if distance > 0.0 else Vector2.RIGHT
	return best if best.charge < INF else null


func advance_throw(delta: float) -> void:
	throw_held_seconds += delta
	var all_goods := cart.all_held_items()
	if is_instance_valid(target) and target is MarketCharacter and target.vulnerable() and pending_ammo in all_goods:
		var rival := target as MarketCharacter
		var rules := cart.throw_rules
		if throw_held_seconds < rules.hold_seconds:
			return
		cart.sfx.set_charge(Sound.Cue.THROW_CHARGE, true)
		var charge := rules.charge_at(throw_held_seconds)
		var aim := throw_solution(rival, pending_ammo, charge)
		if aim:
			if aim.charge > charge:
				return
			var index := all_goods.rfind(pending_ammo)
			crowd.announce(rival, rules.flight_seconds + throw_action_seconds)
			set_action(Action.THROW, rival, countering, pressing_score)
			lock_left = throw_action_seconds
			cooldown = attack_cooldown
			cart.throw_at(index, aim.direction, charge)
			return
	set_action(Action.WAIT)
	decision_left = 0.0


func consider_attack(candidate_action: Action, rival: MarketCharacter, base_score: float, desire: float) -> bool:
	var score := base_score * desire
	return score > min_attack_score and consider(candidate_action, rival, score)


func begin_dash(direction: Vector2, opponent: MarketCharacter = null, counter := false, pressure := false) -> void:
	crowd.announce(opponent, dash_seconds + DECISION_INTERVAL)
	set_action(Action.DASH, opponent, counter, pressure)
	launch(direction, 1.0)
	lock_left = dash_seconds
	cooldown = attack_cooldown

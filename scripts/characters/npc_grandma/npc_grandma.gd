class_name MarketGrandma
extends "res://scripts/characters/market_character.gd"

const Profile := preload("res://scripts/characters/npc_grandma/npc_preference.gd")
const Navigation := preload("res://scripts/characters/npc_grandma/market_navigation.gd")
const Crowd := preload("res://scripts/characters/npc_grandma/crowd_encounter.gd")
const Traffic := preload("res://scripts/characters/npc_grandma/cart_traffic.gd")

enum Action { WAIT, PICK, CHASE, DASH, THROW, STUN, DONE, RETREAT, PATROL, SWAP, HUNT, SHADOW, AIM_THROW, DISPERSE, ATTACH_CART, CHASE_TRAILER, CHECKOUT }
const DECISION_INTERVAL := 0.4
const REFERENCE_SPEED := 140.0
const WAYPOINT_RADIUS := 8.0
const PERSONAL_SPACE := 80.0
const RETREAT_DISTANCE := 120.0
const CONTEST_RADIUS := 120.0
const CHECKOUT_THREAT_RANGE := 480.0
const CHECKOUT_INTERCEPT_RADIUS := 112.0
const CHECKOUT_RISK_COST := 420.0
const TIME_BIAS_SECONDS := 4.0
const LONG_RUN_BOOST_DISTANCE := 700.0
const PATROL_MEMORY_SECONDS := 12.0
const PATROL_SECTOR_SIZE := 320.0
const ZONE_COOLDOWN_SECONDS := 14.0
const OPENING_TRAVEL_SECONDS := 15.0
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
## 空车巡场找货时的目标速度，单位为像素/秒。实际速度受角色的巡航上限约束。
@export_range(10.0, 300.0, 1.0, "or_greater", "suffix:px/s") var patrol_speed := 150.0
## 发出驾驶指令后，累计这么多秒再检查沿路线的前进量。
@export_range(0.1, 3.0, 0.05, "or_greater", "suffix:s") var stall_window := 0.8
## 每次受阻检查至少应沿路线开出的距离。低于此值先退让一次，重试仍失败则换目标。
@export_range(1.0, 64.0, 1.0, "or_greater", "suffix:px") var minimum_progress := 8.0
## 放弃连续受阻的目标后，等待多少秒才允许再次选择它。
@export_range(0.1, 10.0, 0.1, "or_greater", "suffix:s") var failed_goal_delay := 2.0
## 攻击性高于护货倾向时，一次遇到同一前车最多低速挤位多少秒。设为 0 直接选择超车或让行。
@export_range(0.0, 2.0, 0.05, "or_greater", "suffix:s") var squeeze_seconds := 0.5

@export_group("行动节奏")
## 两次常规决策之间的最小间隔（秒）。值越大，NPC 切换目标越不频繁。
@export_range(0.05, 3.0, 0.05, "or_greater", "suffix:s") var decision_interval := DECISION_INTERVAL
## 完成拾取、换货、接车或攻击后，停顿多少秒再开始下一轮决策。
@export_range(0.0, 3.0, 0.05, "or_greater", "suffix:s") var action_pause_delay := 0.32
## 锁定寻货/接车/追击目标后至少维持多少秒，避免多轮决策间频繁摇摆。
@export_range(0.0, 5.0, 0.05, "or_greater", "suffix:s") var min_target_commit_seconds := 0.80
## NPC 进入拾取圈后完成空位拾取或接副车所需的停顿延时（秒）。
@export_range(0.0, 3.0, 0.05, "or_greater", "suffix:s") var pickup_delay := 0.40
## SWAP 换货需要丢弃旧货时，额外叠加的丢弃延时（秒）。
@export_range(0.0, 3.0, 0.05, "or_greater", "suffix:s") var drop_delay := 0.30
## SWAP 换货丢弃的旧货在多少秒内对原主不可重拾或选中。
@export_range(0.0, 5.0, 0.1, "or_greater", "suffix:s") var swap_recollect_cooldown := 1.0
## 寻路赶路自动弹射的冷却时间（秒），防止切换目标后连续弹射。
@export_range(0.0, 20.0, 0.25, "or_greater", "suffix:s") var travel_boost_cooldown := 3.5

@export_group("视野与探索")
## 同通道无货架遮挡时的基础可视搜索半径（像素），再按性格缩放。
@export_range(100.0, 3000.0, 20.0, "or_greater", "suffix:px") var sight_radius := 720.0
## 货架拐角或柜台旁的近身察觉距离（像素），可察觉近在咫尺的遮挡商品。
@export_range(0.0, 800.0, 10.0, "or_greater", "suffix:px") var corner_sense_radius := 280.0
## 看到商品后脱离视野还能记住的基础秒数，再按性格缩放。
@export_range(0.0, 30.0, 0.5, "or_greater", "suffix:s") var item_memory_seconds := 6.0

@export_group("拥堵避让")
## 同一辆可见购物车持续停留在此范围内，才累计僵持时间。
@export_range(1.0, 400.0, 1.0, "or_greater", "suffix:px") var crowd_radius := 120.0
## 持续靠近且没有拿货、换货或交锋多少秒后，选择压分或驶离。
@export_range(0.2, 10.0, 0.1, "or_greater", "suffix:s") var crowd_delay := 2.0
## 要与原来那组车拉开的距离，实际使用值至少为拥堵判定半径。
@export_range(1.0, 500.0, 1.0, "or_greater", "suffix:px") var crowd_clearance := 160.0

## 靠墙或被堵在角落时的避让与脱困。

# 旧场景保存的远距离速度覆盖值迁移到共享的巡航参数。
var sprint_speed: float:
	get: return cruise_speed
	set(value): cruise_speed = value

var rivals: Array[MarketCharacter]
## 教学模式固定待机桩：不移动、不决策、不拾取，但物理保持激活以响应投掷与冲撞。
var stationary_dummy := false
var active := false:
	set(value):
		active = value
		freeze = not value
		if not value:
			travel_charge = 0.0
			travel_boost_cooldown_left = 0.0
			_reset_interaction()
			_commit_left = 0.0
			linear_velocity = Vector2.ZERO
			if action == Action.AIM_THROW:
				set_action(Action.WAIT)
var action := Action.WAIT
var round_nickname := ""
## 由对局设置的主动交战权重，保留角色自身的攻击偏好。
var attack_desire_scale := 1.0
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
var travel_boost_cooldown_left := 0.0
var _interact_elapsed := 0.0
var _interacting := false
var _commit_left := 0.0
var retreat_point: Vector2
var patrol_leg := 0
var patrol_point: Vector2
var patrol_time_left := 0.0
var best_action: Action
var best_target: Node2D
var best_score: float
var throw_held_seconds := 0.0
var pending_ammo: ItemData
var _best_throw_ammo: ItemData
var countering := false
var pressing_score := false
var _best_pressure := false
var crowd := Crowd.new()
var raid_reach := 0.0
var raid_ammo: ItemData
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
var checkout_rect := Rect2()
var chain_bonus_rate := 0.1
var checkout_value_factor := 1.0
var round_time_left := INF
var checkout_rush := false
var _checkout_entry := Vector2.INF
var _time_bias := 0.0
var _time_bias_expires := 0.0
var _time_rng := RandomNumberGenerator.new()
var _time_rng_ready := false
var _seen_items: Dictionary[int, float] = {}
var _visited_sectors: Dictionary[Vector2i, float] = {}
var market_zones: Array[Dictionary] = []
var opening_zone_index := -1
var target_zone_index := -1
var _best_zone_index := -1
var _zone_visited_until: Dictionary[int, float] = {}


class ThrowAim:
	var charge := INF
	var miss := INF
	var direction: Vector2
	var flight_time := 0.0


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
	caption.modulate = preference.color
	leader.default_color = preference.color.darkened(0.25)
	cart.inventory_changed.connect(_on_inventory_changed)
	refresh_caption()


func settlement_record(player_id: int) -> Dictionary:
	var record := super(player_id)
	record["tag"] = preference.tag
	record["nickname"] = display_nickname()
	return record


func display_nickname() -> String:
	return preference.nickname if round_nickname.is_empty() else round_nickname


func _on_inventory_changed() -> void:
	crowd.reset_observation()
	if action == Action.AIM_THROW and pending_ammo not in cart.all_held_items():
		set_action(Action.WAIT)
		decision_left = action_pause_delay
	refresh_caption()


func set_action(next: Action, next_target: Node2D = null, counter := false, pressure := false) -> void:
	if next != action or next_target != target:
		travel_charge = 0.0
		travel_boost_used = false
		_reset_interaction()
		_commit_left = min_target_commit_seconds if next in [Action.PICK, Action.SWAP, Action.ATTACH_CART, Action.HUNT, Action.SHADOW] else 0.0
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
	if next != Action.CHECKOUT:
		checkout_rush = false
	pressing_score = pressure
	action = next
	target = next_target
	countering = counter


func refresh_caption() -> void:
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
	caption.text = "%s\n%s\n总重 %.2f kg" % [
		display_nickname(), "空车" if rows.is_empty() else "\n".join(rows), cart.cart_weight()]
	caption.reset_size()


func _reset_interaction() -> void:
	_interact_elapsed = 0.0
	_interacting = false


func _effective_cadence_scale() -> float:
	return preference.search_cadence_scale if preference else 1.0


func _effective_decision_interval() -> float:
	return decision_interval * _effective_cadence_scale()


func _effective_pause_delay() -> float:
	return action_pause_delay * _effective_cadence_scale()


func _effective_browse_speed() -> float:
	var scale := preference.search_speed_scale if preference else 0.80
	return cruise_speed * scale


func _required_interact_delay(for_action: Action) -> float:
	match for_action:
		Action.SWAP:
			return maxf(0.0, pickup_delay) + maxf(0.0, drop_delay)
		Action.PICK, Action.ATTACH_CART:
			return maxf(0.0, pickup_delay)
		_:
			return 0.0


func _finish_timed_action() -> void:
	_reset_interaction()
	_mark_sector_visited(global_position)
	set_action(Action.WAIT)
	decision_left = _effective_pause_delay()


func _current_target_valid() -> bool:
	if not is_instance_valid(target):
		return false
	match action:
		Action.PICK, Action.SWAP:
			return valid_item(target)
		Action.ATTACH_CART:
			return valid_attachable_cart(target)
		Action.HUNT, Action.SHADOW:
			return target is MarketCharacter and not (target as MarketCharacter).freeze
		_:
			return false


func _physics_process(delta: float) -> void:
	if not active:
		return
	super(delta)
	if stationary_dummy:
		return
	drive_time += delta
	cooldown = maxf(0, cooldown - delta)
	travel_boost_cooldown_left = maxf(0.0, travel_boost_cooldown_left - delta)
	_commit_left = maxf(0.0, _commit_left - delta)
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
		decision_left = action_pause_delay
	if action == Action.RETREAT:
		lock_left -= delta
		drive_towards(retreat_point, cruise_speed, WAYPOINT_RADIUS, delta)
		var safe := is_instance_valid(target) and global_position.distance_to(target.global_position) > guard_distance() + 48.0
		if safe or global_position.distance_to(retreat_point) < WAYPOINT_RADIUS or (lock_left <= 0 and (
				not navigation or (not crowd.stalled.is_empty() and not traffic.in_lane_encounter()))):
			set_action(Action.WAIT)
			decision_left = action_pause_delay
		return
	decision_left -= delta
	var invalid_target := (
		(action in [Action.PICK, Action.SWAP] and (not is_instance_valid(target) or not valid_item(target)))
		or (action == Action.ATTACH_CART and (not is_instance_valid(target) or not valid_attachable_cart(target)))
		or (action == Action.CHASE_TRAILER and (not is_instance_valid(target) or not valid_rival_trailer(target))))
	if invalid_target or (decision_left <= 0 and not _interacting):
		decide(not invalid_target)
		decision_left = _effective_decision_interval()
	if action in [Action.DASH, Action.AIM_THROW, Action.THROW, Action.RETREAT]:
		return
	if action in [Action.PICK, Action.SWAP] and is_instance_valid(target):
		var in_reach := global_position.distance_to(target.global_position) <= cart.pickup_radius
		var can_reach := in_reach and (not navigation or navigation.clear_segment(global_position, target.global_position, false))
		if can_reach:
			var needed := _required_interact_delay(action)
			var recollect := swap_recollect_cooldown if action == Action.SWAP else 0.0
			if needed <= 0.0:
				if cart.try_pick_up(target as Item, action == Action.SWAP, recollect):
					_finish_timed_action()
				else:
					_reset_interaction()
					drive_towards(target.global_position, _effective_browse_speed(), cart.pickup_radius, delta)
			else:
				if not _interacting:
					_interacting = true
					_interact_elapsed = 0.0
					travel_charge = 0.0
				drive_velocity(Vector2.ZERO, delta)
				_interact_elapsed += delta
				if _interact_elapsed >= needed:
					if cart.try_pick_up(target as Item, action == Action.SWAP, recollect):
						_finish_timed_action()
					else:
						_finish_timed_action()
		else:
			if _interacting:
				_reset_interaction()
			drive_towards(target.global_position, _effective_browse_speed(), cart.pickup_radius, delta)
	elif action == Action.ATTACH_CART and is_instance_valid(target):
		var candidate := target as MarketCart
		if not valid_attachable_cart(candidate):
			_finish_timed_action()
		else:
			var in_reach := global_position.distance_to(candidate.global_position) <= cart.pickup_radius
			var can_reach := in_reach and (not navigation or navigation.clear_segment(global_position, candidate.global_position, false))
			if can_reach:
				var needed := _required_interact_delay(Action.ATTACH_CART)
				if needed <= 0.0:
					if cart_train.try_attach_cart(candidate):
						_finish_timed_action()
					else:
						_reset_interaction()
						drive_towards(candidate.global_position, _effective_browse_speed(), cart.pickup_radius, delta)
				else:
					if not _interacting:
						_interacting = true
						_interact_elapsed = 0.0
						travel_charge = 0.0
					drive_velocity(Vector2.ZERO, delta)
					_interact_elapsed += delta
					if _interact_elapsed >= needed:
						if cart_train.try_attach_cart(candidate):
							_finish_timed_action()
						else:
							_finish_timed_action()
			else:
				if _interacting:
					_reset_interaction()
				drive_towards(candidate.global_position, _effective_browse_speed(), cart.pickup_radius, delta)
	elif action == Action.CHASE_TRAILER and is_instance_valid(target):
		var trailer := target as MarketCart
		if not valid_rival_trailer(trailer):
			set_action(Action.WAIT)
			decision_left = action_pause_delay
		elif (cooldown <= 0.0 and global_position.distance_to(trailer.global_position) <= dash_distance
				and (not navigation or navigation.clear_segment(global_position, trailer.global_position))
				and can_break_trailer_by_ram(trailer)):
			begin_dash(global_position.direction_to(trailer.global_position), trailer.owner_character, countering, _best_pressure)
		else:
			drive_towards(trailer.global_position, cruise_speed, 0.0, delta)
	elif action == Action.CHASE and is_instance_valid(target):
		drive_towards(target.global_position, cruise_speed, 0.0, delta)
	elif action in [Action.HUNT, Action.SHADOW] and is_instance_valid(target):
		follow_raid_target(target as MarketCharacter, delta)
	elif action == Action.DISPERSE:
		lock_left -= delta
		if Crowd.clear_of(crowd.leaving, global_position, dispersal_distance()):
			set_action(Action.WAIT)
			decision_left = action_pause_delay
		elif lock_left <= 0.0:
			make_space(null, true)
		elif global_position.distance_to(retreat_point) >= WAYPOINT_RADIUS:
			drive_towards(retreat_point, cruise_speed, WAYPOINT_RADIUS, delta)
		else:
			drive_velocity(Vector2.ZERO, delta)
			lock_left = minf(lock_left, decision_interval)
	elif action == Action.CHECKOUT:
		if not checkout_rect.has_area() or cart.all_held_items().is_empty():
			checkout_rush = false
			set_action(Action.WAIT)
			decision_left = action_pause_delay
		else:
			drive_towards(_checkout_destination(), cruise_speed, WAYPOINT_RADIUS, delta)
	elif action == Action.PATROL:
		patrol_time_left -= delta
		if (not navigation and patrol_time_left <= 0) or global_position.distance_to(patrol_point) < WAYPOINT_RADIUS:
			_mark_sector_visited(global_position)
			if not next_patrol_point() and not _recover_from_wait():
				set_action(Action.WAIT)
				return
		var transit := (target_zone_index >= 0 and target_zone_index < market_zones.size()
			and not (market_zones[target_zone_index].rect as Rect2).has_point(global_position))
		var move_speed := patrol_speed
		if transit:
			move_speed = cruise_speed if opening_zone_index == target_zone_index else _effective_browse_speed()
		drive_towards(patrol_point, move_speed, WAYPOINT_RADIUS, delta)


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
	decision_left = action_pause_delay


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
	if action in [Action.PICK, Action.SWAP, Action.CHASE, Action.HUNT, Action.SHADOW, Action.ATTACH_CART, Action.CHASE_TRAILER] and is_instance_valid(target):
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
			_try_jettison_empty_trailer()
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
	var speed_limit := minf(effective_cruise_speed(), speed_at_current_load(travel_speed) * puddle_speed_factor())
	var heading := offset.normalized()
	var urgent_deadline := not is_inf(round_time_left) and _deadline_slack(braking_distance / maxf(speed_limit, 35.0)) < maxf(6.0, preference.deadline_margin() + 4.0)
	var in_transit_patrol := (action == Action.PATROL and target_zone_index >= 0 and target_zone_index < market_zones.size()
		and not (market_zones[target_zone_index].rect as Rect2).has_point(global_position))
	var want_boost := false
	if action in [Action.HUNT, Action.CHASE_TRAILER]:
		want_boost = true
	elif action == Action.CHECKOUT:
		want_boost = (checkout_rush or urgent_deadline) and braking_distance >= 120.0
	elif in_transit_patrol:
		want_boost = braking_distance >= 380.0
	elif action in [Action.PICK, Action.SWAP, Action.ATTACH_CART]:
		want_boost = braking_distance >= LONG_RUN_BOOST_DISTANCE or (urgent_deadline and braking_distance >= 180.0)
	if allow_boost and want_boost and not travel_boost_used and travel_boost_cooldown_left <= 0.0 and backoff_left <= 0:
		var boosted_velocity := linear_velocity + heading * speed_at_current_load(launch_speed)
		var aligned := linear_velocity.dot(heading) > 0.9 * linear_velocity.length()
		var stop := global_position + boosted_velocity * boosted_velocity.length() / (2.0 * acceleration)
		if aligned and braking_distance > 0.0 and boosted_velocity.length() <= safe_speed and (not navigation or navigation.clear_segment(global_position, stop)):
			travel_charge += delta
			if travel_charge >= charge_seconds:
				travel_charge = 0.0
				launch(heading, 1.0)
				travel_boost_used = true
				travel_boost_cooldown_left = travel_boost_cooldown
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
	if stationary_dummy:
		return
	decision_left = action_pause_delay
	make_space()


func valid_item(item: Node2D) -> bool:
	if not is_instance_valid(item) or not (item is Item) or item.is_queued_for_deletion():
		return false
	var shop_item := item as Item
	if shop_item.in_flight or shop_item.is_pickup_blocked_for(self):
		return false
	return not cart.items_parent or shop_item.get_parent() == cart.items_parent


func valid_attachable_cart(node: Node2D) -> bool:
	if not is_instance_valid(node) or not (node is MarketCart) or not cart_train or not cart_train.can_attach_more_carts():
		return false
	return (node as MarketCart).can_attach_for(self)


func valid_rival_trailer(node: Node2D) -> bool:
	if not is_instance_valid(node) or not (node is MarketCart):
		return false
	var trailer := node as MarketCart
	return trailer.is_attached() and is_instance_valid(trailer.owner_character) and trailer.owner_character != self and not trailer.owner_character.freeze


func pending_pickup(item: Item) -> bool:
	if not active or target != item or action not in [Action.PICK, Action.SWAP]:
		return false
	return item.can_pick_up(global_position, cart.pickup_radius, self) and (not navigation or navigation.clear_segment(global_position, item.global_position, false))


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
			if rival.cart_train:
				for sub_cart in rival.cart_train.sub_carts:
					if is_instance_valid(sub_cart):
						nearest = minf(nearest, point.distance_to(sub_cart.global_position + sub_cart.linear_velocity * lookahead))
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
	var checkout_pull_origin := checkout_rect.get_center() if checkout_rect.has_area() and not cart.all_held_items().is_empty() else Vector2.INF
	var origin_checkout_dist := global_position.distance_to(checkout_pull_origin) if checkout_pull_origin.is_finite() else 0.0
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
		if not separate and checkout_pull_origin.is_finite():
			var gain_to_checkout := clampf((origin_checkout_dist - point.distance_to(checkout_pull_origin)) / radius, -0.35, 1.0)
			gap += gain_to_checkout * (30.0 + 48.0 * preference.guard_bias)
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
		if threat and not separate and effective_cruise_speed() < cruise_speed * 0.88:
			_try_jettison_empty_trailer()
		if (threat and not separate and cart_train and not cart_train.sub_carts.is_empty()
				and effective_cruise_speed() < cruise_speed * 0.72
				and preference.guard_bias >= preference.aggression
				and cart.own_cargo_weight() > 0.0):
			# 遇敌逃生时若负重严重拖慢车速，保守型 NPC 在 5.3 主车容量足以保住大多数价值时全断极速脱身。
			var spill_cents := _estimate_severed_overflow_cents(self, 0)
			if cart.savings_cents() - spill_cents > spill_cents:
				cart_train.cut_all_sub_carts()
		lock_left = escape_length / minf(speed_at_current_load(cruise_speed), REFERENCE_SPEED) + 0.2
		set_action(Action.DISPERSE if separate else Action.RETREAT, threat)
	elif separate:
		# 靠墙时等到下一次决策再探路，继续遵守单车道让行权。
		lock_left = DECISION_INTERVAL
		set_action(Action.DISPERSE)


func _patrol_sector(point: Vector2) -> Vector2i:
	return Vector2i((point / PATROL_SECTOR_SIZE).floor())


func _mark_sector_visited(point: Vector2) -> void:
	for key: Vector2i in _visited_sectors.keys():
		if _visited_sectors[key] <= drive_time:
			_visited_sectors.erase(key)
	_visited_sectors[_patrol_sector(point)] = drive_time + PATROL_MEMORY_SECONDS


func _effective_sight_radius() -> float:
	var scale := preference.search_sight_scale if preference else 1.0
	return sight_radius * scale


func _item_visible_now(item: Item) -> bool:
	var sight := _effective_sight_radius()
	var corner := corner_sense_radius
	if not item.shelf_bound:
		sight *= 1.15
		corner *= 1.15
	var dist := global_position.distance_to(item.global_position)
	if dist <= corner:
		return true
	if dist > sight:
		return false
	return not navigation or navigation.clear_segment(global_position, item.global_position, false)


func _refresh_item_memory() -> void:
	for id: int in _seen_items.keys():
		if _seen_items[id] <= drive_time:
			_seen_items.erase(id)
	if not cart.items_parent:
		return
	var memory_scale := preference.search_memory_scale if preference else 1.0
	var ttl := maxf(0.1, item_memory_seconds * memory_scale)
	for item: Item in cart.items_parent.get_children():
		if not valid_item(item):
			_seen_items.erase(item.get_instance_id())
			continue
		if _item_visible_now(item):
			_seen_items[item.get_instance_id()] = drive_time + ttl


func _is_item_perceived(item: Item) -> bool:
	if action in [Action.PICK, Action.SWAP] and target == item:
		return true
	return _seen_items.get(item.get_instance_id(), 0.0) > drive_time


func _pick_zone_patrol_point(zone_idx: int, ignore_ignored := false) -> bool:
	if zone_idx < 0 or zone_idx >= market_zones.size():
		return false
	var raw_rect := market_zones[zone_idx].rect as Rect2
	var inner := raw_rect.grow(-80.0) if raw_rect.size.x > 200.0 and raw_rect.size.y > 200.0 else raw_rect
	var inside_zone := raw_rect.has_point(global_position)
	var opening_trip := not inside_zone and opening_zone_index == zone_idx
	var desired_gap := maxf(CONTEST_RADIUS * 1.6, dispersal_distance() * 1.2)
	var seat := maxi(0, rivals.find(self))
	var best_score := -INF
	var best_point := Vector2.INF
	var leg_length := 0.0
	for step in 9:
		var idx := (step + seat + patrol_leg) % 9
		var gx := float(idx % 3) * 0.5
		var gy := float(idx / 3) * 0.5
		var tx := lerpf(inner.position.x + inner.size.x * 0.15, inner.end.x - inner.size.x * 0.15, gx)
		var ty := lerpf(inner.position.y + inner.size.y * 0.15, inner.end.y - inner.size.y * 0.15, gy)
		var point := Vector2(tx, ty)
		if global_position.distance_to(point) < WAYPOINT_RADIUS * 4.0:
			continue
		if not ignore_ignored and navigation and ignored_until.get(navigation.cell(point), 0.0) > drive_time:
			continue
		var unvisited := float(_visited_sectors.get(_patrol_sector(point), 0.0)) <= drive_time
		if inside_zone and not ignore_ignored and not unvisited:
			continue
		var path := navigation.path(global_position, point) if navigation else PackedVector2Array([point])
		if path.is_empty():
			continue
		var length := Navigation.path_length(global_position, path)
		var clearance := minf(nearest_rival_distance(point), desired_gap)
		var score := clearance + (desired_gap * 0.9 if unvisited else 0.0)
		if opening_trip:
			score -= length * 0.16
		if score > best_score:
			best_score = score
			best_point = point
			leg_length = length
	patrol_leg += 1
	if not best_point.is_finite():
		return false
	patrol_point = best_point
	var patrol_target_speed := patrol_speed if inside_zone else (cruise_speed if opening_trip else _effective_browse_speed())
	var move_speed := speed_at_current_load(patrol_target_speed)
	patrol_time_left = leg_length / maxf(move_speed, 35.0) + 0.75
	return true


func _zone_rivals_count(zone_rect: Rect2, zone_idx: int) -> int:
	var count := 0
	for rival in rivals:
		if rival == self or not is_instance_valid(rival) or rival.freeze:
			continue
		var heading_here := rival is MarketGrandma and (rival as MarketGrandma).action == Action.PATROL and (rival as MarketGrandma).target_zone_index == zone_idx
		if zone_rect.has_point(rival.global_position) or heading_here:
			count += 1
	return count


func _max_zone_avg_cents() -> float:
	var peak := 0.0
	for zone in market_zones:
		peak = maxf(peak, float(zone.get("avg_savings_cents", 0.0)))
	return peak


func _weakest_held_cents() -> float:
	if cart.used_slots() < cart.slot_limit or cart.held_items.is_empty():
		return 0.0
	var lowest := INF
	for data in cart.held_items:
		lowest = minf(lowest, float(data.savings_cents()))
	return lowest if is_finite(lowest) else 0.0


## 「去哪找」：基于四区位置与平均价值认知，独立规划要前往搜寻的目标板块，不透视单件具体货位。
func _evaluate_search_zones(allow_inside := false) -> Dictionary:
	if market_zones.is_empty():
		return {"index": -1, "score": 0.0}
	var max_avg := maxf(_max_zone_avg_cents(), 1.0)
	var min_held := _weakest_held_cents()
	var fill_ratio := float(cart.used_slots()) / float(maxi(1, cart.slot_limit))
	var transit_speed := maxf(speed_at_current_load(_effective_browse_speed()), 40.0)
	var best_idx := -1
	var best_zone_score := 0.0
	for i in market_zones.size():
		var zone := market_zones[i]
		var rect := zone.rect as Rect2
		var inside := rect.has_point(global_position)
		if inside and not allow_inside:
			continue
		var avg_cents := float(zone.get("avg_savings_cents", 0.0))
		if cart.used_slots() >= cart.slot_limit and avg_cents <= min_held * 1.1:
			continue
		var center := rect.get_center()
		var dist := global_position.distance_to(center)
		if _detour_slack(center, dist / transit_speed, 2.5) < 0.0:
			continue
		var value_appeal := clampf(avg_cents / max_avg, 0.08, 1.0)
		var near_appeal := 1.0 / (1.0 + dist / 1500.0)
		var appeal := lerpf(near_appeal, value_appeal, 0.20 + 0.72 * preference.value_bias)
		var rivals_in_zone := _zone_rivals_count(rect, i)
		if preference.crowd_bias < 0.0:
			appeal /= (1.0 + float(rivals_in_zone) * (0.45 - 0.65 * preference.crowd_bias))
		elif preference.crowd_bias > 0.0:
			appeal *= (1.0 + 0.14 * preference.crowd_bias * minf(float(rivals_in_zone), 3.0))
		appeal /= 1.0 + 0.35 * maxi(0, rivals_in_zone - 1)
		if float(_zone_visited_until.get(i, 0.0)) > drive_time:
			appeal *= 0.20
		if target_zone_index == i:
			appeal *= 1.20
		var score := 0.56 * appeal * (1.0 - 0.35 * fill_ratio)
		if score > best_zone_score:
			best_zone_score = score
			best_idx = i
	return {"index": best_idx, "score": best_zone_score}


func consider_search_zone(scarce: bool) -> void:
	_best_zone_index = -1
	if scarce or market_zones.is_empty():
		return
	var plan := _evaluate_search_zones(false)
	var idx := int(plan.index)
	var score := float(plan.score)
	if idx >= 0 and score > 0.0 and consider(Action.PATROL, null, score):
		_best_zone_index = idx


func next_patrol_point(ignore_ignored := false) -> bool:
	if not market_zones.is_empty():
		if target_zone_index >= 0 and target_zone_index < market_zones.size():
			if _pick_zone_patrol_point(target_zone_index, ignore_ignored):
				return true
			if not ignore_ignored:
				_zone_visited_until[target_zone_index] = drive_time + ZONE_COOLDOWN_SECONDS
		var next_plan := _evaluate_search_zones(true)
		var chosen := int(next_plan.index)
		if chosen >= 0:
			target_zone_index = chosen
			if _pick_zone_patrol_point(chosen, ignore_ignored):
				return true
	# 内外双环共 16 个交错巡逻点，按座位与步进错开，优先挑未刚逛过且远离对手的通道区域。
	var seat := maxi(0, rivals.find(self))
	var stride := 1 if seat % 2 == 0 else -1
	var bounds := cart.ground_bounds
	var safe_bounds := bounds.grow(-16.0) if bounds.size.x > 48.0 and bounds.size.y > 48.0 else bounds
	var best_score := -INF
	var leg_length := 0.0
	var desired_gap := maxf(CONTEST_RADIUS * 1.8, dispersal_distance() * 1.4)
	var nearby := nearest_rival_distance(global_position) < desired_gap
	for step in 16:
		var ring := (step + seat + patrol_leg) % 2
		var sector := posmod(seat + (patrol_leg + step) * stride, 8)
		var angle := TAU * (sector + (0.5 if ring == 1 else 0.0)) / 8.0
		var scale := 0.42 if ring == 0 else 0.24
		var point := (bounds.get_center() + Vector2.RIGHT.rotated(angle) * bounds.size * scale).clamp(safe_bounds.position, safe_bounds.end)
		if not ignore_ignored and global_position.distance_to(point) < WAYPOINT_RADIUS * 4.0:
			continue
		if not ignore_ignored and navigation and ignored_until.get(navigation.cell(point), 0.0) > drive_time:
			continue
		var clearance := minf(nearest_rival_distance(point), desired_gap)
		var path := navigation.path(global_position, point) if navigation else PackedVector2Array([point])
		if path.is_empty():
			continue
		if nearby:
			clearance += minf(nearest_rival_distance(global_position.move_toward(path[0], PERSONAL_SPACE), Traffic.LOOKAHEAD), dispersal_distance())
		var unvisited := float(_visited_sectors.get(_patrol_sector(point), 0.0)) <= drive_time
		var exploration_score := clearance + (desired_gap * 0.9 if unvisited else 0.0)
		if exploration_score > best_score:
			best_score = exploration_score
			patrol_point = point
			leg_length = Navigation.path_length(global_position, path)
			if not nearby and unvisited and clearance >= desired_gap:
				break
	patrol_leg += 1
	if best_score == -INF:
		return false
	patrol_time_left = leg_length / speed_at_current_load(patrol_speed) + 0.75
	return true


func _recover_from_wait() -> bool:
	if cart.ground_bounds.has_area() and next_patrol_point(true):
		set_action(Action.PATROL)
		return true
	if navigation:
		var clear_pt := navigation.nearest_clear_point(global_position)
		if clear_pt.is_finite() and clear_pt.distance_to(global_position) > 1.0:
			patrol_point = clear_pt
			patrol_time_left = maxf(decision_interval, clear_pt.distance_to(global_position) / maxf(patrol_speed, 40.0) + 0.5)
			set_action(Action.PATROL)
			return true
	if cart.ground_bounds.has_area():
		var best_pt := Vector2.INF
		var best_gap := -INF
		for i in 8:
			var pt := (global_position + Vector2.RIGHT.rotated(i * TAU / 8.0) * RETREAT_DISTANCE).clamp(cart.ground_bounds.position, cart.ground_bounds.end)
			if global_position.distance_to(pt) <= 8.0:
				continue
			if navigation and not navigation.clear_segment(global_position, pt, false):
				continue
			var gap := nearest_rival_distance(pt)
			if gap > best_gap:
				best_gap = gap
				best_pt = pt
		if best_pt.is_finite():
			patrol_point = best_pt
			patrol_time_left = decision_interval + 0.5
			set_action(Action.PATROL)
			return true
	return false


func consider(candidate_action: Action, candidate: Node2D, score: float) -> bool:
	var matches_current := action == candidate_action and (candidate == target if candidate == null else (is_instance_valid(target) and candidate == target))
	if matches_current:
		var hysteresis := preference.switch_margin * 0.2 if candidate_action == Action.CHECKOUT and not checkout_rush else preference.switch_margin
		score += hysteresis
	if score <= best_score:
		return false
	best_score = score
	best_target = candidate
	best_action = candidate_action
	return true


func _target_crowd_count(item: Node2D) -> int:
	if not is_instance_valid(item):
		return 0
	var count := 0
	for rival in rivals:
		if rival == self or not is_instance_valid(rival) or rival.freeze:
			continue
		var near := rival.global_position.distance_squared_to(item.global_position) <= CONTEST_RADIUS * CONTEST_RADIUS
		var claiming := rival is MarketGrandma and (rival as MarketGrandma).action in [Action.PICK, Action.SWAP] and (rival as MarketGrandma).target == item
		if near or claiming:
			count += 1
	return count


func _checkout_congestion() -> int:
	if not checkout_rect.has_area():
		return 0
	var zone := checkout_rect.grow(180.0)
	var count := 0
	for rival in rivals:
		if rival == self or not is_instance_valid(rival) or rival.freeze or rival.stun_left > 0.0:
			continue
		var in_zone := zone.has_point(rival.global_position)
		var heading_checkout := rival is MarketGrandma and (rival as MarketGrandma).action == Action.CHECKOUT
		if in_zone or heading_checkout:
			count += 1
	return count


func _continue_opening_trip() -> bool:
	if opening_zone_index < 0:
		return false
	var zone_rect: Rect2 = market_zones[opening_zone_index].rect
	if drive_time >= OPENING_TRAVEL_SECONDS or zone_rect.has_point(global_position):
		opening_zone_index = -1
		return false
	if action == Action.PATROL and target_zone_index == opening_zone_index:
		return true
	if _pick_zone_patrol_point(opening_zone_index):
		target_zone_index = opening_zone_index
		set_action(Action.PATROL)
		return true
	opening_zone_index = -1
	return false


func decide(respect_commit := false) -> void:
	_observe_throws()
	best_action = Action.WAIT
	best_target = null
	best_score = 0.0
	_best_pressure = false
	_best_throw_ammo = null
	_best_zone_index = -1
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
	if not all_goods.is_empty():
		_plan_checkout_entry()
	else:
		_checkout_entry = Vector2.INF
	if not counter and _should_rush_checkout():
		checkout_rush = true
		set_action(Action.CHECKOUT)
		return
	checkout_rush = false
	var boxed_in := not crowd.boxed.is_empty() and not traffic.in_lane_encounter()
	if not counter and action == Action.DISPERSE and not Crowd.clear_of(crowd.leaving, global_position, dispersal_distance()):
		return
	if not counter and not boxed_in and _continue_opening_trip():
		return
	if not counter and not boxed_in and respect_commit and _commit_left > 0.0 and action in [Action.PICK, Action.SWAP, Action.ATTACH_CART, Action.HUNT, Action.SHADOW] and _current_target_valid():
		var crowd_averse := preference.crowd_bias < 0.0 or preference.guard_bias > preference.aggression
		var crowded_target := action in [Action.PICK, Action.SWAP] and _target_crowd_count(target) >= 2
		var target_in_duel := action in [Action.HUNT, Action.SHADOW] and Crowd.rival_in_duel(self, target as MarketCharacter)
		if target_in_duel or (crowd_averse and (not crowd.stalled.is_empty() or crowded_target)):
			_commit_left = 0.0
		else:
			if not crowd.stalled.is_empty() and not traffic.in_lane_encounter():
				_disperse(crowd.stalled)
			return
	if not counter:
		var duel := crowd.nearby_duel(self)
		var avoid := crowd.leaving
		var partner: MarketCharacter
		if duel.has(self):
			partner = duel[1] if duel[0] == self else duel[0]
		elif not duel.is_empty():
			avoid = duel
		var reachable_goods: Dictionary[int, bool] = {}
		var goods_rate := consider_goods(avoid, reachable_goods)
		consider_carts(avoid, reachable_goods)
		var scarce := goods_rate <= 0.0 and (not cart.items_parent or not cart.items_parent.get_children().any(valid_item))
		consider_checkout(goods_rate, scarce, avoid)
		consider_search_zone(scarce)
		if not avoid.is_empty():
			if best_action == Action.WAIT and (action == Action.DISPERSE or not traffic.in_lane_encounter()) and not Crowd.clear_of(avoid, global_position, dispersal_distance()):
				_disperse(avoid)
				return
		elif preference.aggression > 0 and vulnerable():
			if scarce and cart_train and not cart_train.sub_carts.is_empty():
				_try_jettison_empty_trailer()
			var opponents: Array[MarketCharacter] = []
			for rival in rivals:
				if partner and rival != partner:
					continue
				if rival == self or rival.freeze:
					continue
				if not partner and Crowd.rival_in_duel(self, rival):
					continue
				var has_loaded_trailer := rival.cart_train != null and _estimate_severed_overflow_cents(rival, 0) > 0
				if cooldown <= 0 and rival.cart_train and not rival.cart_train.sub_carts.is_empty():
					consider_rival_trailers(rival, goods_rate, scarce)
				var has_head_loot := rival.vulnerable() and not rival.cart.held_items.is_empty()
				if has_head_loot or has_loaded_trailer:
					opponents.append(rival)
				if has_head_loot and cooldown <= 0:
					consider_opponent(rival, false, goods_rate, scarce)
			if scarce and not partner and preference.scarcity_pressure > 0 and best_action == Action.WAIT and crowd.stalled.is_empty():
				for rival in opponents:
					consider_raid(rival)
		if boxed_in and best_action not in [Action.CHASE, Action.THROW, Action.HUNT, Action.CHASE_TRAILER]:
			var safe_pickup := false
			if best_action in [Action.PICK, Action.SWAP, Action.ATTACH_CART] and is_instance_valid(best_target):
				var point := best_target.global_position
				safe_pickup = Crowd.clear_of(crowd.boxed, point, CONTEST_RADIUS) or (
					global_position.distance_squared_to(point) <= cart.pickup_radius * cart.pickup_radius and _rivals_near(point) <= 1)
			if not safe_pickup:
				_disperse(crowd.boxed)
				return
		if not crowd.stalled.is_empty() and not traffic.in_lane_encounter():
			var crowd_averse := preference.crowd_bias < 0.0 or preference.guard_bias > preference.aggression
			var disperse_from_checkout := best_action == Action.CHECKOUT and crowd_averse
			var disperse_from_pick := best_action in [Action.PICK, Action.SWAP] and preference.crowd_bias < -0.2 and is_instance_valid(best_target) and global_position.distance_to(best_target.global_position) > cart.pickup_radius
			if best_action == Action.WAIT or disperse_from_checkout or disperse_from_pick:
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
	elif best_action == Action.CHASE_TRAILER and valid_rival_trailer(best_target) and global_position.distance_to(best_target.global_position) <= dash_distance and (not navigation or navigation.clear_segment(global_position, best_target.global_position)) and can_break_trailer_by_ram(best_target as MarketCart):
		begin_dash(global_position.direction_to(best_target.global_position), (best_target as MarketCart).owner_character, counter, _best_pressure)
	elif best_action == Action.THROW:
		throw_held_seconds = 0.0
		pending_ammo = _best_throw_ammo
		crowd.announce(best_target, cart.throw_rules.hold_seconds + cart.throw_rules.charge_seconds + DECISION_INTERVAL)
		set_action(Action.AIM_THROW, best_target, counter, _best_pressure)
	elif best_action == Action.PATROL:
		var zone_changed := _best_zone_index >= 0 and _best_zone_index != target_zone_index
		if _best_zone_index >= 0:
			target_zone_index = _best_zone_index
		if action != Action.PATROL or zone_changed:
			reset_route()
			if cart.ground_bounds.has_area() and next_patrol_point():
				set_action(Action.PATROL)
			else:
				_recover_from_wait()
	elif best_action != Action.WAIT:
		set_action(best_action, best_target)
	elif action != Action.PATROL:
		set_action(Action.WAIT)
		make_space()
		if action == Action.WAIT and cart.ground_bounds.has_area() and next_patrol_point():
			set_action(Action.PATROL)
		if action == Action.WAIT:
			_recover_from_wait()
	elif not all_goods.is_empty() and traffic.mode == Traffic.Mode.CLEAR:
		# 所有带货性格在游场时都按车链长度保持安全社交间距，避免多车并排擦肩扎堆（单车道会车让行期除外）。
		var sub_count := cart_train.sub_carts.size() if cart_train else 0
		var patrol_space := PERSONAL_SPACE + 18.0 * float(sub_count)
		var here_gap := nearest_rival_distance(global_position)
		var ahead := global_position.move_toward(patrol_point, PERSONAL_SPACE)
		var ahead_gap := nearest_rival_distance(ahead, Traffic.LOOKAHEAD)
		if here_gap < patrol_space * 0.85:
			make_space()
			if action == Action.PATROL and cart.ground_bounds.has_area():
				next_patrol_point()
		elif ahead_gap < patrol_space and cart.ground_bounds.has_area():
			next_patrol_point()


func _disperse(neighbours: Array[MarketCharacter]) -> void:
	var replan := action != Action.DISPERSE
	for car in neighbours:
		if not crowd.leaving.has(car):
			crowd.leaving.append(car)
			replan = true
	if replan:
		traffic.release_pass()
		make_space(null, true)


func consider_goods(avoid: Array[MarketCharacter] = [], reachable_out: Dictionary = {}) -> float:
	_refresh_item_memory()
	var best_rate := 0.0
	var cargo_value := clampf(cart.savings_cents() / 1500.0, 0.0, 1.0)
	var en_route_checkout := action == Action.CHECKOUT and not checkout_rush and checkout_rect.has_area()
	var checkout_point := _checkout_destination() if en_route_checkout else Vector2.ZERO
	var direct_to_checkout := route_distance(global_position, checkout_point, 16.0) if en_route_checkout else INF
	var load_speed := speed_at_current_load(_effective_browse_speed())
	var crowd_bonus := 0.5 * maxf(0.0, preference.crowd_bias)
	var max_checkout_bonus := 0.55 * maxf(0.0, 1.15 - 0.35 * preference.guard_bias)
	var can_prune := preference.crowd_bias <= 3.0
	# 同一轮决策中，地上同款商品的换货组合相同。
	var offers: Dictionary[ItemData, Interaction.Grid.Offer] = {}
	var candidates: Array[Dictionary] = []
	for item: Item in cart.items_parent.get_children():
		if not valid_item(item) or not _is_item_perceived(item):
			continue
		if ignored_until.get(item.get_instance_id(), 0.0) > drive_time:
			continue
		if not offers.has(item.data):
			offers[item.data] = cart.best_offer(item.data)
		var offer := offers[item.data]
		if not offer or offer.gain <= 0:
			continue
		var pick := Action.PICK if offer.removed.is_empty() else Action.SWAP
		var direct_dist := global_position.distance_to(item.global_position)
		var min_travel := maxf(0.0, direct_dist - cart.pickup_radius)
		var max_near := 1.0 / (1.0 + direct_dist / REFERENCE_SPEED)
		var max_rate := offer.gain / (DECISION_INTERVAL + min_travel / load_speed)
		var max_value := max_rate / (max_rate + 100.0)
		var max_score := lerpf(max_near, max_value, preference.value_bias) + crowd_bonus
		if direct_dist <= cart.pickup_radius:
			max_score += 0.6
		elif en_route_checkout and not is_inf(direct_to_checkout) and (offer.removed.is_empty() or offer.gain >= 150):
			max_score += max_checkout_bonus
		if action == pick and is_instance_valid(target) and target == item:
			max_score += preference.switch_margin
		candidates.append({
			"item": item,
			"offer": offer,
			"pick": pick,
			"direct_dist": direct_dist,
			"max_rate": max_rate,
			"max_score": max_score,
			"order": candidates.size(),
		})
	if can_prune:
		candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			if not is_equal_approx(float(a.max_score), float(b.max_score)):
				return float(a.max_score) > float(b.max_score)
			return int(a.order) < int(b.order))
	for entry in candidates:
		if can_prune and float(entry.max_score) < best_score - 0.000001 and float(entry.max_rate) <= best_rate:
			continue
		var item: Item = entry.item
		var offer: Interaction.Grid.Offer = entry.offer
		var pick: Action = entry.pick
		var direct_dist: float = entry.direct_dist
		var travel := route_distance(global_position, item.global_position, cart.pickup_radius)
		reachable_out[item.get_instance_id()] = not is_inf(travel)
		if is_inf(travel):
			continue
		# 倒计时规划：捡完这件货还来得及赶到收银台，才值得去捡。
		if _detour_slack(item.global_position, travel / load_speed, _required_interact_delay(pick)) < 0.0:
			continue
		var distance := travel + minf(cart.pickup_radius, direct_dist)
		if distance > cart.pickup_radius and not Crowd.clear_of(avoid, item.global_position, crowd_radius):
			continue
		var near := 1.0 / (1.0 + distance / REFERENCE_SPEED)
		var rate := offer.gain / (DECISION_INTERVAL + travel / load_speed)
		var value := rate / (rate + 100.0)
		var nearby_carts := 0
		var claimants := 0
		var fighting := false
		var rival_in_reach := false
		for rival in rivals:
			if rival == self or rival.freeze:
				continue
			var rival_distance := rival.global_position.distance_to(item.global_position)
			var nearby := rival_distance <= CONTEST_RADIUS
			if nearby and navigation:
				nearby = route_distance(rival.global_position, item.global_position, rival.cart.pickup_radius) <= CONTEST_RADIUS - rival.cart.pickup_radius
			var claiming := rival is MarketGrandma and (rival as MarketGrandma).action in [Action.PICK, Action.SWAP] and (rival as MarketGrandma).target == item
			if claiming:
				claimants += 1
			if nearby:
				nearby_carts += 1
				rival_in_reach = rival_in_reach or (rival.stun_left <= 0.0 and rival_distance <= rival.cart.pickup_radius)
				fighting = fighting or recently_fighting(rival)
		var contenders := maxi(nearby_carts, claimants)
		# 靠近自己的散货优先抢。赶到时别人早已能拾取且现场正在混战，或已有 3 车扎堆，则放弃这件货避免演变为大混战。
		if distance > cart.pickup_radius and (nearby_carts >= 3 or (preference.crowd_bias < -0.3 and contenders >= 2)):
			continue
		if rival_in_reach and fighting and nearby_carts >= 2 and travel > load_speed * DECISION_INTERVAL:
			continue
		best_rate = maxf(best_rate, rate)
		var score := lerpf(near, value, preference.value_bias) + 0.5 * preference.crowd_bias * minf(nearby_carts / 3.0, 1.0)
		if distance <= cart.pickup_radius:
			score += 0.6
		else:
			if en_route_checkout and not is_inf(direct_to_checkout) and (offer.removed.is_empty() or offer.gain >= 150):
				var item_to_checkout := route_distance(item.global_position, checkout_point, 16.0)
				if not is_inf(item_to_checkout):
					var detour := maxf(0.0, travel + item_to_checkout - direct_to_checkout)
					if detour <= 240.0:
						score += lerpf(0.55, 0.25, detour / 240.0) * (1.15 - 0.35 * preference.guard_bias)
			var exposure := clampf((distance - cart.pickup_radius) / CONTEST_RADIUS, 0.0, 1.0)
			var risk := maxi(0, nearby_carts - 1) * (0.6 - 0.2 * preference.crowd_bias)
			if fighting:
				risk += 0.4 + preference.guard_bias * cargo_value
			if preference.crowd_bias < -0.05 and claimants > 0:
				var avoid_claim := 0.45 - 0.55 * preference.crowd_bias
				score /= (1.0 + float(claimants) * avoid_claim)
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
	return 2.0 * preference.aggression * maxf(0.0, incentive) * attack_desire_scale


func estimated_ram_weight(rival: MarketCharacter) -> float:
	var rival_weight := rival.total_train_weight()
	if preference.ram_weight_error <= 0.0:
		return rival_weight
	var id := rival.get_instance_id()
	var estimate: WeightEstimate = _weight_estimates.get(id)
	var pursuing := target == rival and (action in [Action.CHASE, Action.DASH] or (action == Action.HUNT and not raid_ammo))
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
	elif action == Action.HUNT and cooldown <= 0 and raid_ammo and raid_ammo in cart.held_items:
		# 已经接近却还没有合适的出手角度，移动到能在抛物线中点命中的位置。
		var rules := cart.throw_rules
		var center := rival.global_position + rival.linear_velocity * (0.5 * rules.flight_seconds)
		point = center + center.direction_to(global_position) * (0.5 * full_throw_reach(raid_ammo))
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
	var base := lerpf(proximity, loot, preference.target_value_bias)
	var checkout_urgency := _rival_checkout_urgency(rival)
	if checkout_urgency > 0.0 and preference.aggression > preference.guard_bias:
		base += 0.45 * preference.aggression * checkout_urgency
	return base


func ram_score(rival: MarketCharacter, road: float, prize: float) -> float:
	var advantage := clampf(mass / estimated_ram_weight(rival) - 1.0, -0.25, 0.5)
	var approach := maxf(0.0, road - dash_distance) / REFERENCE_SPEED
	var haul_bonus := 0.35 * preference.scarcity_pressure * preference.target_value_bias * minf(prize / 1000.0, 2.0)
	return preference.ram_bias * (0.45 + target_reward(rival, road) + advantage + haul_bonus) / (1.0 + approach)


func full_throw_reach(ammo: ItemData) -> float:
	return cart.throw_rules.speed(ammo.weight, 1.0) * cart.throw_rules.flight_seconds


func _throw_ammo_indices() -> PackedInt32Array:
	var indices := PackedInt32Array()
	var seen: Dictionary[ItemData, bool] = {}
	for index in range(cart.held_items.size() - 1, -1, -1):
		var ammo := cart.held_items[index]
		if not seen.has(ammo):
			seen[ammo] = true
			indices.append(index)
	return indices


func throw_score(rival: MarketCharacter, ammo: ItemData, velocity: Vector2, distance: float, chance: float, prize: float) -> float:
	var haul_bonus := 0.35 * preference.scarcity_pressure * preference.target_value_bias * minf(prize / 1000.0, 2.0)
	var benefit := (0.35 + target_reward(rival, distance) + cart.throw_rules.stun_seconds(ammo.weight, velocity - rival.linear_velocity) * 0.3 + haul_bonus) * chance
	var cost := preference.throw_cost_aversion * ammo.savings_cents() / 850.0
	# 车队越难靠提速切入，能原地出手的投掷相对于冲撞就越有价值。
	var load_ratio := speed_at_current_load(1.0)
	var ranged_advantage := 1.15 + 0.75 * (1.0 - load_ratio)
	return preference.throw_bias * (benefit - cost) * ranged_advantage


# 没有可达且能增值的地货时，才考虑到远处抢货、截断带货副车或等散货。
func _rivals_near(point: Vector2, ignore: MarketCharacter = null) -> int:
	var count := 0
	for other in rivals:
		if other == self or other == ignore or other.freeze:
			continue
		if other.global_position.distance_squared_to(point) <= CONTEST_RADIUS * CONTEST_RADIUS:
			count += 1
	return count


func consider_raid(rival: MarketCharacter) -> void:
	if ignored_until.get(rival.get_instance_id(), 0.0) > drive_time or (preference.ram_bias <= 0 and preference.throw_bias <= 0):
		return
	# 目标身边已有 2 辆以上其他车辆时，不再从远处赶去凑成 4 车以上大扎堆。
	if global_position.distance_to(rival.global_position) > dash_distance and _rivals_near(rival.global_position, rival) >= 2:
		return
	var contest := assess_contest(rival)
	_consider_trailer_raid(rival, contest)
	if not rival.vulnerable() or rival.cart.held_items.is_empty():
		return
	var road := route_distance(global_position, rival.global_position, cart.pickup_radius)
	if is_inf(road):
		return
	if _detour_slack(rival.global_position, road / maxf(speed_at_current_load(cruise_speed), 35.0) + dash_seconds) < 0.0:
		return
	var share := 1.0 / contest.collectors
	var prize := Loot.net_gain(cart, rival.cart, false, share)
	var opportunity := 0.0
	var ammo_for_raid: ItemData
	if prize > 0 and can_raid_by_ram(rival):
		opportunity = ram_score(rival, dash_distance * 0.7, prize)
	if preference.throw_bias > 0 and rival.allow_item_stun:
		for index in _throw_ammo_indices():
			var ammo := cart.held_items[index]
			var velocity := cart.throw_velocity(ammo, global_position.direction_to(rival.global_position), 1.0)
			if cart.throw_rules.stun_seconds(ammo.weight, velocity - rival.linear_velocity) <= 0.0:
				continue
			var after_throw := Loot.net_gain(cart, rival.cart, true, share, index)
			if after_throw <= 0.0:
				continue
			var shot := throw_score(rival, ammo, velocity, full_throw_reach(ammo) * 0.6, 1.0, after_throw)
			if shot > opportunity:
				opportunity = shot
				ammo_for_raid = ammo
				prize = after_throw
	if prize <= 0.0:
		return
	var desire := attack_desire(rival, true, not ammo_for_raid and preference.ram_bias > 0.0)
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
		raid_ammo = ammo_for_raid
		raid_reach = full_throw_reach(raid_ammo) * 0.6 if raid_ammo else dash_distance * 0.7
		if shadow:
			raid_reach = maxf(PERSONAL_SPACE * 1.5, dash_distance)


func _consider_trailer_raid(rival: MarketCharacter, contest: RaidContest) -> void:
	if not rival.cart_train or rival.cart_train.sub_carts.is_empty():
		return
	if preference.ram_bias <= 0.0 or preference.trailer_cut_bias <= 0.0:
		return
	var leader_pressure := _leader_pressure(rival) if contest.fight_weight >= 0.99 else 0.0
	var can_claim := cart_train != null and cart_train.can_attach_more_carts()
	var sub_carts := rival.cart_train.sub_carts
	for index in sub_carts.size():
		var trailer := sub_carts[index]
		if not valid_rival_trailer(trailer) or ignored_until.get(trailer.get_instance_id(), 0.0) > drive_time:
			continue
		var severed_cents := _estimate_severed_overflow_cents(rival, index)
		if severed_cents <= 0:
			continue
		var road := route_distance(global_position, trailer.global_position)
		if is_inf(road):
			continue
		if _detour_slack(trailer.global_position, road / maxf(effective_cruise_speed(), 40.0) + dash_seconds) < 0.0:
			continue
		var prize := float(severed_cents) / float(contest.collectors) if can_claim else float(severed_cents) * maxf(0.35, preference.pressure_weight)
		prize += float(severed_cents) * preference.pressure_weight * leader_pressure * 0.7
		var seconds := DECISION_INTERVAL + road / maxf(effective_cruise_speed(), 40.0) + dash_seconds
		var return_factor := raid_return_factor(prize, seconds)
		var desire := attack_desire(rival, true, false)
		var opportunity := preference.ram_bias * preference.trailer_cut_bias * (0.45 + 0.45 * minf(prize / 800.0, 2.0))
		if opportunity * desire * contest.fight_weight * return_factor <= min_attack_score:
			continue
		var score := desire * (0.5 + 0.25 * minf(prize / 1000.0, 2.0)) * contest.fight_weight * return_factor * (1.0 + opportunity) / (1.0 + road / maxf(effective_cruise_speed(), 40.0))
		if consider(Action.CHASE_TRAILER, trailer, score):
			_best_pressure = not can_claim


func consider_opponent(rival: MarketCharacter, defending := false, goods_rate := 0.0, scarce := false) -> void:
	var distance := global_position.distance_to(rival.global_position)
	var urgency := _rival_checkout_urgency(rival)
	var ram_reach := dash_distance * 1.5
	if defending:
		ram_reach = dash_distance
	elif preference.is_aggressive_raider():
		ram_reach = dash_distance * (3.0 if urgency > 0.2 else 2.4)
	var road := route_distance(global_position, rival.global_position, cart.pickup_radius)
	if not defending and is_inf(road):
		return
	var contest := RaidContest.new() if defending else assess_contest(rival)
	var weight := contest.fight_weight
	var leader_pressure := _leader_pressure(rival) if not defending and weight >= 0.99 else 0.0
	var ram_gather_time := road / maxf(speed_at_current_load(cruise_speed), 35.0)
	var collect_seconds := DECISION_INTERVAL + ram_gather_time
	var doomed := not defending and _rival_cannot_checkout(rival)
	var pressure := not defending and not doomed and goods_rate <= 0.0 and rival in crowd.stalled and (
		preference.aggression > preference.guard_bias and preference.pressure_weight > 0.0 and
		rival.cart.savings_cents() >= cart.savings_cents() and rival.cart.savings_cents() > 0)
	var rival_crowded := _rivals_near(rival.global_position, rival) >= 1 or rival in crowd.stalled or urgency > 0.15
	var disrupt := (not defending and not doomed and contest.fight_weight >= 0.99
		and preference.aggression > preference.guard_bias and preference.pressure_weight > 0.0
		and rival.cart.savings_cents() > 0 and rival_crowded
		and (urgency > 0.15 or rival.cart.savings_cents() >= cart.savings_cents()))
	var disrupt_scale := (0.65 + 0.65 * (preference.aggression - preference.guard_bias) + 0.5 * urgency) if disrupt else 0.0
	var denial_scale := maxf(disrupt_scale, leader_pressure * (0.55 + 0.45 * urgency))
	var effective_urgency := maxf(urgency, maxf(0.25 if disrupt else 0.0, leader_pressure * 0.6))
	if distance <= ram_reach and can_raid_by_ram(rival):
		var ram_road := route_distance(global_position, rival.global_position)
		if ram_road <= ram_reach and ignored_until.get(rival.get_instance_id(), 0.0) <= drive_time and (
			defending or _detour_slack(rival.global_position, ram_gather_time + dash_seconds) >= 0.0):
			var gain := 0.0 if defending else Loot.net_gain(cart, rival.cart, false, 1.0 / contest.collectors)
			var ram_pressure := pressure and distance <= dash_distance and (not navigation or navigation.clear_segment(global_position, rival.global_position))
			if ram_pressure or denial_scale > 0.0:
				var loss := Loot.rival_loss(cart, rival.cart, false, 1.0)
				gain += preference.pressure_weight * loss * maxf(denial_scale, 1.0 if ram_pressure and not disrupt else 0.0)
			if (defending and (not navigation or navigation.clear_segment(global_position, rival.global_position))) or (
					not defending and worth_raiding(gain, collect_seconds + dash_seconds, weight, goods_rate, effective_urgency)):
				var score := ram_score(rival, ram_road, gain) * weight
				if not defending:
					score *= raid_return_factor(gain, collect_seconds + dash_seconds) * (1.0 + 0.45 * leader_pressure)
				if consider_attack(Action.CHASE, rival, score, attack_desire(rival, scarce, true)):
					_best_pressure = ram_pressure or denial_scale > 0.0
	if preference.throw_bias <= 0 or not rival.allow_item_stun or cart.held_items.is_empty():
		return
	var rules := cart.throw_rules
	var throw_desire := attack_desire(rival, scarce)
	var gather_time := road / maxf(effective_cruise_speed(), 35.0)
	for index in _throw_ammo_indices():
		var ammo := cart.held_items[index]
		var aim := throw_solution(rival, ammo, 0.0)
		if not aim:
			continue
		var velocity := cart.throw_velocity(ammo, aim.direction, aim.charge)
		if rules.stun_seconds(ammo.weight, velocity - rival.linear_velocity) <= 0.0:
			continue
		var chance := 1.0 - 0.5 * aim.miss / rival.cart_radius()
		var gain := 0.0
		var factor := weight
		if not defending:
			var windup := rules.hold_seconds + rules.charge_seconds * aim.charge
			var seconds := DECISION_INTERVAL + windup + maxf(aim.flight_time, throw_action_seconds + gather_time)
			if _detour_slack(rival.global_position, seconds - DECISION_INTERVAL) < 0.0:
				continue
			gain = Loot.net_gain(cart, rival.cart, true, chance / contest.collectors, index)
			if pressure or denial_scale > 0.0:
				var loss := Loot.rival_loss(cart, rival.cart, true, chance, index)
				gain += preference.pressure_weight * loss * maxf(denial_scale, 1.0 if pressure and not disrupt else 0.0)
			if not worth_raiding(gain, seconds, weight, goods_rate, effective_urgency):
				continue
			factor *= raid_return_factor(gain, seconds) * (1.0 + 0.45 * leader_pressure)
		var score := throw_score(rival, ammo, velocity, distance, chance, gain) * factor
		if consider_attack(Action.THROW, rival, score, throw_desire):
			_best_throw_ammo = ammo
			_best_pressure = pressure or denial_scale > 0.0


# 抢夺净收益与追车耗时、现有货物的风险比较。时间成本取每秒 1 元促销价值。
func raid_return_factor(gain: float, seconds: float) -> float:
	var stake := cart.savings_cents() * preference.guard_bias * (1.0 - preference.aggression)
	return gain / (gain + 100.0 * seconds + stake)


func worth_raiding(gain: float, seconds: float, fight_factor: float, goods_rate: float, target_urgency := 0.0) -> bool:
	var effective_ratio := preference.raid_goods_ratio
	if preference.is_aggressive_raider():
		var edge := clampf(preference.aggression - preference.guard_bias + 0.35 * target_urgency, 0.0, 1.0)
		effective_ratio *= lerpf(0.85, 0.35, edge)
	elif preference.is_prudent_survivor() and cart.savings_cents() > 0:
		effective_ratio *= 1.0 + 0.45 * preference.guard_bias
	return gain > 0.0 and gain * fight_factor / seconds >= effective_ratio * goods_rate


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
			best.flight_time = seconds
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
			crowd.announce(rival, rules.flight_seconds + throw_action_seconds, true)
			set_action(Action.THROW, rival, countering, pressing_score)
			lock_left = throw_action_seconds
			cooldown = attack_cooldown
			var thrown := cart.throw_at(index, aim.direction, charge)
			if thrown:
				cart.item_thrown.emit(thrown)
			return
	set_action(Action.WAIT)
	decision_left = action_pause_delay


func consider_attack(candidate_action: Action, candidate: Node2D, base_score: float, desire: float) -> bool:
	var score := base_score * desire
	return score > min_attack_score and consider(candidate_action, candidate, score)


func begin_dash(direction: Vector2, opponent: MarketCharacter = null, counter := false, pressure := false) -> void:
	crowd.announce(opponent, dash_seconds + DECISION_INTERVAL, opponent != null)
	set_action(Action.DASH, opponent, counter, pressure)
	launch(direction, 1.0)
	lock_left = dash_seconds
	cooldown = attack_cooldown


func _estimate_severed_overflow_cents(rival: MarketCharacter, cut_sub_index: int) -> int:
	if not is_instance_valid(rival) or not rival.cart:
		return 0
	var remaining_limit := rival.cart.own_slot_limit()
	if rival.cart_train and cut_sub_index > 0:
		for i in mini(cut_sub_index, rival.cart_train.sub_carts.size()):
			var kept_cart := rival.cart_train.sub_carts[i]
			if is_instance_valid(kept_cart):
				remaining_limit += kept_cart.slot_limit()
	var total_slots := rival.cart.used_slots()
	if total_slots <= remaining_limit:
		return 0
	var spilled := 0
	for i in range(rival.cart.held_items.size() - 1, -1, -1):
		if total_slots <= remaining_limit:
			break
		var item_data := rival.cart.held_items[i]
		total_slots -= item_data.slots
		spilled += item_data.savings_cents()
	return spilled


func _grid_size_for_carts(sub_count: int) -> Vector2i:
	match 1 + sub_count:
		1:
			return cart.grid_size
		2:
			return Vector2i(4, 2)
		3:
			return Vector2i(4, 3)
		_:
			return Vector2i(4, maxi(4, 1 + sub_count))


func _min_keep_sub_carts() -> int:
	if not cart_train or cart_train.sub_carts.is_empty():
		return 0
	var keep_subs := maxi(0, ceili(float(cart.used_slots()) / 4.0) - 1)
	while keep_subs < cart_train.sub_carts.size():
		if cart.held_items.is_empty():
			break
		var candidate_grid := _grid_size_for_carts(keep_subs)
		if not Interaction.Grid.repack(cart.held_items, candidate_grid, cart.item_rects).is_empty():
			break
		keep_subs += 1
	return keep_subs


func _try_jettison_empty_trailer() -> bool:
	if not cart_train or cart_train.sub_carts.is_empty():
		return false
	return cart_train.cut_behind_index(_min_keep_sub_carts())


func on_checkout_settled() -> void:
	checkout_rush = false
	_checkout_entry = Vector2.INF
	set_action(Action.WAIT)
	decision_left = action_pause_delay
	if not cart_train or cart_train.sub_carts.is_empty():
		return
	var floor_goods := 0
	if cart.items_parent:
		for item: Item in cart.items_parent.get_children():
			if valid_item(item):
				floor_goods += 1
	var max_keep := preference.effective_max_sub_carts(cart_train.max_sub_carts)
	var keep := max_keep
	if preference.trip_greed < 0.35 or round_time_left < 14.0 or floor_goods <= 2:
		keep = 0
	elif preference.trip_greed < 0.6 or round_time_left < 22.0 or floor_goods <= 4:
		keep = mini(1, max_keep)
	if keep < cart_train.sub_carts.size():
		cart_train.cut_behind_index(keep)


func _checkout_target_point(origin := Vector2.INF) -> Vector2:
	if not origin.is_finite():
		origin = global_position
	if not checkout_rect.has_area():
		return origin
	if checkout_rect.has_point(origin):
		return Vector2(checkout_rect.position.x - 48.0, checkout_rect.get_center().y)
	# 优先进入收银触发区上半截（柜台前方的开阔排队通道），避免全员死磕同一像素造成拥堵。
	var queue_box := Rect2(
		checkout_rect.position + Vector2(36.0, 32.0),
		Vector2(maxf(32.0, checkout_rect.size.x - 72.0), minf(150.0, maxf(32.0, checkout_rect.size.y - 140.0))))
	var clamped := origin.clamp(queue_box.position, queue_box.end)
	var seat := maxi(0, rivals.find(self))
	var lane_t := (float(seat % 4) + 0.5) / 4.0
	var lane_x := lerpf(queue_box.position.x, queue_box.end.x, lane_t)
	return Vector2(lerpf(clamped.x, lane_x, 0.4), clamped.y)


func _checkout_destination() -> Vector2:
	return _checkout_entry if _checkout_entry.is_finite() else _checkout_target_point()


func _plan_checkout_entry() -> void:
	var previous_entry := _checkout_entry
	_checkout_entry = Vector2.INF
	if not checkout_rect.has_area() or checkout_rect.has_point(global_position) or not vulnerable():
		return
	var normal_entry := _checkout_target_point()
	if global_position.distance_squared_to(normal_entry) > CHECKOUT_THREAT_RANGE * CHECKOUT_THREAT_RANGE:
		return
	var threats: Array[MarketCharacter] = []
	var approach_area := checkout_rect.grow(200.0)
	for rival in rivals:
		if not is_instance_valid(rival) or rival == self or not rival.vulnerable():
			continue
		if rival is MarketGrandma and rival.action == Action.CHECKOUT:
			continue
		var position_now := rival.global_position
		if approach_area.has_point(position_now) and (not navigation or navigation.clear_segment(global_position, position_now, false)):
			threats.append(rival)
	if threats.is_empty():
		return
	var direct_path := _checkout_entry_path(normal_entry)
	var direct_risk := _checkout_path_risk(direct_path, threats)
	if not direct_path.is_empty() and direct_risk <= 0.01:
		return
	var speed := maxf(effective_cruise_speed(), 35.0)
	var direct_length := Navigation.path_length(global_position, direct_path) if not direct_path.is_empty() else INF
	# 绕行不能多花时间到赶不上结算。保留最快路线作为压哨时的选择。
	var distance_limit := maxf(direct_length, (round_time_left - 0.25) * speed) if not is_inf(direct_length) else INF
	var best_score := direct_length + direct_risk * CHECKOUT_RISK_COST
	var margin := Vector2(24.0, 24.0).min(checkout_rect.size * 0.25)
	var first := checkout_rect.position + margin
	var last := checkout_rect.end - margin
	var candidates := PackedVector2Array()
	for x in [first.x, (first.x + last.x) * 0.5, last.x]:
		for y in [first.y, (first.y + last.y) * 0.5, last.y]:
			candidates.append(Vector2(x, y))
	if previous_entry.is_finite() and checkout_rect.has_point(previous_entry):
		candidates.append(previous_entry)
	for candidate in candidates:
		if global_position.distance_squared_to(candidate) > distance_limit * distance_limit:
			continue
		var path := _checkout_entry_path(candidate)
		if path.is_empty():
			continue
		var length := Navigation.path_length(global_position, path)
		if length > distance_limit:
			continue
		var risk := _checkout_path_risk(path, threats)
		var score := length + risk * CHECKOUT_RISK_COST
		if candidate == previous_entry:
			score -= 24.0
		if score < best_score:
			best_score = score
			_checkout_entry = candidate


func _checkout_entry_path(entry: Vector2) -> PackedVector2Array:
	return navigation.path(global_position, entry, WAYPOINT_RADIUS) if navigation else PackedVector2Array([entry])


func _checkout_path_risk(path: PackedVector2Array, threats: Array[MarketCharacter]) -> float:
	var risk := 0.0
	for rival in threats:
		var start := global_position
		var rival_risk := 0.0
		var intercepting := false
		if rival is MarketGrandma:
			var rival_target: Node2D = rival.target
			intercepting = (rival_target == self and rival.action in [Action.CHASE, Action.HUNT, Action.DASH, Action.AIM_THROW]) or (
				rival.action == Action.CHASE_TRAILER and rival_target is MarketCart and rival_target.owner_character == self)
		var radius := CHECKOUT_INTERCEPT_RADIUS * (1.4 if intercepting else 1.0)
		var forecast := rival.global_position + rival.linear_velocity.limit_length(300.0) * 0.4
		for end in path:
			var nearest := Geometry2D.get_closest_point_to_segment(forecast, start, end)
			var distance := forecast.distance_to(nearest)
			if distance < radius and (not navigation or navigation.clear_segment(rival.global_position, nearest, false)):
				rival_risk = maxf(rival_risk, 1.0 - distance / radius)
			start = end
		risk += rival_risk
	return risk


func _cruise_speed_for_weight(weight: float) -> float:
	var base := maxf(cart.empty_cart_weight, 0.1)
	var extra := maxf(0.0, weight - base) / base
	return cruise_speed * maxf(min_load_speed_ratio, 1.0 / (1.0 + load_slowdown_factor * extra))


func _checkout_travel_info(keep_subs_override := -1) -> Dictionary:
	var point := _checkout_destination()
	var road := route_distance(global_position, point, 16.0)
	var speed := maxf(effective_cruise_speed(), 35.0)
	if keep_subs_override >= 0 and cart_train and keep_subs_override < cart_train.sub_carts.size():
		var trimmed_weight := cart.empty_cart_weight + cart.own_cargo_weight()
		for i in keep_subs_override:
			var sub := cart_train.sub_carts[i]
			if is_instance_valid(sub):
				trimmed_weight += sub.empty_cart_weight * cart_train.trailer_weight_factor
		speed = maxf(_cruise_speed_for_weight(trimmed_weight), 35.0)
	var eta := INF if is_inf(road) else road / speed
	return {"point": point, "road": road, "eta": eta}


func _projected_checkout_cents(shopper: MarketCharacter) -> float:
	var sub_count := shopper.cart_train.sub_carts.size() if shopper.cart_train else 0
	return float(shopper.cart.savings_cents()) * (1.0 + chain_bonus_rate * float(sub_count)) * checkout_value_factor


# 倒计时规划只依据当下位置的路程估算，不知道排队、争抢和眩晕；估算还带一个会定期重抽的偏差。
func _time_error_factor() -> float:
	var error := preference.time_estimate_error
	if error <= 0.0:
		return 1.0
	if drive_time >= _time_bias_expires:
		if not _time_rng_ready:
			_time_rng.seed = preference.checkout_time_seed
			_time_rng_ready = true
		_time_bias = _time_rng.randf_range(-error, error)
		_time_bias_expires = drive_time + TIME_BIAS_SECONDS
	return 1.0 + _time_bias


## 完成一件需要 seconds 秒的事（含之后赶到收银台）之后，离截止还剩多少秒。负数表示按当前估算会来不及。
func _deadline_slack(seconds: float) -> float:
	if is_inf(round_time_left):
		return INF
	return round_time_left - seconds * _time_error_factor() - preference.deadline_margin()


## 先去 point（用时 to_point_seconds，再花 extra 秒做事），再从那里赶去收银台后的剩余余量。
func _detour_slack(point: Vector2, to_point_seconds: float, extra := 0.0) -> float:
	if is_inf(round_time_left) or not checkout_rect.has_area():
		return INF
	var speed := maxf(effective_cruise_speed(), 35.0)
	var checkout_point := _checkout_target_point(point)
	var lower_bound := _deadline_slack(to_point_seconds + extra + point.distance_to(checkout_point) / speed)
	# 时间还很充裕时，用直线距离就够了，不必为每个候选点再算一次路线。
	if lower_bound > 15.0:
		return lower_bound
	var back := route_distance(point, checkout_point, 16.0)
	if is_inf(back):
		return -INF
	return _deadline_slack(to_point_seconds + extra + back / speed)


func _should_rush_checkout() -> bool:
	if not checkout_rect.has_area() or cart.all_held_items().is_empty() or cart.savings_cents() <= 0 or is_inf(round_time_left):
		return false
	var info := _checkout_travel_info()
	if is_inf(info.road):
		return false
	var sub_count := cart_train.sub_carts.size() if cart_train else 0
	var keep := _min_keep_sub_carts()
	if keep < sub_count:
		var trimmed_info := _checkout_travel_info(keep)
		if _deadline_slack(float(info.eta)) <= 0.0 and round_time_left > float(trimmed_info.eta) + 0.5:
			_try_jettison_empty_trailer()
			info = trimmed_info
	return _deadline_slack(float(info.eta)) <= 0.0


# 对手已经来不及收银时，压它的分不再有意义。
func _rival_cannot_checkout(rival: MarketCharacter) -> bool:
	if is_inf(round_time_left) or not checkout_rect.has_area():
		return false
	var eta := rival.global_position.distance_to(checkout_rect.get_center()) / maxf(rival.effective_cruise_speed(), 35.0)
	return eta > round_time_left + 1.0


func _race_score(shopper: MarketCharacter) -> float:
	var cargo := 0.0 if _rival_cannot_checkout(shopper) else _projected_checkout_cents(shopper)
	return shopper.settled_score_cents + cargo


## 先算已结算和能带回收银台的价值，再比较这车是否真的在争第一。
func _leader_pressure(rival: MarketCharacter) -> float:
	if preference.pressure_weight <= 0.0 or preference.target_value_bias <= 0.0 or is_inf(round_time_left) or not checkout_rect.has_area():
		return 0.0
	if rival.cart.savings_cents() <= 0 or _rival_cannot_checkout(rival):
		return 0.0
	var projected := _race_score(rival)
	var lead := projected - _race_score(self)
	if lead <= 250.0:
		return 0.0
	var top := projected
	for other in rivals:
		if other != self and other != rival and is_instance_valid(other) and not other.freeze:
			top = maxf(top, _race_score(other))
	var rank_weight := clampf(1.0 - (top - projected) / maxf(450.0, top * 0.15), 0.0, 1.0)
	return rank_weight * preference.target_value_bias * clampf((lead - 250.0) / 1200.0, 0.0, 1.0)


func _rival_checkout_urgency(rival: MarketCharacter) -> float:
	if not checkout_rect.has_area() or rival.cart.savings_cents() <= 0:
		return 0.0
	var reg := checkout_rect.get_center()
	var dist := rival.global_position.distance_to(reg)
	var heading_to := rival.linear_velocity.dot(rival.global_position.direction_to(reg)) > 20.0
	if dist > 1400.0 or (dist > 850.0 and not heading_to):
		return 0.0
	var closeness := clampf(1.0 - dist / 1400.0, 0.0, 1.0)
	var loot_weight := clampf(float(rival.cart.savings_cents()) / 1500.0, 0.2, 1.0)
	return clampf(closeness * loot_weight * (1.25 if heading_to else 0.85), 0.0, 1.0)


func consider_checkout(goods_rate: float, scarce: bool, avoid: Array[MarketCharacter]) -> void:
	if not checkout_rect.has_area() or cart.all_held_items().is_empty() or cart.savings_cents() <= 0:
		return
	var info := _checkout_travel_info()
	if is_inf(info.road):
		return
	var eta := float(info.eta)
	var projected := _projected_checkout_cents(self)
	var free_slots := cart.slot_limit - cart.used_slots()
	var fill_ratio := float(cart.used_slots()) / float(maxi(1, cart.slot_limit))
	var greed := preference.trip_greed
	var prudence := preference.guard_bias
	var sub_count := cart_train.sub_carts.size() if cart_train else 0
	var preferred_max := preference.effective_max_sub_carts(cart_train.max_sub_carts) if cart_train else 0
	var target_fill := lerpf(0.62, 0.92, greed)
	var target_value := lerpf(1100.0, 2400.0, greed)
	var slack := _deadline_slack(eta)
	var horizon := preference.deadline_horizon()
	if scarce:
		consider(Action.CHECKOUT, null, 1.25 + 0.55 * prudence)
		return
	if goods_rate <= 0.0:
		if fill_ratio >= target_fill * 0.85 or projected >= target_value * 0.85 or slack < horizon or free_slots <= 0:
			consider(Action.CHECKOUT, null, 1.25 + 0.55 * prudence)
		return
	var readiness := maxf(clampf(fill_ratio / target_fill, 0.0, 1.35), clampf(projected / target_value, 0.0, 1.35))
	var threat_count := _rivals_near(global_position)
	if fill_ratio < target_fill and projected < target_value and free_slots > 0:
		var under_threat := threat_count >= 1 and prudence >= 0.72 and fill_ratio >= 0.45
		if not under_threat:
			readiness *= 0.22
	var risk_boost := 1.0 + float(threat_count) * (0.18 + 0.45 * prudence)
	if not avoid.is_empty() and fill_ratio >= 0.5:
		risk_boost += 0.2 * prudence
	var opp_weight := clampf(float(free_slots) / 2.5, 0.2, 1.0)
	var opportunity_drag := 1.0 + (goods_rate / 260.0) * (0.45 + 0.8 * greed) * opp_weight
	var distance_keep := 1.0 / (1.0 + eta / 10.0)
	var score := 0.90 * readiness * risk_boost * distance_keep * lerpf(1.25, 0.78, greed) / opportunity_drag
	# 倒计时规划：余量进入性格对应的窗口后，越接近截止越倾向于现在就去收银。
	if slack < horizon:
		var urgency := clampf(1.0 - slack / horizon, 0.0, 1.0)
		var cargo_share := clampf(projected / target_value, 0.2, 1.0)
		score = score * (1.0 + 2.0 * urgency) + urgency * 1.2 * cargo_share
	if greed >= 0.65 and fill_ratio < 0.88 and sub_count < preferred_max and round_time_left > eta + 14.0 and cart_train and not cart_train.available_ground_carts().is_empty():
		score *= 0.35
	var checkout_crowd := _checkout_congestion()
	if checkout_crowd > 0 and round_time_left > eta + preference.checkout_safety_margin + 3.0:
		if preference.crowd_bias < 0.0 or prudence > preference.aggression:
			var crowd_aversion := maxf(0.25, 0.5 * prudence - 0.6 * preference.crowd_bias)
			score /= (1.0 + float(checkout_crowd) * crowd_aversion)
	consider(Action.CHECKOUT, null, score)


func consider_carts(avoid: Array[MarketCharacter] = [], reachable_cache: Dictionary = {}) -> void:
	if not cart_train or not cart_train.can_attach_more_carts():
		return
	if round_time_left < 14.0:
		return
	var current_sub_count := cart_train.sub_carts.size()
	var preferred_max := preference.effective_max_sub_carts(cart_train.max_sub_carts)
	if current_sub_count >= preferred_max:
		return
	var free_slots := cart.slot_limit - cart.used_slots()
	var greed := preference.effective_cart_greed()
	var need_slots := free_slots <= 1
	if not need_slots and not ((greed >= 0.95 or preference.trip_greed >= 0.65) and free_slots <= 2):
		return
	var candidates := cart_train.available_ground_carts()
	if candidates.is_empty():
		return
	var ground_goods_count := 0
	var ground_goods_slots := 0
	var unfit_high_value_cents := 0
	var next_grid_size := _grid_size_for_carts(mini(current_sub_count + 1, cart_train.max_sub_carts))
	if cart.items_parent:
		for item: Item in cart.items_parent.get_children():
			if not valid_item(item) or not _is_item_perceived(item):
				continue
			var item_id := item.get_instance_id()
			if ignored_until.get(item_id, 0.0) > drive_time:
				continue
			if Interaction.Grid.with_item([], [], item.data, next_grid_size).is_empty():
				continue
			var reachable: bool
			if reachable_cache.has(item_id):
				reachable = bool(reachable_cache[item_id])
			else:
				reachable = not is_inf(route_distance(global_position, item.global_position, cart.pickup_radius))
				reachable_cache[item_id] = reachable
			if not reachable:
				continue
			ground_goods_count += 1
			ground_goods_slots += item.data.slots
			if not cart.can_fit(item.data):
				unfit_high_value_cents = maxi(unfit_high_value_cents, item.data.savings_cents())
	if ground_goods_count <= 0:
		return
	var want_greedy_expand := (greed >= 0.95 or preference.trip_greed >= 0.65) and free_slots <= 2 and ground_goods_slots > free_slots and ground_goods_count >= 2
	if not (need_slots or want_greedy_expand):
		return
	if preference.trip_greed <= 0.35 and free_slots >= 2 and unfit_high_value_cents <= 0:
		return
	var current_speed_ratio := effective_cruise_speed() / maxf(cruise_speed, 1.0)
	var current_weight := total_train_weight()
	var base_weight := maxf(cart.empty_cart_weight, 0.1)
	var own_cargo_value := clampf(cart.savings_cents() / 1500.0, 0.0, 1.0)

	for candidate in candidates:
		if not valid_attachable_cart(candidate):
			continue
		if ignored_until.get(candidate.get_instance_id(), 0.0) > drive_time:
			continue
		var travel := route_distance(global_position, candidate.global_position, cart.pickup_radius)
		if is_inf(travel):
			continue
		if _detour_slack(candidate.global_position, travel / maxf(effective_cruise_speed(), 35.0), pickup_delay) < 0.0:
			continue
		var distance := travel + minf(cart.pickup_radius, global_position.distance_to(candidate.global_position))
		if distance > cart.pickup_radius and not Crowd.clear_of(avoid, candidate.global_position, crowd_radius):
			continue
		var nearby_carts := 0
		var fighting := false
		var rival_in_reach := false
		for rival in rivals:
			if rival == self or rival.freeze:
				continue
			var rival_distance := rival.global_position.distance_to(candidate.global_position)
			if rival_distance <= CONTEST_RADIUS:
				nearby_carts += 1
				rival_in_reach = rival_in_reach or (rival.stun_left <= 0.0 and rival_distance <= rival.cart.pickup_radius)
				fighting = fighting or recently_fighting(rival)

		var added_weight := candidate.empty_cart_weight * cart_train.trailer_weight_factor
		var extra_after := maxf(0.0, current_weight + added_weight - base_weight) / base_weight
		var ratio_after := maxf(min_load_speed_ratio, 1.0 / (1.0 + load_slowdown_factor * extra_after))
		var speed_loss := maxf(0.0, current_speed_ratio - ratio_after)
		var near := 1.0 / (1.0 + distance / REFERENCE_SPEED)

		# 避免多名 NPC 扎堆争抢同一辆空车，也避免全场仅剩零星商品时还专门远赴接空车。
		if distance > cart.pickup_radius and (nearby_carts >= 2 or (nearby_carts >= 1 and (fighting or rival_in_reach))):
			continue
		if ground_goods_count <= 1 and distance > CONTEST_RADIUS * 1.5:
			continue
		var capacity_utility := clampf(float(mini(ground_goods_slots, candidate.slot_limit())) / 4.0, 0.25, 1.0)
		if unfit_high_value_cents > 0:
			capacity_utility += clampf(unfit_high_value_cents / 1200.0, 0.0, 0.6)
		var base_score := near * capacity_utility * (0.55 + 0.55 * greed)
		var chain_risk := float(current_sub_count) * (0.32 + 0.45 * preference.guard_bias) + own_cargo_value * 0.1 * preference.guard_bias
		var weight_penalty := speed_loss * (1.8 + 1.4 * preference.guard_bias)
		var crowd_risk := float(nearby_carts) * (0.28 + 0.22 * preference.guard_bias - 0.1 * preference.crowd_bias)
		if fighting:
			crowd_risk += 0.5 + preference.guard_bias
		var score := base_score / (1.0 + chain_risk + weight_penalty + maxf(0.0, crowd_risk))
		if distance <= cart.pickup_radius and need_slots:
			score += 0.35
		consider(Action.ATTACH_CART, candidate, score)


func can_break_trailer_by_ram(trailer: MarketCart) -> bool:
	if preference.ram_bias <= 0.0 or preference.trailer_cut_bias <= 0.0 or not valid_rival_trailer(trailer):
		return false
	var offset := (trailer.global_position - global_position).limit_length(dash_distance)
	if offset.is_zero_approx():
		return false
	var heading := offset.normalized()
	var launch_velocity := linear_velocity + heading * speed_at_current_load(launch_speed)
	var relative := launch_velocity - trailer.linear_velocity
	var closing := relative.dot(heading)
	if closing <= 0.0:
		return false
	var travel := maxf(0.0, offset.length() - (cart_radius() + trailer.cart_radius()))
	var seconds := travel / maxf(closing, 1.0)
	var own_at_hit := launch_velocity.move_toward(Vector2.ZERO, deceleration * seconds).dot(heading)
	var other_at_hit := trailer.linear_velocity.move_toward(Vector2.ZERO, trailer.attached_deceleration * seconds).dot(heading)
	var impact_closing := (own_at_hit - other_at_hit) / (1.0 + preference.ram_margin)
	return impact_closing >= trailer.impact_break_speed


func consider_rival_trailers(rival: MarketCharacter, goods_rate := 0.0, scarce := false) -> void:
	if not rival.cart_train or rival.cart_train.sub_carts.is_empty():
		return
	if preference.ram_bias <= 0.0 or preference.trailer_cut_bias <= 0.0:
		return
	var ram_reach := dash_distance * (2.2 if scarce else 1.8)
	var contest := assess_contest(rival)
	var leader_pressure := _leader_pressure(rival) if contest.fight_weight >= 0.99 else 0.0
	var can_claim := cart_train != null and cart_train.can_attach_more_carts()
	var rival_heavier := rival.total_train_weight() > total_train_weight()
	var sub_carts := rival.cart_train.sub_carts

	for index in sub_carts.size():
		var trailer := sub_carts[index]
		if not valid_rival_trailer(trailer):
			continue
		if ignored_until.get(trailer.get_instance_id(), 0.0) > drive_time:
			continue
		var distance := global_position.distance_to(trailer.global_position)
		if distance > ram_reach or not can_break_trailer_by_ram(trailer):
			continue
		if distance > dash_distance and _rivals_near(trailer.global_position, rival) >= 2:
			continue
		var road := route_distance(global_position, trailer.global_position)
		if is_inf(road) or road > ram_reach:
			continue
		if _detour_slack(trailer.global_position, road / maxf(effective_cruise_speed(), 40.0) + dash_seconds) < 0.0:
			continue
		var severed_cents := _estimate_severed_overflow_cents(rival, index)
		var severed_weight := 0.0
		for tail_idx in range(index, sub_carts.size()):
			var piece := sub_carts[tail_idx]
			if is_instance_valid(piece):
				severed_weight += piece.cart_weight()
		var steal_gain := float(severed_cents) / float(contest.collectors) if can_claim else 0.0
		var denial_gain := float(severed_cents) * (maxf(0.35, preference.pressure_weight)
			+ preference.pressure_weight * leader_pressure) + severed_weight * 25.0
		var gain := steal_gain + (denial_gain if (steal_gain <= 0.0 or rival_heavier or not rival.vulnerable()) else denial_gain * 0.25)
		var collect_seconds := DECISION_INTERVAL + road / maxf(effective_cruise_speed(), 40.0) + dash_seconds
		if not worth_raiding(gain, collect_seconds, contest.fight_weight, goods_rate):
			continue
		var approach := maxf(0.0, road - dash_distance) / REFERENCE_SPEED
		var haul_bonus := 0.45 * minf(gain / 800.0, 2.0)
		var tactical_bonus := 0.25 if (rival_heavier or not rival.vulnerable()) else 0.0
		var proximity := 1.0 / (1.0 + road / dash_distance)
		var urgency := _rival_checkout_urgency(rival)
		var base_score := preference.ram_bias * preference.trailer_cut_bias * (0.4 + proximity + haul_bonus + tactical_bonus + 0.35 * preference.aggression * urgency) / (1.0 + approach)
		base_score *= contest.fight_weight * raid_return_factor(gain, collect_seconds)
		var desire := attack_desire(rival, scarce, false)
		if consider_attack(Action.CHASE_TRAILER, trailer, base_score, desire):
			_best_pressure = not can_claim or severed_cents == 0

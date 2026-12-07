extends RefCounted
## 每位 NPC 的局部会车状态。静态寻路选出的下一段仍是通过前车后要走的方向。

enum Mode { CLEAR, PASS, SQUEEZE, FOLLOW, YIELD }
const LOOKAHEAD := 0.4
const NO_ENTRY := 9223372036854775807

var mode := Mode.CLEAR
var blocker: MarketCharacter
var _observed_lane_entries: Dictionary[int, int] = {}
var _axis := Vector2.ZERO
var _side := 0.0
var _squeeze_deadlines: Dictionary[int, float] = {}
var _yield_to_front := false
var _priority_set := false
var _pullout := Vector2.INF
var _wait_time := 0.0


func in_lane_encounter() -> bool:
	return _priority_set and is_instance_valid(blocker) and mode in [Mode.FOLLOW, Mode.YIELD]


func release_pass() -> void:
	if not in_lane_encounter():
		blocker = null
		mode = Mode.CLEAR


func _clear(npc: MarketGrandma, start: Vector2, end: Vector2) -> bool:
	if npc.navigation:
		return npc.navigation.clear_segment(start, end)
	return not npc.cart.ground_bounds.has_area() or npc.cart.ground_bounds.has_point(end)


func _find_front(npc: MarketGrandma, heading: Vector2, distance: float, speed: float) -> MarketCharacter:
	var nearest: MarketCharacter
	var first := INF
	var desired := heading * maxf(speed, npc.linear_velocity.dot(heading))
	var predicted_velocity := npc.linear_velocity.move_toward(desired, npc.drive_force / npc.mass * LOOKAHEAD * 0.5)
	for rival in npc.rivals:
		if rival == npc or (npc.action == npc.Action.CHASE and rival == npc.target):
			continue
		var offset := rival.global_position - npc.global_position
		var ahead := offset.dot(heading)
		var width := npc.cart_radius() + rival.cart_radius() + 4.0
		if ahead <= 0.0 or ahead >= first or ahead > distance + width:
			continue
		var relative := predicted_velocity - rival.linear_velocity
		var t := clampf(offset.dot(relative) / maxf(relative.length_squared(), 1.0), 0.0, LOOKAHEAD)
		if (offset - relative * t).length() <= width and _clear(npc, npc.global_position, rival.global_position):
			first = ahead
			nearest = rival
	return nearest


func _leg_free(npc: MarketGrandma, start: Vector2, end: Vector2) -> bool:
	if not _clear(npc, start, end):
		return false
	for rival in npc.rivals:
		if rival == npc or rival == blocker:
			continue
		var current := rival.global_position
		var predicted := current + rival.linear_velocity * LOOKAHEAD * 0.5
		var gap: float
		if current.is_equal_approx(predicted):
			var nearest := start if start.is_equal_approx(end) else Geometry2D.get_closest_point_to_segment(current, start, end)
			gap = current.distance_to(nearest)
		elif start.is_equal_approx(end):
			gap = start.distance_to(Geometry2D.get_closest_point_to_segment(start, current, predicted))
		else:
			var nearest := Geometry2D.get_closest_points_between_segments(start, end, current, predicted)
			gap = nearest[0].distance_to(nearest[1])
		if gap < npc.cart_radius() + rival.cart_radius() + 2.0:
			return false
	return true


func _pass_point(npc: MarketGrandma, side: Vector2, width: float) -> Vector2:
	var front := blocker.global_position + blocker.linear_velocity * 0.12
	var lateral := (npc.global_position - front).dot(side)
	var exit := front + side * width + _axis * width * 1.5
	var point := exit
	if lateral < width - 4.0 and (front - npc.global_position).dot(_axis) > 0.0:
		point = front + side * width - _axis * width * (1.0 - clampf(lateral / width, 0.0, 1.0))
	if not _leg_free(npc, npc.global_position, point) or not _leg_free(npc, point, exit):
		return Vector2.INF
	return point


func _observe_lane_entries(npc: MarketGrandma, road_heading: Vector2) -> void:
	# 各车自行记录附近车身何时进入单车道；停车时用当前道路方向探测两侧余量。
	for car in npc.rivals:
		var id := car.get_instance_id()
		if car.freeze or npc.global_position.distance_squared_to(car.global_position) > 256.0 * 256.0:
			_observed_lane_entries.erase(id)
			continue
		var heading := car.linear_velocity.normalized() if car.linear_velocity.length_squared() > 225.0 else road_heading
		var side := heading.orthogonal() * (2.0 * car.cart_radius() + 8.0)
		if not _clear(npc, car.global_position, car.global_position + side) and not _clear(npc, car.global_position, car.global_position - side):
			_observed_lane_entries.get_or_add(id, Engine.get_physics_frames())
		else:
			_observed_lane_entries.erase(id)


func _other_first(npc: MarketGrandma) -> bool:
	if not blocker is MarketGrandma:
		return true
	var own_entry: int = _observed_lane_entries.get(npc.get_instance_id(), NO_ENTRY)
	var other_entry: int = _observed_lane_entries.get(blocker.get_instance_id(), NO_ENTRY)
	if own_entry != other_entry:
		return other_entry < own_entry
	return npc.rivals.find(blocker) < npc.rivals.find(npc)


func _yield_point(npc: MarketGrandma, right: Vector2, width: float) -> Vector2:
	if _pullout.is_finite() and _leg_free(npc, npc.global_position, _pullout):
		return _pullout
	for sign_side in [1.0, -1.0]:
		var bay: Vector2 = npc.global_position + right * sign_side * width
		if _leg_free(npc, npc.global_position, bay):
			_pullout = bay
			return bay
	var back := npc.global_position - _axis * width
	return back if _leg_free(npc, npc.global_position, back) else npc.global_position


func _track_encounter(npc: MarketGrandma, next: Vector2, travel_speed: float, reach: float) -> bool:
	var pos := npc.global_position
	var route_heading := pos.direction_to(next)
	var drive_distance := maxf(0.0, pos.distance_to(next) - reach)
	var width := 2.0 * npc.cart_radius() + 8.0
	_observe_lane_entries(npc, route_heading)
	if is_instance_valid(blocker):
		var offset := blocker.global_position - pos
		var ahead := offset.dot(_axis)
		var lane_cleared := mode in [Mode.FOLLOW, Mode.SQUEEZE] and absf(_axis.cross(offset)) > width and offset.dot(blocker.linear_velocity) >= 0
		var turned_away := route_heading.dot(_axis) < 0.25 or ahead > drive_distance + width
		var separated := ahead < -width or offset.length() > maxf(140.0, npc.linear_velocity.length() * LOOKAHEAD + width * 2.0)
		if separated:
			_squeeze_deadlines.erase(blocker.get_instance_id())
		if separated or turned_away or lane_cleared or (npc.action == npc.Action.CHASE and npc.target == blocker):
			blocker = null
	if not is_instance_valid(blocker):
		blocker = _find_front(npc, route_heading, drive_distance, npc.speed_at_current_load(travel_speed))
		mode = Mode.CLEAR
		if not blocker:
			return false
		_axis = route_heading
		_side = 0.0
		# 选货和绕行可能改变数次方向。只有车真正分开后，才开始下一次挤位。
		for rival in npc.rivals:
			if is_instance_valid(rival) and pos.distance_to(rival.global_position) > 140.0:
				_squeeze_deadlines.erase(rival.get_instance_id())
		_priority_set = false
		_pullout = Vector2.INF
		_wait_time = 0.0
	return true


func _try_squeeze(npc: MarketGrandma, ahead: float, width: float, front_speed: float, travel_speed: float, delta: float) -> bool:
	if npc.squeeze_seconds <= 0.0 or npc.preference.aggression <= npc.preference.guard_bias:
		return false
	if npc.action not in [npc.Action.PICK, npc.Action.SWAP, npc.Action.PATROL] or mode == Mode.PASS:
		return false
	var id := blocker.get_instance_id()
	if _squeeze_deadlines.has(id):
		if npc.drive_time >= _squeeze_deadlines[id]:
			return false
		mode = Mode.SQUEEZE
	elif ahead <= width + 2.0:
		mode = Mode.SQUEEZE
		_squeeze_deadlines[id] = npc.drive_time + npc.squeeze_seconds
	else:
		mode = Mode.FOLLOW
	var speed := minf(npc.speed_at_current_load(travel_speed), maxf(0.0, front_speed) + 70.0)
	npc.drive_velocity(_axis * speed, delta)
	return true


func _steer_aside(npc: MarketGrandma, point: Vector2, speed: float, delta: float) -> void:
	var heading := npc.global_position.direction_to(point)
	if not heading.is_zero_approx():
		npc.previous_heading = heading
	npc.steer(point, speed, 0.0, delta, true, false)


func guide(npc: MarketGrandma, next: Vector2, travel_speed: float, reach: float, delta: float) -> bool:
	if not _track_encounter(npc, next, travel_speed, reach):
		return false
	var right := Vector2(-_axis.y, _axis.x)
	var width := npc.cart_radius() + blocker.cart_radius() + 8.0
	var ahead := (blocker.global_position - npc.global_position).dot(_axis)
	var front_speed := blocker.linear_velocity.dot(_axis)
	var oncoming := front_speed < -15.0 or _priority_set
	npc.travel_charge = 0.0
	if not oncoming and _try_squeeze(npc, ahead, width, front_speed, travel_speed, delta):
		return true
	var preferred := _side
	if preferred == 0.0:
		preferred = 1.0 if oncoming or (npc.global_position - blocker.global_position).dot(right) >= 0.0 else -1.0
	for sign_side: float in [preferred, -preferred]:
		var via := _pass_point(npc, right * sign_side, width)
		if via.is_finite():
			mode = Mode.PASS
			_side = sign_side
			_wait_time = 0.0
			_steer_aside(npc, via, travel_speed, delta)
			return true
	if oncoming and not _priority_set:
		_yield_to_front = _other_first(npc)
		_priority_set = true
	if _yield_to_front:
		mode = Mode.YIELD
		_steer_aside(npc, _yield_point(npc, right, width), npc.approach_speed, delta)
		return true
	mode = Mode.FOLLOW
	var following_speed := clampf(front_speed + (ahead - width) * 2.0, 0.0, npc.speed_at_current_load(travel_speed))
	if not _priority_set and front_speed < 12.0 and ahead < width + 12.0:
		_wait_time += delta
		if _wait_time >= npc.stall_window:
			mode = Mode.YIELD
			if _wait_time >= npc.stall_window + 0.4:
				npc.abandon_route()
			else:
				_steer_aside(npc, _yield_point(npc, right, width), npc.approach_speed, delta)
			return true
	npc.drive_velocity(_axis * following_speed, delta)
	return true

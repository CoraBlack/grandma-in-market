extends RefCounted
## 每辆车按自己的视野计时。公开交锋只在实际冲刺或开始投掷蓄力时登记。

const CLOSE_PACK_RADIUS := 80.0
const PACK_DELAY := 0.6

var stalled: Array[MarketCharacter] = []
var boxed: Array[MarketCharacter] = []
var leaving: Array[MarketCharacter] = []
var opponent: MarketCharacter
var _commit_until := -1
var _recent_opponent: MarketCharacter
var _recent_until := -1
var _since: Dictionary[int, float] = {}
var _values: Dictionary[int, int] = {}
var _close_since: Dictionary[int, float] = {}
var _next_sample := 0.0


func reset_observation() -> void:
	_since.clear()
	_values.clear()
	stalled.clear()
	_next_sample = 0.0


func announce(rival: MarketCharacter, seconds: float, record_duel := false) -> void:
	opponent = rival
	_commit_until = Engine.get_physics_frames() + ceili(seconds * Engine.physics_ticks_per_second)
	if record_duel and is_instance_valid(rival):
		_recent_opponent = rival
		_recent_until = Engine.get_physics_frames() + ceili(maxf(1.05, seconds) * Engine.physics_ticks_per_second)
	reset_observation()


func recent_duel_active() -> bool:
	return is_instance_valid(_recent_opponent) and not _recent_opponent.freeze and Engine.get_physics_frames() < _recent_until


func committed() -> bool:
	return is_instance_valid(opponent) and not opponent.freeze and Engine.get_physics_frames() < _commit_until


func sample(npc: MarketGrandma) -> void:
	if npc.drive_time < _next_sample:
		return
	_next_sample = npc.drive_time + minf(0.2, npc.decision_interval) - 0.000001
	var nearby: Dictionary[int, float] = {}
	var values: Dictionary[int, int] = {}
	var close_since: Dictionary[int, float] = {}
	var close_rivals: Array[MarketCharacter] = []
	var cramped: Array[MarketCharacter] = []
	var close_pack_size := 0
	stalled.clear()
	boxed.clear()
	for rival in npc.rivals:
		if rival == npc or not is_instance_valid(rival) or rival.freeze or npc.recently_fighting(rival):
			continue
		if npc.global_position.distance_squared_to(rival.global_position) > npc.crowd_radius * npc.crowd_radius:
			continue
		if npc.navigation and not npc.navigation.clear_segment(npc.global_position, rival.global_position, false):
			continue
		if rival is MarketGrandma and rival.crowd.committed():
			continue
		close_rivals.append(rival)
		var id := rival.get_instance_id()
		var offset := rival.global_position - npc.global_position
		var separating_speed := (rival.linear_velocity - npc.linear_velocity).dot(offset.normalized())
		if separating_speed < 30.0:
			cramped.append(rival)
			if offset.length_squared() <= CLOSE_PACK_RADIUS * CLOSE_PACK_RADIUS:
				close_pack_size += 1
		var value := rival.cart.savings_cents()
		values[id] = value
		nearby[id] = _since.get(id, npc.drive_time) if _values.get(id, -1) == value else npc.drive_time
	var base_delay := npc.crowd_delay * lerpf(1.1, 0.55, npc.preference.guard_bias)
	if close_rivals.size() >= 2:
		base_delay *= 0.65
	for rival in close_rivals:
		var id := rival.get_instance_id()
		if npc.drive_time - nearby[id] >= base_delay - 0.000001:
			stalled.append(rival)
	_since = nearby
	_values = values
	# 多辆车短时间挤在同一处会阻塞通道，库存变动不重置实际的贴车时间。
	for rival in cramped:
		var distance := npc.global_position.distance_to(rival.global_position)
		var tight_gap := npc.cart_radius() + rival.cart_radius() + 22.0
		var tightly_packed := distance <= tight_gap or cramped.size() >= 3 or (
			close_pack_size >= 2 and distance <= CLOSE_PACK_RADIUS)
		if not tightly_packed:
			continue
		var id := rival.get_instance_id()
		close_since[id] = _close_since.get(id, npc.drive_time)
		if npc.drive_time - close_since[id] >= PACK_DELAY - 0.000001:
			boxed.append(rival)
	_close_since = close_since


## 旁观者只对已经公开的近距交锋让行，同一场景的玩家也可以是其中一方。
func nearby_duel(npc: MarketGrandma) -> Array[MarketCharacter]:
	for car in npc.rivals:
		if not car is MarketGrandma or car.freeze:
			continue
		var rival: MarketCharacter = null
		if car.crowd.committed():
			rival = car.crowd.opponent
		elif car != npc and car.crowd.recent_duel_active() and car.crowd._recent_opponent != npc:
			rival = car.crowd._recent_opponent
		if rival == null:
			continue
		if car.global_position.distance_to(rival.global_position) > npc.dispersal_distance():
			continue
		for participant: MarketCharacter in [car, rival]:
			if npc.global_position.distance_to(participant.global_position) <= npc.crowd_radius and (
					not npc.navigation or npc.navigation.clear_segment(npc.global_position, participant.global_position, false)):
				return [car, rival]
	return []


static func rival_in_duel(npc: MarketGrandma, target: MarketCharacter) -> bool:
	if not is_instance_valid(target):
		return false
	var duel_gap := npc.dispersal_distance()
	for car in npc.rivals:
		if not car is MarketGrandma or car == npc or car.freeze:
			continue
		var rival: MarketCharacter = null
		if car.crowd.committed():
			rival = car.crowd.opponent
		elif car.crowd.recent_duel_active():
			rival = car.crowd._recent_opponent
		if rival == null or rival == npc:
			continue
		if (car == target or rival == target) and car.global_position.distance_to(rival.global_position) <= duel_gap:
			return true
	return false


static func clear_of(group: Array[MarketCharacter], pos: Vector2, radius: float) -> bool:
	for car in group:
		if is_instance_valid(car) and not car.freeze and pos.distance_squared_to(car.global_position) < radius * radius:
			return false
	return true

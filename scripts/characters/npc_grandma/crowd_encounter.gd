extends RefCounted
## 每辆车按自己的视野计时。公开交锋只在实际冲刺或开始投掷蓄力时登记。

var stalled: Array[MarketCharacter] = []
var leaving: Array[MarketCharacter] = []
var opponent: MarketCharacter
var _commit_until := -1
var _since: Dictionary[int, float] = {}
var _values: Dictionary[int, int] = {}
var _next_sample := 0.0


func reset_observation() -> void:
	_since.clear()
	_values.clear()
	stalled.clear()
	_next_sample = 0.0


func announce(rival: MarketCharacter, seconds: float) -> void:
	opponent = rival
	_commit_until = Engine.get_physics_frames() + ceili(seconds * Engine.physics_ticks_per_second)
	reset_observation()


func committed() -> bool:
	return is_instance_valid(opponent) and not opponent.freeze and Engine.get_physics_frames() < _commit_until


func sample(npc: MarketGrandma) -> void:
	if npc.drive_time < _next_sample:
		return
	_next_sample = npc.drive_time + minf(0.2, npc.decision_interval) - 0.000001
	var nearby: Dictionary[int, float] = {}
	var values: Dictionary[int, int] = {}
	var close_rivals: Array[MarketCharacter] = []
	stalled.clear()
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


## 旁观者只对已经公开的近距交锋让行，同一场景的玩家也可以是其中一方。
func nearby_duel(npc: MarketGrandma) -> Array[MarketCharacter]:
	for car in npc.rivals:
		if not car is MarketGrandma or car.freeze or not car.crowd.committed():
			continue
		var rival: MarketCharacter = car.crowd.opponent
		if car.global_position.distance_to(rival.global_position) > npc.dispersal_distance():
			continue
		for participant: MarketCharacter in [car, rival]:
			if npc.global_position.distance_to(participant.global_position) <= npc.crowd_radius and (
					not npc.navigation or npc.navigation.clear_segment(npc.global_position, participant.global_position, false)):
				return [car, rival]
	return []


static func clear_of(group: Array[MarketCharacter], pos: Vector2, radius: float) -> bool:
	for car in group:
		if is_instance_valid(car) and not car.freeze and pos.distance_squared_to(car.global_position) < radius * radius:
			return false
	return true

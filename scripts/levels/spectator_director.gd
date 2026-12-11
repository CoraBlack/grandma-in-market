extends RefCounted

const Npc := preload("res://scripts/characters/npc_grandma/npc_grandma.gd")
const SHOT_SECONDS := 3.0
const EVENT_LIFETIME := 2.5
const FIGHT_RANGE := 420.0
const BRAWL_RADIUS := 230.0
const ATTACK_ACTIONS := [Npc.Action.DASH, Npc.Action.THROW, Npc.Action.AIM_THROW, Npc.Action.HUNT]

class Shot:
	var title: String
	var priority: int
	var anchors: Array[Node2D]
	var area: Rect2
	var max_zoom: float
	var expires := 0.0

	func _init(label: String, importance: int, subjects: Array[Node2D],
			fixed_area := Rect2(), zoom_limit := 2.3) -> void:
		title = label
		priority = importance
		anchors = subjects
		area = fixed_area
		max_zoom = zoom_limit

	func bounds(space: Node2D) -> Rect2:
		var frame := area
		for subject in anchors:
			if is_instance_valid(subject):
				var point := Rect2(space.to_local(subject.global_position) - Vector2(12, 12), Vector2(24, 24))
				frame = frame.merge(point) if frame.has_area() else point
		return frame

var shot: Shot
var _events: Array[Shot] = []
var _time := 0.0
var _shot_started := 0.0


func record(title: String, priority: int, anchors: Array[Node2D], area := Rect2()) -> void:
	var event := Shot.new(title, priority, anchors, area)
	event.expires = _time + EVENT_LIFETIME
	_events.append(event)
	if _events.size() > 12:
		_events.pop_front()


func advance(delta: float) -> void:
	_time += delta
	while not _events.is_empty() and _events[0].expires <= _time:
		_events.pop_front()


func reset_view() -> void:
	shot = null


func select_shot(contestants: Array[Npc], areas: Dictionary[String, Rect2], space: Node2D) -> bool:
	# 每个镜头完整播完，期间出现的高光只记录，过期就略过。
	if shot and _time - _shot_started < SHOT_SECONDS:
		return false
	var highlight := _best_event()
	if highlight:
		_events.erase(highlight)
		shot = highlight
	else:
		shot = _battle_shot(contestants)
		if not shot:
			shot = _checkout_shot(contestants)
		if not shot:
			shot = _area_shot(contestants, areas, space)
		if not shot:
			shot = Shot.new("全场俯瞰", 0, [])
	_shot_started = _time
	return true


func _best_event() -> Shot:
	var best: Shot
	for event in _events:
		if not best or event.priority >= best.priority:
			best = event
	return best


func _battle_shot(contestants: Array[Npc]) -> Shot:
	var engagements: Dictionary[Npc, Npc] = {}
	for npc in contestants:
		if not is_instance_valid(npc) or not npc.active or npc.action not in ATTACK_ACTIONS:
			continue
		if not is_instance_valid(npc.target) or not npc.target is Npc:
			continue
		var rival := npc.target as Npc
		if rival.active and npc.global_position.distance_squared_to(rival.global_position) <= FIGHT_RANGE * FIGHT_RANGE:
			engagements[npc] = rival
	var best: Shot
	for attacker in engagements:
		var rival := engagements[attacker]
		var center := attacker.global_position.lerp(rival.global_position, 0.5)
		var fighters: Array[Node2D] = [attacker, rival]
		for nearby in engagements:
			var opponent := engagements[nearby]
			if (nearby.global_position.distance_squared_to(center) <= BRAWL_RADIUS * BRAWL_RADIUS
					and opponent.global_position.distance_squared_to(center) <= BRAWL_RADIUS * BRAWL_RADIUS):
				if nearby not in fighters:
					fighters.append(nearby)
				if opponent not in fighters:
					fighters.append(opponent)
		var importance := 50 + fighters.size() * 4
		if not best or importance > best.priority:
			var title := "多人乱斗" if fighters.size() >= 3 else "交战 · %s / %s" % [attacker.display_nickname(), rival.display_nickname()]
			best = Shot.new(title, importance, fighters)
	return best


func _checkout_shot(contestants: Array[Npc]) -> Shot:
	var best: Shot
	for npc in contestants:
		if not is_instance_valid(npc) or not npc.active or npc.action != Npc.Action.CHECKOUT:
			continue
		var cargo := npc.cart.savings_cents()
		if cargo <= 0:
			continue
		var anchors: Array[Node2D] = [npc]
		var trailers := npc.cart_train.sub_carts
		if not trailers.is_empty() and is_instance_valid(trailers[-1]):
			anchors.append(trailers[-1])
		var importance := 30 + mini(trailers.size() * 4 + floori(cargo / 1000.0), 20)
		if not best or importance > best.priority:
			best = Shot.new("运货收银 · %s" % npc.display_nickname(), importance, anchors)
	return best


func _area_shot(contestants: Array[Npc], areas: Dictionary[String, Rect2], space: Node2D) -> Shot:
	var best: Shot
	for title in areas:
		var area := areas[title]
		var count := 0
		var moving := 0
		for npc in contestants:
			if is_instance_valid(npc) and npc.active and area.has_point(space.to_local(npc.global_position)):
				count += 1
				if npc.linear_velocity.length_squared() >= 35.0 * 35.0 or npc.action in [Npc.Action.PICK, Npc.Action.SWAP]:
					moving += 1
		var importance := count + 2 * moving
		if count >= 2 and moving > 0 and (not best or importance > best.priority):
			best = Shot.new(title + "动向", importance, [], area, 1.65)
	return best

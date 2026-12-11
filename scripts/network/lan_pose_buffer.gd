extends RefCounted

const PLAYBACK_DELAY_USEC := 100_000
const MAX_SAMPLES := 12
const TELEPORT_DISTANCE_SQUARED := 256.0 * 256.0

class Sample:
	var stamp: int
	var position: Vector2
	var appearance: Array

	func _init(time_usec: int, point: Vector2, visual: Array) -> void:
		stamp = time_usec
		position = point
		appearance = visual

var _tracks: Dictionary[int, Array] = {}
var _latest_stamp := -1
var _offset := 0.0
var _lowest_offset := 0.0
var _playhead := -1


func observe_clock(stamp: int, received_at: int) -> void:
	if stamp <= _latest_stamp:
		return
	var measured_offset := float(received_at - stamp)
	if _latest_stamp < 0:
		_offset = measured_offset
		_lowest_offset = measured_offset
	else:
		_lowest_offset = minf(_lowest_offset, measured_offset)
	_latest_stamp = stamp


func playback_time(now: int, delta: float) -> int:
	if _latest_stamp >= 0:
		# 较早到达的包可以校准时钟，每帧最多修正该帧时长的十分之一。
		_offset = move_toward(_offset, _lowest_offset, delta * 100_000.0)
		_playhead = maxi(_playhead, now - roundi(_offset) - PLAYBACK_DELAY_USEC)
	return _playhead


func push(id: int, stamp: int, position: Vector2, appearance: Array) -> bool:
	var history: Array = _tracks.get_or_add(id, [])
	if not history.is_empty():
		var latest: Sample = history[-1]
		if stamp <= latest.stamp:
			return false
		if position.distance_squared_to(latest.position) >= TELEPORT_DISTANCE_SQUARED:
			history.clear()
	history.append(Sample.new(stamp, position, appearance))
	if history.size() > MAX_SAMPLES:
		history.pop_front()
	return true


func bracket(id: int, stamp: int) -> Array[Sample]:
	var history: Array = _tracks.get(id, [])
	if history.is_empty():
		return []
	while history.size() > 1 and history[1].stamp <= stamp:
		history.pop_front()
	var earlier: Sample = history[0]
	var later: Sample = history[1] if history.size() > 1 else earlier
	return [earlier, later]


func erase(id: int) -> void:
	_tracks.erase(id)


func entity_ids() -> Array[int]:
	return _tracks.keys()

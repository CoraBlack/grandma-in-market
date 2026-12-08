extends RefCounted
## 所有购物车共用的静态地图。路径点和查询坐标都使用世界像素。

const CELL := 32.0
const SECTOR := 256.0
const MAX_RUNTIME_CACHE := 4096

class Barrier:
	var outline: PackedVector2Array
	var clearance: PackedVector2Array
	var bounds: Rect2

	func blocks(start: Vector2, end: Vector2, span: Rect2, normal: Vector2, cart_width: bool) -> bool:
		if not span.intersects(bounds, true):
			return false
		# 矩形在线段法向上的投影也必须相交，长斜线可以快速排除路旁的瓦片。
		if absf(normal.dot(bounds.get_center() - start)) > normal.abs().dot(bounds.size * 0.5):
			return false
		var polygon := clearance if cart_width else outline
		if Geometry2D.is_point_in_polygon(start, polygon) or Geometry2D.is_point_in_polygon(end, polygon):
			return true
		for i in polygon.size():
			if Geometry2D.segment_intersects_segment(start, end, polygon[i - 1], polygon[i]) != null:
				return true
		return false

var grid := AStarGrid2D.new()
var drivable: Rect2
var _field: Rect2
var _sectors: Dictionary[Vector2i, Array] = {}
var _components: Dictionary[Vector2i, int] = {}
var _grid_paths: Dictionary[Vector4i, PackedVector2Array] = {}
var _static_pulled_paths: Dictionary[Vector4i, PackedVector2Array] = {}
var _pulled_paths: Dictionary[Vector4i, PackedVector2Array] = {}
var _static_anchors: Dictionary[Vector3i, Array] = {}
var _anchors_cache: Dictionary[Vector3i, Array] = {}


func build(field: Rect2, cart_radius: float, sources: Array[Node2D], collision_mask: int) -> void:
	# 给物理解算后紧贴墙面的车留一点数值容差。网格路径另有转弯余量。
	var radius := maxf(0.0, cart_radius - 0.5)
	_field = field
	drivable = field.grow(-radius)
	grid.region = Rect2i(Vector2i.ZERO, Vector2i((field.size / CELL).ceil()))
	grid.cell_size = Vector2.ONE * CELL
	grid.offset = field.position + grid.cell_size * 0.5
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.update()
	grid.fill_solid_region(grid.region, false)
	_sectors.clear()
	_grid_paths.clear()
	_static_pulled_paths.clear()
	_pulled_paths.clear()
	_static_anchors.clear()
	_anchors_cache.clear()
	var settings := NavigationPolygon.new()
	settings.parsed_geometry_type = NavigationPolygon.PARSED_GEOMETRY_STATIC_COLLIDERS
	settings.parsed_collision_mask = collision_mask
	for source in sources:
		if not is_instance_valid(source):
			continue
		var geometry := NavigationMeshSourceGeometryData2D.new()
		NavigationServer2D.parse_source_geometry_data(settings, geometry, source)
		for outline: PackedVector2Array in geometry.get_obstruction_outlines():
			_add_barrier(source.global_transform * outline, radius)
	for y in grid.region.size.y:
		for x in grid.region.size.x:
			var id := Vector2i(x, y)
			if not drivable.has_point(grid.get_point_position(id)):
				grid.set_point_solid(id)
	_label_components()


# 禁止斜穿障碍角后，四邻接和八邻接的连通区域相同。封闭区只需判定一次。
func _label_components() -> void:
	_components.clear()
	var region_id := 0
	for y in grid.region.size.y:
		for x in grid.region.size.x:
			var seed_id := Vector2i(x, y)
			if grid.is_point_solid(seed_id) or _components.has(seed_id):
				continue
			region_id += 1
			var pending: Array[Vector2i] = [seed_id]
			_components[seed_id] = region_id
			while not pending.is_empty():
				var current: Vector2i = pending.pop_back()
				for direction: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
					var neighbor := current + direction
					if grid.is_in_boundsv(neighbor) and not grid.is_point_solid(neighbor) and not _components.has(neighbor):
						_components[neighbor] = region_id
						pending.append(neighbor)


func _add_barrier(outline: PackedVector2Array, radius: float) -> void:
	var expanded := Geometry2D.offset_polygon(outline, radius, Geometry2D.JOIN_ROUND)
	for polygon: PackedVector2Array in expanded:
		var barrier := Barrier.new()
		barrier.outline = outline
		barrier.clearance = polygon
		barrier.bounds = Rect2(polygon[0], Vector2.ZERO)
		for vertex in polygon:
			barrier.bounds = barrier.bounds.expand(vertex)
		var sector_min := Vector2i((barrier.bounds.position / SECTOR).floor())
		var sector_max := Vector2i((barrier.bounds.end / SECTOR).floor())
		for sy in range(sector_min.y, sector_max.y + 1):
			for sx in range(sector_min.x, sector_max.x + 1):
				var sector := Vector2i(sx, sy)
				if not _sectors.has(sector):
					_sectors[sector] = []
				_sectors[sector].append(barrier)
		var first := cell(barrier.bounds.position)
		var last := cell(barrier.bounds.end)
		for y in range(first.y, last.y + 1):
			for x in range(first.x, last.x + 1):
				var id := Vector2i(x, y)
				if not grid.is_in_boundsv(id):
					continue
				var box := Rect2(grid.get_point_position(id) - grid.cell_size * 0.5, grid.cell_size)
				var corners := PackedVector2Array([box.position, Vector2(box.end.x, box.position.y),
					box.end, Vector2(box.position.x, box.end.y)])
				if not Geometry2D.intersect_polygons(polygon, corners).is_empty():
					grid.set_point_solid(id)


func cell(point: Vector2) -> Vector2i:
	return Vector2i(((point - grid.offset) / CELL).round())


func clear_segment(start: Vector2, end: Vector2, cart_width := true) -> bool:
	var limits := drivable if cart_width else _field
	if not limits.has_point(start) or not limits.has_point(end):
		return false
	var span := Rect2(start, Vector2.ZERO).expand(end)
	var normal := (end - start).orthogonal()
	var first := Vector2i((span.position / SECTOR).floor())
	var last := Vector2i((span.end / SECTOR).floor())
	for y in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			var sector := Vector2i(x, y)
			for barrier: Barrier in _sectors.get(sector, []):
				if barrier.blocks(start, end, span, normal, cart_width):
					return false
	return true


# 留出两像素，瞄准拾取范围内侧，避免停在边界外一帧。
func approach_point(start: Vector2, goal: Vector2, reach: float) -> Vector2:
	return goal.move_toward(start, maxf(0.0, reach - 2.0))


func direct(start: Vector2, goal: Vector2, reach: float) -> bool:
	var end := approach_point(start, goal, reach)
	return clear_segment(start, end) and (reach <= 0.0 or clear_segment(end, goal, false))


static func _anchor_key(point: Vector2, reach: float) -> Vector3i:
	return Vector3i(roundi(point.x * 2.0), roundi(point.y * 2.0), roundi(reach * 2.0))


static func _evict_oldest(cache: Dictionary, limit: int, batch := 512) -> void:
	if cache.size() < limit:
		return
	var keys := cache.keys()
	var remove_count := mini(batch, keys.size())
	for i in remove_count:
		cache.erase(keys[i])


func _anchors(point: Vector2, reach: float, pin_static := false) -> Array[Vector2i]:
	var key := _anchor_key(point, reach)
	if _static_anchors.has(key):
		return _static_anchors[key]
	if _anchors_cache.has(key):
		var cached: Array[Vector2i] = _anchors_cache[key]
		if pin_static:
			_static_anchors[key] = cached
		return cached
	var result: Array[Vector2i] = []
	var origin := cell(point)
	var span := ceili(reach / CELL) + 2
	for y in range(origin.y - span, origin.y + span + 1):
		for x in range(origin.x - span, origin.x + span + 1):
			var id := Vector2i(x, y)
			if not grid.is_in_boundsv(id) or grid.is_point_solid(id):
				continue
			if direct(grid.get_point_position(id), point, reach):
				result.append(id)
	# 若起点被物理挤入障碍物膨胀边距或边界外缘，允许借由未膨胀外框直连到最近可用网格以脱困。
	if result.is_empty() and reach <= 0.0 and not clear_segment(point, point, true):
		var inside_point := point.clamp(_field.position + Vector2.ONE, _field.end - Vector2.ONE) if _field.has_area() else point
		var recover_span := span + 2
		for y in range(origin.y - recover_span, origin.y + recover_span + 1):
			for x in range(origin.x - recover_span, origin.x + recover_span + 1):
				var id := Vector2i(x, y)
				if not grid.is_in_boundsv(id) or grid.is_point_solid(id):
					continue
				if clear_segment(grid.get_point_position(id), inside_point, false):
					result.append(id)
	result.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return point.distance_squared_to(grid.get_point_position(a)) < point.distance_squared_to(grid.get_point_position(b)))
	if pin_static:
		_static_anchors[key] = result
	else:
		_evict_oldest(_anchors_cache, MAX_RUNTIME_CACHE)
		_anchors_cache[key] = result
	return result


func nearest_clear_point(point: Vector2) -> Vector2:
	if clear_segment(point, point, true):
		return point
	var anchors := _anchors(point, 0.0)
	if not anchors.is_empty():
		return grid.get_point_position(anchors[0])
	var origin := cell(point)
	var best := Vector2.INF
	var best_d2 := INF
	for radius in range(1, 6):
		for y in range(origin.y - radius, origin.y + radius + 1):
			for x in range(origin.x - radius, origin.x + radius + 1):
				var id := Vector2i(x, y)
				if not grid.is_in_boundsv(id) or grid.is_point_solid(id):
					continue
				var candidate := grid.get_point_position(id)
				var d2 := point.distance_squared_to(candidate)
				if d2 < best_d2:
					best_d2 = d2
					best = candidate
		if best.is_finite():
			return best
	return Vector2.INF


func _pulled_grid_path(a: Vector2i, b: Vector2i, pin_static := false) -> PackedVector2Array:
	var key := Vector4i(a.x, a.y, b.x, b.y)
	if _static_pulled_paths.has(key):
		return _static_pulled_paths[key]
	if _pulled_paths.has(key):
		var cached: PackedVector2Array = _pulled_paths[key]
		if pin_static:
			_static_pulled_paths[key] = cached
		return cached
	var raw: PackedVector2Array
	if _grid_paths.has(key):
		raw = _grid_paths[key]
	else:
		_evict_oldest(_grid_paths, MAX_RUNTIME_CACHE)
		raw = grid.get_point_path(a, b)
		_grid_paths[key] = raw
	var pulled := PackedVector2Array()
	if not raw.is_empty():
		var anchor := raw[0]
		pulled.append(anchor)
		for i in range(2, raw.size()):
			if not clear_segment(anchor, raw[i]):
				anchor = raw[i - 1]
				pulled.append(anchor)
		if raw.size() > 1:
			pulled.append(raw[-1])
	if pin_static:
		_static_pulled_paths[key] = pulled
	else:
		_evict_oldest(_pulled_paths, MAX_RUNTIME_CACHE)
		_pulled_paths[key] = pulled
	return pulled


func warm_up(starts: Array[Vector2], goals: Array[Dictionary]) -> void:
	var start_anchors_list: Array[Array] = []
	for start in starts:
		var anchors := _anchors(start, 0.0, true)
		if not anchors.is_empty():
			start_anchors_list.append(anchors)
	for entry in goals:
		var point: Vector2 = entry.point
		var reach: float = entry.reach
		var ends := _anchors(point, reach, true)
		if ends.is_empty():
			continue
		for start_anchors in start_anchors_list:
			var warmed := false
			for a: Vector2i in start_anchors:
				for b: Vector2i in ends:
					if _components.get(a, -1) != _components.get(b, -2):
						continue
					if not _pulled_grid_path(a, b, true).is_empty():
						warmed = true
						break
				if warmed:
					break


func path(start: Vector2, goal: Vector2, reach := 0.0) -> PackedVector2Array:
	if direct(start, goal, reach):
		return PackedVector2Array([approach_point(start, goal, reach)])
	return _detour(start, goal, reach)


func _detour(start: Vector2, goal: Vector2, reach: float) -> PackedVector2Array:
	var starts := _anchors(start, 0.0)
	var ends := _anchors(goal, reach)
	for a in starts:
		for b in ends:
			if _components[a] != _components[b]:
				continue
			var corners := _pulled_grid_path(a, b)
			if corners.is_empty():
				continue
			var end := approach_point(corners[-1], goal, reach)
			var points := PackedVector2Array()
			var anchor := start
			for i in range(1, corners.size()):
				if not clear_segment(anchor, corners[i]):
					anchor = corners[i - 1]
					points.append(anchor)
			if not clear_segment(anchor, end):
				anchor = corners[-1]
				points.append(anchor)
			points.append(end)
			return points
	return PackedVector2Array()


func distance(start: Vector2, goal: Vector2, reach := 0.0) -> float:
	if direct(start, goal, reach):
		return maxf(0.0, start.distance_to(goal) - reach)
	var points := _detour(start, goal, reach)
	if points.is_empty():
		return INF
	return path_length(start, points)


static func path_length(start: Vector2, points: PackedVector2Array) -> float:
	var length := 0.0
	var previous := start
	for point in points:
		length += previous.distance_to(point)
		previous = point
	return length

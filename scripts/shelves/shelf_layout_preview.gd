@tool
class_name ShelfLayoutPreview
extends Node2D
## 只在编辑器里画出四区边界、预留区、货架占位与槽位中心点，方便摆场景时核对布局。
## 运行时由 ShelfGenerator 生成真正的货架，这里不画。

const ZONE_FILL := Color(0.24, 0.52, 0.62, 0.14)
const ZONE_LINE := Color(0.38, 0.84, 0.96, 0.85)
const SHELF_FILL := Color(0.20, 0.28, 0.42, 0.78)
const SHELF_BORDER := Color(0.76, 0.88, 0.98, 0.95)
const SHELF_LIP := Color(0.95, 0.74, 0.30, 0.92)
const SHELF_LINE := Color(0.62, 0.78, 0.94, 0.85)
const SLOT_HALO := Color(0.06, 0.10, 0.16, 0.95)
const SLOT_CENTER := Color(0.28, 0.96, 0.84, 0.98)
const RESERVED_FILL := Color(0.85, 0.32, 0.24, 0.22)
const RESERVED_LINE := Color(0.96, 0.56, 0.32, 0.92)

## 预览用的布局资源，通常与场景里 ShelfGenerator 的 layout 相同。
@export var layout: MarketLayout:
	set(value):
		layout = value
		_rewire_signals()
		queue_redraw()

## 编辑器里打开场景时，顺便把竞技场自带的测试方块藏起来。
@export var hide_obstacles := true:
	set(value):
		hide_obstacles = value
		_apply_obstacle_visibility()

var _watched: Array[Resource] = []


func _ready() -> void:
	if not Engine.is_editor_hint():
		return
	# 布局资源在外部被改过时，编辑器会继续用缓存里的旧版本。
	# 打开场景时尝试从磁盘刷新一次（跳过未就绪的占位脚本），避免预览和实际文件脱节。
	if layout and not layout.resource_path.is_empty():
		var fresh := ResourceLoader.load(layout.resource_path, "", ResourceLoader.CACHE_MODE_REPLACE) as MarketLayout
		if fresh and _is_layout_ready(fresh):
			layout = fresh
	_rewire_signals()
	_apply_obstacle_visibility()
	queue_redraw()


func _exit_tree() -> void:
	_disconnect_watched()


func _rewire_signals() -> void:
	_disconnect_watched()
	if not layout:
		return
	_watch(layout)
	for zone in layout.zones:
		if not zone:
			continue
		_watch(zone)
		if zone.shelf_data:
			_watch(zone.shelf_data)


func _watch(res: Resource) -> void:
	if not res:
		return
	if not res.changed.is_connected(_on_resource_changed):
		res.changed.connect(_on_resource_changed)
	_watched.append(res)


func _disconnect_watched() -> void:
	for res in _watched:
		if is_instance_valid(res) and res.changed.is_connected(_on_resource_changed):
			res.changed.disconnect(_on_resource_changed)
	_watched.clear()


func _on_resource_changed() -> void:
	_rewire_signals()
	queue_redraw()


func _is_layout_ready(candidate: MarketLayout) -> bool:
	for zone in candidate.zones:
		if zone and zone.shelf_data and not zone.shelf_data.has_method("footprint"):
			return false
	return true


func _preview_rng() -> RandomNumberGenerator:
	var parent := get_parent()
	if not parent:
		return null
	var generator := parent.get_node_or_null("ShelfGenerator") as ShelfGenerator
	if generator and not generator.randomize_layout:
		return null
	var parent_seed: Variant = parent.get("random_seed")
	var seed_value := int(parent_seed) if parent_seed is int and int(parent_seed) != 0 else 0
	if seed_value == 0 and generator:
		seed_value = generator.random_seed
	if seed_value == 0:
		return null
	var preview_rng := RandomNumberGenerator.new()
	preview_rng.seed = seed_value
	return preview_rng


func _draw() -> void:
	if not Engine.is_editor_hint() or not layout:
		return
	var preview_rng := _preview_rng()
	for zone in layout.zones:
		if not zone or not zone.shelf_data or not zone.shelf_data.has_method("footprint"):
			continue
		draw_rect(zone.rect, ZONE_FILL)
		draw_rect(zone.rect, ZONE_LINE, false, 3.0)
		for reserved in zone.reserved_rects:
			draw_rect(reserved, RESERVED_FILL)
			var corners := [
				reserved.position,
				Vector2(reserved.end.x, reserved.position.y),
				reserved.end,
				Vector2(reserved.position.x, reserved.end.y),
			]
			for index in corners.size():
				draw_dashed_line(corners[index], corners[(index + 1) % corners.size()],
					RESERVED_LINE, 2.0, 8.0)
		var data := zone.shelf_data
		var footprint: Vector2 = data.footprint()
		var local := Rect2(-footprint * 0.5, footprint)
		# 货架越高，前沿立面越宽，和实际货架的画法保持一致。
		var lip := 3.0 if data.is_low else 6.0
		var lip_rect := Rect2(Vector2(local.position.x, local.end.y - lip), Vector2(footprint.x, lip))
		for placement in ShelfGenerator.placements_for(zone, layout, preview_rng):
			draw_set_transform_matrix(placement)
			draw_rect(local, SHELF_FILL)
			draw_rect(lip_rect, SHELF_LIP)
			draw_rect(local, SHELF_BORDER, false, 2.0)
			for index in range(1, data.slot_count):
				var x := local.position.x + float(index) * data.slot_size.x
				draw_line(Vector2(x, local.position.y),
					Vector2(x, local.end.y - lip), SHELF_LINE, 1.5)
			var slot_y := footprint.y * 0.5 - minf(footprint.y, Shelf.BASE_COLLISION_HEIGHT) * 0.5
			for index in data.slot_count:
				var slot_x := local.position.x + (float(index) + 0.5) * data.slot_size.x
				var slot_pos := Vector2(slot_x, slot_y)
				draw_circle(slot_pos, 4.5, SLOT_HALO)
				draw_circle(slot_pos, 3.0, SLOT_CENTER)
		draw_set_transform_matrix(Transform2D.IDENTITY)


func _apply_obstacle_visibility() -> void:
	if not Engine.is_editor_hint():
		return
	var parent := get_parent()
	if not parent:
		return
	var obstacles := parent.get_node_or_null("Obstacles")
	if obstacles:
		obstacles.visible = not hide_obstacles

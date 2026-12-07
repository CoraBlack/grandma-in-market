@tool
class_name ShelfLayoutPreview
extends Node2D
## 只在编辑器里把货架布局画成灰色占位块，方便摆场景时看到四区和货架落位。
## 运行时由 ShelfGenerator 生成真正的货架，这里不画。

const ZONE_FILL := Color(0.36, 0.36, 0.36, 0.32)
const ZONE_LINE := Color(0.55, 0.55, 0.55)
const SHELF_FILL := Color(0.45, 0.45, 0.45, 0.85)
const SHELF_LIP := Color(0.3, 0.3, 0.3, 0.95)
const SHELF_LINE := Color(0.25, 0.25, 0.25)
const RESERVED_FILL := Color(0.1, 0.1, 0.1, 0.55)
const RESERVED_LINE := Color(0.55, 0.55, 0.55)

## 预览用的布局资源，通常与场景里 ShelfGenerator 的 layout 相同。
@export var layout: MarketLayout:
	set(value):
		if layout and layout.changed.is_connected(queue_redraw):
			layout.changed.disconnect(queue_redraw)
		layout = value
		if layout:
			layout.changed.connect(queue_redraw)
		queue_redraw()

## 编辑器里打开场景时，顺便把竞技场自带的测试方块藏起来。
@export var hide_obstacles := true:
	set(value):
		hide_obstacles = value
		_apply_obstacle_visibility()


func _ready() -> void:
	if not Engine.is_editor_hint():
		return
	# 布局资源在外部被改过时，编辑器会继续用缓存里的旧版本。
	# 打开场景时强制从磁盘重新加载一次，预览就不会和实际文件对不上。
	if layout and not layout.resource_path.is_empty():
		var fresh := ResourceLoader.load(layout.resource_path, "", ResourceLoader.CACHE_MODE_REPLACE) as MarketLayout
		if fresh:
			layout = fresh
	_apply_obstacle_visibility()
	queue_redraw()


func _draw() -> void:
	if not Engine.is_editor_hint() or not layout:
		return
	for zone in layout.zones:
		if not zone or not zone.shelf_data:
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
		var footprint := data.footprint()
		var local := Rect2(-footprint * 0.5, footprint)
		# 货架越高，前沿立面越宽，和实际货架的画法保持一致。
		var lip := 3.0 if data.is_low else 8.0
		var lip_rect := Rect2(Vector2(local.position.x, local.end.y - lip), Vector2(footprint.x, lip))
		for placement in ShelfGenerator.placements_for(zone, layout):
			draw_rect(placement * local, SHELF_FILL)
			draw_rect(placement * lip_rect, SHELF_LIP)
			draw_rect(placement * local, Color(0.62, 0.62, 0.62), false, 2.0)
			for index in range(1, data.slot_count):
				var x := local.position.x + float(index) * data.slot_size.x
				draw_line(placement * Vector2(x, local.position.y),
					placement * Vector2(x, local.end.y - lip), SHELF_LINE, 1.0)


func _apply_obstacle_visibility() -> void:
	if not Engine.is_editor_hint():
		return
	var obstacles := get_parent().get_node_or_null("Obstacles")
	if obstacles:
		obstacles.visible = not hide_obstacles

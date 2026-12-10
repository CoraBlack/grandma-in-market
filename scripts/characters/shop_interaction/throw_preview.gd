extends Line2D

const Rules := preload("res://scripts/characters/shop_interaction/throw_rules.gd")

@export_group("瞄准线")
## 显示起飞后多少比例的轨迹。50 显示到最高点，100 显示到落点，0 隐藏瞄准线。
@export_range(0.0, 100.0, 1.0, "suffix:%") var preview_percent := 50.0

## 将可见的轨迹分成多少段来绘制。段数越多，弧线越平滑。
@export_range(1, 128) var preview_segments := 12


func points_for_throw(origin: Vector2, travel: Vector2, height: float, bounds: Rect2) -> PackedVector2Array:
	var path := PackedVector2Array()
	if preview_percent <= 0.0:
		return path
	origin = Rules.ground_point(origin, bounds)
	var landing_progress := Rules.ground_travel_fraction(origin, travel, bounds)
	var preview_progress := preview_percent / 100.0
	var end_progress := minf(preview_progress, landing_progress)
	for index in range(preview_segments + 1):
		var progress := end_progress * index / preview_segments
		var lands_here := index == preview_segments and preview_progress >= landing_progress
		var point := origin + Rules.arc_offset(travel, progress, 0.0 if lands_here else height)
		path.append(to_local(Rules.ground_point(point, bounds)))
	return path

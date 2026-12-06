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
	var end_progress := preview_percent / 100.0
	for index in range(preview_segments + 1):
		var progress := end_progress * index / preview_segments
		var point := origin + Rules.arc_offset(travel, progress, height)
		if progress == 1.0:
			point = Rules.ground_point(point, bounds)
		path.append(to_local(point))
	return path

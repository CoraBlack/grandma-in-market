extends Line2D

const Item := preload("res://scripts/items/shop_item/shop_item.gd")

@export_group("投掷轨迹")
## 从起点到落点的地面距离，单位为像素。由鼠标或瞄准摇杆控制投掷方向。
@export_range(1.0, 1024.0, 1.0, "or_greater", "suffix:px") var throw_distance := Item.THROW_DISTANCE

## 飞到一半时，商品图标高出地面的像素数。设为 0 时沿直线飞行。
@export_range(0.0, 512.0, 1.0, "or_greater", "suffix:px") var throw_height := Item.THROW_HEIGHT

## 从出手到落地的时间，单位为秒。相同距离下，时间越长飞得越慢。
@export_range(0.01, 5.0, 0.01, "or_greater", "suffix:s") var flight_seconds := Item.FLIGHT_SECONDS

@export_group("瞄准线")
## 显示起飞后多少比例的轨迹。50 显示到最高点，100 显示到落点，0 隐藏瞄准线。
@export_range(0.0, 100.0, 1.0, "suffix:%") var preview_percent := 50.0

## 将可见的轨迹分成多少段来绘制。段数越多，弧线越平滑。
@export_range(1, 128) var preview_segments := 12


func points_for_throw(origin: Vector2, direction: Vector2) -> PackedVector2Array:
	var path := PackedVector2Array()
	if preview_percent <= 0.0:
		return path
	var end_progress := preview_percent / 100.0
	for index in range(preview_segments + 1):
		var progress := end_progress * index / preview_segments
		var offset := Item.arc_offset(direction, progress, throw_distance, throw_height)
		path.append(to_local(origin + offset))
	return path

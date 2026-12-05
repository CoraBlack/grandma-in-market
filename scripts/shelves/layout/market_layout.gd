@tool
class_name MarketLayout
extends Resource
## 超市地图的货架布局。改地图只改这份资源，不用改生成器代码。
## 中心促销空地、收银台和大门暂时不生成，等地图和美术定稿后再加进来。

## 可行走地板。货物落地和投掷物的活动范围都被夹在这个矩形里。
@export var floor_rect := Rect2(0, 0, 3840, 2048)

## 玩家与老奶的出生点。大门本身暂不生成。
@export var entry_point := Vector2(1920, 1960)

## 四个板块，田字摆放。
@export var zones: Array[ZonePlan] = []


## 八名老奶在出生点排成一排的位置。
func entry_positions(count := 8) -> Array[Vector2]:
	var positions: Array[Vector2] = []
	for index in count:
		var offset := (float(index) + 0.5) / float(count) - 0.5
		positions.append(entry_point + Vector2(offset * float(count) * 32.0, 0.0))
	return positions

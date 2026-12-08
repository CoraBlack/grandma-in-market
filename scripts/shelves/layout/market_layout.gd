@tool
class_name MarketLayout
extends Resource
## 超市地图的货架布局。改地图只改这份资源，不用改生成器代码。
## 中心促销空地、收银台和大门暂时不生成，等地图和美术定稿后再加进来。

## 可行走地板。货物落地和投掷物的活动范围都被夹在这个矩形里。
@export var floor_rect := Rect2(0, 0, 3840, 2048)

## 玩家与老奶的出生点（右侧入口中央）。出生逻辑目前仍由竞技场写在底边，等后续步骤再迁过来。
@export var entry_point := Vector2(3599, 1024)

## 中心"特价鸡蛋"空地，四区十字过道的交汇处，只占过道、不压区域。
@export var promo_rect := Rect2(1792, 928, 256, 256)

## 右侧入口区域，盖在日用区右下角上方。
@export var entrance_rect := Rect2(3392, 768, 416, 352)

## 右侧收银处，与主干道底边（y=1120）对齐并向下延伸，下方仍露出烘焙区。
@export var checkout_rect := Rect2(3392, 1120, 416, 320)

## 四个板块，田字摆放（生鲜左上 / 日用右上 / 家电左下 / 烘焙右下）。
@export var zones: Array[ZonePlan] = []


## 八名老奶在出生点排成一排的位置。
func entry_positions(count := 8) -> Array[Vector2]:
	var positions: Array[Vector2] = []
	for index in count:
		var offset := (float(index) + 0.5) / float(count) - 0.5
		positions.append(entry_point + Vector2(offset * float(count) * 32.0, 0.0))
	return positions

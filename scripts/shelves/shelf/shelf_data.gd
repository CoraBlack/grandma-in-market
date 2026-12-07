@tool
class_name ShelfData
extends Resource
## 一排货架的固定规格。同一份资源可以用在多个场景和多个货架实例上。
## 货架原点在占地中心，正面（过道一侧）朝节点本地的 +Y。

## 货架所属的板块。生成器按它从商品配表里挑货。
@export var category: ShopItemData.Category = ShopItemData.Category.FRESH

## 一排货架的槽位数。策划案要求"每架固定 N 个商品槽位"，这里就是 N。
@export_range(1, 32, 1) var slot_count := 8

## 单个槽位的尺寸，单位像素。宽度决定货架总宽，高度决定货架纵深。
@export var slot_size := Vector2(32, 32)

## 低矮货柜：只阻挡移动，投掷物可以从上方飞越。默认布局四个区统一使用。
@export var is_low := true

## 没有美术图时占位色块的颜色。
@export var body_color := Color(0.42, 0.36, 0.29, 1.0)

## 槽位分隔线的颜色。
@export var slot_color := Color(0.62, 0.54, 0.44, 1.0)


## 货架占地尺寸（宽 × 深），单位为像素。
func footprint() -> Vector2:
	return Vector2(slot_count * slot_size.x, slot_size.y)

@tool
class_name ZonePlan
extends Resource
## 一个板块（生鲜 / 日用 / 烘焙 / 家电）在地图上的占地区域和货架摆放规则。
## 生成器只读这份数据，改布局不用改代码。

## 实际过道宽度不低于这个值，避免货架挤成死路。
const MIN_AISLE := 40.0
## 随机阵型保证的安全过道宽度，兼容 32px 导航网格与串车通行。
const SAFE_AISLE := 64.0

## 本板块使用的货架规格。它的 category 决定这块区域卖什么。
@export var shelf_data: ShelfData

## 板块在地图上的占地矩形，单位像素。
@export var rect := Rect2(0, 0, 1024, 512)

## 本板块基准货架排数（未设置随机区间或关闭随机排布时使用）。
@export_range(0, 24, 1) var shelf_count := 3

## 随机货架排数下限。与 shelf_count_max 同为 0 时固定使用 shelf_count。
@export_range(0, 24, 1) var shelf_count_min := 0

## 随机货架排数上限。大于 0 时在 [shelf_count_min, shelf_count_max] 内随机抽取排数。
@export_range(0, 24, 1) var shelf_count_max := 0

## 每行并排放几排货架。1 表示单列纵向排列。
@export_range(1, 8, 1) var columns := 1

## 固定阵型在可摆放空间内的位置，(0.5, 0.5) 表示居中。
@export var alignment := Vector2(0.5, 0.5)

## 固定阵型每行相对于默认位置的偏移，单位像素。从上往下填写。
@export var row_offsets := PackedVector2Array()

## 逐架覆盖固定阵型的位置与朝向。键为从 0 开始的货架序号。
@export var fixed_shelf_overrides: Dictionary[int, Transform2D] = {}

## 货架之间的过道宽度。改小会让货架更密。
@export_range(0.0, 512.0, 1.0, "suffix:px") var aisle := 96.0

## 商品总数分配权重，不是每架放多满。本区从总件数里分到的占比 =
## density / 四区 density 之和（填 0 表示这区不刷货；四区都为 0 时均分）。
## 家电这类高价商品调小，让场上家电总数比日用/生鲜少，收益才不被家电一家独大。
@export_range(0.0, 1.0, 0.05) var density := 0.6

## 货架正面朝向，单位度。0 朝下、90 朝左、180 朝上、270 朝右。
## 偶数行自动反向，让相邻两排背靠背、共用一条过道。
@export_range(0, 270, 90, "suffix:°") var facing := 0

## 本板块不摆货架、也不刷货的区域，例如生鲜区的积水区。
@export var reserved_rects: Array[Rect2] = []

## 覆盖商品配表的自定义货物。留空时按 shelf_data.category 从配表取货。
@export var item_pool: Array[ShopItemData] = []


## 实际过道宽度，不再受 density 影响。
func spacing() -> float:
	return maxf(aisle, MIN_AISLE)


## 本板块是否使用自定义货物池。
func uses_custom_pool() -> bool:
	return not item_pool.is_empty()


## 返回随机货架排数的 [min, max] 区间；未配置区间时固定返回 [shelf_count, shelf_count]。
func shelf_count_range(cap: int) -> Vector2i:
	if shelf_count_max <= 0:
		var fixed := clampi(shelf_count, 0, cap)
		return Vector2i(fixed, fixed)
	var low := clampi(mini(shelf_count_min, shelf_count_max), 0, cap)
	var high := clampi(maxi(shelf_count_min, shelf_count_max), low, cap)
	return Vector2i(low, high)

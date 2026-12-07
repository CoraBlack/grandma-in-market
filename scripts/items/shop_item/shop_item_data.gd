@tool
class_name ShopItemData
extends Resource
## 一种商品的共享属性。每种商品保存为一份资源，可供多个场景和商品实例使用。

## 商品所属的货架区。货架生成器按这个类别把商品摆到对应板块的货架上。
enum Category { FRESH, DAILY, BAKERY, APPLIANCE }

const DEFAULT_TEXTURE: Texture2D = preload("res://asserts/texture/gd_icon.svg")

## 商品名称，显示在商品上方的提示和拾取时的控制台消息中。
@export var item_name: String

## 商品所属的货架区：生鲜、日用、烘焙、家电。
@export var category: Category = Category.FRESH

## 商品在地面和投掷时显示的贴图。留空时使用 Godot 图标，贴图会按原比例缩放到碰撞形状内。
@export var texture: Texture2D = DEFAULT_TEXTURE:
	set(value):
		texture = value if value else DEFAULT_TEXTURE
		emit_changed()

## 商品的促销前单价，单位为元。
@export var price: float

## 相对原价减免的百分比。填 20 表示省 20%，即打八折。
@export_range(0, 100) var discount_percent: int

## 商品重量，单位为千克。该值用作刚体质量，相同推力下越重的商品越难推动。
@export_range(0.01, 100.0, 0.01, "or_greater") var weight: float = 1.0

## 投掷时贴图每秒旋转的角度。正值顺时针，负值逆时针，0 表示不旋转。落地时立即回正。
@export_range(-1440.0, 1440.0, 1.0, "or_less", "or_greater", "suffix:°/s") var throw_spin_speed := 720.0

@export_group("购物车占用")
## 商品默认横向占用的格数。购物车可将本件旋转 90°，任一边超过当前车厢网格尺寸都无法装入。
@export_range(1, 10, 1, "or_greater", "suffix:格") var length: int = 1:
	set(value):
		length = maxi(1, value)
		emit_changed()
## 商品默认纵向占用的格数。例如长 3 格、宽 2 格的商品需要一整块 3×2 或 2×3 的空位。
@export_range(1, 10, 1, "or_greater", "suffix:格") var width: int = 1:
	set(value):
		width = maxi(1, value)
		emit_changed()

## 单件商品占用的总格数，供拾取、换货和容量显示共用。
var slots: int:
	get:
		return length * width
	set(value):
		# 旧版资源只保存 slots。读取时按 N × 1 格迁移。
		if value != length * width:
			length = value
			width = 1


func savings_cents() -> int:
	return roundi(price * discount_percent)

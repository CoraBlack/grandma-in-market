@tool
class_name ShopItemData
extends Resource
## 一种商品的共享属性。每种商品保存为一份资源，可供多个场景和商品实例使用。

const DEFAULT_TEXTURE: Texture2D = preload("res://icon.svg")

## 商品名称，显示在商品上方的提示和拾取时的控制台消息中。
@export var item_name: String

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

## 单件商品占用的购物车格数。测试场景会在商品上方显示此值。
@export_range(1, 10, 1, "or_greater") var slots: int = 1


func savings_cents() -> int:
	return roundi(price * discount_percent)

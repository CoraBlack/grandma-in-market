extends Node2D

const ItemData := preload("res://scripts/items/shop_item/shop_item_data.gd")
const Player := preload("res://scripts/characters/player.gd")
const SubCart := preload("res://scripts/items/market_cart/market_cart.gd")
const CART_SCENE := preload("res://scenes/items/market_cart.tscn")

## 将 ShopItemData 资源拖入此列表。每按一次 G 按顺序生成一种商品，跳过空项，到末尾后从头循环。
@export var samples: Array[ItemData]

## 按 C 键在鼠标位置生成的购物车车厢场景。
@export var cart_scene: PackedScene = CART_SCENE

## 接收驾驶、弹射和鼠标拾取操作的玩家角色。
@export var player: Player

## 本测试场景中用于存放地面商品和飞行商品的节点。
@export var items: Node2D

## 本测试场景中用于存放散落与尾接购物车车厢的节点。
@export var carts: Node2D

## 用于测试购物车链绕过货架拐角的静态障碍物。
@export var obstacle: StaticBody2D

var next_sample := 0


func _ready() -> void:
	player.cart.items_parent = items
	player.cart_train.carts_parent = carts


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_G:
			spawn_next_sample()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_C:
			spawn_cart(player.pointer_world_position())
			get_viewport().set_input_as_handled()


func spawn_next_sample() -> void:
	for _index in samples.size():
		next_sample %= samples.size()
		var sample := samples[next_sample]
		next_sample += 1
		if sample:
			player.cart.spawn_item(sample, player.pointer_world_position())
			return


func spawn_cart(world_position: Vector2) -> SubCart:
	if not cart_scene:
		return null
	var sub_cart := cart_scene.instantiate() as SubCart
	var parent: Node2D = carts if carts else self
	sub_cart.position = parent.to_local(world_position)
	parent.add_child(sub_cart)
	return sub_cart

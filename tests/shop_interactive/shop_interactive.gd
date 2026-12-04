extends Node2D

const ItemData := preload("res://scripts/items/shop_item/shop_item_data.gd")
const Player := preload("res://scripts/characters/player.gd")

## 将 ShopItemData 资源拖入此列表。每按一次 G 按顺序生成一种商品，跳过空项，到末尾后从头循环。
@export var samples: Array[ItemData]

## 接收驾驶、弹射和鼠标拾取操作的玩家角色。
@export var player: Player

## 本测试场景中用于存放地面商品和飞行商品的节点。
@export var items: Node2D

var next_sample := 0


func _ready() -> void:
	player.cart.items_parent = items


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_G:
		spawn_next_sample()
		get_viewport().set_input_as_handled()


func spawn_next_sample() -> void:
	for _index in samples.size():
		next_sample %= samples.size()
		var sample := samples[next_sample]
		next_sample += 1
		if sample:
			player.cart.spawn_item(sample, player.pointer_world_position())
			return

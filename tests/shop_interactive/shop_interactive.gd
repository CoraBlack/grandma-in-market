extends Node2D

const Interaction := preload("res://scripts/characters/shop_interaction/shop_interaction.gd")
const ItemData := preload("res://scripts/items/shop_item/shop_item_data.gd")
const MOVE_SPEED := 220.0
const PUSH_FORCE := 900.0

## 将 ShopItemData 资源拖入此列表。每按一次空格按顺序生成一种商品，跳过空项，到末尾后从头循环。
@export var samples: Array[ItemData]

## 测试场景中响应左键移动、推动商品的角色。
@export var player: CharacterBody2D

## 角色上负责拾取、放下和投掷商品的交互组件。
@export var interaction: Interaction

var move_target: Vector2
var next_sample := 0


func _ready() -> void:
	player.position = get_viewport_rect().get_center()
	move_target = player.global_position
	interaction.pointer_world_position = get_global_mouse_position()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouse:
		interaction.pointer_world_position = get_canvas_transform().affine_inverse() * event.position
	if event is InputEventKey:
		if event.pressed and not event.echo and event.keycode == KEY_SPACE:
			spawn_next_sample()
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			if not interaction.try_pick_up_at(interaction.pointer_world_position):
				move_target = interaction.pointer_world_position
			get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			if event.pressed:
				interaction.begin_use()
			else:
				interaction.finish_use()
			get_viewport().set_input_as_handled()


func spawn_next_sample() -> void:
	for _index in samples.size():
		next_sample %= samples.size()
		var sample := samples[next_sample]
		next_sample += 1
		if sample:
			interaction.spawn_item(sample, interaction.pointer_world_position)
			return


func _physics_process(delta: float) -> void:
	var remaining := move_target - player.global_position
	player.velocity = remaining.limit_length(MOVE_SPEED * delta) / delta
	var direction := player.velocity.normalized()
	player.move_and_slide()
	for index in player.get_slide_collision_count():
		var collision := player.get_slide_collision(index)
		var body := collision.get_collider() as RigidBody2D
		if body:
			var normal := collision.get_normal()
			var strength := maxf(0.0, -direction.dot(normal))
			body.apply_central_impulse(-normal * strength * PUSH_FORCE * delta)

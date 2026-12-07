@tool
extends Node2D
## 货架与货物生成的试玩场景：田字四区、可驾驶的老奶、T 中场补货、R 重新开局。
## 编辑器里会直接画出货架的落位（粉笔线），按 F6 运行才生成真正的货架和货物。

const Player := preload("res://scripts/characters/player.gd")

## 本次试玩的货架布局。改它就能改四个板块的位置、货架数量和填充率。
@export var layout: MarketLayout:
	set(value):
		layout = value
		queue_redraw()
## 生成四区货架和货物的生成器。
@export var generator: ShelfGenerator
## 本地玩家。
@export var player: Player
## 地面商品的挂载节点，同时是玩家的拾取范围。
@export var items: Node2D
## 生成的货架挂载节点。
@export var shelves: Node2D
## 左上角状态文字。
@export var status: Label
@export var scene_cam: Camera2D

var _extra := ""


func _ready() -> void:
	#scene_cam.make_current()
	if Engine.is_editor_hint():
		queue_redraw()
		return
	if generator:
		if not generator.layout:
			generator.layout = layout
		if not generator.shelves_parent:
			generator.shelves_parent = shelves
		if not generator.items_parent:
			generator.items_parent = items
	if player:
		player.cart.items_parent = items
		if layout:
			player.position = layout.entry_point
	build_walls()
	update_status()
	queue_redraw()


## 按地板范围生成四面墙，防止角色开车冲出地图。
func build_walls() -> void:
	if not layout:
		return
	var body := StaticBody2D.new()
	body.name = "Walls"
	var rect := layout.floor_rect
	var shape := CollisionPolygon2D.new()
	shape.build_mode = CollisionPolygon2D.BUILD_SEGMENTS
	shape.polygon = PackedVector2Array([
		rect.position,
		Vector2(rect.end.x, rect.position.y),
		rect.end,
		Vector2(rect.position.x, rect.end.y),
	])
	body.add_child(shape)
	add_child(body)


func _unhandled_key_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo or not generator:
		return
	match event.keycode:
		KEY_T:
			_extra = "补货 %d 件" % generator.restock()
		KEY_R:
			generator.generate()
			_extra = "重新生成"
		_:
			return
	get_viewport().set_input_as_handled()
	update_status()


func update_status() -> void:
	if not status or not generator:
		return
	var goods := 0
	if items:
		for child in items.get_children():
			if child is ShopItem and not child.is_queued_for_deletion():
				goods += 1
	status.text = "货架 %d 排　·　场内货物 %d 件　·　已占槽位 %d　%s" % [
		generator.shelves.size(), goods, generator.occupied_slots(), _extra]
	_extra = ""


func _draw() -> void:
	if not layout:
		return
	draw_rect(layout.floor_rect, Color(0.17, 0.17, 0.17))
	draw_rect(layout.floor_rect, Color(0.38, 0.38, 0.38), false, 4.0)
	for zone in layout.zones:
		if not zone or not zone.shelf_data:
			continue
		draw_rect(zone.rect, Color(0.36, 0.36, 0.36, 0.32))
		draw_rect(zone.rect, Color(0.55, 0.55, 0.55), false, 3.0)
		for reserved in zone.reserved_rects:
			# 预留区（生鲜积水等）用虚线框，避免和货架混淆。
			draw_rect(reserved, Color(0.1, 0.1, 0.1, 0.55))
			var corners := [
				reserved.position,
				Vector2(reserved.end.x, reserved.position.y),
				reserved.end,
				Vector2(reserved.position.x, reserved.end.y),
			]
			for index in corners.size():
				draw_dashed_line(corners[index], corners[(index + 1) % corners.size()],
					Color(0.55, 0.55, 0.55), 2.0, 8.0)
	if Engine.is_editor_hint():
		_draw_shelf_preview()


## 编辑器里把每排货架的落位画出来，不用运行游戏就能检查布局。
## 用的是生成器同一份计算，所以预览和实际生成一定一致。
func _draw_shelf_preview() -> void:
	for zone in layout.zones:
		if not zone or not zone.shelf_data:
			continue
		var data := zone.shelf_data
		var footprint := data.footprint()
		var local := Rect2(-footprint * 0.5, footprint)
		# 货架越高，前沿立面越宽，和实际货架的画法保持一致。
		var lip := 3.0 if data.is_low else 8.0
		var lip_rect := Rect2(Vector2(local.position.x, local.end.y - lip), Vector2(footprint.x, lip))
		var face_rect := Rect2(Vector2(local.position.x, local.end.y), Vector2(footprint.x, 6.0))
		for placement in ShelfGenerator.placements_for(zone, layout):
			draw_rect(placement * local, Color(0.45, 0.45, 0.45, 0.85))
			draw_rect(placement * lip_rect, Color(0.3, 0.3, 0.3, 0.95))
			if not data.is_low:
				draw_rect(placement * face_rect, Color(0.24, 0.24, 0.24, 0.95))
			draw_rect(placement * local, Color(0.62, 0.62, 0.62), false, 2.0)
			for index in range(1, data.slot_count):
				var x := local.position.x + float(index) * data.slot_size.x
				draw_line(placement * Vector2(x, local.position.y),
					placement * Vector2(x, local.end.y - lip), Color(0.25, 0.25, 0.25), 1.0)

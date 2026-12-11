@tool
class_name Shelf
extends Node2D
## 一排货架。按 ShelfData 生成碰撞、画出占位外观，并把商品嵌在货架格位里。
##
## 碰撞拆成三个静态体，这样货物才能"内嵌"在货架上：
##   Back（第 1 层，靠背一条）：挡住地面商品，货物不会被推穿货架。
##   Blocker（第 2 层，整块占地）：挡住角色。地面商品的遮罩不含第 2 层，所以货物能待在货架里。
##   ThrowWall（第 4 层，整块占地）：只在高货架启用，拦住投掷物；烘焙区矮货柜不启用，投掷物飞越。

## 贴图底部参与碰撞的基准高度；超出此高度的上半部分不挡路，并遮挡后方实体。
const BASE_COLLISION_HEIGHT := 32.0
## 靠背挡板厚度。
const BACK_DEPTH := 6.0
## 货架前沿这一条不参与角色碰撞：商品就摆在这里，NPC 的可达性检查才认为它们能被拿到。
## 取 4px：角色（半径 13）停在货架边线外一点，车头不会压到货架美术里。
const FRONT_CLEARANCE := 4.0
## 商品中心相对"碰撞前沿"前移的距离，保证商品在碰撞体之外、又在货架占地之内。
const ITEM_FORWARD := 3.0
## 高货架画在占地外侧的正立面厚度，用来表现"高"。
const FRONT_FACE := 6.0
const ITEM_LAYER := 1 << 0
## 第 5 层：只给货架的"整块占地"用，挡住角色。商品遮罩不含这一层，所以货物能嵌在货架里。
## 角色的 collision_mask 需要包含这一层（见 scenes/characters/market_character.tscn）。
const CHARACTER_LAYER := 1 << 4
## 第 4 层：只给高货架用，挡住投掷物。角色和地面商品的遮罩都不含这一层。
const THROW_LAYER := 1 << 3

const TOP_COLOR := Color(0.42, 0.42, 0.42)
const BACK_COLOR := Color(0.24, 0.24, 0.24)
const LIP_COLOR := Color(0.3, 0.3, 0.3)
const LINE_COLOR := Color(0.53, 0.53, 0.53)
const CATEGORY_ART := {
	ShopItemData.Category.FRESH: [
		preload("res://asserts/texture/shelves/shelf_fresh_l.png"),
		preload("res://asserts/texture/shelves/shelf_fresh_mid.png"),
		preload("res://asserts/texture/shelves/shelf_fresh_r.png"),
	],
	ShopItemData.Category.DAILY: [
		preload("res://asserts/texture/shelves/shelf_daily_l.png"),
		preload("res://asserts/texture/shelves/shelf_daily_mid.png"),
		preload("res://asserts/texture/shelves/shelf_daily_r.png"),
	],
	ShopItemData.Category.BAKERY: [
		preload("res://asserts/texture/shelves/shelf_bakery_l.png"),
		preload("res://asserts/texture/shelves/shelf_bakery_mid.png"),
		preload("res://asserts/texture/shelves/shelf_bakery_r.png"),
	],
	ShopItemData.Category.APPLIANCE: [
		preload("res://asserts/texture/shelves/shelf_appliance_l.png"),
		preload("res://asserts/texture/shelves/shelf_appliance_mid.png"),
		preload("res://asserts/texture/shelves/shelf_appliance_r.png"),
	],
}
const VERTICAL_ART := {
	ShopItemData.Category.FRESH: [
		preload("res://asserts/texture/shelves/shelf_fresh_vert_top.png"),
		preload("res://asserts/texture/shelves/shelf_fresh_vert_mid.png"),
		preload("res://asserts/texture/shelves/shelf_fresh_vert_bot.png"),
	],
	ShopItemData.Category.DAILY: [
		preload("res://asserts/texture/shelves/shelf_daily_vert_top.png"),
		preload("res://asserts/texture/shelves/shelf_daily_vert_mid.png"),
		preload("res://asserts/texture/shelves/shelf_daily_vert_bot.png"),
	],
	ShopItemData.Category.BAKERY: [
		preload("res://asserts/texture/shelves/shelf_bakery_vert_top.png"),
		preload("res://asserts/texture/shelves/shelf_bakery_vert_mid.png"),
		preload("res://asserts/texture/shelves/shelf_bakery_vert_bot.png"),
	],
	ShopItemData.Category.APPLIANCE: [
		preload("res://asserts/texture/shelves/shelf_appliance_vert_top.png"),
		preload("res://asserts/texture/shelves/shelf_appliance_vert_mid.png"),
		preload("res://asserts/texture/shelves/shelf_appliance_vert_bot.png"),
	],
}

## 货架规格。生成器会按板块覆盖这份数据。
@export var data: ShelfData:
	set(value):
		if data and data.changed.is_connected(_on_data_changed):
			data.changed.disconnect(_on_data_changed)
		data = value
		if data and not data.changed.is_connected(_on_data_changed):
			data.changed.connect(_on_data_changed)
		if is_node_ready():
			_on_data_changed()

## 是否画出占位外观。开启时隐藏模块化美术；关闭时显示拼装后的货架贴图。
@export var draw_placeholder := true:
	set(value):
		draw_placeholder = value
		_sync_art_visibility()
		queue_redraw()


func _ready() -> void:
	_sync_art_visibility()
	if Engine.is_editor_hint():
		_rebuild_art()
		queue_redraw()
		return
	rebuild()


func _on_data_changed() -> void:
	if Engine.is_editor_hint():
		_rebuild_art()
		queue_redraw()
		return
	rebuild()


## 按当前数据重建三个碰撞体与模块化美术。尺寸全部跟着货架规格走。
func rebuild() -> void:
	if not data:
		return
	var size := data.footprint()
	var base_depth := minf(size.y, BASE_COLLISION_HEIGHT)
	var base_top := size.y * 0.5 - base_depth
	_body("Back", ITEM_LAYER)
	_set_shape("Back", Vector2(size.x, BACK_DEPTH), Vector2(0.0, base_top + BACK_DEPTH * 0.5))
	# 角色阻挡只盖住基准高度内从靠背到"商品线"之间，上方超出 32px 的部分允许实体走入并被遮挡。
	var solid_depth := maxf(1.0, base_depth - FRONT_CLEARANCE)
	_body("Blocker", CHARACTER_LAYER)
	_set_shape("Blocker", Vector2(size.x, solid_depth), Vector2(0.0, base_top + solid_depth * 0.5))
	_body("ThrowWall", 0 if data.is_low else THROW_LAYER)
	_set_shape("ThrowWall", Vector2(size.x, base_depth), Vector2(0.0, base_top + base_depth * 0.5))
	_rebuild_art()
	_sync_art_visibility()
	queue_redraw()


## 第 index 个槽位的货物中心落点，本地坐标。货物停在碰撞体前沿之外、货架占地之内。
func slot_anchor(index: int) -> Vector2:
	var size := data.footprint()
	var x := (float(index) + 0.5) * data.slot_size.x - size.x * 0.5
	var y := size.y * 0.5 - FRONT_CLEARANCE + ITEM_FORWARD
	return Vector2(x, y)


## 第 index 个槽位在货架上的视觉中心，本地坐标（居中在底部 32px 货架展示面内）。
func slot_center(index: int) -> Vector2:
	var size := data.footprint()
	var base_depth := minf(size.y, BASE_COLLISION_HEIGHT)
	var x := (float(index) + 0.5) * data.slot_size.x - size.x * 0.5
	var y := size.y * 0.5 - base_depth * 0.5
	return Vector2(x, y)


func _rebuild_art() -> void:
	var art := get_node_or_null("Art") as Node2D
	if not art:
		art = Node2D.new()
		art.name = "Art"
		add_child(art)
	for child in art.get_children():
		art.remove_child(child)
		child.queue_free()
	var top_overlay := get_node_or_null("TopOverlay") as Node2D
	if not top_overlay:
		top_overlay = Node2D.new()
		top_overlay.name = "TopOverlay"
		top_overlay.z_index = 1
		add_child(top_overlay)
	for child in top_overlay.get_children():
		top_overlay.remove_child(child)
		child.queue_free()
	if not data or data.slot_count <= 0:
		return
	art.rotation = 0.0
	var facing := posmod(roundi(rotation_degrees / 90.0), 4)
	if facing == 1 or facing == 3:
		_rebuild_vertical_art(art, facing == 1)
		return
	var has_top_occlusion := data.slot_size.y > BASE_COLLISION_HEIGHT
	var top_world_h := maxf(0.0, data.slot_size.y - BASE_COLLISION_HEIGHT)
	for index in data.slot_count:
		var tex := _art_texture(data.category, index, data.slot_count)
		var tex_size := tex.get_size().max(Vector2.ONE)
		var piece_scale := Vector2(data.slot_size.x / tex_size.x, data.slot_size.y / tex_size.y)
		var center := slot_center(index)
		var piece := Sprite2D.new()
		piece.name = "Bay%d" % index
		piece.texture = tex
		piece.position = center
		piece.scale = piece_scale
		if has_top_occlusion:
			var base_tex_h := clampf(BASE_COLLISION_HEIGHT / piece_scale.y, 1.0, tex_size.y)
			var top_tex_h := maxf(0.0, tex_size.y - base_tex_h)
			piece.region_enabled = true
			piece.region_rect = Rect2(0.0, top_tex_h, tex_size.x, base_tex_h)
			if top_tex_h > 0.0:
				var top_piece := Sprite2D.new()
				top_piece.name = "Top%d" % index
				top_piece.texture = tex
				top_piece.region_enabled = true
				top_piece.region_rect = Rect2(0.0, 0.0, tex_size.x, top_tex_h)
				top_piece.position = Vector2(center.x, -data.slot_size.y * 0.5 + top_world_h * 0.5)
				top_piece.scale = piece_scale
				top_overlay.add_child(top_piece)
		else:
			# 32px 占地使用完整贴图，底边对齐碰撞占地，顶部随整架参与 Y-Sort。
			piece.scale.y = piece.scale.x
			piece.position.y = (data.slot_size.y - tex_size.y * piece.scale.y) * 0.5
		art.add_child(piece)


func _rebuild_vertical_art(art: Node2D, faces_left: bool) -> void:
	# 仅抵消贴图旋转，让碰撞体和商品槽位继续跟随货架正面。
	art.rotation = -rotation
	var orientation := Transform2D(rotation, Vector2.ZERO)
	var art_scale := data.slot_size.x / 32.0
	for index in data.slot_count:
		var order := index if faces_left else data.slot_count - 1 - index
		var tex := _art_texture(data.category, order, data.slot_count, VERTICAL_ART)
		var piece := Sprite2D.new()
		piece.name = "Bay%d" % index
		piece.texture = tex
		piece.flip_h = faces_left
		piece.scale = Vector2.ONE * art_scale
		piece.position = orientation.basis_xform(slot_center(index))
		piece.position.y -= (tex.get_height() - 32.0) * art_scale * 0.5
		art.add_child(piece)


func _art_texture(category: ShopItemData.Category, index: int, count: int, variants := CATEGORY_ART) -> Texture2D:
	var trio: Array = variants.get(category, variants[ShopItemData.Category.FRESH])
	if count <= 1:
		return trio[1]
	if index == 0:
		return trio[0]
	if index == count - 1:
		return trio[2]
	return trio[1]


func _sync_art_visibility() -> void:
	var art := get_node_or_null("Art") as Node2D
	if art:
		art.visible = not draw_placeholder
	var top_overlay := get_node_or_null("TopOverlay") as Node2D
	if top_overlay:
		top_overlay.visible = not draw_placeholder


## 货架占地在世界坐标下的轴对齐包围盒。
func body_rect() -> Rect2:
	var size := data.footprint()
	return global_transform * Rect2(-size * 0.5, size)


func _draw() -> void:
	if not data or not draw_placeholder:
		return
	var size := data.footprint()
	var rect := Rect2(-size * 0.5, size)
	# 货架越高，前沿的"立面"越宽，俯视角下能看出高低差。
	var lip := 2.0 if data.is_low else 8.0
	draw_rect(Rect2(rect.position, Vector2(size.x, size.y - lip)), TOP_COLOR)
	draw_rect(Rect2(rect.position, Vector2(size.x, BACK_DEPTH)), BACK_COLOR)
	draw_rect(Rect2(Vector2(rect.position.x, rect.end.y - lip), Vector2(size.x, lip)), LIP_COLOR)
	if not data.is_low:
		# 高货架额外来一条立在占地外的正立面，读起来像"有高度"的货架。
		draw_rect(Rect2(Vector2(rect.position.x, rect.end.y), Vector2(size.x, FRONT_FACE)),
			LIP_COLOR.darkened(0.25))
		draw_line(Vector2(rect.position.x, rect.position.y + BACK_DEPTH),
			Vector2(rect.end.x, rect.position.y + BACK_DEPTH), LINE_COLOR.lightened(0.3), 2.0)
	for index in range(1, data.slot_count):
		var x := rect.position.x + float(index) * data.slot_size.x
		draw_line(Vector2(x, rect.position.y), Vector2(x, rect.end.y - lip), LINE_COLOR, 1.0)
	draw_rect(rect, LINE_COLOR, false, 1.0)
	if data.is_low:
		# 矮货柜：虚线提示投掷物可以从这里飞过去。
		draw_dashed_line(
			Vector2(rect.position.x, rect.end.y - lip),
			Vector2(rect.end.x, rect.end.y - lip),
			LINE_COLOR, 1.0, 6.0)


func _body(body_name: String, layer: int) -> void:
	var body := get_node_or_null(body_name) as StaticBody2D
	if not body:
		body = StaticBody2D.new()
		body.name = body_name
		body.collision_mask = 0
		add_child(body)
	body.collision_layer = layer


func _set_shape(body_name: String, size: Vector2, offset: Vector2) -> void:
	var body := get_node_or_null(body_name) as StaticBody2D
	if not body:
		return
	var shape_node := body.get_node_or_null("Shape") as CollisionShape2D
	if not shape_node:
		shape_node = CollisionShape2D.new()
		shape_node.name = "Shape"
		body.add_child(shape_node)
	var rect := RectangleShape2D.new()
	rect.size = size
	shape_node.shape = rect
	shape_node.position = offset

@tool
class_name Shelf
extends Node2D
## 一排货架。按 ShelfData 生成碰撞、画出占位外观，并把商品嵌在货架格位里。
##
## 碰撞拆成三个静态体，这样货物才能"内嵌"在货架上：
##   Back（第 1 层，靠背一条）：挡住地面商品，货物不会被推穿货架。
##   Blocker（第 2 层，整块占地）：挡住角色。地面商品的遮罩不含第 2 层，所以货物能待在货架里。
##   ThrowWall（第 4 层，整块占地）：只在高货架启用，拦住投掷物；烘焙区矮货柜不启用，投掷物飞越。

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
const ART_TOP := preload("res://asserts/texture/market_tileset/shelf_vert_top.png")
const ART_MID := preload("res://asserts/texture/market_tileset/shelf_vert_mid.png")
const ART_BOTTOM := preload("res://asserts/texture/market_tileset/shelf_vert_bottom.png")
const ART_REGION := Rect2(32.0, 0.0, 32.0, 64.0)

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
	_body("Back", ITEM_LAYER)
	_set_shape("Back", Vector2(size.x, BACK_DEPTH), Vector2(0.0, -size.y * 0.5 + BACK_DEPTH * 0.5))
	# 角色阻挡只盖住靠背到"商品线"之间，前沿留给商品，寻路才能把商品当成可接近的目标。
	var solid_depth := maxf(1.0, size.y - FRONT_CLEARANCE)
	_body("Blocker", CHARACTER_LAYER)
	_set_shape("Blocker", Vector2(size.x, solid_depth), Vector2(0.0, -size.y * 0.5 + solid_depth * 0.5))
	_body("ThrowWall", 0 if data.is_low else THROW_LAYER)
	_set_shape("ThrowWall", size, Vector2.ZERO)
	_rebuild_art()
	_sync_art_visibility()
	queue_redraw()


## 第 index 个槽位的货物中心落点，本地坐标。货物停在碰撞体前沿之外、货架占地之内。
func slot_anchor(index: int) -> Vector2:
	var size := data.footprint()
	var x := (float(index) + 0.5) * data.slot_size.x - size.x * 0.5
	var y := size.y * 0.5 - FRONT_CLEARANCE + ITEM_FORWARD
	return Vector2(x, y)


## 第 index 个槽位在货架上的视觉中心，本地坐标。
func slot_center(index: int) -> Vector2:
	var size := data.footprint()
	var x := (float(index) + 0.5) * data.slot_size.x - size.x * 0.5
	return Vector2(x, 0.0)


func _rebuild_art() -> void:
	var art := get_node_or_null("Art") as Node2D
	if not art:
		art = Node2D.new()
		art.name = "Art"
		add_child(art)
	for child in art.get_children():
		art.remove_child(child)
		child.queue_free()
	if not data or data.slot_count <= 0:
		return
	var piece_scale := Vector2(data.slot_size.y / ART_REGION.size.x, data.slot_size.x / ART_REGION.size.y)
	for index in data.slot_count:
		var piece := Sprite2D.new()
		piece.name = "Bay%d" % index
		piece.texture = _art_texture(index, data.slot_count)
		piece.region_enabled = true
		piece.region_rect = ART_REGION
		piece.rotation = PI * 0.5
		piece.position = slot_center(index)
		piece.scale = piece_scale
		art.add_child(piece)


func _art_texture(index: int, count: int) -> Texture2D:
	if count <= 1 or index == count - 1:
		return ART_TOP
	if index == 0:
		return ART_BOTTOM
	return ART_MID


func _sync_art_visibility() -> void:
	var art := get_node_or_null("Art") as Node2D
	if art:
		art.visible = not draw_placeholder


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

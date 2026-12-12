extends Control
## 场地保持固定朝向，标记使用节点的当前世界坐标。

const PADDING := 10.0
const PORTRAIT_SIZE := 20.0
const FRAME_COLOR := Color("#17273b")
const BORDER_COLOR := Color("#819bad")
const FLOOR_COLOR := Color("#2a4053")
const ENTRANCE_COLOR := Color("#3e5969")
const CHECKOUT_ATLAS := preload("res://asserts/texture/market_tileset/fixtures.png")
const REGISTER_REGION := Rect2(194, 66, 28, 30)
const ZONE_COLORS := {
	ShopItemData.Category.FRESH: Color("#315a59"),
	ShopItemData.Category.DAILY: Color("#4a5961"),
	ShopItemData.Category.BAKERY: Color("#554e65"),
	ShopItemData.Category.APPLIANCE: Color("#354c68"),
}

@export var layout: MarketLayout
@export var map_space: Node2D
@export var player: MarketCharacter
@export var checkout_counters: Array[Node2D]
## 底板、分区、主干道和入口的不透明度。0 为透明，1 为完全不透明。
@export_range(0.0, 1.0, 0.01) var background_opacity := 239.0 / 255.0:
	set(value):
		background_opacity = value
		if _background:
			_background.self_modulate.a = value

var _background: CanvasGroup
var _background_fill: Node2D
var _portrait_regions: Dictionary[Texture2D, Rect2] = {}


func _ready() -> void:
	_background = CanvasGroup.new()
	_background.name = "Background"
	_background.show_behind_parent = true
	_background.self_modulate.a = background_opacity
	add_child(_background)
	_background_fill = Node2D.new()
	_background.add_child(_background_fill)
	_background_fill.draw.connect(_draw_background)


func _process(_delta: float) -> void:
	_background_fill.queue_redraw()
	queue_redraw()


func _draw_background() -> void:
	if not layout or not layout.floor_rect.has_area() or not is_instance_valid(map_space):
		return
	var projection := _map_projection()
	_background_fill.draw_rect(Rect2(Vector2.ZERO, size), FRAME_COLOR)
	_background_fill.draw_rect(projection * layout.floor_rect, FLOOR_COLOR)
	for zone in layout.zones:
		if zone and zone.shelf_data:
			_background_fill.draw_rect(projection * zone.rect, ZONE_COLORS.get(zone.shelf_data.category, FLOOR_COLOR))
	if layout.main_aisle_rect.has_area():
		_background_fill.draw_rect(projection * layout.main_aisle_rect, FLOOR_COLOR)
	_background_fill.draw_rect(projection * layout.entrance_rect, ENTRANCE_COLOR)


func _draw() -> void:
	if not layout or not layout.floor_rect.has_area() or not is_instance_valid(map_space):
		return
	var projection := _map_projection()
	draw_rect(Rect2(Vector2.ZERO, size).grow(-1.0), BORDER_COLOR, false, 2.0)
	for counter in checkout_counters:
		if is_instance_valid(counter):
			_draw_checkout(_marker_position(counter, projection))
	if is_instance_valid(player) and player.head_sprite and player.head_sprite.texture:
		_draw_player_portrait(_marker_position(player, projection), player.head_sprite.texture)


func _draw_checkout(center: Vector2) -> void:
	var register_size := REGISTER_REGION.size * 0.5
	var register := Rect2((center - register_size * 0.5).round(), register_size)
	draw_texture_rect_region(CHECKOUT_ATLAS, register, REGISTER_REGION)


func _draw_player_portrait(center: Vector2, portrait: Texture2D) -> void:
	if not _portrait_regions.has(portrait):
		var image := portrait.get_image()
		_portrait_regions[portrait] = Rect2(image.get_used_rect()) if image else Rect2(Vector2.ZERO, portrait.get_size())
	var region := _portrait_regions[portrait]
	if not region.has_area():
		return
	var portrait_size := region.size * (PORTRAIT_SIZE / maxf(region.size.x, region.size.y))
	var destination := Rect2((center - portrait_size * 0.5).round(), portrait_size)
	draw_texture_rect_region(portrait, destination, region)


func _map_projection() -> Transform2D:
	var floor := layout.floor_rect
	var available := (size - Vector2.ONE * (2.0 * PADDING)).max(Vector2.ONE)
	var fit := available / floor.size
	var scale_factor := minf(fit.x, fit.y)
	var offset := size * 0.5 - floor.get_center() * scale_factor
	return Transform2D(Vector2.RIGHT * scale_factor, Vector2.DOWN * scale_factor, offset)


func _marker_position(marker: Node2D, projection: Transform2D) -> Vector2:
	var map_position := map_space.to_local(marker.global_position)
	return projection * map_position.clamp(layout.floor_rect.position, layout.floor_rect.end)

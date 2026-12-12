extends RefCounted

const TILE_SIZE := 32
const MAP_TILES := Vector2i(25, 25)
const MAP_SIZE := Vector2(MAP_TILES * TILE_SIZE)
const AISLE_WIDTH := 5
const THEME_LAYERS := [&"FreshZone", &"DailyZone", &"BakeryZone", &"ApplianceZone"]
const ZONE_LABELS := [&"Fresh", &"Daily", &"Bakery", &"Appliance"]


static func build(map: Node2D, base: MarketLayout, seed_value: int) -> MarketLayout:
	var draw := RandomNumberGenerator.new()
	draw.seed = hash([seed_value, "four_player_zone"])
	var source := base.zones[draw.randi_range(0, base.zones.size() - 1)]
	var fresh := base.zones[ShopItemData.Category.FRESH]
	var category := int(source.shelf_data.category)
	var layout := base.duplicate() as MarketLayout
	layout.floor_rect.size = MAP_SIZE
	var size_change := layout.floor_rect.size - base.floor_rect.size
	var checkout_shift := Vector2(size_change.x * 0.5, size_change.y)
	layout.spawn_rect.position += checkout_shift
	layout.spawn_rect = layout.spawn_rect.grow_individual(-48, 0, -48, 0)
	layout.entry_point = layout.spawn_rect.get_center()
	layout.checkout_rect.position += checkout_shift
	layout.entrance_rect.position += checkout_shift
	var aisle_width := float(AISLE_WIDTH * TILE_SIZE)
	var aisle_left := layout.floor_rect.get_center().x - aisle_width * 0.5
	layout.main_aisle_rect = Rect2(aisle_left, 0, aisle_width, layout.entrance_rect.position.y)
	layout.promo_rect = Rect2(aisle_left, TILE_SIZE, aisle_width, aisle_width)
	var zone := source.duplicate() as ZonePlan
	zone.rect = Rect2(0, 0, MAP_SIZE.x, layout.entrance_rect.position.y)
	zone.shelf_count = fresh.shelf_count
	zone.density = fresh.density
	zone.aisle = fresh.aisle
	zone.columns = 2
	zone.alignment = Vector2(0.5, 0.5)
	zone.row_offsets = PackedVector2Array()
	zone.fixed_shelf_overrides = {}
	# 主干道两侧各摆一列，排距使用生鲜区的设置。
	var columns := [aisle_left * 0.5, MAP_SIZE.x - aisle_left * 0.5]
	var rows := ceili(float(zone.shelf_count) / zone.columns)
	var shelf_height := zone.shelf_data.footprint().y
	var first_row := zone.rect.position.y + TILE_SIZE * 3
	var last_row := zone.rect.end.y - ShelfGenerator.ZONE_MARGIN - shelf_height * 0.5
	var row_step := minf(shelf_height + zone.aisle, (last_row - first_row) / maxi(1, rows - 1))
	for row in rows:
		var y := first_row + row_step * row
		for column in zone.columns:
			zone.fixed_shelf_overrides[row * zone.columns + column] = Transform2D(0.0, Vector2(columns[column], y))
	var reserved: Array[Rect2] = []
	for index in source.reserved_rects.size():
		var rect := source.reserved_rects[index]
		var inset := float(TILE_SIZE * 4)
		var x := lerpf(inset, MAP_SIZE.x - rect.size.x - inset, float(index) / maxi(1, source.reserved_rects.size() - 1))
		reserved.append(Rect2(Vector2(x, TILE_SIZE * 4), rect.size))
	reserved.append(layout.main_aisle_rect)
	zone.reserved_rects = reserved
	layout.zones = [zone]
	_rebuild_tiles(map, layout, source, category, checkout_shift)
	_reposition_fixtures(map, layout, source, category, checkout_shift)
	return layout


static func _rebuild_tiles(map: Node2D, layout: MarketLayout, source: ZonePlan, category: int, checkout_shift: Vector2) -> void:
	# 保持原版 32px 地块与五格宽主干道。
	var floor_layer := map.get_node("Floor") as TileMapLayer
	var theme := map.get_node(NodePath(THEME_LAYERS[category])) as TileMapLayer
	_fill_tiles(floor_layer, Rect2i(Vector2i.ZERO, MAP_TILES), theme)
	for layer_name in THEME_LAYERS:
		(map.get_node(NodePath(layer_name)) as TileMapLayer).clear()
	var wall := map.get_node("Wall") as TileMapLayer
	var original_bounds := wall.get_used_rect()
	var original_edge := original_bounds.end - Vector2i.ONE
	for cell in wall.get_used_cells():
		if (cell.x >= MAP_TILES.x and cell.x != original_edge.x) or (cell.y >= MAP_TILES.y and cell.y != original_edge.y):
			wall.erase_cell(cell)
	_move_tiles(wall, Vector2i(MAP_TILES.x - original_edge.x, 0), Rect2i(original_edge.x, original_bounds.position.y, 1, original_bounds.size.y))
	_move_tiles(wall, Vector2i(0, MAP_TILES.y - original_edge.y), Rect2i(original_bounds.position.x, original_edge.y, MAP_TILES.x + 2, 1))
	var aisle := layout.main_aisle_rect
	_fill_tiles(map.get_node("Aisles"), Rect2i(aisle.position / TILE_SIZE, aisle.size / TILE_SIZE))
	var promo := layout.promo_rect
	_fill_tiles(map.get_node("PromoPlaza"), Rect2i(promo.position / TILE_SIZE, promo.size / TILE_SIZE))
	for name in [&"EntranceAndCheckout", &"Door"]:
		(map.get_node(NodePath(name)) as TileMapLayer).position += checkout_shift
	var puddles := map.get_node("Puddles") as TileMapLayer
	if category == ShopItemData.Category.FRESH:
		for index in source.reserved_rects.size():
			var original := source.reserved_rects[index]
			var offset := layout.zones[0].reserved_rects[index].position - original.position
			_move_tiles(puddles, Vector2i(offset / TILE_SIZE), Rect2i(original.position / TILE_SIZE, original.size / TILE_SIZE))
	else:
		puddles.clear()


static func _fill_tiles(layer: TileMapLayer, rect: Rect2i, theme: TileMapLayer = null) -> void:
	var source_layer := theme if theme else layer
	# 区域图层的第一格是边角，地板要取区域中央的纹理。
	var sample := theme.get_used_rect().get_center() if theme else layer.get_used_cells()[0]
	var source := source_layer.get_cell_source_id(sample)
	var atlas := source_layer.get_cell_atlas_coords(sample)
	var alternative := source_layer.get_cell_alternative_tile(sample)
	layer.clear()
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			layer.set_cell(Vector2i(x, y), source, atlas, alternative)


static func _move_tiles(layer: TileMapLayer, offset: Vector2i, region := Rect2i()) -> void:
	var cells: Array[Array] = []
	for cell in layer.get_used_cells():
		if not region.has_area() or region.has_point(cell):
			cells.append([cell, layer.get_cell_source_id(cell), layer.get_cell_atlas_coords(cell), layer.get_cell_alternative_tile(cell)])
			layer.erase_cell(cell)
	for entry in cells:
		layer.set_cell(entry[0] + offset, entry[1], entry[2], entry[3])


static func _reposition_fixtures(map: Node2D, layout: MarketLayout, source: ZonePlan, category: int, checkout_shift: Vector2) -> void:
	var zone := layout.zones[0]
	for path in ["Fixtures", "CheckoutArrow", "SpawnPoints", "Labels/Checkout", "Labels/Entrance"]:
		var node = map.get_node(path)
		node.position += checkout_shift
	var checkout := map.get_node("CheckoutArea") as Area2D
	checkout.position = layout.checkout_rect.get_center()
	var checkout_shape := RectangleShape2D.new()
	checkout_shape.size = layout.checkout_rect.size
	(checkout.get_node("CollisionShape2D") as CollisionShape2D).shape = checkout_shape
	var promo := map.get_node("PromoDisplay") as Node2D
	promo.position = layout.promo_rect.get_center() - Vector2(1136, 592)
	for index in ZONE_LABELS.size():
		var label := map.get_node("Labels/" + String(ZONE_LABELS[index])) as Label
		label.visible = index == category
		label.position = zone.rect.position + Vector2(32, 24)
	for prop: Node2D in map.get_node("Decorations").get_children():
		if prop.name.begins_with("EntrancePlant"):
			prop.position += checkout_shift
		elif source.rect.has_point(prop.position):
			var offset := zone.rect.position - source.rect.position
			for index in source.reserved_rects.size():
				var original := source.reserved_rects[index]
				if original.grow(TILE_SIZE).has_point(prop.position):
					offset = zone.reserved_rects[index].position - original.position
					break
			prop.position += offset
			prop.position.x = clampf(prop.position.x, TILE_SIZE, zone.rect.end.x - TILE_SIZE)
		else:
			prop.free()

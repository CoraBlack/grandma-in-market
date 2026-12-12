extends SceneTree

const FourPlayerScene := preload("res://scenes/levels/market_four.tscn")
const Market := preload("res://scripts/levels/market_round.gd")
const BASE_LAYOUT := preload("res://resources/map/new_market_layout.tres")

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var themes := {}
	for round_seed in range(1, 25):
		var arena := FourPlayerScene.instantiate() as Market
		arena.random_seed = round_seed
		root.add_child(arena)
		var layout := arena.round_layout
		var category := layout.zones[0].shelf_data.category
		if not themes.has(category):
			themes[category] = true
			_check_layout(arena, category)
			if themes.size() == 1:
				_check_round(arena)
		arena.free()
		if themes.size() == 4:
			break
	_check(themes.size() == 4, "All four existing themes can be selected")
	print("market_four: %d failures" % failures)
	quit(1 if failures else 0)


func _check_layout(arena: Market, category: ShopItemData.Category) -> void:
	var map := arena.get_node("Map")
	var layout := arena.round_layout
	var floor := layout.floor_rect
	var fresh := BASE_LAYOUT.zones[ShopItemData.Category.FRESH]
	var zone := layout.zones[0]
	_check(zone.density == fresh.density and zone.aisle == fresh.aisle and zone.shelf_count == fresh.shelf_count,
		"Every theme uses the fresh zone's stock weight, aisle width and shelf count")
	_check(layout.zones.size() == 1 and floor.size == Vector2(800, 800),
		"The square four-player market is exactly 800 by 800")
	var aisle: TileMapLayer = map.get_node("Aisles")
	var bounds := aisle.get_used_rect()
	_check(bounds.size.x == 5 and aisle.get_used_cells().size() == bounds.size.x * bounds.size.y,
		"Only the five-tile-wide vertical aisle remains")
	var centerline := floor.get_center().x
	_check(is_equal_approx(aisle.position.x + (bounds.position.x + bounds.size.x * 0.5) * 32, centerline)
		and layout.main_aisle_rect.get_center().x == centerline,
		"The physical aisle and minimap aisle are centered")
	_check(layout.floor_rect.encloses(layout.checkout_rect) and layout.checkout_rect.position.y >= layout.main_aisle_rect.end.y,
		"The checkout sits at the bottom inside the compact map")
	_check(layout.checkout_rect.get_center().x == centerline and layout.promo_rect.get_center().x == centerline,
		"The promotion and checkout line up with the center aisle")
	var theme_layers := ["FreshZone", "DailyZone", "BakeryZone", "ApplianceZone"]
	var source := BASE_LAYOUT.zones[category]
	var original_map := (load("res://scenes/map/market_map.tscn") as PackedScene).instantiate()
	var original_theme := original_map.get_node(theme_layers[category]) as TileMapLayer
	var sample := original_theme.get_used_rect().get_center()
	var floor_layer := map.get_node("Floor") as TileMapLayer
	var floor_matches := true
	for cell in floor_layer.get_used_cells():
		if floor_layer.get_cell_source_id(cell) != original_theme.get_cell_source_id(sample) or (
				floor_layer.get_cell_atlas_coords(cell) != original_theme.get_cell_atlas_coords(sample)):
			floor_matches = false
			break
	var tiles := Vector2i(floor.size / 32.0)
	_check(floor_matches and floor_layer.get_used_cells().size() == tiles.x * tiles.y,
		"The whole floor uses the original zone's interior tile")
	var walls := map.get_node("Wall") as TileMapLayer
	var door := map.get_node("Door") as TileMapLayer
	var door_bounds := door.get_used_rect()
	_check(walls.get_used_rect() == Rect2i(Vector2i(-1, -1), tiles + Vector2i(2, 2))
		and door.position.y + door_bounds.position.y * 32 == floor.end.y
		and door.position.x + (door_bounds.position.x + door_bounds.size.x * 0.5) * 32 == centerline,
		"The rescaled walls and centered door meet the new floor boundaries")
	for y in tiles.y:
		_check(walls.get_cell_source_id(Vector2i(-1, y)) >= 0 and walls.get_cell_source_id(Vector2i(tiles.x, y)) >= 0,
			"Both side walls cover the full height of the square market")
	for layer_name in theme_layers:
		var layer: TileMapLayer = map.get_node(layer_name)
		_check(layer.get_used_cells().is_empty(), "No former zone overlay covers the themed floor")
	var expected_decorations: Array[StringName] = []
	for prop: Node2D in original_map.get_node("Decorations").get_children():
		if source.rect.has_point(prop.position) or prop.name.begins_with("EntrancePlant"):
			expected_decorations.append(prop.name)
	var decorations := map.get_node("Decorations")
	_check(decorations.get_child_count() == expected_decorations.size(), "Decorations from other zones are removed")
	for prop_name in expected_decorations:
		_check(decorations.has_node(NodePath(prop_name)), "Selected zone decorations and common entrance plants are retained")
	original_map.free()
	var generator := arena.spawner.shelf_generator
	_check(not generator.shelves.is_empty() and generator.goods_count() > 0, "The selected zone has stocked shelves")
	var left_count := 0
	var right_count := 0
	for shelf in generator.shelves:
		_check(shelf.data.category == category, "All shelves match the selected theme")
		var shelf_bounds := Rect2(shelf.position - shelf.data.footprint() * 0.5, shelf.data.footprint())
		_check(not shelf_bounds.intersects(layout.main_aisle_rect), "The central aisle is kept clear")
		if shelf.position.x < centerline:
			left_count += 1
		else:
			right_count += 1
	_check(left_count == 4 and right_count == 4, "Four shelves face each side of the aisle")
	for child in arena.items.get_children():
		if child is ShopItem:
			_check(child.data.category == category, "All initial products match the selected theme")
	_check(arena.shoppers.size() == 4 and arena.contestants.size() == 3, "Solo starts with one player and three NPCs")


func _check_round(arena: Market) -> void:
	for npc in arena.contestants:
		var scaled_attack := npc.attack_desire(arena.player, false)
		var scale := npc.attack_desire_scale
		npc.attack_desire_scale = 1.0
		var base_attack := npc.attack_desire(arena.player, false)
		npc.attack_desire_scale = scale
		_check(base_attack > 0.0 and is_equal_approx(scaled_attack, base_attack * 1.12),
			"Each four-player NPC is slightly more willing to attack with its own preference")
	var generator := arena.spawner.shelf_generator
	var original: Array[ShopItem] = []
	for slot in generator.slots:
		if not slot.is_free():
			original.append(slot.item)
	if not _check(not original.is_empty(), "There is shelf stock before the refresh"):
		return
	var removed_from_shelf: ShopItem = original.pop_back()
	removed_from_shelf.shelf_bound = false
	# 模拟中场前已被捡走并在此前的帧释放的商品。
	var purchased: ShopItem = original.pop_back()
	purchased.free()
	arena.remaining = 0.01
	arena._physics_process(0.02)
	_check(arena.phase == Market.Phase.SHOPPING and arena.remaining == 60.0, "Shopping begins with 60 seconds")
	arena._physics_process(29.99)
	_check(not original[0].is_queued_for_deletion(), "Shelf stock stays in place before 30 seconds")
	arena._physics_process(0.02)
	_check(not removed_from_shelf.is_queued_for_deletion(), "The refresh leaves goods already taken off the shelf alone")
	_check(generator.occupied_slots() == generator.total_goods, "The refresh stocks the shelves again after a purchase")
	for item in original:
		_check(item.is_queued_for_deletion(), "The refresh replaces previously stocked items")
	var new_item: ShopItem
	for slot in generator.slots:
		if not slot.is_free():
			new_item = slot.item
			break
	arena._physics_process(0.01)
	_check(is_instance_valid(new_item) and not new_item.is_queued_for_deletion(), "The shelf refresh only runs once")
	arena.remaining = 20.01
	arena._physics_process(0.02)
	var title: Sprite2D = arena.get_node("Map/PromoDisplay/EdgTitle")
	var egg_count := 0
	for child in arena.items.get_children():
		if child is ShopItem and child.data == Market.PROMO_EGG:
			egg_count += 1
			_check(child.global_position.y > title.global_position.y and absf(child.global_position.x - title.global_position.x) <= 32.0,
				"Promo eggs appear under the sign at the end of the aisle")
	_check(egg_count == 3 and arena.remaining > 19.9, "EDG eggs spawn and the event leaves the 60-second clock intact")


func _check(ok: bool, message: String) -> bool:
	if not ok:
		failures += 1
		push_error(message)
	return ok

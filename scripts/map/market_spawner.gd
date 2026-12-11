@tool
class_name MarketSpawner
extends Node2D
## 独立超市生成器：统一负责货架、货架商品、散落商品与无主购物车的生成及定时补刷。

const SpawnConfig := preload("res://scripts/map/market_spawn_config.gd")
const DEFAULT_CONFIG_PATH := "res://resources/map/default_market_spawn.tres"
const CART_SCENE := preload("res://scenes/items/market_cart.tscn")
const ITEM_SCENE := preload("res://scenes/items/shop_item.tscn")
const ITEM_GAP := 2.0

## 共享生成配置（默认指向 resources/map/default_market_spawn.tres）。
@export var config: MarketSpawnConfig:
	set(value):
		config = value
		_sync_editor_nodes()

## 是否启用货架与货架商品生成（单元测试需要空场时可设为 false）。
@export var enable_shelves := true
## 随机种子（0 表示每局随机）。
@export var random_seed := 0
## 可选：把生成的货架注册为该节点的寻路障碍（需包含 navigation_sources 数组）。
@export var navigation_owner: Node

@export_group("内部节点")
@export var shelves_parent: Node2D
@export var shelf_preview: ShelfLayoutPreview
@export var shelf_generator: ShelfGenerator
@export var items_parent: Node2D
@export var carts_parent: Node2D

var item_cell: Rect2
var _cart_spawn_elapsed := 0.0
var _config_isolated := false


func _ready() -> void:
	if Engine.is_editor_hint():
		_sync_editor_nodes()
		return
	editable_config()
	_measure_item_cell()
	_sync_editor_nodes()


func editable_config() -> MarketSpawnConfig:
	var cfg := _active_config()
	if cfg and not _config_isolated:
		cfg = cfg.duplicate()
		config = cfg
		_config_isolated = true
	return cfg


func _measure_item_cell() -> void:
	if item_cell.has_area():
		return
	var sample: ShopItem = ITEM_SCENE.instantiate()
	var collider := sample.collision_shape
	if collider and collider.shape:
		var footprint := collider.global_transform * collider.shape.get_rect()
		footprint.position -= sample.position
		item_cell = footprint.grow(ITEM_GAP * 0.5)
	sample.free()


func _active_config() -> MarketSpawnConfig:
	if config == null and ResourceLoader.exists(DEFAULT_CONFIG_PATH):
		config = load(DEFAULT_CONFIG_PATH) as MarketSpawnConfig
	return config


func _sync_editor_nodes() -> void:
	if not is_node_ready():
		return
	var cfg := _active_config()
	var layout_res := cfg.effective_layout() if cfg else null
	if shelf_preview:
		shelf_preview.layout = layout_res
	if shelf_generator:
		shelf_generator.generate_on_ready = false
		shelf_generator.layout = layout_res
		shelf_generator.random_seed = random_seed
		if cfg:
			shelf_generator.catalog_path = cfg.shelf_catalog_path
			shelf_generator.total_goods = cfg.shelf_total_goods
			shelf_generator.randomize_layout = cfg.randomize_shelf_layout
			shelf_generator.draw_placeholders = cfg.draw_shelf_placeholders
		if shelves_parent:
			shelf_generator.shelves_parent = shelves_parent
		if items_parent:
			shelf_generator.items_parent = items_parent
		if navigation_owner:
			shelf_generator.navigation_owner = navigation_owner


func configure(seed_value: int, nav_owner: Node = null) -> void:
	random_seed = seed_value
	if nav_owner != null:
		navigation_owner = nav_owner
	_sync_editor_nodes()


func generate_shelves(seed_value: int, rng: RandomNumberGenerator, stock_goods := true) -> Dictionary:
	random_seed = seed_value
	_sync_editor_nodes()
	if not enable_shelves or not shelf_generator:
		return {"shelves": 0, "goods": 0}
	var gen_seed := seed_value
	if gen_seed == 0 and rng:
		gen_seed = int(rng.randi())
		if gen_seed == 0:
			gen_seed = 1
	var result := shelf_generator.generate(gen_seed, stock_goods)
	if navigation_owner and shelves_parent:
		var sources: Variant = navigation_owner.get("navigation_sources")
		if sources is Array and not sources.has(shelves_parent):
			sources.append(shelves_parent)
	return result


func populate_goods(amount: int) -> int:
	var cfg := editable_config()
	if cfg:
		cfg.shelf_total_goods = maxi(0, amount)
	if not enable_shelves or not shelf_generator:
		return 0
	return shelf_generator.populate_goods(amount)


func zone_summaries() -> Array[Dictionary]:
	if not enable_shelves or not shelf_generator:
		return []
	var summaries: Array[Dictionary] = []
	for entry in shelf_generator.zone_summaries():
		var copy := entry.duplicate()
		copy["rect"] = global_transform * (entry["rect"] as Rect2)
		summaries.append(copy)
	return summaries


func spawn_area(floor_rect: Rect2) -> Rect2:
	return floor_rect.grow(-4)


func scatter_grid_limits(floor_rect: Rect2) -> Vector2i:
	_measure_item_cell()
	if not item_cell.has_area():
		return Vector2i.ZERO
	return Vector2i((spawn_area(floor_rect).size / item_cell.size).floor())


func _scatter_jitter(cell_size: Vector2) -> Vector2:
	return (cell_size * 0.25).min((cell_size - item_cell.size) * 0.5)


func free_scatter_cells(floor_rect: Rect2, obstacle_bounds: Array[Rect2], grid: Vector2i, stop_after := -1) -> Array[Vector2]:
	var cells: Array[Vector2] = []
	if grid.x == 0 or grid.y == 0:
		return cells
	_measure_item_cell()
	var area := spawn_area(floor_rect)
	var cell_size := area.size / Vector2(grid)
	var half_extent := item_cell.size * 0.5 + _scatter_jitter(cell_size)
	for row in grid.y:
		for column in grid.x:
			var center := area.position + (Vector2(column, row) + Vector2(0.5, 0.5)) * cell_size
			var envelope := Rect2(center - half_extent, half_extent * 2.0)
			if obstacle_bounds.any(envelope.intersects):
				continue
			cells.append(center)
			if cells.size() == stop_after:
				return cells
	return cells


func setup_error(floor_rect: Rect2, obstacle_bounds: Array[Rect2]) -> String:
	_measure_item_cell()
	if not item_cell.has_area():
		return "请为商品场景设置有效的碰撞形状"
	var cfg := _active_config()
	if not cfg:
		return "请为 MarketSpawner 配置有效的 MarketSpawnConfig"
	var count := cfg.scatter_product_count
	var limits := scatter_grid_limits(floor_rect)
	var capacity := limits.x * limits.y
	if not obstacle_bounds.is_empty() and count != 0:
		capacity = free_scatter_cells(floor_rect, obstacle_bounds, limits, count).size()
	if count < 0 or count > capacity:
		return "此场地可放置 0～%d 件商品，请调整数量或场地尺寸" % capacity
	if count > 0 and (cfg.scatter_products.is_empty() or cfg.scatter_products.has(null)):
		return "请配置有效的商品列表"
	return ""


func scatter_products(rng: RandomNumberGenerator, cart: MarketCharacter.Interaction, floor_rect: Rect2, obstacle_bounds: Array[Rect2]) -> void:
	var cfg := _active_config()
	if not cfg or cfg.scatter_product_count <= 0 or not cart:
		return
	var count := cfg.scatter_product_count
	var area := spawn_area(floor_rect)
	var limits := scatter_grid_limits(floor_rect)
	var candidates := mini(count * 3, limits.x * limits.y)
	var min_columns := ceili(float(candidates) / limits.y)
	var columns := clampi(roundi(sqrt(candidates * area.size.aspect())), min_columns, mini(candidates, limits.x))
	var rows := ceili(float(candidates) / columns)
	var grid := Vector2i(columns, rows)
	var cells := free_scatter_cells(floor_rect, obstacle_bounds, grid)
	if cells.size() < count:
		grid = limits
		cells = free_scatter_cells(floor_rect, obstacle_bounds, grid)
	var jitter_limit := _scatter_jitter(area.size / Vector2(grid))
	for index in count:
		var selected := rng.randi_range(index, cells.size() - 1)
		var cell := cells[selected]
		cells[selected] = cells[index]
		var jitter := Vector2(rng.randf_range(-jitter_limit.x, jitter_limit.x), rng.randf_range(-jitter_limit.y, jitter_limit.y))
		var product := cfg.scatter_products[rng.randi_range(0, cfg.scatter_products.size() - 1)]
		cart.spawn_item(product, to_global(cell + jitter - item_cell.get_center()))


func total_cart_count() -> int:
	if not carts_parent:
		return 0
	var count := 0
	for child in carts_parent.get_children():
		if child is MarketCart and not child.is_queued_for_deletion():
			count += 1
	return count


func free_cart_count() -> int:
	if not carts_parent:
		return 0
	var count := 0
	for child in carts_parent.get_children():
		var sub_cart := child as MarketCart
		if sub_cart and not sub_cart.is_queued_for_deletion() and not sub_cart.is_attached():
			count += 1
	return count


func _can_spawn_more_carts() -> bool:
	var cfg := _active_config()
	if not cfg or not carts_parent:
		return false
	var scene := cfg.cart_scene if cfg.cart_scene else CART_SCENE
	if not scene or cfg.max_total_carts <= 0 or cfg.max_free_carts <= 0:
		return false
	return total_cart_count() < cfg.max_total_carts and free_cart_count() < cfg.max_free_carts


func _cart_spawn_point_is_safe(local_point: Vector2, obstacle_bounds: Array[Rect2], shoppers: Array[MarketCharacter]) -> bool:
	var clearance := Rect2(local_point - Vector2(20, 20), Vector2(40, 40))
	if obstacle_bounds.any(clearance.intersects):
		return false
	var cfg := _active_config()
	var safe_radius := cfg.cart_spawn_safe_radius if cfg else 100.0
	var world_point := to_global(local_point)
	var min_sq := safe_radius * safe_radius
	for shopper in shoppers:
		if is_instance_valid(shopper) and shopper.global_position.distance_squared_to(world_point) < min_sq:
			return false
	if carts_parent:
		for child in carts_parent.get_children():
			var sub_cart := child as MarketCart
			if sub_cart and not sub_cart.is_queued_for_deletion() and sub_cart.global_position.distance_squared_to(world_point) < min_sq:
				return false
	return true


func find_cart_spawn_point(rng: RandomNumberGenerator, floor_rect: Rect2, obstacle_bounds: Array[Rect2], shoppers: Array[MarketCharacter]) -> Vector2:
	var area := spawn_area(floor_rect).grow(-24.0)
	if not area.has_area():
		return Vector2.INF
	for _attempt in 24:
		var candidate := Vector2(
			rng.randf_range(area.position.x, area.end.x),
			rng.randf_range(area.position.y, area.end.y)
		)
		if _cart_spawn_point_is_safe(candidate, obstacle_bounds, shoppers):
			return to_global(candidate)
	return Vector2.INF


func spawn_free_cart(world_position: Vector2) -> MarketCart:
	var cfg := _active_config()
	var scene := cfg.cart_scene if cfg and cfg.cart_scene else CART_SCENE
	if not scene or not carts_parent:
		return null
	var sub_cart: MarketCart = scene.instantiate()
	sub_cart.position = carts_parent.to_local(world_position)
	carts_parent.add_child(sub_cart)
	return sub_cart


func scatter_free_carts(rng: RandomNumberGenerator, floor_rect: Rect2, obstacle_bounds: Array[Rect2], shoppers: Array[MarketCharacter]) -> void:
	_cart_spawn_elapsed = 0.0
	var cfg := _active_config()
	if not cfg or not _can_spawn_more_carts() or cfg.initial_free_carts <= 0:
		return
	var target_count := mini(cfg.initial_free_carts, mini(cfg.max_total_carts, cfg.max_free_carts))
	for _index in target_count:
		if not _can_spawn_more_carts():
			break
		var point := find_cart_spawn_point(rng, floor_rect, obstacle_bounds, shoppers)
		if point.is_finite():
			spawn_free_cart(point)


func step_cart_spawner(delta: float, rng: RandomNumberGenerator, floor_rect: Rect2, obstacle_bounds: Array[Rect2], shoppers: Array[MarketCharacter]) -> void:
	var cfg := _active_config()
	if not cfg or not _can_spawn_more_carts():
		_cart_spawn_elapsed = 0.0
		return
	_cart_spawn_elapsed += delta
	if _cart_spawn_elapsed < cfg.cart_spawn_interval:
		return
	_cart_spawn_elapsed = 0.0
	var point := find_cart_spawn_point(rng, floor_rect, obstacle_bounds, shoppers)
	if point.is_finite():
		spawn_free_cart(point)


func freeze_round_entities() -> void:
	if items_parent:
		for item: ShopItem in items_parent.get_children():
			item.freeze = true
			item.set_physics_process(false)
	if carts_parent:
		for child in carts_parent.get_children():
			var sub_cart := child as MarketCart
			if sub_cart:
				sub_cart.freeze = true
				sub_cart.linear_velocity = Vector2.ZERO

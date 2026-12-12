@tool
class_name ShelfGenerator
extends Node2D
## 按 MarketLayout 生成四个板块的货架，并把商品摆到货架前方的过道上。
## 开局调用 generate()，随机事件"中场补货"调用 restock()。

const Interaction := preload("res://scripts/characters/shop_interaction/shop_interaction.gd")
const ShelfScene := preload("res://scenes/shelves/shelf.tscn")
const Catalog := preload("res://scripts/items/item_catalog.gd")
const DEFAULT_LAYOUT := preload("res://resources/map/default_market_layout.tres")

## 板块占地内缩这么多像素后再摆货架，避免货架贴墙。
const ZONE_MARGIN := 64.0
## 商品落地时与地板边界保持的间距。
const FLOOR_MARGIN := 16.0
## 单个板块最多生成多少排货架，避免配置写错时刷爆场景。
const MAX_SHELVES_PER_ZONE := 24


## 一个货架槽位的生成状态。商品被捡走或销毁后，槽位重新变为空闲。
class Slot:
	var shelf: Shelf
	var index := 0
	var item: ShopItem
	var data: ShopItemData

	func is_free() -> bool:
		return not is_instance_valid(item) or item.is_queued_for_deletion()


@export_group("布局与随机")
## 货架布局资源。留空时使用 resources/map/default_market_layout.tres。
@export var layout: MarketLayout
## 商品配表路径。策划更新 items.csv 后不用改代码。
@export var catalog_path := Catalog.DEFAULT_CSV
## 全局商品总数参数（两格家电算 1 件）。0 表示空场；超过货架容量时按容量生成。
## 各区实际分到多少件由 ZonePlan.density 的权重决定（密度因子只分权总数，不控制单架填充）。
@export_range(0, 999, 1, "or_greater") var total_goods := 60
## 0 表示随机开局；填非 0 可以复现同一次生成。
@export var random_seed := 0
## 是否按种子随机各板块的货架排数与阵型；关闭后按 ZonePlan 固定配置生成。
@export var randomize_layout := true
## 进入场景时是否立刻生成。测试和需要手动接线的场景可以关掉。
@export var generate_on_ready := true

@export_group("场景节点")
## 生成的货架挂到这个节点下。留空时挂在生成器自己身上。
@export var shelves_parent: Node2D
## 生成的商品挂到这个节点下，通常就是角色购物车的 items_parent。
@export var items_parent: Node2D
## 货架场景。留空时使用 scenes/shelves/shelf.tscn。
@export var shelf_scene: PackedScene
## 可选：把货架注册进这个节点的寻路障碍（该节点需要有 navigation_sources 数组）。
## 演示场景指向竞技场根节点，NPC 就会绕开货架走。
@export var navigation_owner: Node
## 是否画货架自带的占位色块。地图已经用美术画了货架时关掉，避免灰色块盖住美术。
@export var draw_placeholders := true

## 本局生成的全部货架。
var shelves: Array[Shelf] = []
## 本局生成的全部槽位，按货架顺序排开。
var slots: Array[Slot] = []
## 本局使用的随机数发生器。同一个种子会得到同一局货架和货物。
var rng := RandomNumberGenerator.new()

var _plan: MarketLayout
var _zones := {}
var _shelf_slots := {}
var _pools := {}
var _spawned_items: Array[ShopItem] = []
## 每排货架开局分配到的商品件数，补货时按这个配额补齐。
var _shelf_targets := {}
var _warned := {}


func _ready() -> void:
	if generate_on_ready and not Engine.is_editor_hint():
		generate()
		_register_navigation()


## 把货架根节点加进竞技场的寻路障碍，让 NPC 绕开货架。
func _register_navigation() -> void:
	if not navigation_owner or not shelves_parent:
		return
	var sources: Variant = navigation_owner.get("navigation_sources")
	if sources is Array and not sources.has(shelves_parent):
		sources.append(shelves_parent)


## 当前仍在场上、由本生成器刷出的商品数量。
func goods_count() -> int:
	var total := 0
	for item in _spawned_items:
		if is_instance_valid(item) and not item.is_queued_for_deletion():
			total += 1
	return total


## 清空并重新生成全部货架与货物。返回 {"shelves": 排数, "goods": 件数}。
func generate(seed_value := 0, stock_goods := true) -> Dictionary:
	clear()
	_plan = layout if layout else DEFAULT_LAYOUT as MarketLayout
	if not _plan:
		push_warning("ShelfGenerator 缺少布局资源，无法生成货架")
		return {"shelves": 0, "goods": 0}
	_seed_rng(seed_value)
	_pools = _build_pools() if stock_goods else {}
	for zone in _plan.zones:
		if zone and zone.shelf_data:
			_spawn_zone(zone)
	var goods := _stock_shelves() if stock_goods else 0
	return {"shelves": shelves.size(), "goods": goods}


## 移除本生成器创建的全部货架和货物。角色手里和其他系统生成的商品不受影响。
func clear() -> void:
	for item in _spawned_items:
		if is_instance_valid(item):
			if item.get_parent():
				item.get_parent().remove_child(item)
			item.queue_free()
	for shelf in shelves:
		if is_instance_valid(shelf):
			if shelf.get_parent():
				shelf.get_parent().remove_child(shelf)
			shelf.queue_free()
	_spawned_items.clear()
	shelves.clear()
	slots.clear()
	_zones.clear()
	_shelf_slots.clear()
	_shelf_targets.clear()


## 本局生成的全部货架与槽位概览；供 AI 认知四区位置与商品平均节省价值，不暴露单件隐藏货位。
func zone_summaries() -> Array[Dictionary]:
	var summaries: Array[Dictionary] = []
	var plan := _plan if _plan else (layout if layout else DEFAULT_LAYOUT as MarketLayout)
	if not plan:
		return summaries
	var pools := _pools if not _pools.is_empty() else _build_pools()
	for zone in plan.zones:
		if not zone or zone.density <= 0.0:
			continue
		var pool: Array = zone.item_pool if zone.uses_custom_pool() else (pools.get(zone.shelf_data.category, []) if zone.shelf_data else [])
		var total_w := 0.0
		var weighted_cents := 0.0
		for item: ShopItemData in pool:
			var w := _price_weight(item)
			total_w += w
			weighted_cents += float(item.savings_cents()) * w
		var avg_cents := weighted_cents / total_w if total_w > 0.0 else 0.0
		var cat := zone.shelf_data.category if zone.shelf_data else ShopItemData.Category.FRESH
		summaries.append({
			"rect": zone.rect,
			"category": cat,
			"label": Catalog.label_of(cat),
			"avg_savings_cents": avg_cents,
			"density": zone.density,
		})
	return summaries


## 货架上已被商品占用的格子数（一格一件货）。调试和测试用。
func occupied_slots() -> int:
	var total := 0
	for slot in slots:
		if not slot.is_free():
			total += 1
	return total


## 中场补货：把每排货架补回开局记录下来的件数配额，场上已有商品不动。返回新生成件数。
func restock() -> int:
	if not _plan or _shelf_targets.is_empty():
		return 0
	var spawned := 0
	for shelf in shelves:
		if not is_instance_valid(shelf):
			continue
		var zone: ZonePlan = _zones.get(shelf)
		if not zone:
			continue
		var target: int = _shelf_targets.get(shelf, 0)
		if target <= 0:
			continue
		var pool := _pool_for(zone)
		if pool.is_empty():
			continue
		var shelf_slots: Array[Slot] = _shelf_slots.get(shelf, [])
		if shelf_slots.is_empty():
			continue
		var live := _shelf_live_count(shelf)
		while live < target:
			var free := _free_indices(shelf_slots)
			if free.is_empty():
				break
			_shuffle(free)
			var item := _pick_item(pool)
			if not item:
				break
			# 货架上一格只放一件货（两格家电在货架上也只占一格，购物车里仍然占两格）。
			var picked := _pick_slots(free, 1)
			if not item or picked.is_empty() or not _place(shelf, picked, item, zone):
				break
			live += 1
			spawned += 1
	return spawned


## 一排货架上还活着的商品件数。两格商品占两个槽位，只算一件。
func _shelf_live_count(shelf: Shelf) -> int:
	var shelf_slots: Array[Slot] = _shelf_slots.get(shelf, [])
	var counted := {}
	for slot in shelf_slots:
		if not slot.is_free():
			counted[slot.item] = true
	return counted.size()


func _free_indices(shelf_slots: Array[Slot]) -> Array[int]:
	var free: Array[int] = []
	for index in shelf_slots.size():
		if shelf_slots[index].is_free():
			free.append(index)
	return free


func _seed_rng(seed_value: int) -> void:
	var value := seed_value if seed_value != 0 else random_seed
	if value == 0:
		rng.randomize()
	else:
		rng.seed = value


func _build_pools() -> Dictionary:
	var pools := {}
	for item in Catalog.load_items(catalog_path):
		var pool: Array = pools.get(item.category, [])
		pool.append(item)
		pools[item.category] = pool
	return pools


func _pool_for(zone: ZonePlan) -> Array:
	if zone.uses_custom_pool():
		return zone.item_pool
	if not zone.shelf_data:
		return []
	return _pools.get(zone.shelf_data.category, [])


func _single_slot_item(pool: Array) -> ShopItemData:
	for candidate: ShopItemData in pool:
		if candidate.slots <= 1:
			return candidate
	return null


## 按价格反比抽一件货：越贵越稀有，家电区不会一整排都是电视机。
func _pick_item(pool: Array) -> ShopItemData:
	if pool.is_empty():
		return null
	var total := 0.0
	for candidate: ShopItemData in pool:
		total += _price_weight(candidate)
	if total <= 0.0:
		return pool[rng.randi_range(0, pool.size() - 1)]
	var roll := rng.randf() * total
	for candidate: ShopItemData in pool:
		roll -= _price_weight(candidate)
		if roll <= 0.0:
			return candidate
	return pool[pool.size() - 1]


## 价格越高权重越低。指数 0.6 让高价货明显更少，但不会完全消失。
static func _price_weight(item: ShopItemData) -> float:
	return 1.0 / pow(maxf(item.price, 1.0), 0.6)


func _spawn_zone(zone: ZonePlan) -> void:
	var result := _zone_placements(zone, _plan, rng if randomize_layout else null)
	var placements: Array[Transform2D] = result.placements
	var requested: int = result.requested
	if requested > 0 and placements.size() < requested:
		_warn("板块 %s 有货架放不下：超出占地区域或被预留区挡住" % Catalog.label_of(zone.shelf_data.category))
	for placement in placements:
		_add_shelf(zone, placement)


## 计算一个板块里每排货架的摆放位置与朝向。运行时生成和编辑器预览共用这段计算。
## rng 为 null 时按 ZonePlan 固定配置生成；传入 rng 时在合法阵型与排数区间内随机抽选。
static func placements_for(zone: ZonePlan, plan: MarketLayout, rng: RandomNumberGenerator = null) -> Array[Transform2D]:
	return _zone_placements(zone, plan, rng).placements


static func _zone_placements(zone: ZonePlan, plan: MarketLayout, rng: RandomNumberGenerator = null) -> Dictionary:
	var empty: Array[Transform2D] = []
	if not zone or not zone.shelf_data or not plan:
		return {"placements": empty, "requested": 0}
	var area := zone.rect.grow(-ZONE_MARGIN)
	if area.size.x <= 0.0 or area.size.y <= 0.0:
		var fallback_count := mini(zone.shelf_count, MAX_SHELVES_PER_ZONE)
		return {"placements": empty, "requested": fallback_count}
	if rng:
		return _random_placements(zone, plan, area, rng)
	var count := mini(zone.shelf_count, MAX_SHELVES_PER_ZONE)
	return {"placements": _fixed_placements(zone, plan, area, count), "requested": count}


static func _reserved_areas(zone: ZonePlan, plan: MarketLayout) -> Array[Rect2]:
	var areas: Array[Rect2] = []
	if zone:
		for reserved in zone.reserved_rects:
			if reserved.has_area():
				areas.append(reserved)
	if plan:
		for rect in [plan.entrance_rect, plan.checkout_rect, plan.promo_rect]:
			if rect.has_area():
				areas.append(rect)
	return areas


static func _fixed_placements(zone: ZonePlan, plan: MarketLayout, area: Rect2, count: int) -> Array[Transform2D]:
	var placements: Array[Transform2D] = []
	if count <= 0:
		return placements
	var footprint := zone.shelf_data.footprint()
	var default_angle := deg_to_rad(float(posmod(zone.facing, 360)))
	var size := Vector2(footprint.y, footprint.x) if posmod(zone.facing, 180) == 90 else footprint
	var columns := clampi(zone.columns, 1, count)
	var rows := ceili(float(count) / float(columns))
	var gap_x := zone.spacing() if columns > 1 else 0.0
	var gap_y := zone.spacing() if rows > 1 else 0.0
	if columns > 1 and size.x * float(columns) + gap_x * float(columns - 1) > area.size.x:
		gap_x = maxf(0.0, (area.size.x - size.x * float(columns)) / float(columns - 1))
	if rows > 1 and size.y * float(rows) + gap_y * float(rows - 1) > area.size.y:
		gap_y = maxf(0.0, (area.size.y - size.y * float(rows)) / float(rows - 1))
	var reserved_areas := _reserved_areas(zone, plan)
	var used := Vector2(
		size.x * float(columns) + gap_x * float(columns - 1),
		size.y * float(rows) + gap_y * float(rows - 1))
	var origin := area.position + (area.size - used) * zone.alignment.clamp(Vector2.ZERO, Vector2.ONE)
	var placed_rects: Array[Rect2] = []
	for index in count:
		var row := floori(float(index) / float(columns))
		var column := index % columns
		var center := origin + Vector2(
			float(column) * (size.x + gap_x) + size.x * 0.5,
			float(row) * (size.y + gap_y) + size.y * 0.5)
		if row < zone.row_offsets.size():
			center += zone.row_offsets[row]
		var placement: Transform2D = zone.fixed_shelf_overrides.get(index, Transform2D(default_angle, center))
		var sideways := absf(placement.x.y) > 0.5
		var shelf_size := Vector2(footprint.y, footprint.x) if sideways else footprint
		center = _resolve_center(placement.origin, shelf_size, area, reserved_areas, placed_rects, sideways)
		if is_nan(center.x):
			continue
		placed_rects.append(Rect2(center - shelf_size * 0.5, shelf_size))
		placements.append(Transform2D(placement.get_rotation(), center))
	return placements


static func _random_placements(
		zone: ZonePlan,
		plan: MarketLayout,
		area: Rect2,
		rng: RandomNumberGenerator) -> Dictionary:
	var count_bounds := zone.shelf_count_range(MAX_SHELVES_PER_ZONE)
	var target_count := rng.randi_range(count_bounds.x, count_bounds.y)
	if target_count <= 0:
		var empty: Array[Transform2D] = []
		return {"placements": empty, "requested": 0}
	var footprint := zone.shelf_data.footprint()
	var reserved_areas := _reserved_areas(zone, plan)
	var min_aisle := maxf(ZonePlan.SAFE_AISLE, ZonePlan.MIN_AISLE)
	for try_count in range(target_count, 0, -1):
		var templates := _formation_templates(try_count, area, footprint, min_aisle)
		_shuffle_array(templates, rng)
		for template in templates:
			var fitted := _try_fit_template(
				try_count, area, footprint, zone.spacing(), min_aisle, reserved_areas, template, rng)
			if fitted.size() == try_count:
				return {"placements": fitted, "requested": target_count}
	return {"placements": _fixed_placements(zone, plan, area, target_count), "requested": target_count}


static func _formation_templates(
		count: int,
		area: Rect2,
		footprint: Vector2,
		min_aisle: float) -> Array[Dictionary]:
	var templates: Array[Dictionary] = []
	# 3/4 俯视角货架美术均为正面朝下（+Y），固定横向正放，不旋转 90°/180°/270°。
	var facing := 0
	var sideways := false
	var size := footprint
	if size.x > area.size.x or size.y > area.size.y:
		return templates
	var primary_limit := mini(4, count)
	for primary in range(1, primary_limit + 1):
		var columns := ceili(float(count) / float(primary))
		var rows := primary
		var min_w := size.x * float(columns) + min_aisle * float(maxi(0, columns - 1))
		var min_h := size.y * float(rows) + min_aisle * float(maxi(0, rows - 1))
		if min_w > area.size.x or min_h > area.size.y:
			continue
		templates.append({
			"facing": facing,
			"sideways": sideways,
			"columns": columns,
			"rows": rows,
			"stagger": 0.0,
		})
		var can_stagger := rows > 1 and area.size.x - min_w >= size.x * 0.25
		if can_stagger:
			templates.append({
				"facing": facing,
				"sideways": sideways,
				"columns": columns,
				"rows": rows,
				"stagger": 0.35,
			})
	return templates


static func _try_fit_template(
		count: int,
		area: Rect2,
		footprint: Vector2,
		preferred_aisle: float,
		min_aisle: float,
		reserved_areas: Array[Rect2],
		template: Dictionary,
		rng: RandomNumberGenerator) -> Array[Transform2D]:
	var facing: int = template.facing
	var sideways: bool = template.sideways
	var columns: int = template.columns
	var rows: int = template.rows
	var stagger_factor: float = template.stagger
	var size := Vector2(footprint.y, footprint.x) if sideways else footprint
	var max_gap_x := ((area.size.x - size.x * float(columns)) / float(columns - 1)) if columns > 1 else 0.0
	var max_gap_y := ((area.size.y - size.y * float(rows)) / float(rows - 1)) if rows > 1 else 0.0
	var cap_gap := maxf(preferred_aisle * 1.45, min_aisle * 2.2)
	var upper_gap_x := minf(max_gap_x, cap_gap) if columns > 1 else 0.0
	var upper_gap_y := minf(max_gap_y, cap_gap) if rows > 1 else 0.0
	var lower_gap_x := min_aisle if columns > 1 else 0.0
	var lower_gap_y := min_aisle if rows > 1 else 0.0
	var stagger_sign := -1.0 if rng.randi_range(0, 1) == 0 else 1.0
	var samples: Array[Dictionary] = []
	for _i in 10:
		samples.append({
			"gap_x": rng.randf_range(lower_gap_x, maxf(lower_gap_x, upper_gap_x)),
			"gap_y": rng.randf_range(lower_gap_y, maxf(lower_gap_y, upper_gap_y)),
			"align": Vector2(rng.randf(), rng.randf()),
			"sign": stagger_sign,
		})
	samples.append({
		"gap_x": clampf(preferred_aisle, lower_gap_x, maxf(lower_gap_x, upper_gap_x)) if columns > 1 else 0.0,
		"gap_y": clampf(preferred_aisle, lower_gap_y, maxf(lower_gap_y, upper_gap_y)) if rows > 1 else 0.0,
		"align": Vector2(0.5, 0.5),
		"sign": stagger_sign,
	})
	samples.append({
		"gap_x": lower_gap_x,
		"gap_y": lower_gap_y,
		"align": Vector2(0.5, 0.5),
		"sign": -stagger_sign,
	})
	for sample in samples:
		var placed := _build_candidate_grid(
			count, area, size, facing, sideways, columns, rows,
			sample.gap_x, sample.gap_y, stagger_factor * float(sample.sign),
			sample.align, reserved_areas, min_aisle)
		if placed.size() == count:
			return placed
	var empty: Array[Transform2D] = []
	return empty


static func _build_candidate_grid(
		count: int,
		area: Rect2,
		size: Vector2,
		facing: int,
		sideways: bool,
		columns: int,
		rows: int,
		gap_x: float,
		gap_y: float,
		stagger_ratio: float,
		align_ratio: Vector2,
		reserved_areas: Array[Rect2],
		min_aisle: float) -> Array[Transform2D]:
	var base_used := Vector2(
		size.x * float(columns) + gap_x * float(maxi(0, columns - 1)),
		size.y * float(rows) + gap_y * float(maxi(0, rows - 1)))
	var max_stagger_x := maxf(0.0, area.size.x - base_used.x) if not sideways and rows > 1 else 0.0
	var max_stagger_y := maxf(0.0, area.size.y - base_used.y) if sideways and columns > 1 else 0.0
	var stagger_x := clampf(size.x * stagger_ratio, -max_stagger_x, max_stagger_x) if not sideways and rows > 1 else 0.0
	var stagger_y := clampf(size.y * stagger_ratio, -max_stagger_y, max_stagger_y) if sideways and columns > 1 else 0.0
	var total_used := base_used + Vector2(absf(stagger_x), absf(stagger_y))
	if total_used.x > area.size.x + 0.1 or total_used.y > area.size.y + 0.1:
		var empty: Array[Transform2D] = []
		return empty
	var slack := (area.size - total_used).max(Vector2.ZERO)
	var origin := area.position + slack * align_ratio + Vector2(absf(stagger_x), absf(stagger_y)) * 0.5
	var placements: Array[Transform2D] = []
	var placed_rects: Array[Rect2] = []
	var bounds := area.grow(0.5)
	for index in count:
		var row := (index % rows) if sideways else floori(float(index) / float(columns))
		var column := floori(float(index) / float(rows)) if sideways else (index % columns)
		var extra_center := Vector2.ZERO
		if not sideways and row == rows - 1:
			var row_items := count - row * columns
			if row_items < columns:
				extra_center.x = float(columns - row_items) * (size.x + gap_x) * 0.5
		elif sideways and column == columns - 1:
			var col_items := count - column * rows
			if col_items < rows:
				extra_center.y = float(rows - col_items) * (size.y + gap_y) * 0.5
		var shift_x := (0.5 if row % 2 == 1 else -0.5) * stagger_x
		var shift_y := (0.5 if column % 2 == 1 else -0.5) * stagger_y
		var center := origin + extra_center + Vector2(
			float(column) * (size.x + gap_x) + size.x * 0.5 + shift_x,
			float(row) * (size.y + gap_y) + size.y * 0.5 + shift_y)
		var rect := Rect2(center - size * 0.5, size)
		if not bounds.encloses(rect) or _blocked(rect, reserved_areas, placed_rects, min_aisle):
			var nudged := _resolve_center(center, size, area, reserved_areas, placed_rects, sideways, min_aisle)
			if is_nan(nudged.x):
				var empty: Array[Transform2D] = []
				return empty
			center = nudged
			rect = Rect2(center - size * 0.5, size)
		placed_rects.append(rect)
		placements.append(Transform2D(deg_to_rad(float(posmod(facing, 360))), center))
	return placements


static func _shuffle_array(values: Array, rng: RandomNumberGenerator) -> void:
	for index in range(values.size() - 1, 0, -1):
		var other := rng.randi_range(0, index)
		var swap: Variant = values[index]
		values[index] = values[other]
		values[other] = swap


static func _blocked(
		rect: Rect2,
		reserved_areas: Array[Rect2],
		placed_rects: Array[Rect2] = [],
		min_aisle := ZonePlan.MIN_AISLE) -> bool:
	for reserved in reserved_areas:
		if rect.intersects(reserved.grow(FLOOR_MARGIN * 0.5)):
			return true
	for placed in placed_rects:
		if rect.intersects(placed.grow(min_aisle)):
			return true
	return false


## 若默认中心压到预留区（如积水）或已摆货架，沿通道方向寻找最近的可放置中心。
static func _resolve_center(
		center: Vector2,
		size: Vector2,
		area: Rect2,
		reserved_areas: Array[Rect2],
		placed_rects: Array[Rect2],
		sideways: bool,
		min_aisle := ZonePlan.MIN_AISLE) -> Vector2:
	var half := size * 0.5
	var min_x := area.position.x + half.x
	var max_x := area.end.x - half.x
	var min_y := area.position.y + half.y
	var max_y := area.end.y - half.y
	if min_x > max_x or min_y > max_y:
		return Vector2(NAN, NAN)
	var base := Vector2(clampf(center.x, min_x, max_x), clampf(center.y, min_y, max_y))
	if not _blocked(Rect2(base - half, size), reserved_areas, placed_rects, min_aisle):
		return base
	const STEP := 16.0
	var primary_span := (max_y - min_y) if sideways else (max_x - min_x)
	var max_steps := ceili(primary_span / STEP)
	for step_i in range(1, max_steps + 1):
		var delta := float(step_i) * STEP
		for sign in [-1.0, 1.0]:
			var offset := Vector2(0.0, sign * delta) if sideways else Vector2(sign * delta, 0.0)
			var candidate := base + offset
			if candidate.x < min_x or candidate.x > max_x or candidate.y < min_y or candidate.y > max_y:
				continue
			if not _blocked(Rect2(candidate - half, size), reserved_areas, placed_rects, min_aisle):
				return candidate
	return Vector2(NAN, NAN)


func _add_shelf(zone: ZonePlan, placement: Transform2D) -> void:
	var data := zone.shelf_data
	var packed: PackedScene = shelf_scene if shelf_scene else ShelfScene
	var shelf: Shelf = packed.instantiate()
	shelf.data = data
	shelf.draw_placeholder = draw_placeholders
	shelf.transform = placement
	var parent := shelves_parent if shelves_parent else self
	parent.add_child(shelf)
	shelves.append(shelf)
	_zones[shelf] = zone
	var shelf_slots: Array[Slot] = []
	for index in data.slot_count:
		var slot := Slot.new()
		slot.shelf = shelf
		slot.index = index
		shelf_slots.append(slot)
		slots.append(slot)
	_shelf_slots[shelf] = shelf_slots


## 把 total_goods 按各区密度权重分到每排货架，再逐架填货。返回实际件数。
func populate_goods(amount: int) -> int:
	total_goods = maxi(0, amount)
	if _pools.is_empty():
		_pools = _build_pools()
	return _stock_shelves()


## 中场换货只替换货架上的商品，地上的掉落物与玩家库存继续保留。
func refresh_goods() -> int:
	for slot in slots:
		if not slot.is_free() and slot.item.shelf_bound:
			slot.item.queue_free()
		slot.item = null
		slot.data = null
	for index in range(_spawned_items.size() - 1, -1, -1):
		var item: Variant = _spawned_items[index]
		if not is_instance_valid(item) or item.is_queued_for_deletion():
			_spawned_items.remove_at(index)
	return _stock_shelves()


func _stock_shelves() -> int:
	if total_goods <= 0:
		return 0
	var zone_shelves := {}
	for shelf in shelves:
		var zone: ZonePlan = _zones.get(shelf)
		if not zone:
			continue
		var group: Array = zone_shelves.get(zone, [])
		group.append(shelf)
		zone_shelves[zone] = group
	if zone_shelves.is_empty():
		return 0
	var counts := _distribute_counts(zone_shelves)
	var goods := 0
	for zone in zone_shelves:
		goods += _fill_zone(zone_shelves[zone], int(counts.get(zone, 0)))
	return goods


## 按密度权重把总件数分到各区。容量不足时截断并尽量补给还有空间的区。
func _distribute_counts(zone_shelves: Dictionary) -> Dictionary:
	var zones: Array = zone_shelves.keys()
	var capacities := {}
	var weights := {}
	var total_capacity := 0
	var weight_sum := 0.0
	for zone: ZonePlan in zones:
		var capacity := _zone_capacity(zone_shelves[zone])
		capacities[zone] = capacity
		total_capacity += capacity
		weights[zone] = maxf(zone.density, 0.0)
		weight_sum += weights[zone]
	if weight_sum <= 0.0:
		for zone: ZonePlan in zones:
			weights[zone] = 1.0
			weight_sum += 1.0
	var requested := mini(total_goods, total_capacity)
	if total_goods > total_capacity:
		_warn("商品总数 %d 超过货架容量 %d，已按容量生成" % [total_goods, total_capacity])
	var shares := {}
	var assigned := 0
	var remainders: Array[Dictionary] = []
	for order in zones.size():
		var zone: ZonePlan = zones[order]
		var exact := float(requested) * float(weights[zone]) / weight_sum
		var whole := floori(exact)
		shares[zone] = whole
		assigned += whole
		remainders.append({"zone": zone, "fraction": exact - float(whole), "order": order})
	remainders.sort_custom(_compare_remainders)
	var missing := requested - assigned
	for index in mini(missing, remainders.size()):
		shares[remainders[index].zone] += 1
	# 某个区装不下时，把多出来的件数让给还有空间的区。
	var overflow := 0
	for zone: ZonePlan in zones:
		var capacity: int = capacities[zone]
		if int(shares[zone]) > capacity:
			overflow += int(shares[zone]) - capacity
			shares[zone] = capacity
	var guard := 0
	while overflow > 0 and guard < zones.size() * 8:
		for zone: ZonePlan in zones:
			if overflow <= 0:
				break
			if int(shares[zone]) >= int(capacities[zone]):
				continue
			shares[zone] = int(shares[zone]) + 1
			overflow -= 1
		guard += 1
	if overflow > 0:
		_warn("有 %d 件商品按权重分配后没有空间，已丢弃" % overflow)
	return shares


static func _compare_remainders(a: Dictionary, b: Dictionary) -> bool:
	if not is_equal_approx(float(a.fraction), float(b.fraction)):
		return float(a.fraction) > float(b.fraction)
	return int(a.order) < int(b.order)


func _zone_capacity(zone_shelves: Array) -> int:
	var total := 0
	for shelf: Shelf in zone_shelves:
		var shelf_slots: Array[Slot] = _shelf_slots.get(shelf, [])
		total += shelf_slots.size()
	return total


## 把一个区的件数预算摊到本区每排货架上，再逐架填货。
func _fill_zone(zone_shelves: Array, budget: int) -> int:
	if budget <= 0 or zone_shelves.is_empty():
		return 0
	var ordered := zone_shelves.duplicate()
	_shuffle_variants(ordered)
	var count := ordered.size()
	var base := floori(float(budget) / float(count))
	var extra := budget % count
	var placed := 0
	for index in count:
		var shelf: Shelf = ordered[index]
		var shelf_slots: Array[Slot] = _shelf_slots.get(shelf, [])
		var shelf_budget := base + (1 if index < extra else 0)
		shelf_budget = mini(shelf_budget, shelf_slots.size())
		_shelf_targets[shelf] = shelf_budget
		placed += _fill_shelf(shelf, shelf_budget)
	return placed


func _shuffle_variants(values: Array) -> void:
	for index in range(values.size() - 1, 0, -1):
		var other := rng.randi_range(0, index)
		var swap: Variant = values[index]
		values[index] = values[other]
		values[other] = swap


func _fill_shelf(shelf: Shelf, budget: int) -> int:
	var zone: ZonePlan = _zones.get(shelf)
	if not zone:
		return 0
	var pool := _pool_for(zone)
	if pool.is_empty():
		_warn("板块 %s 在商品配表里没有货，货架留空" % Catalog.label_of(zone.shelf_data.category))
		return 0
	if budget <= 0:
		return 0
	var shelf_slots: Array[Slot] = _shelf_slots[shelf]
	var free := _indices(shelf_slots.size())
	_shuffle(free)
	var placed := 0
	while placed < budget and not free.is_empty():
		var item := _pick_item(pool)
		if not item:
			break
		# 一格一件货。
		var picked := _pick_slots(free, 1)
		if not item or picked.is_empty():
			break
		if _place(shelf, picked, item, zone):
			placed += 1
		for index in picked:
			free.erase(index)
	return placed


func _indices(count: int) -> Array[int]:
	var values: Array[int] = []
	for index in count:
		values.append(index)
	return values


func _shuffle(values: Array[int]) -> void:
	for index in range(values.size() - 1, 0, -1):
		var swap := rng.randi_range(0, index)
		var value := values[index]
		values[index] = values[swap]
		values[swap] = value


## 在空闲槽位里挑出 size 个相邻槽位。找不到连续空位时返回空数组。
func _pick_slots(free: Array[int], size: int) -> Array[int]:
	var picked: Array[int] = []
	var wanted := maxi(size, 1)
	if wanted == 1:
		if not free.is_empty():
			picked.append(free[0])
		return picked
	for start_index in free.size():
		picked.clear()
		var next := free[start_index]
		while picked.size() < wanted and free.has(next):
			picked.append(next)
			next += 1
		if picked.size() == wanted:
			return picked
	picked.clear()
	return picked


func _place(shelf: Shelf, indexes: Array[int], item: ShopItemData, zone: ZonePlan) -> bool:
	var shelf_slots: Array[Slot] = _shelf_slots.get(shelf, [])
	if indexes.is_empty() or shelf_slots.is_empty():
		return false
	for index in indexes:
		if index < 0 or index >= shelf_slots.size() or not shelf_slots[index].is_free():
			return false
	# 占两格的商品摆在两格中间，视觉上居中。
	var point := (shelf.to_global(shelf.slot_anchor(indexes[0]))
		+ shelf.to_global(shelf.slot_anchor(indexes[indexes.size() - 1]))) * 0.5
	var bounds := _floor_bounds()
	if not bounds.has_point(point):
		return false
	for reserved in _reserved_areas(zone, _plan):
		# 多留半件商品的余量，避免商品压在预留区边缘上。
		if reserved.grow(FLOOR_MARGIN * 0.5).has_point(point):
			return false
	var parent := items_parent if items_parent else self
	var spawned: ShopItem = Interaction.spawn_in(parent, item, point)
	if not spawned:
		return false
	spawned.ground_bounds = bounds
	spawned.shelf_bound = true
	# 艺术上货架的格子中心在货架原点的 y=0 处，商品逻辑位置在货架前沿。
	# 按世界坐标算图标到槽位中点的偏移，这样奇数行翻转 180° 或两格商品也能正确居中。
	if spawned.icon:
		var first_center := shelf.slot_center(indexes[0])
		var last_center := shelf.slot_center(indexes[indexes.size() - 1])
		var cell_center: Vector2 = shelf.to_global((first_center + last_center) * 0.5)
		spawned.icon.position = cell_center - spawned.global_position
	# 货架上的商品不参与刚体模拟：数量多时能省掉大量物理开销，也不会被车碾着跑。
	spawned.freeze = true
	# 同时关掉它们的碰撞：车轮、投掷物、其它商品都碰不到，贴着货架开过去也不会把货撞走。
	# 拾取走的是图标命中 + 距离判定，不依赖物理，所以不影响拿货。
	spawned.collision_layer = 0
	spawned.collision_mask = 0
	_spawned_items.append(spawned)
	for index in indexes:
		shelf_slots[index].item = spawned
		shelf_slots[index].data = item
	return true


func _floor_bounds() -> Rect2:
	return _plan.floor_rect.grow(-FLOOR_MARGIN) if _plan else Rect2()


func _warn(message: String) -> void:
	if _warned.has(message):
		return
	_warned[message] = true
	push_warning(message)

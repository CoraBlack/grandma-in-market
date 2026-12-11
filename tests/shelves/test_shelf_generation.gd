extends SceneTree
## 货架与货物生成的 headless 测试。
## 跑法：Godot_v4.7.2-stable_win64_console.exe --headless --path . \
##       --script res://tests/shelves/test_shelf_generation.gd

const Generator := preload("res://scripts/shelves/shelf_generator.gd")
const ShelfDataScript := preload("res://scripts/shelves/shelf/shelf_data.gd")
const ZonePlanScript := preload("res://scripts/shelves/layout/zone_plan.gd")
const MarketLayoutScript := preload("res://scripts/shelves/layout/market_layout.gd")
const Catalog := preload("res://scripts/items/item_catalog.gd")
const ShelfScene := preload("res://scenes/shelves/shelf.tscn")
const ItemScene := preload("res://scenes/items/shop_item.tscn")

const CSV := "res://resources/items/items.csv"
const LAYOUT_PATH := "res://resources/map/default_market_layout.tres"
const NPC_MARKET_SCENE := preload("res://tests/npc_market/npc_market.tscn")
const MARKET_DEMO_SCENE := preload("res://scenes/levels/market_demo.tscn")

var failures := 0
var checks := 0
var worlds: Array[Node] = []


func _initialize() -> void:
	run_tests.call_deferred()


func check(condition: bool, description: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(description)


func run_tests() -> void:
	test_catalog()
	test_default_layout()
	test_random_seed_zero_and_fixed_layout()
	test_scene_random_seed_zero()
	test_new_market_vertical_shelves()
	test_two_slot_items()
	test_restock()
	test_degenerate_configs()
	test_collision_layers()
	test_goods_share()
	test_total_goods()
	await test_goods_stay_embedded()
	await test_throws()
	print("货架生成测试：%d 项检查，%d 项失败" % [checks, failures])
	for world in worlds:
		if is_instance_valid(world):
			world.free()
	quit(0 if failures == 0 else 1)


func test_catalog() -> void:
	var items := Catalog.load_items(CSV)
	check(items.size() == 41, "商品配表应有 41 种商品，实际 %d" % items.size())
	var categories := {}
	for item in items:
		categories[item.category] = true
	check(categories.size() == 4, "四个板块都要有商品，实际 %d 个板块" % categories.size())


func test_default_layout() -> void:
	var plan: MarketLayout = load(LAYOUT_PATH)
	check(plan != null, "默认布局资源要能加载")
	if not plan:
		return
	check(plan.zones.size() == 4, "默认布局要有四个板块，实际 %d" % plan.zones.size())
	for zone in plan.zones:
		check(zone != null and zone.shelf_data != null, "每个板块都要配置货架规格")
	check(plan.floor_rect.has_area(), "地板矩形要有效")
	var generator := make_generator(plan, 1234, 40)
	var min_total := 0
	var max_total := 0
	for zone in plan.zones:
		var bounds := zone.shelf_count_range(Generator.MAX_SHELVES_PER_ZONE)
		min_total += bounds.x
		max_total += bounds.y
	check(generator.shelves.size() >= min_total and generator.shelves.size() <= max_total,
		"默认布局总货架排数应在 %d~%d 之间，实际 %d" % [min_total, max_total, generator.shelves.size()])
	var by_category := {}
	for shelf in generator.shelves:
		by_category[shelf.data.category] = int(by_category.get(shelf.data.category, 0)) + 1
		var body := shelf.body_rect()
		for rect in [plan.entrance_rect, plan.checkout_rect, plan.promo_rect]:
			if rect.has_area():
				check(not body.intersects(rect.grow(Generator.FLOOR_MARGIN * 0.5)),
					"货架不能落入入口/收银/促销禁区 %s" % rect)
	for zone in plan.zones:
		var bounds := zone.shelf_count_range(Generator.MAX_SHELVES_PER_ZONE)
		var cat_count := int(by_category.get(zone.shelf_data.category, 0))
		check(cat_count >= bounds.x and cat_count <= bounds.y,
			"板块 %s 货架排数应在 %d~%d 之间，实际 %d" % [
				Catalog.label_of(zone.shelf_data.category), bounds.x, bounds.y, cat_count])
		for reserved in zone.reserved_rects:
			for shelf in generator.shelves:
				if shelf.data.category == zone.shelf_data.category:
					check(not shelf.body_rect().intersects(reserved.grow(Generator.FLOOR_MARGIN * 0.5)),
						"货架不能压到板块预留区 %s" % reserved)
	for i in generator.shelves.size():
		var a := generator.shelves[i]
		for j in range(i + 1, generator.shelves.size()):
			var b := generator.shelves[j]
			if a.data.category == b.data.category:
				check(not a.body_rect().intersects(b.body_rect().grow(ZonePlan.SAFE_AISLE - 0.5)),
					"同区相邻货架间距必须不少于安全过道宽 %.0fpx" % ZonePlan.SAFE_AISLE)
	for shelf in generator.shelves:
		check(is_zero_approx(shelf.rotation), "3/4 俯视角货架应保持正面朝下（rotation = 0）")
		var expected_low := shelf.data.category == ShopItemData.Category.BAKERY
		check(shelf.data.is_low == expected_low, "仅烘焙区使用矮货柜，其余三区为高货架")
		var art := shelf.get_node_or_null("Art")
		check(art != null and art.get_child_count() == shelf.data.slot_count,
			"货架 Art 子节点应与槽位数 %d 一致" % shelf.data.slot_count)
		if art and art.get_child_count() == shelf.data.slot_count and shelf.data.slot_count >= 2:
			var first_bay := art.get_child(0) as Sprite2D
			var mid_bay := art.get_child(1) as Sprite2D
			var last_bay := art.get_child(shelf.data.slot_count - 1) as Sprite2D
			check(first_bay != null and first_bay.texture != null and first_bay.texture.resource_path.ends_with("_l.png"),
				"首节货架应使用 _l.png 贴图")
			check(mid_bay != null and mid_bay.texture != null and mid_bay.texture.resource_path.ends_with("_mid.png"),
				"中间货架应使用 _mid.png 贴图")
			check(last_bay != null and last_bay.texture != null and last_bay.texture.resource_path.ends_with("_r.png"),
				"末节货架应使用 _r.png 贴图")
		var slot_map := {}
		for slot in generator.slots:
			if slot.shelf == shelf and is_instance_valid(slot.item):
				slot_map[slot.item] = slot.index
		for item in slot_map:
			var expected_center := shelf.to_global(shelf.slot_center(slot_map[item]))
			check(item.icon != null and item.icon.global_position.distance_to(expected_center) <= 0.5,
				"商品 %s 图标应居中在槽位中心" % item.data.item_name)
	var goods := items_of(generator)
	check(goods.size() == 40, "默认布局应生成 40 件商品（全局总数），实际 %d" % goods.size())
	var categories := {}
	for item in goods:
		categories[item.data.category] = true
		check(plan.floor_rect.grow(-16.0).has_point(item.global_position), "商品要落在地板内")
		# 货物要内嵌在货架里，而且必须和所在区域的货架类别一致。
		var embedded := false
		for shelf in generator.shelves:
			if shelf.body_rect().has_point(item.global_position):
				embedded = true
				check(shelf.data.category == item.data.category,
					"货物 %s 不能出现在 %s 区的货架上" % [
						item.data.item_name, Catalog.label_of(shelf.data.category)])
		check(embedded, "货物 %s 必须内嵌在货架里" % item.data.item_name)
	check(categories.size() == 4, "四个板块都要有货，实际 %d 个板块" % categories.size())
	for zone in plan.zones:
		for reserved in zone.reserved_rects:
			for item in goods:
				check(not reserved.has_point(item.global_position), "预留区（积水区）不能刷货")
	# 同一个种子必须复现同一批货架和货物。
	check(signature(generator) == signature(make_generator(plan, 1234, 40)),
		"同一种子要复现同一批货架和货物")
	check(signature(generator) != signature(make_generator(plan, 4321)),
		"不同种子应生成不同结果")


func test_random_seed_zero_and_fixed_layout() -> void:
	var plan: MarketLayout = load(LAYOUT_PATH)
	if not plan:
		return
	var generator := make_generator(plan, 0, 40)
	var seen := {}
	for _run in 6:
		generator.generate(0)
		seen[shelf_signature(generator)] = true
	check(seen.size() >= 2, "random_seed 为 0 时每次应随机生成不同货架排布，6 次仅见 %d 种" % seen.size())

	var fixed_a := make_generator(plan, 1234, 40, false)
	var fixed_b := make_generator(plan, 4321, 40, false)
	check(fixed_a.shelves.size() == 20 and fixed_b.shelves.size() == 20,
		"关闭 randomize_layout 后应退回基准 20 排货架")
	check(shelf_signature(fixed_a) == shelf_signature(fixed_b),
		"关闭 randomize_layout 后不同种子也应保持 ZonePlan 固定排布")


func test_scene_random_seed_zero() -> void:
	var seen_npc := {}
	var npc_config_path := ""
	for _i in 4:
		var scene := NPC_MARKET_SCENE.instantiate()
		root.add_child(scene)
		var spawner: MarketSpawner = scene.spawner
		var gen := spawner.shelf_generator if spawner else null
		if _i == 0 and spawner and spawner.config:
			npc_config_path = spawner.config.resource_path
		check(spawner != null and gen != null and gen.random_seed == 0, "npc_market.tscn 的 MarketSpawner/ShelfGenerator 默认种子应为 0")
		if gen:
			seen_npc[shelf_signature(gen)] = true
		scene.free()
	check(seen_npc.size() == 1, "npc_market.tscn 使用新地图的固定货架排布")

	var seen_demo := {}
	var demo_config_path := ""
	for _i in 4:
		var demo := MARKET_DEMO_SCENE.instantiate()
		root.add_child(demo)
		var spawner: MarketSpawner = demo.spawner
		var gen := spawner.shelf_generator if spawner else null
		if _i == 0 and spawner and spawner.config:
			demo_config_path = spawner.config.resource_path
		check(spawner != null and gen != null and gen.random_seed == 0, "market_demo.tscn 的 MarketSpawner/ShelfGenerator 默认种子应为 0")
		if gen:
			seen_demo[shelf_signature(gen)] = true
		demo.free()
	check(seen_demo == seen_npc, "market_demo.tscn 与 npc_market.tscn 使用同样的固定货架排布")
	var shared_npc := NPC_MARKET_SCENE.instantiate()
	var shared_demo := MARKET_DEMO_SCENE.instantiate()
	check(shared_npc.get_node("MarketSpawner").config == shared_demo.get_node("MarketSpawner").config
		and shared_npc.get_node("MarketSpawner").config.resource_path == "res://resources/map/new_market_spawn.tres",
		"market_demo 与 npc_market 共享新版地图生成配置")
	shared_npc.free()
	shared_demo.free()


func test_new_market_vertical_shelves() -> void:
	var plan := preload("res://resources/map/new_market_layout.tres")
	var gen := make_generator(plan, 57, 85, false)
	var category_names := ["fresh", "daily", "bakery", "appliance"]
	var vertical_categories := {}
	var shelf_count := 0
	for zone in plan.zones:
		shelf_count += zone.shelf_count
	check(gen.shelves.size() == shelf_count, "新版商店的竖架沿用各区货架总数")
	for shelf in gen.shelves:
		if not is_equal_approx(absf(shelf.transform.x.y), 1.0):
			continue
		var faces_left := shelf.transform.y.x < 0.0
		var category := shelf.data.category
		vertical_categories[category] = true
		var art := shelf.get_node("Art")
		var top := art.get_child(0 if faces_left else shelf.data.slot_count - 1) as Sprite2D
		var middle := art.get_child(1) as Sprite2D
		var bottom := art.get_child(shelf.data.slot_count - 1 if faces_left else 0) as Sprite2D
		var prefix := "shelf_%s_vert_" % category_names[category]
		check(top.texture.resource_path.ends_with(prefix + "top.png")
			and middle.texture.resource_path.ends_with(prefix + "mid.png")
			and bottom.texture.resource_path.ends_with(prefix + "bot.png"), "竖架使用本区的上、中、下贴图")
		check(top.global_position.y < middle.global_position.y and middle.global_position.y < bottom.global_position.y
			and top.flip_h == faces_left and middle.flip_h == faces_left and bottom.flip_h == faces_left,
			"竖架从上到下拼接，朝左时水平镜像")
		for other in gen.shelves:
			if other != shelf:
				check(not shelf.body_rect().grow(ZonePlan.MIN_AISLE - 0.5).intersects(other.body_rect()),
					"竖架与相邻货架之间保留通行空间")
	check(vertical_categories.size() == 4, "新版商店的四个区都显示竖架")


func test_two_slot_items() -> void:
	var data := make_shelf_data(ShopItemData.Category.APPLIANCE, 6)
	var zone := make_zone(data, Rect2(100, 100, 800, 400), 1)
	var heavy := ShopItemData.new()
	heavy.item_name = "测试重物"
	heavy.category = ShopItemData.Category.APPLIANCE
	heavy.price = 999.0
	heavy.discount_percent = 30
	heavy.weight = 12.0
	heavy.slots = 2
	zone.item_pool.append(heavy)
	var generator := make_generator(make_layout(zones_of(zone)), 11, 3)
	var goods := items_of(generator)
	check(goods.size() == 3, "6 格货架每格一件，3 件两格家电也要全部放下，实际 %d" % goods.size())
	check(generator.occupied_slots() == goods.size(),
		"两格家电在货架上也只占一格，实际占 %d 格" % generator.occupied_slots())
	check(generator.occupied_slots() <= 6, "占用格数不能超过货架格数")
	var seen := {}
	for item in goods:
		check(not seen.has(item.global_position), "商品不能重叠在同一个格子里")
		seen[item.global_position] = true


func test_restock() -> void:
	var data := make_shelf_data(ShopItemData.Category.FRESH, 6)
	var generator := make_generator(make_layout(zones_of(make_zone(data, Rect2(100, 100, 800, 400), 1))), 5, 6)
	var before := items_of(generator)
	check(before.size() == 6, "补货前应放满 6 件，实际 %d" % before.size())
	if before.is_empty():
		return
	var removed: ShopItem = before[0]
	var removed_id := removed.get_instance_id()
	var kept: Array[int] = []
	for item in before:
		if item != removed:
			kept.append(item.get_instance_id())
	removed.queue_free()
	var added := generator.restock()
	check(added == 1, "空出一个槽位只补一件，实际补了 %d 件" % added)
	var after := items_of(generator)
	check(after.size() == 6, "补货后场上应仍是 6 件，实际 %d" % after.size())
	var after_ids: Array[int] = []
	for item in after:
		after_ids.append(item.get_instance_id())
		check(item.get_instance_id() != removed_id, "补货不能复活被拿走的商品")
	for id in kept:
		check(after_ids.has(id), "场上的旧商品不能被补货动到")

	# 配额小于槽位数时，补货只补回配额，不能把货架填满。
	var quota_zone := make_zone(make_shelf_data(ShopItemData.Category.FRESH, 8), Rect2(100, 100, 800, 400), 1)
	var partial := make_generator(make_layout(zones_of(quota_zone)), 5, 3)
	check(items_of(partial).size() == 3, "总数 3 时只放 3 件，实际 %d" % items_of(partial).size())
	var first: ShopItem = items_of(partial)[0]
	first.queue_free()
	check(partial.restock() == 1, "补货只补回抽走的那一件")
	check(items_of(partial).size() == 3,
		"补货后仍是 3 件，不能被补到 8 件，实际 %d" % items_of(partial).size())


func test_degenerate_configs() -> void:
	var no_zones: Array[ZonePlan] = []
	var empty := make_generator(make_layout(no_zones), 3)
	check(empty.shelves.is_empty(), "空布局不生成货架")
	var data := make_shelf_data(ShopItemData.Category.FRESH, 4)
	var zero := make_generator(make_layout(zones_of(make_zone(data, Rect2(100, 100, 800, 400), 0))), 3)
	check(zero.shelves.is_empty(), "货架数为 0 的板块不生成货架")
	var broken := Generator.new()
	broken.generate_on_ready = false
	broken.catalog_path = "res://resources/items/missing.csv"
	broken.layout = make_layout(zones_of(make_zone(data, Rect2(100, 100, 800, 400), 1)))
	var world := Node2D.new()
	root.add_child(world)
	worlds.append(world)
	broken.shelves_parent = Node2D.new()
	broken.items_parent = Node2D.new()
	world.add_child(broken.shelves_parent)
	world.add_child(broken.items_parent)
	world.add_child(broken)
	broken.generate(1)
	check(broken.shelves.size() == 1, "缺配表时货架照常生成")
	check(items_of(broken).is_empty(), "缺配表时不生成货物")


func test_collision_layers() -> void:
	var high: Shelf = ShelfScene.instantiate()
	high.data = make_shelf_data(ShopItemData.Category.APPLIANCE, 4, false)
	var low: Shelf = ShelfScene.instantiate()
	low.data = make_shelf_data(ShopItemData.Category.BAKERY, 4, true)
	var world := Node2D.new()
	root.add_child(world)
	worlds.append(world)
	world.add_child(high)
	world.add_child(low)
	# 货架由三个静态体组成：靠背挡货、整块挡角色、高货架额外挡投掷。
	check(_layer_of(high, "Back") == 1, "靠背要占第 1 层挡住地面商品")
	check(_layer_of(high, "Blocker") == 16, "角色阻挡要占第 5 层")
	check(_layer_of(high, "ThrowWall") == 8, "高货架要占第 4 层挡住投掷物")
	check(_layer_of(low, "ThrowWall") == 0, "矮货柜不能挡投掷物")
	check(_layer_of(low, "Blocker") == 16, "矮货柜也要挡住角色")
	var shape := high.get_node("Back/Shape") as CollisionShape2D
	var rect := shape.shape as RectangleShape2D
	check(rect != null and is_equal_approx(rect.size.y, Shelf.BACK_DEPTH), "靠背碎片厚度固定")
	check(high.get_node("Blocker/Shape") is CollisionShape2D, "角色阻挡要有碰撞形状")

	# 高于 32px 的货架应把超出部分放到 TopOverlay（z_index=1）以遮挡后方实体，且不阻挡上方 16px 区域。
	var tall := ShelfScene.instantiate()
	tall.data = load("res://resources/shelves/fresh_shelf.tres")
	world.add_child(tall)
	var top_overlay := tall.get_node_or_null("TopOverlay") as Node2D
	check(top_overlay != null and top_overlay.z_index == 1 and top_overlay.get_child_count() == tall.data.slot_count,
		"48px 货架应在 TopOverlay(z_index=1) 生成 %d 块遮挡顶片" % tall.data.slot_count)
	var blocker_shape := tall.get_node("Blocker/Shape") as CollisionShape2D
	var blocker_rect := blocker_shape.shape as RectangleShape2D
	var blocker_top := blocker_shape.position.y - blocker_rect.size.y * 0.5
	check(is_equal_approx(blocker_top, tall.data.footprint().y * 0.5 - Shelf.BASE_COLLISION_HEIGHT),
		"48px 货架的碰撞体只覆盖底部 32px，上方 16px 不挡路")
	var tall_bay := tall.get_node("Art").get_child(0) as Sprite2D
	var tall_top := top_overlay.get_child(0) as Sprite2D
	check(tall_bay.region_enabled and is_equal_approx(tall_bay.region_rect.size.y * tall_bay.scale.y, 32.0),
		"货架底座贴图高度应为 32px")
	check(tall_top.region_enabled and is_equal_approx(tall_top.region_rect.size.y * tall_top.scale.y, 16.0),
		"货架超出 32px 的遮挡部分高度应为 16px")

	var flat := ShelfScene.instantiate()
	flat.data = make_shelf_data(ShopItemData.Category.BAKERY, 4, true)
	flat.data.slot_size = Vector2(32, 32)
	world.add_child(flat)
	var flat_top := flat.get_node_or_null("TopOverlay") as Node2D
	check(flat_top != null and flat_top.get_child_count() == 0,
		"高度不超过 32px 的货架不生成额外遮挡层")


func _layer_of(shelf: Shelf, body_name: String) -> int:
	var body := shelf.get_node_or_null(body_name) as StaticBody2D
	return body.collision_layer if body else -1


func test_goods_share() -> void:
	var fresh := make_shelf_data(ShopItemData.Category.FRESH, 8)
	var daily := make_shelf_data(ShopItemData.Category.DAILY, 8)
	var heavy := make_zone(fresh, Rect2(100, 100, 800, 400), 1)
	var light := make_zone(daily, Rect2(100, 520, 800, 400), 1)
	heavy.density = 0.75
	light.density = 0.25
	check(is_equal_approx(heavy.spacing(), heavy.aisle), "density 不再影响过道宽度")
	var zones: Array[ZonePlan] = [heavy, light]
	var generator := make_generator(make_layout(zones), 21, 8)
	var heavy_count := 0
	for item in items_of(generator):
		if item.data.category == ShopItemData.Category.FRESH:
			heavy_count += 1
	check(heavy_count == 6, "权重 3:1 时 8 件应分成 6/2，实际 %d/%d" % [heavy_count, 8 - heavy_count])

	# 权重 0 的区不刷货，但货架照常生成。
	var zero := make_zone(make_shelf_data(ShopItemData.Category.DAILY, 8), Rect2(100, 100, 800, 300), 1)
	zero.density = 0.0
	var other := make_zone(make_shelf_data(ShopItemData.Category.FRESH, 8), Rect2(100, 520, 800, 300), 1)
	var zero_zones: Array[ZonePlan] = [zero, other]
	var zero_gen := make_generator(make_layout(zero_zones), 21, 4)
	check(zero_gen.shelves.size() == 2, "权重 0 的区也要生成货架，实际 %d 排" % zero_gen.shelves.size())
	var fresh_only := true
	for item in items_of(zero_gen):
		if item.data.category != ShopItemData.Category.FRESH:
			fresh_only = false
	check(fresh_only and items_of(zero_gen).size() == 4,
		"权重 0 的区不能刷货，4 件全给另一个区，实际 %d 件" % items_of(zero_gen).size())


func test_total_goods() -> void:
	var data := make_shelf_data(ShopItemData.Category.FRESH, 8)
	var zone := make_zone(data, Rect2(100, 100, 800, 400), 2)
	var none := make_generator(make_layout(zones_of(zone)), 3, 0)
	check(items_of(none).is_empty(), "total_goods = 0 时货架留空")
	var five := make_generator(make_layout(zones_of(zone)), 3, 5)
	check(items_of(five).size() == 5, "总数 5 要正好生成 5 件，实际 %d" % items_of(five).size())
	var clamped := make_generator(make_layout(zones_of(zone)), 3, 100)
	check(items_of(clamped).size() == 16, "总数超过容量时按容量 16 生成，实际 %d" % items_of(clamped).size())


func test_goods_stay_embedded() -> void:
	var world := Node2D.new()
	root.add_child(world)
	worlds.append(world)
	var shelf: Shelf = ShelfScene.instantiate()
	shelf.data = make_shelf_data(ShopItemData.Category.APPLIANCE, 4, false)
	world.add_child(shelf)
	var data := ShopItemData.new()
	data.item_name = "测试商品"
	var item: ShopItem = ItemScene.instantiate()
	item.data = data
	world.add_child(item)
	item.global_position = shelf.to_global(shelf.slot_anchor(0))
	for _frame in 10:
		await physics_frame
	check(shelf.body_rect().has_point(item.global_position),
		"货物必须稳定停在货架格位里，实际跑到了 %s" % item.global_position)


func test_throws() -> void:
	var blocked := await throw_at_shelf(false)
	check(blocked < 300.0, "高货架应挡住投掷物，实际停在了 %.1f" % blocked)
	var flown := await throw_at_shelf(true)
	check(flown > 300.0, "低矮货柜应被投掷物飞越，实际停在了 %.1f" % flown)


## 朝正下方的货架扔一件商品，返回商品最终的 Y 坐标。
func throw_at_shelf(is_low: bool) -> float:
	var world := Node2D.new()
	root.add_child(world)
	worlds.append(world)
	var shelf: Shelf = ShelfScene.instantiate()
	var category := ShopItemData.Category.BAKERY if is_low else ShopItemData.Category.APPLIANCE
	shelf.data = make_shelf_data(category, 4, is_low)
	shelf.position = Vector2(0, 200)
	world.add_child(shelf)
	var data := ShopItemData.new()
	data.item_name = "测试抛掷物"
	data.weight = 1.0
	var item: ShopItem = ItemScene.instantiate()
	item.data = data
	item.position = Vector2(0, 60)
	world.add_child(item)
	var rules := ThrowRules.new()
	rules.peak_height = 0.0
	rules.flight_seconds = 0.5
	item.launch(Vector2.DOWN * 560.0, rules)
	for _frame in 40:
		await physics_frame
	var result := item.global_position.y
	# 立即清掉这个试验场，避免它的货架挡住下一次投掷。
	world.free()
	return result


func shelf_signature(generator: Generator) -> String:
	var parts := PackedStringArray()
	for shelf in generator.shelves:
		parts.append("%d:%d:%d" % [
			roundi(shelf.global_position.x),
			roundi(shelf.global_position.y),
			posmod(roundi(rad_to_deg(shelf.rotation)), 360)])
	return ",".join(parts)


func signature(generator: Generator) -> String:
	var parts := PackedStringArray()
	for shelf in generator.shelves:
		parts.append("%d:%d:%d" % [
			roundi(shelf.global_position.x),
			roundi(shelf.global_position.y),
			posmod(roundi(rad_to_deg(shelf.rotation)), 360)])
	for item in items_of(generator):
		parts.append("%s@%d,%d" % [
			item.data.item_name, roundi(item.global_position.x), roundi(item.global_position.y)])
	return ",".join(parts)


func items_of(generator: Generator) -> Array[ShopItem]:
	var found: Array[ShopItem] = []
	if not generator.items_parent:
		return found
	for child in generator.items_parent.get_children():
		if child is ShopItem and not child.is_queued_for_deletion():
			found.append(child)
	return found


func make_shelf_data(category: ShopItemData.Category, slots: int, is_low := false) -> ShelfData:
	var data: ShelfData = ShelfDataScript.new()
	data.category = category
	data.slot_count = slots
	data.is_low = is_low
	return data


func make_zone(data: ShelfData, rect: Rect2, count: int, columns := 1, aisle := 64.0, density := 1.0) -> ZonePlan:
	var zone: ZonePlan = ZonePlanScript.new()
	zone.shelf_data = data
	zone.rect = rect
	zone.shelf_count = count
	zone.columns = columns
	zone.aisle = aisle
	zone.density = density
	zone.facing = 0
	return zone


func zones_of(zone: ZonePlan) -> Array[ZonePlan]:
	var zones: Array[ZonePlan] = []
	zones.append(zone)
	return zones


func make_layout(zones: Array[ZonePlan]) -> MarketLayout:
	var plan: MarketLayout = MarketLayoutScript.new()
	plan.floor_rect = Rect2(0, 0, 2000, 1200)
	plan.zones = zones
	return plan


func make_generator(plan: MarketLayout, seed_value: int, total := 60, randomize_shelves := true) -> Generator:
	var world := Node2D.new()
	root.add_child(world)
	worlds.append(world)
	var generator: Generator = Generator.new()
	generator.generate_on_ready = false
	generator.randomize_layout = randomize_shelves
	generator.layout = plan
	generator.catalog_path = CSV
	generator.total_goods = total
	generator.shelves_parent = Node2D.new()
	generator.items_parent = Node2D.new()
	world.add_child(generator.shelves_parent)
	world.add_child(generator.items_parent)
	world.add_child(generator)
	generator.generate(seed_value)
	return generator

extends Node2D

const Npc := preload("res://scripts/characters/npc_grandma/npc_grandma.gd")
const Profile := preload("res://scripts/characters/npc_grandma/npc_preference.gd")
const ItemData := preload("res://scripts/items/shop_item/shop_item_data.gd")
const Item := preload("res://scripts/items/shop_item/shop_item.gd")
const NPC_SCENE := preload("res://scenes/characters/npc_grandma.tscn")
const FLOOR_ORIGIN := Vector2(20, 84)
const BOTTOM_MARGIN := 22.0
const ENTRY_DEPTH := 57.0
const ITEM_PITCH := 24.0 # 22 px collision shape plus a small gap.
const SHOPPERS := 7
const ROUND_SECONDS := 60.0
enum Phase { READY, SHOPPING, FINISHED }

@export_group("开局设置")
## 可行走场地的宽和高（像素），在下次开局时生效。至少 224 × 128 像素，以留出七人入口。
@export var arena_size := Vector2i(1112, 542)
## 开局随机散落的商品总件数。0 表示空场；数量超过场地容量时会提示可容纳的件数。
@export_range(0, 200, 1, "or_greater") var product_count := 20
## 0 表示随机开局。场地、件数及商品列表相同时，使用相同的非零种子可以复现商品和位置。
@export var random_seed: int = 0
## 七名老奶按列表顺序从入口出发，各自使用一份偏好资源。
@export var profiles: Array[Profile]
## 开局从此列表有放回地抽取商品，同一种商品可以出现多次。
@export var products: Array[ItemData]
@export_group("场景节点")
## 包围可行走区域的物理边界，会按场地尺寸生成。
@export var perimeter: CollisionPolygon2D
## 地面商品和飞行中商品的父节点。
@export var items: Node2D
## 显示准备、比赛倒计时和结算状态。
@export var clock_label: Label
## 结算时展示并列排名、老奶名字及最终收益。
@export var results: Label
## 随窗口缩放以完整展示场地的固定俯视相机。
@export var camera: Camera2D

var contestants: Array[Npc] = []
var phase := Phase.READY
var remaining := 3.0
var rng := RandomNumberGenerator.new()
var floor_rect: Rect2


func _ready() -> void:
	floor_rect = Rect2(FLOOR_ORIGIN, Vector2(arena_size))
	var issue := setup_error()
	if not issue.is_empty():
		clock_label.text = issue
		push_warning(issue)
		set_physics_process(false)
		set_process(false)
		return
	perimeter.polygon = PackedVector2Array([floor_rect.position, Vector2(floor_rect.end.x, floor_rect.position.y),
		floor_rect.end, Vector2(floor_rect.position.x, floor_rect.end.y)])
	if random_seed == 0:
		rng.randomize()
	else:
		rng.seed = random_seed
	get_viewport().size_changed.connect(fit_camera)
	fit_camera()
	for index in SHOPPERS:
		var npc: Npc = NPC_SCENE.instantiate()
		npc.preference = profiles[index]
		npc.rivals = contestants
		npc.position = Vector2(floor_rect.position.x + floor_rect.size.x * (index + 0.5) / SHOPPERS, floor_rect.end.y - 25)
		npc.cart.items_parent = items
		npc.cart.ground_bounds = floor_rect.grow(-16)
		contestants.append(npc)
		add_child(npc)
	scatter_products()
	update_clock()
	arrange_captions()


func fit_camera() -> void:
	var padding := Vector2(2.0 * FLOOR_ORIGIN.x, FLOOR_ORIGIN.y + BOTTOM_MARGIN)
	var available := (get_viewport_rect().size - padding).max(Vector2.ONE)
	var ratio := available / floor_rect.size
	var zoom_factor := minf(ratio.x, ratio.y)
	camera.zoom = Vector2.ONE * zoom_factor
	camera.position = floor_rect.get_center() - Vector2.DOWN * (FLOOR_ORIGIN.y - BOTTOM_MARGIN) * 0.5 / zoom_factor
	queue_redraw()


func visible_field() -> Rect2:
	var visible_size := get_viewport_rect().size / camera.zoom
	return Rect2(camera.position - visible_size * 0.5, visible_size)


func spawn_area() -> Rect2:
	var area := floor_rect.grow(-4)
	area.size.y -= ENTRY_DEPTH
	return area


func setup_error() -> String:
	if arena_size.x < SHOPPERS * 32 or arena_size.y < 128:
		return "场地至少需要 %d × 128 像素" % (SHOPPERS * 32)
	var limits := Vector2i((spawn_area().size / ITEM_PITCH).floor())
	if product_count < 0 or product_count > limits.x * limits.y:
		return "此场地可放置 0～%d 件商品，请调整数量或场地尺寸" % (limits.x * limits.y)
	if profiles.size() != SHOPPERS or profiles.has(null):
		return "请配置七份有效的 NPC 偏好"
	if product_count > 0 and (products.is_empty() or products.has(null)):
		return "请配置有效的商品列表"
	return ""


func scatter_products() -> void:
	if product_count == 0:
		return
	var area := spawn_area()
	var limits := Vector2i((area.size / ITEM_PITCH).floor())
	var candidates := mini(product_count * 3, limits.x * limits.y)
	var min_columns := ceili(float(candidates) / limits.y)
	var columns := clampi(roundi(sqrt(candidates * area.size.aspect())), min_columns, mini(candidates, limits.x))
	var rows := ceili(float(candidates) / columns)
	var cell_size := area.size / Vector2(columns, rows)
	var jitter_limit := (cell_size * 0.25).min((cell_size - Vector2.ONE * ITEM_PITCH) * 0.5)
	var cells: Array[Vector2] = []
	for row in rows:
		for column in columns:
			cells.append(area.position + (Vector2(column, row) + Vector2(0.5, 0.5)) * cell_size)
	for index in product_count:
		var selected := rng.randi_range(index, cells.size() - 1)
		var cell := cells[selected]
		cells[selected] = cells[index]
		var jitter := Vector2(rng.randf_range(-jitter_limit.x, jitter_limit.x), rng.randf_range(-jitter_limit.y, jitter_limit.y))
		var product := products[rng.randi_range(0, products.size() - 1)]
		contestants[0].cart.spawn_item(product, cell + jitter)


func _physics_process(delta: float) -> void:
	remaining -= delta
	if remaining <= 0.000001:
		if phase == Phase.READY:
			phase = Phase.SHOPPING
			remaining = ROUND_SECONDS
			for npc in contestants:
				npc.active = true
		else:
			finish_round()
	update_clock()


func update_clock() -> void:
	match phase:
		Phase.READY: clock_label.text = "准备开抢　%d" % ceili(remaining)
		Phase.SHOPPING: clock_label.text = "剩余　%02d 秒" % ceili(remaining)
		Phase.FINISHED: clock_label.text = "已打烊"


func finish_round() -> void:
	phase = Phase.FINISHED
	remaining = 0
	set_physics_process(false)
	for npc in contestants:
		npc.active = false
		npc.velocity = Vector2.ZERO
		npc.set_action(Npc.Action.DONE)
	for item: Item in items.get_children():
		item.freeze = true
		item.set_physics_process(false)
	var sorted: Array[Npc] = contestants.duplicate()
	sorted.sort_custom(func(a: Npc, b: Npc) -> bool:
		if a.cart.savings_cents() == b.cart.savings_cents():
			return a.get_index() < b.get_index()
		return a.cart.savings_cents() > b.cart.savings_cents())
	var rows := PackedStringArray(["促销价值排名"])
	var previous := -1
	var rank := 0
	for index in sorted.size():
		var npc := sorted[index]
		var cents := npc.cart.savings_cents()
		if index == 0 or cents != previous:
			rank = index + 1
		rows.append("%d　%s　¥%.2f" % [rank, npc.preference.nickname, cents / 100.0])
		previous = cents
	results.text = "\n".join(rows)
	results.show()
	arrange_captions()
	set_process(false)


func _process(_delta: float) -> void:
	arrange_captions()


func arrange_captions() -> void:
	var bounds := visible_field()
	bounds = bounds.grow_individual(0, -60.0 / camera.zoom.y, 0, 0)
	var occupied: Array[Rect2] = []
	for npc in contestants:
		occupied.append(Rect2(npc.position - Vector2(14, 14), Vector2(28, 28)))
	for npc in contestants:
		var extent := npc.caption.size
		var above := npc.position - Vector2(extent.x * 0.5, extent.y + 17.0)
		var last_origin := (bounds.end - extent).max(bounds.position)
		var origin := above.clamp(bounds.position, last_origin)
		var best := origin
		var lowest_cost := INF
		for row in [0, -1, 1, -2, 2]:
			for col in [0, -1, 1, -2, 2]:
				var offset := Vector2(col * (extent.x + 5), row * (extent.y + 5))
				var point := (origin + offset).clamp(bounds.position, last_origin)
				var rect := Rect2(point, extent).grow(1)
				var cost := point.distance_to(above)
				for taken in occupied:
					cost += rect.intersection(taken).get_area() * 10.0
				if cost < lowest_cost:
					best = point
					lowest_cost = cost
				if lowest_cost < 0.01:
					break
			if lowest_cost < 0.01:
				break
		npc.caption.position = best - npc.position
		occupied.append(Rect2(best, extent))
		var closest := npc.position.clamp(best, best + extent) - npc.position
		npc.leader.points = PackedVector2Array([closest.normalized() * 14, closest])


func _draw() -> void:
	draw_rect(visible_field(), Color("#20272d"))
	if floor_rect.has_area():
		draw_rect(floor_rect, Color("#354345"))
		draw_rect(floor_rect, Color("#6e8580"), false, 2.0)
		var entry_y := floor_rect.end.y - ENTRY_DEPTH
		draw_line(Vector2(floor_rect.position.x + 20, entry_y), Vector2(floor_rect.end.x - 20, entry_y), Color("#58706c"), 1.0)

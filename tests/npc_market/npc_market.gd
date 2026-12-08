extends Node2D

const Npc := preload("res://scripts/characters/npc_grandma/npc_grandma.gd")
const Player := preload("res://scripts/characters/player.gd")
const Profile := preload("res://scripts/characters/npc_grandma/npc_preference.gd")
const ItemData := preload("res://scripts/items/shop_item/shop_item_data.gd")
const Item := preload("res://scripts/items/shop_item/shop_item.gd")
const NPC_SCENE := preload("res://scenes/characters/npc_grandma.tscn")
const CART_SCENE := preload("res://scenes/items/market_cart.tscn")
const Navigation := preload("res://scripts/characters/npc_grandma/market_navigation.gd")
const RecordStore := preload("res://scripts/data/records.gd")
const ITEM_GAP := 2.0
const SHOPPERS := 7
const ROUND_SECONDS := 60.0
const HUD_TOP_PADDING := 64.0
enum Phase { READY, SHOPPING, FINISHED }

@export_group("开局设置")
## 可行走场地的宽和高（像素），与 scenes/map/market_map.tscn 的可通行地面保持一致。
@export var arena_size := Vector2i(3840, 2048)
## 开局随机散落的商品总件数。0 表示空场；数量超过场地容量时会提示可容纳的件数。
@export_range(0, 200, 1, "or_greater") var product_count := 20
## 0 表示随机开局。场地、件数及商品列表相同时，使用相同的非零种子可以复现商品和位置。
@export var random_seed: int = 0
## 七名老奶按列表顺序从入口出发，各自使用一份偏好资源。
@export var profiles: Array[Profile]
## 开局从此列表有放回地抽取商品，同一种商品可以出现多次。
@export var products: Array[ItemData]
@export_group("购物车刷新")
## 场内刷新使用的无主购物车场景。
@export var cart_scene: PackedScene = CART_SCENE
## 全场同时存在的子购物车总数上限（含已挂载与无主空车）。设为 0 关闭刷车。
@export_range(0, 32, 1, "or_greater") var max_total_carts := 12
## 开局在场地公共区投放的初始无主空车数。
@export_range(0, 32, 1, "or_greater") var initial_free_carts := 4
## 场上同时存在的无主空车上限；达到上限后暂停定时补刷，被挂走后自动恢复。
@export_range(0, 32, 1, "or_greater") var max_free_carts := 12
## 抢购阶段定时补刷一辆无主空车的间隔秒数。
@export_range(0.5, 60.0, 0.5, "or_greater", "suffix:s") var cart_spawn_interval := 3.0
## 刷新空车时与角色及已有车厢之间保持的最小安全距离。
@export_range(0.0, 200.0, 5.0, "or_greater", "suffix:px") var cart_spawn_safe_radius := 100.0
@export_group("场景节点")
## 包围可行走区域的物理边界，会按场地尺寸生成。
@export var perimeter: CollisionPolygon2D
## 场内静态障碍物的父节点。可在编辑器中移动方块，越界或进入底部出发区的方块在开局时停用。
@export var obstacles: Node2D
## 是否启用上面那些静态方块。改用超市地图与货架后默认关闭。
@export var obstacles_enabled := false
## 额外参与寻路的静态几何根节点，可拖入带碰撞的 TileMapLayer 或货架。场内有效方块自动加入。
@export var navigation_sources: Array[Node2D]
## 地面商品和飞行中商品的父节点。
@export var items: Node2D
## 场内子购物车的父节点。留空时开局自动创建。
@export var carts: Node2D
## 显示准备、比赛倒计时和结算状态。
## 旧占位倒计时（保留节点但隐藏），新版 HUD 由下面的 hud 驱动。
@export var clock_label: Label
## 新版对局 HUD（scenes/ui/hud.tscn 实例）；留空时只显示旧占位。
@export var hud: Control
## 结算时展示并列排名、老奶名字及最终收益。
@export var results: Label
## 试玩使用玩家的跟随镜头，纯 NPC 对局使用俯瞰全场的固定镜头。
@export var camera: Camera2D
## 开抢时从头播放，结算时停止。通过 BGM 总线独立调节音量。
@export var round_music: AudioStreamPlayer
## 同场参赛的本地玩家。留空时运行七名 NPC 的模拟。
@export var player: Player
## 试玩时显示玩家的格数、重量、促销价值和眩晕状态。
@export var player_status: Label
## 跟随玩家头顶的“你”字标记。镜头变焦时保持屏幕字号。
@export var player_marker: Label
## 选手出生矩形。默认从东侧大门前沿主干道竖向排开；留空时沿底边排开。
@export var spawn_rect := Rect2(3686, 896, 100, 256)

@export_group("收银台")
## 收银触发区（竞技场局部坐标），与 MarketLayout.checkout_rect 保持一致。
@export var checkout_rect := Rect2(3392, 1120, 416, 320)
## 每节尾接子车厢带来的串车加成系数；设为 0 时倍率恒为 1。
@export_range(0.0, 1.0, 0.01) var chain_bonus_rate := 0.1
## 局内收银成功时显示的金额与倍率提示（可选）。
@export var checkout_note: Label

@export_group("局末结算")
## 玩家局末的个人结算界面（如 result_success.tscn）。留空时只显示排名文本。
@export var result_scene: PackedScene
## 玩家局末失败（没在规定时间内结账）时的结算界面（如 result_failure.tscn）。
@export var failure_scene: PackedScene

var contestants: Array[Npc] = []
var shoppers: Array[MarketCharacter] = []
var phase := Phase.READY
var remaining := 3.0
var rng := RandomNumberGenerator.new()
var floor_rect: Rect2
var item_cell: Rect2
var obstacle_bounds: Array[Rect2] = []
var navigation := Navigation.new()
## 局末统一输出的参赛角色结算记录（字段见 MarketCharacter.settlement_record）。
var results_data: Array[Dictionary] = []
var _cart_spawn_elapsed := 0.0
var _checkout_inside: Dictionary[MarketCharacter, bool] = {}
var _checkout_note_left := 0.0


func _ready() -> void:
	floor_rect = Rect2(Vector2.ZERO, Vector2(arena_size))
	var map_camera := get_node_or_null("Map/Camera2D") as Camera2D
	if map_camera:
		map_camera.enabled = false
	var sample: Item = MarketCharacter.Interaction.ITEM_SCENE.instantiate()
	var collider := sample.collision_shape
	if collider and collider.shape:
		# 每个网格单元在商品碰撞边界的四周各留半份间距。
		var footprint := collider.global_transform * collider.shape.get_rect()
		footprint.position -= sample.position
		item_cell = footprint.grow(ITEM_GAP * 0.5)
	sample.free()
	configure_obstacles()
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
		var shelf_gen := get_node_or_null("ShelfGenerator") as ShelfGenerator
		if shelf_gen and shelf_gen.generate_on_ready:
			shelf_gen.generate(random_seed)
	var zone_list: Array[Dictionary] = []
	var gen_for_zones := get_node_or_null("ShelfGenerator") as ShelfGenerator
	if gen_for_zones and gen_for_zones.generate_on_ready:
		for entry in gen_for_zones.zone_summaries():
			var copy := entry.duplicate()
			copy["rect"] = global_transform * (entry["rect"] as Rect2)
			zone_list.append(copy)
	if player:
		player.cart.inventory_changed.connect(update_player_status)
		player.stun_started.connect(update_player_status)
		player.stun_ended.connect(update_player_status)
		player.recovery_ended.connect(update_player_status)
	else:
		get_viewport().size_changed.connect(fit_camera)
		fit_camera()
	if not carts:
		carts = Node2D.new()
		carts.name = "Carts"
		add_child(carts)
	var seats := SHOPPERS + int(player != null)
	for index in seats:
		var shopper: MarketCharacter
		if player and index == floori(seats * 0.5):
			shopper = player
			player.freeze = true
			player.allow_ready_charge = true
		else:
			var npc: Npc = NPC_SCENE.instantiate()
			npc.preference = profiles[contestants.size()]
			npc.ram_rng.seed = hash([rng.seed, index])
			npc.rivals = shoppers
			npc.navigation = navigation
			npc.checkout_rect = _global_checkout_rect()
			npc.chain_bonus_rate = chain_bonus_rate
			npc.round_time_left = ROUND_SECONDS
			npc.market_zones = zone_list
			contestants.append(npc)
			shopper = npc
		shopper.position = _spawn_position(index, seats)
		shopper.cart.items_parent = items
		shopper.cart.spill_rng = rng
		shopper.cart.ground_bounds = global_transform * floor_rect.grow(-16)
		if shopper.cart_train:
			shopper.cart_train.carts_parent = carts
		shoppers.append(shopper)
		if shopper != player:
			add_child(shopper)
	var sources: Array[Node2D] = navigation_sources.duplicate()
	if obstacles:
		for block: Node2D in obstacles.get_children():
			if block.visible and not sources.has(block):
				sources.append(block)
	navigation.build(global_transform * floor_rect, contestants[0].cart_radius(), sources, contestants[0].collision_mask)
	camera.make_current()
	camera.force_update_scroll()
	camera.reset_smoothing()
	scatter_products()
	scatter_free_carts()
	_warm_up_navigation()
	update_player_status()
	update_clock()
	arrange_captions()


## 预热初始出生点到货架商品、散落车与收银区的静态锚点及拐点路径，避免开局同帧决策卡顿。
func _warm_up_navigation() -> void:
	if contestants.is_empty():
		return
	var starts: Array[Vector2] = []
	var seen_cells := {}
	for npc in contestants:
		var cell_id := navigation.cell(npc.global_position)
		if not seen_cells.has(cell_id):
			seen_cells[cell_id] = true
			starts.append(npc.global_position)
	var goals: Array[Dictionary] = []
	var reach := contestants[0].cart.pickup_radius
	if items:
		for child in items.get_children():
			var item := child as Item
			if item and not item.is_queued_for_deletion():
				goals.append({"point": item.global_position, "reach": reach})
	if carts:
		for child in carts.get_children():
			var sub_cart := child as MarketCart
			if sub_cart and not sub_cart.is_queued_for_deletion():
				goals.append({"point": sub_cart.global_position, "reach": reach})
	var global_checkout := _global_checkout_rect()
	if global_checkout.has_area():
		goals.append({"point": global_checkout.get_center(), "reach": 16.0})
	navigation.warm_up(starts, goals)


## 选手开局站位。设了 spawn_rect 就沿它的长边排开（右侧大门 → 沿竖直方向排），
## 否则保持原来的底边一字排开。
func _spawn_position(index: int, seats: int) -> Vector2:
	var ratio := (float(index) + 0.5) / float(seats)
	if spawn_rect.has_area():
		if spawn_rect.size.y >= spawn_rect.size.x:
			return Vector2(spawn_rect.get_center().x, spawn_rect.position.y + spawn_rect.size.y * ratio)
		return Vector2(spawn_rect.position.x + spawn_rect.size.x * ratio, spawn_rect.get_center().y)
	return Vector2(floor_rect.position.x + floor_rect.size.x * ratio, floor_rect.end.y - 25)


func fit_camera() -> void:
	var padding := Vector2(24.0, HUD_TOP_PADDING + 16.0)
	var available := (get_viewport_rect().size - padding).max(Vector2.ONE)
	var ratio := available / floor_rect.size
	var zoom_factor := minf(ratio.x, ratio.y)
	camera.zoom = Vector2.ONE * zoom_factor
	camera.position = floor_rect.get_center() - Vector2.DOWN * ((HUD_TOP_PADDING - 16.0) * 0.5) / zoom_factor


func visible_field() -> Rect2:
	return get_global_transform_with_canvas().affine_inverse() * get_viewport_rect()


func spawn_area() -> Rect2:
	return floor_rect.grow(-4)


func scatter_grid_limits() -> Vector2i:
	return Vector2i((spawn_area().size / item_cell.size).floor())


func configure_obstacles() -> void:
	obstacle_bounds.clear()
	if not obstacles:
		return
	var allowed := floor_rect
	for collider: CollisionShape2D in obstacles.find_children("*", "CollisionShape2D", true, false):
		var transform_in_arena := global_transform.affine_inverse() * collider.global_transform
		var bounds := transform_in_arena * collider.shape.get_rect()
		var enabled := obstacles_enabled and allowed.encloses(bounds)
		(collider.get_parent() as StaticBody2D).visible = enabled
		collider.disabled = not enabled
		if enabled:
			obstacle_bounds.append(bounds)


func scatter_jitter(cell_size: Vector2) -> Vector2:
	return (cell_size * 0.25).min((cell_size - item_cell.size) * 0.5)


func free_scatter_cells(grid: Vector2i, stop_after := -1) -> Array[Vector2]:
	var cells: Array[Vector2] = []
	if grid.x == 0 or grid.y == 0:
		return cells
	var area := spawn_area()
	var cell_size := area.size / Vector2(grid)
	# 整个随机偏移范围都要能容下商品，选中这个格子后即可安全生成。
	var half_extent := item_cell.size * 0.5 + scatter_jitter(cell_size)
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


func setup_error() -> String:
	var minimum_width := (SHOPPERS + int(player != null)) * 32
	if arena_size.x < minimum_width or arena_size.y < 128:
		return "场地至少需要 %d × 128 像素" % minimum_width
	if not item_cell.has_area():
		return "请为商品场景设置有效的碰撞形状"
	var limits := scatter_grid_limits()
	var capacity := limits.x * limits.y
	if not obstacle_bounds.is_empty() and product_count != 0:
		capacity = free_scatter_cells(limits, product_count).size()
	if product_count < 0 or product_count > capacity:
		return "此场地可放置 0～%d 件商品，请调整数量或场地尺寸" % capacity
	if profiles.size() != SHOPPERS or profiles.has(null):
		return "请配置七份有效的 NPC 偏好"
	if product_count > 0 and (products.is_empty() or products.has(null)):
		return "请配置有效的商品列表"
	return ""


func scatter_products() -> void:
	if product_count == 0:
		return
	var area := spawn_area()
	var limits := scatter_grid_limits()
	var candidates := mini(product_count * 3, limits.x * limits.y)
	var min_columns := ceili(float(candidates) / limits.y)
	var columns := clampi(roundi(sqrt(candidates * area.size.aspect())), min_columns, mini(candidates, limits.x))
	var rows := ceili(float(candidates) / columns)
	var grid := Vector2i(columns, rows)
	var cells := free_scatter_cells(grid)
	if cells.size() < product_count:
		grid = limits
		cells = free_scatter_cells(grid)
	var jitter_limit := scatter_jitter(area.size / Vector2(grid))
	for index in product_count:
		var selected := rng.randi_range(index, cells.size() - 1)
		var cell := cells[selected]
		cells[selected] = cells[index]
		var jitter := Vector2(rng.randf_range(-jitter_limit.x, jitter_limit.x), rng.randf_range(-jitter_limit.y, jitter_limit.y))
		var product := products[rng.randi_range(0, products.size() - 1)]
		contestants[0].cart.spawn_item(product, to_global(cell + jitter - item_cell.get_center()))


func total_cart_count() -> int:
	if not carts:
		return 0
	var count := 0
	for child in carts.get_children():
		if child is MarketCart and not child.is_queued_for_deletion():
			count += 1
	return count


func free_cart_count() -> int:
	if not carts:
		return 0
	var count := 0
	for child in carts.get_children():
		var sub_cart := child as MarketCart
		if sub_cart and not sub_cart.is_queued_for_deletion() and not sub_cart.is_attached():
			count += 1
	return count


func _can_spawn_more_carts() -> bool:
	if not cart_scene or not carts or max_total_carts <= 0 or max_free_carts <= 0:
		return false
	return total_cart_count() < max_total_carts and free_cart_count() < max_free_carts


func _cart_spawn_point_is_safe(local_point: Vector2) -> bool:
	var clearance := Rect2(local_point - Vector2(20, 20), Vector2(40, 40))
	if obstacle_bounds.any(clearance.intersects):
		return false
	var world_point := to_global(local_point)
	var min_sq := cart_spawn_safe_radius * cart_spawn_safe_radius
	for shopper in shoppers:
		if is_instance_valid(shopper) and shopper.global_position.distance_squared_to(world_point) < min_sq:
			return false
	if carts:
		for child in carts.get_children():
			var sub_cart := child as MarketCart
			if sub_cart and not sub_cart.is_queued_for_deletion() and sub_cart.global_position.distance_squared_to(world_point) < min_sq:
				return false
	return true


func find_cart_spawn_point() -> Vector2:
	var area := spawn_area().grow(-24.0)
	if not area.has_area():
		return Vector2.INF
	for _attempt in 24:
		var candidate := Vector2(
			rng.randf_range(area.position.x, area.end.x),
			rng.randf_range(area.position.y, area.end.y)
		)
		if _cart_spawn_point_is_safe(candidate):
			return to_global(candidate)
	return Vector2.INF


func spawn_free_cart(world_position: Vector2) -> MarketCart:
	if not cart_scene or not carts:
		return null
	var sub_cart: MarketCart = cart_scene.instantiate()
	sub_cart.position = carts.to_local(world_position)
	carts.add_child(sub_cart)
	return sub_cart


func scatter_free_carts() -> void:
	if not _can_spawn_more_carts() or initial_free_carts <= 0:
		return
	var target_count := mini(initial_free_carts, mini(max_total_carts, max_free_carts))
	for _index in target_count:
		if not _can_spawn_more_carts():
			break
		var point := find_cart_spawn_point()
		if point.is_finite():
			spawn_free_cart(point)


func _step_cart_spawner(delta: float) -> void:
	if not _can_spawn_more_carts():
		_cart_spawn_elapsed = 0.0
		return
	_cart_spawn_elapsed += delta
	if _cart_spawn_elapsed < cart_spawn_interval:
		return
	_cart_spawn_elapsed = 0.0
	var point := find_cart_spawn_point()
	if point.is_finite():
		spawn_free_cart(point)


func _global_checkout_rect() -> Rect2:
	return Rect2(to_global(checkout_rect.position), checkout_rect.size) if checkout_rect.has_area() else Rect2()


func _sync_contestants_market_state() -> void:
	var target_rect := _global_checkout_rect()
	var time_left := remaining if phase == Phase.SHOPPING else ROUND_SECONDS
	for npc in contestants:
		if not is_instance_valid(npc):
			continue
		npc.checkout_rect = target_rect
		npc.chain_bonus_rate = chain_bonus_rate
		npc.round_time_left = time_left


func _physics_process(delta: float) -> void:
	remaining -= delta
	if phase == Phase.SHOPPING and remaining > 0.000001:
		_sync_contestants_market_state()
		_step_cart_spawner(delta)
		_step_checkout()
		_step_checkout_note(delta)
	if remaining <= 0.000001:
		if phase == Phase.READY:
			phase = Phase.SHOPPING
			remaining = ROUND_SECONDS
			_sync_contestants_market_state()
			round_music.play()
			for npc in contestants:
				npc.active = true
			if player:
				player.allow_ready_charge = false
				player.freeze = false
		else:
			finish_round()
	update_clock()
	_sync_hud()


## 把对局状态同步到新版 HUD：剩余时间、累计收益、串联推车数量。
func _sync_hud() -> void:
	if hud == null:
		return
	# 准备阶段显示整局时长 60s，开抢后再走真实倒计时。
	hud.set_time(ROUND_SECONDS if phase == Phase.READY else remaining)
	if player:
		hud.set_income(player.settled_score_cents)
		hud.set_cart_chain(player.cart_train.sub_carts.size() if player.cart_train else 0)


## 收银判定：只看主车是否进入收银区，进入的上升沿触发一次结算。
func _step_checkout() -> void:
	if not checkout_rect.has_area():
		return
	for shopper in shoppers:
		if not is_instance_valid(shopper):
			continue
		var inside := checkout_rect.has_point(to_local(shopper.global_position))
		var was_inside: bool = _checkout_inside.get(shopper, false)
		if inside and not was_inside:
			settle_cart(shopper)
		_checkout_inside[shopper] = inside


## 串车倍率：1 车 1.0，每多一节副车 +chain_bonus_rate。
func checkout_multiplier(cart_count: int) -> float:
	return 1.0 + chain_bonus_rate * float(maxi(1, cart_count) - 1)


## 结算一辆主车：清空主车与全部子车厢的商品并累计收益，返回本次收银记录。
func settle_cart(shopper: MarketCharacter) -> Dictionary:
	if not shopper or not shopper.cart:
		return {}
	var base := shopper.cart.savings_cents()
	if base <= 0:
		return {}
	var cart_count := 1 + (shopper.cart_train.sub_carts.size() if shopper.cart_train else 0)
	var multiplier := checkout_multiplier(cart_count)
	var score := roundi(float(base) * multiplier)
	var item_count := shopper.cart.all_held_items().size()
	shopper.cart.clear_cargo()
	shopper.add_settlement(base, score, item_count)
	if shopper is Npc:
		(shopper as Npc).on_checkout_settled()
	if shopper == player:
		_checkout_note_left = 2.0
		if checkout_note:
			checkout_note.text = "收银 +¥%.2f　×%.2f（%d 车）" % [score / 100.0, multiplier, cart_count]
			checkout_note.show()
		update_player_status()
		if hud:
			hud.show_income_delta(score, player.settled_score_cents)
	return {"base_cents": base, "score_cents": score, "multiplier": multiplier, "cart_count": cart_count}


func _step_checkout_note(delta: float) -> void:
	if _checkout_note_left <= 0.0:
		return
	_checkout_note_left -= delta
	if _checkout_note_left <= 0.0 and checkout_note:
		checkout_note.hide()


func update_clock() -> void:
	match phase:
		Phase.READY: clock_label.text = "准备开抢　%d" % ceili(remaining)
		Phase.SHOPPING: clock_label.text = "剩余　%02d 秒" % ceili(remaining)
		Phase.FINISHED: clock_label.text = "已打烊　·　R / Start 再来一局" if player else "已打烊"


func update_player_status() -> void:
	if player and player_status:
		var state := ""
		if player.stun_left > 0:
			state = "　眩晕"
		elif player.recovery_left > 0:
			state = "　保护中"
		player_status.text = "你的购物车　%d/%d 格　%.2f kg　累计 ¥%.2f（%d 次）%s" % [
			player.cart.used_slots(), player.cart.slot_limit, player.cart.cart_weight(),
			player.settled_score_cents / 100.0, player.checkout_count, state]


func _unhandled_input(event: InputEvent) -> void:
	if player and phase == Phase.FINISHED and event.is_action_pressed(&"restart_round"):
		get_viewport().set_input_as_handled()
		get_tree().reload_current_scene()


func finish_round() -> void:
	phase = Phase.FINISHED
	round_music.stop()
	remaining = 0
	set_physics_process(false)
	for npc in contestants:
		npc.active = false
		npc.set_action(Npc.Action.DONE)
	if player:
		player.allow_ready_charge = false
		player.freeze = true
		player.linear_velocity = Vector2.ZERO
		player.cancel_charge()
		player.cart.cancel_use()
	for item: Item in items.get_children():
		item.freeze = true
		item.set_physics_process(false)
	if carts:
		for child in carts.get_children():
			var sub_cart := child as MarketCart
			if sub_cart:
				sub_cart.freeze = true
				sub_cart.linear_velocity = Vector2.ZERO
	var sorted: Array[MarketCharacter] = shoppers.duplicate()
	sorted.sort_custom(func(a: MarketCharacter, b: MarketCharacter) -> bool:
		if a.settled_score_cents == b.settled_score_cents:
			return a.get_index() < b.get_index()
		return a.settled_score_cents > b.settled_score_cents)
	var rows := PackedStringArray(["结算排名"])
	var previous := -1
	var rank := 0
	results_data.clear()
	for index in sorted.size():
		var shopper := sorted[index]
		var cents := shopper.settled_score_cents
		if index == 0 or cents != previous:
			rank = index + 1
		var nickname: String = shopper.preference.nickname if shopper is Npc else "玩家（你）"
		rows.append("%d　%s　¥%.2f" % [rank, nickname, cents / 100.0])
		results_data.append(shopper.settlement_record(shopper.get_index()))
		previous = cents
	results.text = "\n".join(rows)
	results.show()
	arrange_captions()
	if player:
		var score := player.settled_score_cents
		if score > 0 and result_scene:
			var record: Dictionary = RecordStore.submit(score)
			var success := result_scene.instantiate()
			success.score_cents = score
			success.best_cents = int(record.get("best", score))
			success.new_record = bool(record.get("new_record", false))
			_show_result_overlay(success)
		elif score <= 0 and failure_scene:
			var failure := failure_scene.instantiate()
			failure.score_cents = 0
			failure.unscored_cents = player.cart.savings_cents()
			_show_result_overlay(failure)


func _show_result_overlay(overlay: Control) -> void:
	var overlay_layer := CanvasLayer.new()
	overlay_layer.layer = 10
	add_child(overlay_layer)
	overlay_layer.add_child(overlay)


func _process(_delta: float) -> void:
	arrange_captions()


func arrange_captions() -> void:
	var view := get_viewport_rect()
	var bounds := view.grow_individual(0, -76.0, 0, 0)
	var occupied: Array[Rect2] = []
	if results.visible:
		occupied.append(results.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, results.size))
	for shopper in shoppers:
		var body := shopper.icon.get_global_transform_with_canvas() * shopper.icon.get_rect()
		occupied.append(body)
		if shopper == player and player_marker:
			var transform := player.get_global_transform_with_canvas()
			player_marker.scale = Vector2.ONE / transform.get_scale()
			var top := Vector2(body.get_center().x - player_marker.size.x * 0.5, body.position.y - player_marker.size.y - 4)
			player_marker.position = transform.affine_inverse() * top
			occupied.append(Rect2(top, player_marker.size))
	for npc in contestants:
		var body := npc.icon.get_global_transform_with_canvas() * npc.icon.get_rect()
		var on_screen := view.intersects(body)
		npc.caption.visible = on_screen
		npc.leader.visible = on_screen
		if not on_screen:
			continue
		var transform := npc.get_global_transform_with_canvas()
		npc.caption.scale = Vector2.ONE / transform.get_scale()
		var extent := npc.caption.size
		var above := Vector2(body.get_center().x - extent.x * 0.5, body.position.y - extent.y - 4)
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
		npc.caption.position = transform.affine_inverse() * best
		occupied.append(Rect2(best, extent))
		var end := body.get_center().clamp(best, best + extent)
		var start := end.clamp(body.position, body.end)
		npc.leader.scale = npc.caption.scale
		var to_local_point := npc.leader.get_global_transform_with_canvas().affine_inverse()
		npc.leader.points = PackedVector2Array([to_local_point * start, to_local_point * end])

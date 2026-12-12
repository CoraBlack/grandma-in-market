extends Node2D

const Npc := preload("res://scripts/characters/npc_grandma/npc_grandma.gd")
const Player := preload("res://scripts/characters/player.gd")
const Profile := preload("res://scripts/characters/npc_grandma/npc_preference.gd")
const ItemData := preload("res://scripts/items/shop_item/shop_item_data.gd")
const Item := preload("res://scripts/items/shop_item/shop_item.gd")
const NPC_SCENE := preload("res://scenes/characters/npc_grandma.tscn")
const Navigation := preload("res://scripts/characters/npc_grandma/market_navigation.gd")
const RecordStore := preload("res://scripts/data/records.gd")
const MARKET_LAYOUT := preload("res://resources/map/new_market_layout.tres")
const FourPlayerMarket := preload("res://scripts/map/four_player_market.gd")
const RoundAssignments := preload("res://scripts/levels/round_assignments.gd")
const ZONE_NAMES := {
	ItemData.Category.FRESH: "生鲜区",
	ItemData.Category.DAILY: "日用区",
	ItemData.Category.BAKERY: "烘焙区",
	ItemData.Category.APPLIANCE: "家电区",
}
const SHOPPERS := 7
const FOUR_PLAYER_ATTACK_DESIRE_SCALE := 1.12
const ROUND_SECONDS := 60.0
const FOUR_PLAYER_REFRESH_ELAPSED := 30.0
const RANDOM_EVENT_LEFT := 20.0
const EARLY_CLOSING_LEFT := 12.0
const EARLY_CLOSING_FACTOR := 0.85
const PROMO_EGG := preload("res://resources/items/promo_edg_egg.tres")
const READY_ZERO_SECONDS := 0.25
const HUD_TOP_PADDING := 64.0
enum Phase { READY, SHOPPING, FINISHED }
enum RoundEvent { NONE, PROMO_EGGS, EMERGENCY_RESTOCK, EARLY_CLOSING }

@export_group("开局设置")
## 可行走场地的宽和高（像素）。
@export var arena_size := Vector2i(MARKET_LAYOUT.floor_rect.size)
## 0 表示随机开局。场地、生成配置相同的情况下，使用相同的非零种子可以复现商品和位置。
@export var random_seed: int = 0
@export var four_player := false
## 七名老奶各自使用一份偏好资源，名字和出生席位在每局开场抽签。
@export var profiles: Array[Profile]
@export_group("场景节点")
## 独立生成的货架、货物与购物车管理器（挂载 scenes/map/market_spawner.tscn）。
@export var spawner: MarketSpawner
## 包围可行走区域的物理边界，会按场地尺寸生成。
@export var walls: ArenaWalls
## 场内静态障碍物的父节点。可在编辑器中移动方块，越界或进入底部出发区的方块在开局时停用。
@export var obstacles: Node2D
## 是否启用上面那些静态方块。改用超市地图与货架后默认关闭。
@export var obstacles_enabled := false
## 额外参与寻路的静态几何根节点，可拖入带碰撞的 TileMapLayer 或货架。场内有效方块自动加入。
@export var navigation_sources: Array[Node2D]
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
## 正式对局启用全场随机事件。
@export var enable_round_events := false
@export var event_alert: AudioStreamPlayer
## 同场参赛的本地玩家。留空时运行七名 NPC 的模拟。
@export var player: Player
## 跟随玩家头顶的“你”字标记。镜头变焦时保持屏幕字号。
@export var player_marker: Label
## 选手出生矩形。默认在底边大门前横排。
@export var spawn_rect: Rect2 = MARKET_LAYOUT.spawn_rect

@export_group("收银台")
## 收银触发区（竞技场局部坐标），与 MarketLayout.checkout_rect 保持一致。
@export var checkout_rect: Rect2 = MARKET_LAYOUT.checkout_rect
## 每节尾接子车厢带来的串车加成系数；设为 0 时倍率恒为 1。
@export_range(0.0, 1.0, 0.01) var chain_bonus_rate := 0.1
## 局内收银成功时显示的金额与倍率提示（可选）。
@export var checkout_note: Label

@export_group("局末结算")
## 回合结束先弹出的出票小票展示界面。
@export var receipt_scene: PackedScene = preload("res://scenes/ui/checkout_receipt.tscn")
## 玩家局末的个人结算界面（如 result_success.tscn）。留空时只显示排名文本。
@export var result_scene: PackedScene
## 玩家局末失败（没在规定时间内结账）时的结算界面（如 result_failure.tscn）。
@export var failure_scene: PackedScene

var contestants: Array[Npc] = []
var shoppers: Array[MarketCharacter] = []
var phase := Phase.READY
var _last_announced_zone: ZonePlan
var remaining := 3.0
var rng := RandomNumberGenerator.new()
var floor_rect: Rect2
var round_layout: MarketLayout = MARKET_LAYOUT
var _four_player_refreshed := false
var obstacle_bounds: Array[Rect2] = []
var navigation := Navigation.new()
## 局末统一输出的参赛角色结算记录（字段见 MarketCharacter.settlement_record）。
var results_data: Array[Dictionary] = []
var _checkout_inside: Dictionary[MarketCharacter, bool] = {}
var _checkout_note_left := 0.0
var _round_event := RoundEvent.NONE
var event_announcement := ""
var lan_market: Node
var _spawn_seats: Array[int] = []
var _npc_names := PackedStringArray()

var items: Node2D:
	get: return spawner.items_parent if spawner else null
var carts: Node2D:
	get: return spawner.carts_parent if spawner else null
var products: Array[ItemData]:
	get: return spawner.config.scatter_products if spawner and spawner.config else ([] as Array[ItemData])


func _ready() -> void:
	if not spawner:
		spawner = get_node_or_null("MarketSpawner") as MarketSpawner
	if random_seed == 0:
		rng.randomize()
	else:
		rng.seed = random_seed
	if four_player:
		_configure_four_player()
	floor_rect = Rect2(Vector2.ZERO, Vector2(arena_size))
	configure_obstacles()
	var issue := setup_error()
	if not issue.is_empty():
		clock_label.text = issue
		push_warning(issue)
		set_physics_process(false)
		set_process(false)
		if lan_market:
			lan_market.show_setup_error(issue)
		return
	if walls:
		walls.fit_rect(floor_rect)
	_prepare_round_assignments()
	if spawner:
		spawner.configure(random_seed, self)
		spawner.generate_shelves(random_seed, rng, not lan_market or lan_market.authoritative)
	var zone_list: Array[Dictionary] = spawner.zone_summaries() if spawner else []
	if not player:
		get_viewport().size_changed.connect(fit_camera)
		fit_camera()
	if lan_market:
		lan_market.spawn_shoppers(zone_list)
	else:
		_spawn_solo_shoppers(zone_list)
	var authoritative: bool = not lan_market or lan_market.authoritative
	if authoritative:
		var reference: MarketCharacter = contestants[0] if not contestants.is_empty() else shoppers[0]
		var sources: Array[Node2D] = navigation_sources.duplicate()
		if obstacles:
			for block: Node2D in obstacles.get_children():
				if block.visible and not sources.has(block):
					sources.append(block)
		if not contestants.is_empty():
			navigation.build(global_transform * floor_rect, reference.cart_radius(), sources, reference.collision_mask)
		_add_spawn_obstacles(reference.collision_mask)
		if spawner:
			spawner.scatter_products(rng, reference.cart, floor_rect, obstacle_bounds)
			spawner.scatter_free_carts(rng, floor_rect, obstacle_bounds, shoppers)
		_warm_up_navigation()
	if player and camera:
		camera.limit_left = -96
		camera.limit_top = -96
		camera.limit_right = arena_size.x + 96
		camera.limit_bottom = arena_size.y + 96
		camera.limit_smoothed = true
	camera.make_current()
	camera.force_update_scroll()
	camera.reset_smoothing()
	update_clock()
	_sync_hud()
	arrange_captions()
	if lan_market:
		set_physics_process(false)
		lan_market.arena_built.call_deferred()


func _configure_four_player() -> void:
	round_layout = FourPlayerMarket.build($Map, MARKET_LAYOUT, rng.seed)
	arena_size = Vector2i(round_layout.floor_rect.size)
	spawn_rect = round_layout.spawn_rect
	checkout_rect = round_layout.checkout_rect
	var config := spawner.editable_config()
	config.layout = round_layout
	config.shelf_total_goods = ceili(config.shelf_total_goods * 0.5)
	config.initial_free_carts = ceili(config.initial_free_carts * 0.5)
	config.max_total_carts = ceili(config.max_total_carts * 0.5)
	config.max_free_carts = ceili(config.max_free_carts * 0.5)
	$MinimapLayer/MarketMinimap.layout = round_layout


func _seat_count() -> int:
	return 4 if four_player else SHOPPERS + int(player != null)


func _spawn_solo_shoppers(zone_list: Array[Dictionary]) -> void:
	var seats := _seat_count()
	var profile_order: Array[int] = []
	if four_player:
		profile_order = RoundAssignments.draw_profiles(profiles.size(), rng.seed)
	else:
		profile_order.assign(range(profiles.size()))
	for index in seats:
		var shopper: MarketCharacter
		if player and index == floori(seats * 0.5):
			shopper = player
			player.freeze = true
			player.allow_ready_charge = true
		else:
			shopper = make_npc(profile_order[contestants.size()], index, zone_list)
		add_shopper(shopper, index, seats)


func _prepare_round_assignments() -> void:
	var draw := RandomNumberGenerator.new()
	# 名字和席位使用独立的对局随机流，货架和地面商品的随机序列不受影响。
	draw.seed = hash([rng.seed, "round_assignments"])
	_spawn_seats = RoundAssignments.shuffled_indices(_seat_count(), draw)
	_npc_names.clear()
	for index in RoundAssignments.shuffled_indices(profiles.size(), draw):
		_npc_names.append(profiles[index].nickname)


func make_npc(profile: int, seat: int, zones: Array[Dictionary]) -> Npc:
	var npc: Npc = NPC_SCENE.instantiate()
	npc.preference = profiles[profile]
	if four_player:
		npc.attack_desire_scale = FOUR_PLAYER_ATTACK_DESIRE_SCALE
	npc.round_nickname = _npc_names[contestants.size()]
	npc.ram_rng.seed = hash([rng.seed, seat])
	npc.rivals = shoppers
	npc.navigation = navigation
	npc.checkout_rect = _global_checkout_rect()
	npc.chain_bonus_rate = chain_bonus_rate
	npc.round_time_left = ROUND_SECONDS
	npc.market_zones = zones
	contestants.append(npc)
	return npc


func add_shopper(shopper: MarketCharacter, index: int, seats: int) -> void:
	shopper.position = _spawn_position(_spawn_seats[index], seats)
	shopper.cart.items_parent = items
	shopper.cart.spill_rng = rng
	shopper.cart.ground_bounds = global_transform * floor_rect.grow(-16)
	if shopper.cart_train:
		shopper.cart_train.carts_parent = carts
	shoppers.append(shopper)
	if not shopper.is_inside_tree():
		add_child(shopper)
	shopper.reset_physics_interpolation()


## 刷车与散落商品避开地图摆件和货架上的实体碰撞形状。
func _add_spawn_obstacles(collision_mask: int) -> void:
	var arena_inverse := global_transform.affine_inverse()
	for source in navigation_sources:
		for collider: CollisionShape2D in source.find_children("*", "CollisionShape2D", true, false):
			var body := collider.get_parent() as StaticBody2D
			if body and (body.collision_layer & collision_mask) != 0 and collider.shape and not collider.disabled:
				var bounds := arena_inverse * collider.global_transform * collider.shape.get_rect()
				if floor_rect.intersects(bounds):
					obstacle_bounds.append(bounds)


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


## 选手沿出生矩形长边排开，未配置出生区时沿场地底边排开。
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


func setup_error() -> String:
	var minimum_width := _seat_count() * 32
	if arena_size.x < minimum_width or arena_size.y < 128:
		return "场地至少需要 %d × 128 像素" % minimum_width
	if not spawner:
		return "请为场地配置 MarketSpawner 节点"
	var spawn_err := spawner.setup_error(floor_rect, obstacle_bounds)
	if not spawn_err.is_empty():
		return spawn_err
	if profiles.size() != SHOPPERS or profiles.has(null):
		return "请配置七份有效的 NPC 偏好"
	return ""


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
		npc.checkout_value_factor = _checkout_value_factor()
		npc.round_time_left = time_left


func _physics_process(delta: float) -> void:
	remaining -= delta
	if phase == Phase.SHOPPING and remaining > 0.000001:
		if four_player:
			if not _four_player_refreshed and remaining <= ROUND_SECONDS - FOUR_PLAYER_REFRESH_ELAPSED + 0.000001:
				_four_player_refreshed = true
				if spawner and spawner.enable_shelves and spawner.shelf_generator:
					var added := spawner.shelf_generator.refresh_goods()
					show_round_event(RoundEvent.EMERGENCY_RESTOCK, "货架换货！已刷新 %d 件商品" % added)
			if enable_round_events and _round_event != RoundEvent.PROMO_EGGS and remaining <= RANDOM_EVENT_LEFT + 0.000001:
				_activate_round_event(RoundEvent.PROMO_EGGS)
		elif enable_round_events and _round_event == RoundEvent.NONE and remaining <= RANDOM_EVENT_LEFT + 0.000001:
			var event := rng.randi_range(RoundEvent.PROMO_EGGS, RoundEvent.EARLY_CLOSING) as RoundEvent
			_activate_round_event(event)
		_sync_contestants_market_state()
		if spawner:
			spawner.step_cart_spawner(delta, rng, floor_rect, obstacle_bounds, shoppers)
		_step_checkout()
		_step_checkout_note(delta)
		_check_player_zone()
	if remaining <= 0.000001:
		if phase == Phase.READY:
			phase = Phase.SHOPPING
			remaining = ROUND_SECONDS
			if hud:
				hud.set_broadcast_text("今日特价，手慢无！")
			_sync_contestants_market_state()
			round_music.play()
			_assign_opening_zones()
			for npc in contestants:
				npc.active = true
			if player:
				player.allow_ready_charge = false
				player.freeze = false
			if lan_market:
				lan_market.open_market()
		else:
			finish_round()
	update_clock()
	_sync_hud()


func _assign_opening_zones() -> void:
	if contestants.is_empty() or not spawn_rect.has_area():
		return
	var zones: Array[Dictionary] = contestants[0].market_zones
	if zones.size() < 3:
		return
	var entrance := to_global(spawn_rect.get_center())
	var order := range(zones.size())
	order.sort_custom(func(a: int, b: int) -> bool:
		var distance_a := entrance.distance_squared_to((zones[a].rect as Rect2).get_center())
		var distance_b := entrance.distance_squared_to((zones[b].rect as Rect2).get_center())
		if not is_equal_approx(distance_a, distance_b):
			return distance_a > distance_b
		return float(zones[a].avg_savings_cents) > float(zones[b].avg_savings_cents))
	var scouts: Array[Npc] = contestants.duplicate()
	scouts.sort_custom(func(a: Npc, b: Npc) -> bool:
		if not is_equal_approx(a.preference.value_bias, b.preference.value_bias):
			return a.preference.value_bias > b.preference.value_bias
		return a.get_index() < b.get_index())
	var count := mini(scouts.size(), maxi(2, ceili(scouts.size() * 0.5)))
	var capacity := [ceili(count * 0.5), floori(count * 0.5)]
	for index in count:
		var npc := scouts[index]
		var side := -1
		var shortest := INF
		for candidate in 2:
			if capacity[candidate] <= 0:
				continue
			var center := (zones[order[candidate]].rect as Rect2).get_center()
			var distance := npc.global_position.distance_squared_to(center)
			if distance < shortest:
				shortest = distance
				side = candidate
		npc.opening_zone_index = order[side]
		capacity[side] -= 1


func _activate_round_event(event: RoundEvent) -> void:
	_round_event = event
	var announcement := ""
	match event:
		RoundEvent.PROMO_EGGS:
			_spawn_promo_eggs()
			announcement = "特价 EDG 蛋！主干道尽头开抢" if four_player else "特价 EDG 蛋！中央蛋台开抢"
		RoundEvent.EMERGENCY_RESTOCK:
			var added := 0
			if spawner and spawner.enable_shelves and spawner.shelf_generator:
				added = spawner.shelf_generator.restock()
			announcement = "紧急补货！货架补上 %d 件" % added if added > 0 else "紧急补货！货架库存充足"
		RoundEvent.EARLY_CLOSING:
			remaining = minf(remaining, EARLY_CLOSING_LEFT)
			announcement = "提前打烊！限时结算 ×%.2f" % EARLY_CLOSING_FACTOR
	show_round_event(event, announcement)


func show_round_event(event: RoundEvent, announcement: String) -> void:
	_round_event = event
	event_announcement = announcement
	if hud:
		hud.set_early_closing(event == RoundEvent.EARLY_CLOSING)
		hud.show_event_broadcast(announcement)
	if event_alert:
		event_alert.play()


func _spawn_promo_eggs() -> void:
	if not items:
		return
	var promo := round_layout.promo_rect
	var table_front := promo.get_center() + Vector2(0, promo.size.y * 0.22)
	for x in [-32.0, 0.0, 32.0]:
		var egg := MarketCharacter.Interaction.spawn_in(items, PROMO_EGG, to_global(table_front + Vector2(x, 0)))
		egg.ground_bounds = global_transform * floor_rect.grow(-16.0)
		egg.shelf_bound = true
		egg.freeze = true
		egg.collision_layer = 0
		egg.collision_mask = 0


func _check_player_zone() -> void:
	if not player or not hud:
		return
	var map_position := to_local(player.global_position)
	for zone in round_layout.zones:
		if zone.rect.has_point(map_position):
			if zone != _last_announced_zone:
				_last_announced_zone = zone
				hud.show_zone_name(ZONE_NAMES[zone.shelf_data.category])
			return


## 把剩余时间和累计收益同步到对局 HUD。
func _sync_hud() -> void:
	if hud == null:
		return
	# 准备阶段显示整局时长 60s，开抢后再走真实倒计时。
	hud.set_time(ROUND_SECONDS if phase == Phase.READY else remaining)
	if phase == Phase.READY:
		# 在准备阶段末尾露出 0，不延长准备时间。
		var seconds := 0 if remaining <= READY_ZERO_SECONDS else ceili(remaining)
		hud.set_broadcast_text("%ds后准备开抢！手慢无！" % seconds)
	if player:
		hud.set_income(player.settled_score_cents)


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


## 收银倍率由串车加成和当前活动修正相乘。
func checkout_multiplier(cart_count: int) -> float:
	return _chain_multiplier(cart_count) * _checkout_value_factor()


func _chain_multiplier(cart_count: int) -> float:
	return 1.0 + chain_bonus_rate * float(maxi(1, cart_count) - 1)


func _checkout_value_factor() -> float:
	return EARLY_CLOSING_FACTOR if _round_event == RoundEvent.EARLY_CLOSING else 1.0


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
	var cargo := shopper.cart.all_held_items()
	var item_count := cargo.size()
	shopper.cart.clear_cargo()
	var event_adjustment := score - roundi(float(base) * _chain_multiplier(cart_count))
	shopper.add_settlement(base, score, item_count, cargo, event_adjustment)
	if shopper is Npc:
		(shopper as Npc).on_checkout_settled()
	if shopper == player:
		_checkout_note_left = 2.0
		if checkout_note:
			checkout_note.text = "收银 +¥%.2f　×%.2f（%d 车）" % [score / 100.0, multiplier, cart_count]
			checkout_note.show()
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
		Phase.FINISHED: clock_label.text = "已打烊　·　R / Start 再来一局" if player and not lan_market else "已打烊"


func _unhandled_input(event: InputEvent) -> void:
	if not lan_market and player and phase == Phase.FINISHED and event.is_action_pressed(&"restart_round"):
		get_viewport().set_input_as_handled()
		get_tree().reload_current_scene()


func finish_round() -> void:
	freeze_round()
	collect_rankings()
	if lan_market:
		lan_market.finish_game(results_data)
		return
	show_solo_result()


func freeze_round() -> void:
	phase = Phase.FINISHED
	if hud and hud.has_method("set_pause_enabled"):
		hud.set_pause_enabled(false)
		hud.set_early_closing(false)
	if event_alert:
		event_alert.stop()
	round_music.stop()
	remaining = 0
	set_physics_process(false)
	for npc in contestants:
		npc.active = false
		npc.set_action(Npc.Action.DONE)
	if lan_market:
		lan_market.freeze_players()
	elif player:
		player.allow_ready_charge = false
		player.freeze = true
		player.linear_velocity = Vector2.ZERO
		player.cancel_charge()
		player.cart.cancel_use()
	if spawner:
		spawner.freeze_round_entities()


func collect_rankings() -> void:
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
		var ranking_id: int = lan_market.ranking_id(shopper) if lan_market else shopper.get_index()
		var record := shopper.settlement_record(ranking_id)
		if lan_market and shopper is Player:
			record["nickname"] = lan_market.display_name(ranking_id)
		var nickname: String = record.get("nickname", "玩家（你）")
		rows.append("%d　%s　¥%.2f" % [rank, nickname, cents / 100.0])
		record["rank"] = rank
		record["nickname"] = nickname
		results_data.append(record)
		previous = cents
	results.text = "\n".join(rows)
	results.show()
	arrange_captions()


func show_solo_result() -> void:
	if player:
		var score := player.settled_score_cents
		var record_mode := RecordStore.Mode.FOUR_PLAYERS if four_player else RecordStore.Mode.EIGHT_PLAYERS
		var has_next := (score > 0 and result_scene != null) or (score <= 0 and failure_scene != null)
		if receipt_scene and has_next:
			var receipt := receipt_scene.instantiate()
			receipt.apply_summary_from_character(player)
			receipt.set_rankings(results_data, player.get_index())
			receipt.next_scene = result_scene if score > 0 else failure_scene
			if four_player:
				receipt.replay_scene = scene_file_path
			results.hide()
			if score > 0:
				var record: Dictionary = RecordStore.submit(score, RecordStore.SAVE_PATH, record_mode)
				receipt.best_cents = int(record.get("best", score))
				receipt.new_record = bool(record.get("new_record", false))
			_show_result_overlay(receipt)
		elif score > 0 and result_scene:
			var record: Dictionary = RecordStore.submit(score, RecordStore.SAVE_PATH, record_mode)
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
		var marker: Label = player_marker if shopper == player else (lan_market.name_tag(shopper) if lan_market else null)
		if marker:
			var transform := shopper.get_global_transform_with_canvas()
			marker.scale = Vector2.ONE / transform.get_scale()
			var top := Vector2(body.get_center().x - marker.size.x * 0.5, body.position.y - marker.size.y - 4)
			marker.position = transform.affine_inverse() * top
			occupied.append(Rect2(top, marker.size))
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

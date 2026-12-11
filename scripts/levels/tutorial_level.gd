extends Node2D
## 新手教学关卡，最后安排一场限时模拟抢购。

const Npc := preload("res://scripts/characters/npc_grandma/npc_grandma.gd")
const Player := preload("res://scripts/characters/player.gd")
const Profile := preload("res://scripts/characters/npc_grandma/npc_preference.gd")
const ItemData := preload("res://scripts/items/shop_item/shop_item_data.gd")
const Item := preload("res://scripts/items/shop_item/shop_item.gd")
const Interaction := preload("res://scripts/characters/shop_interaction/shop_interaction.gd")
const Catalog := preload("res://scripts/items/item_catalog.gd")
const Navigation := preload("res://scripts/characters/npc_grandma/market_navigation.gd")
const RecordStore := preload("res://scripts/data/records.gd")
const NPC_SCENE := preload("res://scenes/characters/npc_grandma.tscn")
const WATERMELON_TEMPLATE: ItemData = preload("res://resources/items/watermelon.res")

enum Phase { TUTORIAL, SHOPPING, FINISHED }
enum Step {
	MOVE,
	DASH,
	PICK_LETTUCE,
	DROP_LETTUCE,
	THROW_HIT_NPC,
	WAIT_NPC_RECOVER,
	REPICK_LETTUCE,
	THROW_HEAVY,
	RAM_NPC,
	LINK_BOTH_FOR_CUT_ALL,
	LINK_BOTH_FOR_CUT_PART,
	PREPARE_CHECKOUT,
	CHECKOUT_ROUND,
	DONE,
}
enum Lesson { MOVE, DASH, PICKUP, DROP, THROW, THROW_HEAVY, RAM, LINK, CUT_ALL, CUT_TAIL, CHECKOUT }

const MOVE_DISTANCE := 120.0
const MIN_DASH_CHARGE := 0.3
const LESSON_GAP_SECONDS := 0.3
const CHECKOUT_READY_SECONDS := 3.0
const CHECKOUT_SECONDS := 40.0
const TUTORIAL_GOODS_COUNT := 24
const DEFAULT_SPAWN := Vector2(1740.0, 1024.0)
const TUTORIAL_SCENE_PATH := "res://scenes/levels/tutorial_level.tscn"
const LESSON_FEEDBACK := {
	Lesson.MOVE: ["移动购物车", preload("res://asserts/audio/tutorial/move.wav")],
	Lesson.DASH: ["蓄力冲刺", preload("res://asserts/audio/tutorial/dash.wav")],
	Lesson.PICKUP: ["拾取商品", preload("res://asserts/audio/tutorial/pickup.wav")],
	Lesson.DROP: ["放下商品", preload("res://asserts/audio/tutorial/drop.wav")],
	Lesson.THROW: ["投掷商品", preload("res://asserts/audio/tutorial/throw.wav")],
	Lesson.THROW_HEAVY: ["重物投掷", preload("res://asserts/audio/tutorial/throw_heavy.wav")],
	Lesson.RAM: ["冲撞对手", preload("res://asserts/audio/tutorial/ram.wav")],
	Lesson.LINK: ["挂接购物车", preload("res://asserts/audio/tutorial/link.wav")],
	Lesson.CUT_ALL: ["断开全部副车", preload("res://asserts/audio/tutorial/cut_all.wav")],
	Lesson.CUT_TAIL: ["断开尾车", preload("res://asserts/audio/tutorial/cut_tail.wav")],
	Lesson.CHECKOUT: ["结账", preload("res://asserts/audio/tutorial/checkout.wav")],
}

@export_group("场地与生成")
@export var arena_size := Vector2i(1920, 2048)
@export var random_seed: int = 1001
@export var player_spawn := DEFAULT_SPAWN
@export var checkout_rect := Rect2(1472, 1120, 416, 320)
@export_range(0.0, 1.0, 0.01) var chain_bonus_rate := 0.1
@export var npc_profile: Profile
@export var companion_profile: Profile

@export_group("场景节点")
@export var spawner: MarketSpawner
@export var walls: ArenaWalls
@export var navigation_sources: Array[Node2D]
@export var hud: Control
@export var clock_label: Label
@export var results: Label
@export var camera: Camera2D
@export var round_music: AudioStreamPlayer
@export var player: Player
@export var player_status: Label
@export var player_marker: Label
@export var checkout_note: Label
@export var lesson_voice: AudioStreamPlayer
@export var objective_indicator: Node2D
@export var objective_arrow: Sprite2D
@export var objective_label: Label

@export_group("结算界面")
@export var receipt_scene: PackedScene = preload("res://scenes/ui/checkout_receipt.tscn")
@export var result_scene: PackedScene
@export var failure_scene: PackedScene

var phase := Phase.TUTORIAL
var step := Step.MOVE
var remaining := CHECKOUT_SECONDS
var rng := RandomNumberGenerator.new()
var floor_rect: Rect2
var navigation := Navigation.new()
var tutorial_npc: Npc
var companion_npc: Npc
var shoppers: Array[MarketCharacter] = []
var lettuce_item: Item
var watermelon_item: Item
var tutorial_carts: Array[MarketCart] = []
var results_data: Array[Dictionary] = []

var _move_origin := Vector2.ZERO
var _dash_warning := false
var _drop_warning := false
var _throw_missed := false
var _valid_watermelon_throw := false
var _ram_warning := false
var _cut_all_warning := false
var _cut_part_warning := false
var _lesson_pending := false
var _lesson_left := 0.0
var _next_step := Step.MOVE
var _has_learned_link := false
var _checkout_ready_left := 0.0
var _checkout_inside: Dictionary = {}
var _checkout_note_left := 0.0
var _lettuce_data: ItemData
var _watermelon_data: ItemData

## 最近一次输入来自手柄时提示手柄键位，否则提示键鼠键位。
var _gamepad := false

var items: Node2D:
	get: return spawner.items_parent if spawner else null
var carts: Node2D:
	get: return spawner.carts_parent if spawner else null


func _ready() -> void:
	floor_rect = Rect2(Vector2.ZERO, Vector2(arena_size))
	var map_camera := get_node_or_null("Map/Camera2D") as Camera2D
	if map_camera:
		map_camera.enabled = false
	if not spawner:
		spawner = get_node_or_null("MarketSpawner") as MarketSpawner
	if walls:
		walls.fit_rect(floor_rect)
	if random_seed == 0:
		rng.randomize()
	else:
		rng.seed = random_seed
	if spawner:
		spawner.configure(random_seed, self)
		spawner.generate_shelves(random_seed, rng)
	_load_training_items()
	_setup_player()
	_setup_hud()
	camera.limit_left = -96
	camera.limit_top = -96
	camera.limit_right = arena_size.x + 96
	camera.limit_bottom = arena_size.y + 96
	camera.make_current()
	camera.force_update_scroll()
	camera.reset_smoothing()
	update_player_status()
	_enter_step(Step.MOVE)


func _setup_player() -> void:
	if not player:
		return
	player.position = player_spawn
	player.reset_physics_interpolation()
	player.freeze = false
	player.allow_ready_charge = false
	player.cart.items_parent = items
	player.cart.spill_rng = rng
	player.cart.ground_bounds = global_transform * floor_rect.grow(-16)
	if player.cart_train:
		player.cart_train.carts_parent = carts
		player.cart_train.sub_carts_changed.connect(_on_player_carts_changed)
		player.cart_train.cut_all_triggered.connect(_on_player_cut_all)
		player.cart_train.cut_trailing_triggered.connect(_on_player_cut_trailing)
	player.cart.inventory_changed.connect(update_player_status)
	player.cart.item_picked_up.connect(_on_player_picked_up)
	player.cart.item_dropped.connect(_on_player_dropped)
	player.cart.item_thrown.connect(_on_player_thrown)
	player.cart.throw_mode_changed.connect(_refresh_prompt)
	player.launched.connect(_on_player_launched)
	player.stun_started.connect(update_player_status)
	player.stun_ended.connect(update_player_status)
	player.recovery_ended.connect(update_player_status)


func _setup_hud() -> void:
	if clock_label:
		clock_label.hide()
	if results:
		results.hide()
	if checkout_note:
		checkout_note.hide()
	if hud:
		hud.set_tutorial_broadcast_mode(true)
		hud.set_round_hud_visible(false)
		hud.set_time(CHECKOUT_SECONDS)
		hud.set_income(0)
		hud.set_cart_chain(0)


func _load_training_items() -> void:
	for entry in Catalog.load_items():
		match entry.item_name:
			"生菜": _lettuce_data = entry
			"西瓜": _watermelon_data = entry
	if not _lettuce_data:
		_lettuce_data = ItemData.new()
		_lettuce_data.item_name = "生菜"
		_lettuce_data.price = 70
		_lettuce_data.discount_percent = 40
		_lettuce_data.weight = 0.8
	if not _watermelon_data:
		_watermelon_data = WATERMELON_TEMPLATE.duplicate()
		_watermelon_data.slots = 1
		_watermelon_data.price = 110
		_watermelon_data.discount_percent = 50
		_watermelon_data.weight = 5.0


func _enter_step(next_step: Step) -> void:
	step = next_step
	player.action_input_locked = step in [Step.WAIT_NPC_RECOVER, Step.PREPARE_CHECKOUT]
	_dash_warning = false
	_drop_warning = false
	_throw_missed = false
	_ram_warning = false
	_cut_all_warning = false
	_cut_part_warning = false
	match step:
		Step.MOVE:
			_move_origin = player.global_position
		Step.DASH:
			pass
		Step.PICK_LETTUCE:
			_spawn_lettuce_near_player()
		Step.DROP_LETTUCE:
			pass
		Step.THROW_HIT_NPC:
			_spawn_tutorial_npc()
			_ensure_lettuce_available()
		Step.REPICK_LETTUCE:
			_ensure_lettuce_available()
		Step.THROW_HEAVY:
			player.cart.set_throw_mode(Interaction.ThrowMode.CHEAPEST)
			watermelon_item = player.cart.spawn_item(_watermelon_data, player.cart.global_position)
			player.cart.try_pick_up(watermelon_item)
		Step.RAM_NPC:
			if is_instance_valid(tutorial_npc):
				tutorial_npc.recovery_left = 0.0
				tutorial_npc.allow_item_stun = false
				tutorial_npc.allow_ram_stun = true
		Step.LINK_BOTH_FOR_CUT_ALL:
			_despawn_tutorial_npc()
			_cleanup_training_items()
			_spawn_two_carts()
		Step.LINK_BOTH_FOR_CUT_PART:
			_clear_cart_cooldowns()
		Step.PREPARE_CHECKOUT:
			_checkout_ready_left = CHECKOUT_READY_SECONDS
		Step.CHECKOUT_ROUND:
			_start_checkout_round()
	_refresh_prompt()


func _complete_lesson(lesson: Lesson, next_step: Step) -> void:
	if _lesson_pending:
		return
	var feedback: Array = LESSON_FEEDBACK[lesson]
	var stream: AudioStream = feedback[1]
	_lesson_left = stream.get_length() + LESSON_GAP_SECONDS
	_lesson_pending = true
	_next_step = next_step
	if phase == Phase.TUTORIAL:
		player.action_input_locked = true
	if lesson_voice:
		lesson_voice.stream = stream
		lesson_voice.play()
	if hud:
		hud.set_broadcast_text("恭喜你学会了%s！" % feedback[0])


func _input(event: InputEvent) -> void:
	var gamepad := event is InputEventJoypadButton or event is InputEventJoypadMotion
	var keyboard := event is InputEventKey or event is InputEventMouseButton
	if gamepad == _gamepad or (not gamepad and not keyboard):
		return
	_gamepad = gamepad
	_refresh_prompt()


func _hint(keyboard_text: String, gamepad_text: String) -> String:
	return gamepad_text if _gamepad else keyboard_text


func _refresh_prompt() -> void:
	if not hud or _lesson_pending:
		return
	var text := ""
	match step:
		Step.MOVE:
			text = _hint("欢迎来到超市！用 WASD 移动购物车，按 ESC 暂停",
				"欢迎来到超市！用左摇杆移动购物车，按 Start 暂停")
		Step.DASH:
			if _dash_warning:
				text = _hint("蓄力不足！长按空格蓄力，用鼠标瞄准，松手冲刺",
					"蓄力不足！长按 LT 蓄力，用右摇杆瞄准，松手冲刺")
			else:
				text = _hint("长按空格蓄力，用鼠标瞄准，松手冲刺！",
					"长按 LT 蓄力，用右摇杆瞄准，松手冲刺！")
		Step.PICK_LETTUCE:
			text = _hint("地上出现了一颗生菜！用鼠标左键点击将它拾取",
				"地上出现了一颗生菜！按 A / X 将它拾取")
		Step.DROP_LETTUCE:
			if _drop_warning:
				if player.cart.held_items.is_empty():
					text = _hint("刚才扔出了生菜！重新捡起它，再短按鼠标右键放下",
						"刚才扔出了生菜！按 A / X 重新捡起它，再短按 RT 放下")
				else:
					text = _hint("请短按鼠标右键放下生菜", "请短按 RT 放下生菜")
			else:
				text = _hint("短按鼠标右键，把生菜放到地上", "短按 RT，把生菜放到地上")
		Step.THROW_HIT_NPC:
			if player.cart.held_items.is_empty():
				if _throw_missed:
					text = _hint("没砸中！捡起生菜，长按鼠标右键蓄力，瞄准老奶后松手投掷",
						"没砸中！按 A / X 捡起生菜，长按 RT 蓄力，瞄准老奶后松手投掷")
				else:
					text = _hint("重新捡起生菜，长按鼠标右键蓄力，瞄准老奶后松手投掷",
						"按 A / X 重新捡起生菜，长按 RT 蓄力，瞄准老奶后松手投掷")
			else:
				text = _hint("长按鼠标右键蓄力，瞄准老奶后松手投掷。按 Tab 可切换投掷模式",
					"长按 RT 蓄力，瞄准老奶后松手投掷。按 RB 可切换投掷模式")
		Step.WAIT_NPC_RECOVER:
			text = "等老奶从眩晕中恢复"
		Step.REPICK_LETTUCE:
			text = "把刚才扔出的生菜捡回来。用鼠标左键点击，或靠近后按 A / X"
		Step.THROW_HEAVY:
			if is_instance_valid(watermelon_item) and watermelon_item.in_flight:
				text = "西瓜已扔出！"
			elif _watermelon_data not in player.cart.held_items:
				text = "捡回西瓜，再用重物优先模式瞄准老奶重试"
			elif _lettuce_data not in player.cart.held_items:
				text = "先捡回生菜，让背包同时装着生菜和西瓜"
			elif player.cart.throw_mode != Interaction.ThrowMode.HEAVIEST:
				text = "背包里有生菜和西瓜。按 Tab / RB 切换到「重物优先」，选中西瓜"
			else:
				text = "已选中西瓜！靠近老奶，长按鼠标右键 / RT 蓄力后瞄准投掷"
		Step.RAM_NPC:
			if _ram_warning:
				text = _hint("请用购物车高速冲撞老奶（可用空格冲刺），不要向她投掷商品",
					"请用购物车高速冲撞老奶（可用 LT 冲刺），不要向她投掷商品")
			else:
				text = "趁现在！用冲刺或高速驾驶撞向老奶，再次撞晕她！"
		Step.LINK_BOTH_FOR_CUT_ALL:
			var count := player.cart_train.sub_carts.size() if player.cart_train else 0
			if _cut_all_warning:
				text = _hint("短按只会断开尾车。请重新挂满两辆空车，再长按 Q 断开全部副车",
					"短按只会断开尾车。请重新挂满两辆空车，再长按十字键下断开全部副车")
			elif count < 2:
				text = _hint("鼠标左键点击空车，挂上两辆副车（%d/2）" % count,
					"按 A / X 挂上两辆副车（%d/2）" % count)
			else:
				text = _hint("已挂上两辆副车！长按 Q，断开全部副车",
					"已挂上两辆副车！长按十字键下，断开全部副车")
		Step.LINK_BOTH_FOR_CUT_PART:
			var count := player.cart_train.sub_carts.size() if player.cart_train else 0
			if _cut_part_warning and count < 2:
				text = _hint("重新挂满两辆空车（%d/2），再短按 Q，只断开最后一节尾车" % count,
					"重新挂满两辆空车（%d/2），再短按十字键下，只断开最后一节尾车" % count)
			elif count < 2:
				text = _hint("鼠标左键点击空车，重新挂满两辆副车（%d/2）" % count,
					"按 A / X 重新挂满两辆副车（%d/2）" % count)
			else:
				text = _hint("短按 Q，只断开最后一节尾车", "短按十字键下，只断开最后一节尾车")
		Step.PREPARE_CHECKOUT:
			text = "模拟抢购 %d 秒后开始！拿到商品后去右侧收银处结账" % ceili(_checkout_ready_left)
		Step.CHECKOUT_ROUND:
			if player.checkout_count > 0:
				text = "结账成功！倒计时结束前可继续与竞争老奶抢购并前往收银处"
			else:
				text = "货架已补货！抢在竞争老奶前拾取商品并开进右侧收银处结账（限时 40 秒）"
		Step.DONE:
			text = "教学结束！"
	hud.set_broadcast_text(text)


func _safe_ground_point(desired: Vector2, radius := 18.0) -> Vector2:
	var clamped := desired.clamp(floor_rect.position + Vector2(64, 64), floor_rect.end - Vector2(64, 64))
	var space := get_world_2d().direct_space_state
	var shape := CircleShape2D.new()
	shape.radius = radius
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = shape
	query.collision_mask = 1 | (1 << 3)
	var offsets: Array[Vector2] = [
		Vector2.ZERO,
		Vector2(-80, 0), Vector2(80, 0),
		Vector2(0, -64), Vector2(0, 64),
		Vector2(-140, 0), Vector2(140, 0),
		Vector2(-80, -64), Vector2(-80, 64),
		Vector2(80, -64), Vector2(80, 64),
	]
	for offset in offsets:
		var candidate := (clamped + offset).clamp(floor_rect.position + Vector2(64, 64), floor_rect.end - Vector2(64, 64))
		query.transform = Transform2D(0.0, to_global(candidate))
		if space.intersect_shape(query, 1).is_empty():
			return candidate
	return Vector2(clampf(clamped.x, 200.0, 1400.0), 1024.0)


func _spawn_training_item(data: ItemData) -> Item:
	var local_player := to_local(player.global_position)
	var offset := Vector2(-100.0, 0.0) if local_player.x > 320.0 else Vector2(100.0, 0.0)
	var pos := _safe_ground_point(local_player + offset, 16.0)
	return player.cart.spawn_item(data, to_global(pos))


func _spawn_lettuce_near_player() -> void:
	if not is_instance_valid(lettuce_item) or lettuce_item.is_queued_for_deletion():
		lettuce_item = _spawn_training_item(_lettuce_data)


func _ensure_lettuce_available() -> void:
	if _lettuce_data in player.cart.held_items:
		return
	_spawn_lettuce_near_player()


func _cleanup_training_items() -> void:
	if is_instance_valid(lettuce_item) and not lettuce_item.is_queued_for_deletion():
		lettuce_item.queue_free()
	lettuce_item = null
	watermelon_item = null
	if items:
		for child in items.get_children():
			var item := child as Item
			if item and not item.shelf_bound and not item.is_queued_for_deletion():
				item.queue_free()
	if player and not player.cart.held_items.is_empty():
		player.cart.clear_cargo()


func _spawn_tutorial_npc() -> void:
	_despawn_tutorial_npc()
	var npc: Npc = NPC_SCENE.instantiate()
	npc.preference = npc_profile
	npc.stationary_dummy = true
	npc.recovery_seconds = 0.0
	npc.allow_item_stun = true
	npc.allow_ram_stun = false
	npc.ram_rng.seed = hash([rng.seed, 99])
	var local_player := to_local(player.global_position)
	var offset := Vector2(-140.0, 0.0) if local_player.x > 320.0 else Vector2(140.0, 0.0)
	npc.position = _safe_ground_point(Vector2(local_player.x + offset.x, clampf(local_player.y, 940.0, 1080.0)), 22.0)
	npc.cart.items_parent = items
	npc.cart.spill_rng = rng
	npc.cart.ground_bounds = global_transform * floor_rect.grow(-16)
	npc.hit_stunned.connect(_on_npc_hit_stunned)
	npc.ram_stunned.connect(_on_npc_ram_stunned)
	add_child(npc)
	npc.active = true
	tutorial_npc = npc


func _despawn_tutorial_npc() -> void:
	if is_instance_valid(tutorial_npc):
		tutorial_npc.active = false
		tutorial_npc.queue_free()
	tutorial_npc = null


func _spawn_two_carts() -> void:
	for existing in tutorial_carts:
		if is_instance_valid(existing):
			existing.queue_free()
	tutorial_carts.clear()
	if not spawner:
		return
	var local_player := to_local(player.global_position)
	var base_x := local_player.x - 110.0 if local_player.x > 340.0 else local_player.x + 110.0
	var offsets := [Vector2(0.0, -56.0), Vector2(0.0, 56.0)]
	for offset in offsets:
		var pos := _safe_ground_point(Vector2(base_x, clampf(local_player.y + offset.y, 920.0, 1120.0)), 20.0)
		var sub_cart := spawner.spawn_free_cart(to_global(pos))
		if sub_cart:
			tutorial_carts.append(sub_cart)


func _clear_cart_cooldowns() -> void:
	for sub_cart in tutorial_carts:
		if is_instance_valid(sub_cart):
			sub_cart.clear_reattach_cooldown()


func _start_checkout_round() -> void:
	phase = Phase.SHOPPING
	remaining = CHECKOUT_SECONDS
	_checkout_inside.clear()
	if hud:
		hud.set_round_hud_visible(true)
		hud.set_time(remaining)
		hud.set_income(player.settled_score_cents)
	if spawner:
		spawner.populate_goods(TUTORIAL_GOODS_COUNT)
	_spawn_companion_npc()
	if round_music:
		round_music.play()
	_sync_hud()


func _global_checkout_rect() -> Rect2:
	return Rect2(to_global(checkout_rect.position), checkout_rect.size) if checkout_rect.has_area() else Rect2()


func _spawn_companion_npc() -> void:
	if is_instance_valid(companion_npc):
		companion_npc.active = false
		companion_npc.queue_free()
	shoppers = [player]
	var npc: Npc = NPC_SCENE.instantiate()
	npc.preference = companion_profile if companion_profile else npc_profile
	npc.stationary_dummy = false
	npc.ram_rng.seed = hash([rng.seed, 1])
	npc.rivals = shoppers
	npc.navigation = navigation
	npc.checkout_rect = _global_checkout_rect()
	npc.chain_bonus_rate = chain_bonus_rate
	npc.round_time_left = CHECKOUT_SECONDS
	npc.market_zones = spawner.zone_summaries() if spawner else []
	npc.cart.items_parent = items
	npc.cart.spill_rng = rng
	npc.cart.ground_bounds = global_transform * floor_rect.grow(-16)
	if npc.cart_train:
		npc.cart_train.carts_parent = carts
	var spawn_candidate := Vector2(1740.0, 960.0)
	if player and to_local(player.global_position).distance_to(spawn_candidate) < 80.0:
		spawn_candidate = Vector2(1580.0, 960.0)
	npc.position = _safe_ground_point(spawn_candidate, 22.0)
	navigation.build(global_transform * floor_rect, npc.cart_radius(), navigation_sources, npc.collision_mask)
	shoppers.append(npc)
	add_child(npc)
	npc.active = true
	companion_npc = npc


func _on_player_launched(_direction: Vector2, strength: float) -> void:
	if step != Step.DASH:
		return
	if strength >= MIN_DASH_CHARGE:
		_complete_lesson(Lesson.DASH, Step.PICK_LETTUCE)
	else:
		_dash_warning = true
		_refresh_prompt()


func _on_player_picked_up(data: ItemData) -> void:
	if data == _lettuce_data:
		lettuce_item = null
	elif data == _watermelon_data:
		watermelon_item = null
	if step == Step.PICK_LETTUCE:
		_complete_lesson(Lesson.PICKUP, Step.DROP_LETTUCE)
	elif step == Step.DROP_LETTUCE:
		_refresh_prompt()
	elif step == Step.THROW_HIT_NPC:
		_throw_missed = false
		_refresh_prompt()
	elif step == Step.REPICK_LETTUCE and data == _lettuce_data:
		_enter_step(Step.THROW_HEAVY)
	elif step == Step.THROW_HEAVY:
		_refresh_prompt()


func _on_player_dropped(data: ItemData, spawned: Item) -> void:
	if data == _lettuce_data:
		lettuce_item = spawned
	elif data == _watermelon_data:
		watermelon_item = spawned
	if step == Step.DROP_LETTUCE:
		_complete_lesson(Lesson.DROP, Step.THROW_HIT_NPC)
	elif step in [Step.THROW_HIT_NPC, Step.THROW_HEAVY]:
		_refresh_prompt()


func _on_player_thrown(thrown: Item) -> void:
	if thrown.data == _lettuce_data:
		lettuce_item = thrown
	elif thrown.data == _watermelon_data:
		watermelon_item = thrown
		_valid_watermelon_throw = step == Step.THROW_HEAVY \
			and player.cart.throw_mode == Interaction.ThrowMode.HEAVIEST and _lettuce_data in player.cart.held_items
	if step == Step.DROP_LETTUCE:
		_drop_warning = true
		_refresh_prompt()
	elif step == Step.THROW_HIT_NPC:
		_throw_missed = true
		_refresh_prompt()
	elif step == Step.THROW_HEAVY:
		_refresh_prompt()
	elif step == Step.RAM_NPC:
		_ram_warning = true
		_refresh_prompt()


func _on_npc_hit_stunned(data: ItemData) -> void:
	if step == Step.THROW_HIT_NPC and data == _lettuce_data:
		_enter_step(Step.WAIT_NPC_RECOVER)
		_complete_lesson(Lesson.THROW, Step.REPICK_LETTUCE)
	elif step == Step.THROW_HEAVY and data == _watermelon_data and _valid_watermelon_throw:
		_enter_step(Step.WAIT_NPC_RECOVER)
		_complete_lesson(Lesson.THROW_HEAVY, Step.RAM_NPC)


func _on_npc_ram_stunned(rammer: MarketCharacter) -> void:
	if step == Step.RAM_NPC and rammer == player:
		_enter_step(Step.WAIT_NPC_RECOVER)
		_complete_lesson(Lesson.RAM, Step.LINK_BOTH_FOR_CUT_ALL)


func _on_player_carts_changed() -> void:
	if step == Step.LINK_BOTH_FOR_CUT_ALL:
		if player.cart_train and player.cart_train.sub_carts.size() >= 2:
			_cut_all_warning = false
			if not _has_learned_link:
				_has_learned_link = true
				_complete_lesson(Lesson.LINK, step)
		_refresh_prompt()
	elif step == Step.LINK_BOTH_FOR_CUT_PART:
		if player.cart_train and player.cart_train.sub_carts.size() >= 2:
			_cut_part_warning = false
		_refresh_prompt()
	_sync_hud()


func _on_player_cut_all() -> void:
	if step == Step.LINK_BOTH_FOR_CUT_ALL:
		if _has_learned_link:
			_complete_lesson(Lesson.CUT_ALL, Step.LINK_BOTH_FOR_CUT_PART)
		else:
			_clear_cart_cooldowns()
	elif step == Step.LINK_BOTH_FOR_CUT_PART:
		_clear_cart_cooldowns()
		_cut_part_warning = true
		_refresh_prompt()


func _on_player_cut_trailing(kept_count: int) -> void:
	if step == Step.LINK_BOTH_FOR_CUT_ALL:
		_clear_cart_cooldowns()
		_cut_all_warning = true
		_refresh_prompt()
	elif step == Step.LINK_BOTH_FOR_CUT_PART:
		if kept_count == 1:
			_complete_lesson(Lesson.CUT_TAIL, Step.PREPARE_CHECKOUT)
		else:
			_clear_cart_cooldowns()
			_cut_part_warning = true
			_refresh_prompt()


func _physics_process(delta: float) -> void:
	if _lesson_pending:
		_step_lesson(delta)
		if phase == Phase.TUTORIAL:
			return
	match step:
		Step.MOVE:
			if player and player.global_position.distance_to(_move_origin) >= MOVE_DISTANCE:
				_complete_lesson(Lesson.MOVE, Step.DASH)
		Step.PICK_LETTUCE, Step.DROP_LETTUCE, Step.THROW_HIT_NPC, Step.REPICK_LETTUCE:
			_ensure_lettuce_available()
		Step.THROW_HEAVY:
			_ensure_lettuce_available()
			if _watermelon_data not in player.cart.held_items:
				if not is_instance_valid(watermelon_item) or watermelon_item.is_queued_for_deletion():
					watermelon_item = _spawn_training_item(_watermelon_data)
			_refresh_prompt()
		Step.PREPARE_CHECKOUT:
			_checkout_ready_left = maxf(0.0, _checkout_ready_left - delta)
			if _checkout_ready_left <= 0.000001:
				_enter_step(Step.CHECKOUT_ROUND)
			else:
				_refresh_prompt()
		Step.CHECKOUT_ROUND:
			if phase == Phase.SHOPPING and remaining > 0.000001:
				remaining -= delta
				if is_instance_valid(companion_npc):
					companion_npc.checkout_rect = _global_checkout_rect()
					companion_npc.chain_bonus_rate = chain_bonus_rate
					companion_npc.round_time_left = remaining
				_step_checkout()
				_step_checkout_note(delta)
				if remaining <= 0.000001:
					finish_round()
	_sync_hud()


func _step_lesson(delta: float) -> void:
	_lesson_left = maxf(0.0, _lesson_left - delta)
	if _lesson_left > 0.0:
		return
	if step == Step.WAIT_NPC_RECOVER and is_instance_valid(tutorial_npc) and tutorial_npc.stun_left > 0.0:
		return
	_lesson_pending = false
	if step == _next_step:
		player.action_input_locked = false
		_refresh_prompt()
	else:
		_enter_step(_next_step)


func _step_checkout() -> void:
	if not checkout_rect.has_area():
		return
	var targets: Array[MarketCharacter] = shoppers if not shoppers.is_empty() else ([player] as Array[MarketCharacter])
	for shopper in targets:
		if not is_instance_valid(shopper):
			continue
		var key := shopper.get_instance_id()
		var inside := checkout_rect.has_point(to_local(shopper.global_position))
		var was_inside := bool(_checkout_inside.get(key, false))
		if inside and not was_inside:
			settle_cart(shopper)
		_checkout_inside[key] = inside


func checkout_multiplier(cart_count: int) -> float:
	return 1.0 + chain_bonus_rate * float(maxi(1, cart_count) - 1)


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
	shopper.add_settlement(base, score, item_count, cargo)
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
		if player.checkout_count == 1 and phase == Phase.SHOPPING:
			_complete_lesson(Lesson.CHECKOUT, step)
		else:
			_refresh_prompt()
	return {"base_cents": base, "score_cents": score, "multiplier": multiplier, "cart_count": cart_count}


func _step_checkout_note(delta: float) -> void:
	if _checkout_note_left <= 0.0:
		return
	_checkout_note_left -= delta
	if _checkout_note_left <= 0.0 and checkout_note:
		checkout_note.hide()


func _sync_hud() -> void:
	if hud == null:
		return
	if phase == Phase.SHOPPING or phase == Phase.FINISHED:
		hud.set_time(remaining)
	if player:
		hud.set_income(player.settled_score_cents)
		hud.set_cart_chain(player.cart_train.sub_carts.size() if player.cart_train else 0)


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
	_lesson_pending = false
	phase = Phase.FINISHED
	step = Step.DONE
	remaining = 0.0
	RecordStore.mark_tutorial_completed()
	if hud and hud.has_method("set_pause_enabled"):
		hud.set_pause_enabled(false)
	if round_music:
		round_music.stop()
	set_physics_process(false)
	if is_instance_valid(companion_npc):
		companion_npc.active = false
		companion_npc.set_action(Npc.Action.DONE)
	if player:
		player.allow_ready_charge = false
		player.freeze = true
		player.linear_velocity = Vector2.ZERO
		player.cancel_charge()
		player.cart.cancel_use()
	results_data.clear()
	var targets: Array[MarketCharacter] = shoppers if not shoppers.is_empty() else ([player] as Array[MarketCharacter])
	for index in targets.size():
		if is_instance_valid(targets[index]):
			results_data.append(targets[index].settlement_record(index))
	if spawner:
		spawner.freeze_round_entities()
	_refresh_prompt()
	if player:
		var score := player.settled_score_cents
		var has_next := (score > 0 and result_scene != null) or (score <= 0 and failure_scene != null)
		if receipt_scene and has_next:
			var receipt := receipt_scene.instantiate()
			receipt.apply_summary_from_character(player)
			receipt.best_cents = score
			receipt.new_record = false
			receipt.replay_scene = TUTORIAL_SCENE_PATH
			receipt.next_scene = result_scene if score > 0 else failure_scene
			_show_result_overlay(receipt)
		elif score > 0 and result_scene:
			var success := result_scene.instantiate()
			success.score_cents = score
			success.best_cents = score
			success.new_record = false
			success.replay_scene = TUTORIAL_SCENE_PATH
			_show_result_overlay(success)
		elif score <= 0 and failure_scene:
			var failure := failure_scene.instantiate()
			failure.score_cents = 0
			failure.unscored_cents = player.cart.savings_cents()
			failure.replay_scene = TUTORIAL_SCENE_PATH
			_show_result_overlay(failure)


func _show_result_overlay(overlay: Control) -> void:
	var overlay_layer := CanvasLayer.new()
	overlay_layer.layer = 10
	add_child(overlay_layer)
	overlay_layer.add_child(overlay)


func _process(_delta: float) -> void:
	arrange_captions()
	_update_objective_indicator()


func _objective_target() -> Node2D:
	if _lesson_pending:
		return null
	match step:
		Step.THROW_HEAVY:
			if _is_ground_objective(watermelon_item):
				return watermelon_item
			if _is_ground_objective(lettuce_item):
				return lettuce_item
		Step.PICK_LETTUCE, Step.DROP_LETTUCE, Step.THROW_HIT_NPC, Step.REPICK_LETTUCE:
			if _is_ground_objective(lettuce_item):
				return lettuce_item
		Step.LINK_BOTH_FOR_CUT_ALL, Step.LINK_BOTH_FOR_CUT_PART:
			var nearest: MarketCart
			var nearest_distance := INF
			for cart in tutorial_carts:
				if not is_instance_valid(cart) or cart.is_attached():
					continue
				var distance := player.global_position.distance_squared_to(cart.global_position)
				if distance < nearest_distance:
					nearest_distance = distance
					nearest = cart
			return nearest
	return null


func _is_ground_objective(item: Variant) -> bool:
	return is_instance_valid(item) and not item.in_flight and not item.is_queued_for_deletion()


func _update_objective_indicator() -> void:
	if not objective_indicator:
		return
	var target := _objective_target()
	var guide_checkout := phase == Phase.SHOPPING and player.checkout_count == 0 and checkout_rect.has_area()
	var view := get_viewport_rect()
	if not target and not guide_checkout:
		objective_indicator.hide()
		return
	var screen_point: Vector2
	if guide_checkout:
		screen_point = get_global_transform_with_canvas() * checkout_rect.get_center()
		objective_label.text = "收银台"
	else:
		screen_point = target.get_global_transform_with_canvas().origin
		if view.has_point(screen_point):
			objective_indicator.hide()
			return
		objective_label.text = target.data.item_name if target is Item else "空车"
	var safe := view.grow_individual(-80.0, -132.0, -80.0, -72.0)
	if guide_checkout and view.has_point(screen_point):
		objective_indicator.position = (screen_point + Vector2.UP * 80.0).clamp(safe.position, safe.end)
		objective_arrow.rotation = objective_indicator.position.direction_to(screen_point).angle()
		objective_indicator.show()
		return
	var center := safe.get_center()
	var direction := center.direction_to(screen_point)
	var half_size := safe.size * 0.5
	var distance := minf(half_size.x / maxf(absf(direction.x), 0.001),
		half_size.y / maxf(absf(direction.y), 0.001))
	objective_indicator.position = center + direction * distance
	objective_arrow.rotation = direction.angle()
	objective_indicator.show()


func arrange_captions() -> void:
	var view := get_viewport_rect()
	if player and player_marker:
		var body := player.icon.get_global_transform_with_canvas() * player.icon.get_rect()
		var transform := player.get_global_transform_with_canvas()
		player_marker.scale = Vector2.ONE / transform.get_scale()
		var top := Vector2(body.get_center().x - player_marker.size.x * 0.5, body.position.y - player_marker.size.y - 4)
		player_marker.position = transform.affine_inverse() * top
	for active_npc: Npc in [tutorial_npc, companion_npc]:
		if not is_instance_valid(active_npc) or not active_npc.is_inside_tree():
			continue
		var body := active_npc.icon.get_global_transform_with_canvas() * active_npc.icon.get_rect()
		var on_screen := view.intersects(body)
		active_npc.caption.visible = on_screen
		active_npc.leader.visible = on_screen
		if on_screen:
			var transform := active_npc.get_global_transform_with_canvas()
			active_npc.caption.scale = Vector2.ONE / transform.get_scale()
			var extent := active_npc.caption.size
			var above := Vector2(body.get_center().x - extent.x * 0.5, body.position.y - extent.y - 4)
			var bounds := view.grow_individual(0, -76.0, 0, 0)
			var origin := above.clamp(bounds.position, (bounds.end - extent).max(bounds.position))
			active_npc.caption.position = transform.affine_inverse() * origin
			var end := body.get_center().clamp(origin, origin + extent)
			var start := end.clamp(body.position, body.end)
			active_npc.leader.scale = active_npc.caption.scale
			var to_local_point := active_npc.leader.get_global_transform_with_canvas().affine_inverse()
			active_npc.leader.points = PackedVector2Array([to_local_point * start, to_local_point * end])

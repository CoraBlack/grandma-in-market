extends "res://scripts/levels/market_round.gd"

const UiFocus := preload("res://scripts/ui/ui_focus.gd")
const SpectatorDirector := preload("res://scripts/levels/spectator_director.gd")
const MarketMinimap := preload("res://scripts/ui/market_minimap/market_minimap.gd")
const MAIN_MENU := "res://scenes/ui/main_menu.tscn"
const CHARACTER_CARD := preload("res://scenes/ui/spectator_character_card.tscn")
const TOP_ROW_SIZE := 3
const DIRECTOR_CAMERA_SPEED := 6.0

@export var spectator_title: Label
@export var spectator_hud: Control
@export var minimap: MarketMinimap
@export var selection_panel: Control
@export var top_row: HBoxContainer
@export var bottom_row: HBoxContainer
@export var selection_back: BaseButton
@export var view_hint: Label

## 仍可直接运行场景来测试 AI，主菜单入口先打开选角。
var select_before_round := false
var selected_npc: Npc
var director_mode := false
var _director := SpectatorDirector.new()
var _director_areas: Dictionary[String, Rect2] = {}
var _overview_zoom := 1.0
var _overview_position := Vector2.ZERO


func _ready() -> void:
	super()
	_register_director_events()
	if not select_before_round or contestants.is_empty():
		_update_view_hint()
		return
	set_physics_process(false)
	clock_label.hide()
	selection_back.pressed.connect(_return_to_menu)
	var cards: Array[Control] = []
	for index in contestants.size():
		var npc := contestants[index]
		var card := CHARACTER_CARD.instantiate() as TextureButton
		var portrait := card.get_node("Portrait") as TextureRect
		portrait.texture = npc.outfit_sprite.texture
		(portrait.get_node("Head") as TextureRect).texture = npc.head_sprite.texture
		(card.get_node("Name") as Label).text = npc.display_nickname()
		card.pressed.connect(_select_npc.bind(npc))
		var row := top_row if index < TOP_ROW_SIZE else bottom_row
		row.add_child(card)
		cards.append(card)
	UiFocus.setup(cards)
	UiFocus.setup([selection_back])
	for index in TOP_ROW_SIZE:
		UiFocus.link(cards[index], SIDE_BOTTOM, cards[index + TOP_ROW_SIZE])
	for index in range(TOP_ROW_SIZE, cards.size()):
		UiFocus.link(cards[index], SIDE_TOP, cards[mini(index - TOP_ROW_SIZE, TOP_ROW_SIZE - 1)])
		UiFocus.link(cards[index], SIDE_BOTTOM, selection_back)
	UiFocus.link(selection_back, SIDE_TOP, cards[TOP_ROW_SIZE + 1])
	selection_panel.show()
	cards[0].grab_focus()


func _select_npc(npc: Npc) -> void:
	if not selection_panel.visible:
		return
	selected_npc = npc
	spectator_title.hide()
	npc.caption.modulate = UiFocus.FOCUS_COLOR
	npc.leader.default_color = UiFocus.FOCUS_COLOR
	selection_panel.hide()
	hud = spectator_hud
	hud.show()
	minimap.player = npc
	minimap.show()
	_update_view_hint()
	_sync_hud()
	set_physics_process(true)


func _sync_hud() -> void:
	super()
	if selected_npc == null:
		return
	hud.set_income(selected_npc.settled_score_cents)
	var name_text := "观战 · %s" % selected_npc.display_nickname()
	if phase == Phase.READY:
		hud.set_broadcast_text("%s　%d 秒后开抢" % [name_text, ceili(remaining)])
	elif phase == Phase.SHOPPING:
		hud.set_broadcast_text(name_text)


func finish_round() -> void:
	if phase == Phase.FINISHED:
		return
	if director_mode:
		_set_director_mode(false)
	view_hint.hide()
	super()
	if selected_npc == null:
		return
	var score := selected_npc.settled_score_cents
	var won := score > 0 and score == int(results_data[0].final_score)
	var outcome := "你赢了！" if won else "你输了！"
	var receipt := receipt_scene.instantiate()
	receipt.configure_final_rankings(results_data, selected_npc.get_index(),
		"%s %s" % [outcome, selected_npc.display_nickname()], MAIN_MENU)
	results.hide()
	hud.hide()
	minimap.hide()
	_show_result_overlay(receipt)


func _input(event: InputEvent) -> void:
	var tab: bool = event is InputEventKey and event.keycode == KEY_TAB
	var right_bumper: bool = event is InputEventJoypadButton and event.button_index == JOY_BUTTON_RIGHT_SHOULDER
	if (tab or right_bumper) and event.is_pressed() and not event.is_echo():
		if not selection_panel.visible and phase != Phase.FINISHED and not contestants.is_empty():
			get_viewport().set_input_as_handled()
			_set_director_mode(not director_mode)


func _set_director_mode(enabled: bool) -> void:
	director_mode = enabled
	_director.reset_view()
	if director_mode:
		camera.process_callback = Camera2D.CAMERA2D_PROCESS_IDLE
	else:
		camera.process_callback = Camera2D.CAMERA2D_PROCESS_PHYSICS
		fit_camera()
		camera.force_update_scroll()
	_update_view_hint()


func fit_camera() -> void:
	var current_position := camera.position
	var current_zoom := camera.zoom
	super()
	_overview_zoom = camera.zoom.x
	_overview_position = camera.position
	if director_mode:
		camera.position = current_position
		camera.zoom = current_zoom


func _process(delta: float) -> void:
	if phase == Phase.SHOPPING:
		_director.advance(delta)
	if director_mode:
		_update_director(delta)
	super(delta)


func _update_director(delta: float) -> void:
	if phase == Phase.SHOPPING and _director.select_shot(contestants, _director_areas, self):
		_update_view_hint()
	var weight := 1.0 - exp(-delta * DIRECTOR_CAMERA_SPEED)
	var shot := _director.shot
	var frame := shot.bounds(self) if shot else Rect2()
	if frame.has_area():
		var viewport_size := get_viewport_rect().size
		var fit := (viewport_size - Vector2(48, 144)).max(Vector2.ONE) / frame.grow(125.0).size
		var zoom := clampf(minf(fit.x, fit.y), _overview_zoom, _overview_zoom * shot.max_zoom)
		camera.zoom = camera.zoom.lerp(Vector2.ONE * zoom, weight)
		var half_view := viewport_size / (2.0 * camera.zoom)
		var min_center := (floor_rect.position + half_view).min(floor_rect.get_center())
		var max_center := (floor_rect.end - half_view).max(floor_rect.get_center())
		camera.position = camera.position.lerp(frame.get_center(), weight).clamp(min_center, max_center)
	else:
		camera.zoom = camera.zoom.lerp(Vector2.ONE * _overview_zoom, weight)
		camera.position = camera.position.lerp(_overview_position, weight)
	camera.force_update_scroll()


func _register_director_events() -> void:
	for zone in MARKET_LAYOUT.zones:
		if zone and zone.shelf_data:
			_director_areas[ZONE_NAMES[zone.shelf_data.category]] = zone.rect
	_director_areas["中央促销区"] = MARKET_LAYOUT.promo_rect
	_director_areas["收银区"] = checkout_rect
	for npc in contestants:
		npc.ram_slid.connect(_director_collision.bind(npc))
		npc.ram_stunned.connect(_director_knockout.bind(npc))
		npc.hit_stunned.connect(_director_hit.bind(npc))
		npc.cart.item_thrown.connect(_director_throw.bind(npc))


func _director_collision(other: MarketCharacter, npc: Npc) -> void:
	_record_highlight("推车碰撞", 82, [npc, other])


func _director_knockout(rammer: MarketCharacter, npc: Npc) -> void:
	_record_highlight("撞晕对手", 100, [rammer, npc])


func _director_hit(_data: ItemData, npc: Npc) -> void:
	_record_highlight("道具命中 · %s" % npc.display_nickname(), 95, [npc])


func _director_throw(item: Item, npc: Npc) -> void:
	var subjects: Array[Node2D] = [npc, item]
	if is_instance_valid(npc.target) and npc.target is MarketCharacter:
		subjects.append(npc.target)
	_record_highlight("投掷道具 · %s" % npc.display_nickname(), 76, subjects)


func settle_cart(shopper: MarketCharacter) -> Dictionary:
	var result := super(shopper)
	if shopper is Npc and not result.is_empty():
		var npc := shopper as Npc
		var priority := 74 + mini(int(result.cart_count) * 4 + floori(int(result.score_cents) / 1500.0), 15)
		_record_highlight("收银完成 · %s" % npc.display_nickname(), priority, [shopper], checkout_rect)
	return result


func _record_highlight(title: String, priority: int, subjects: Array[Node2D], area := Rect2()) -> void:
	if phase == Phase.SHOPPING:
		_director.record(title, priority, subjects, area)


func _update_view_hint() -> void:
	if director_mode:
		var title := _director.shot.title if _director.shot else "全场俯瞰"
		view_hint.text = "导播模式 · %s · Tab / RB 切换" % title
	else:
		view_hint.text = "上帝视角 · Tab / RB 切换"
	view_hint.show()


func _unhandled_input(event: InputEvent) -> void:
	var can_return := selection_panel.visible or (selected_npc != null and phase == Phase.FINISHED)
	if can_return and (event.is_action_pressed(&"ui_cancel") or event.is_action_pressed(&"pause_menu")):
		get_viewport().set_input_as_handled()
		_return_to_menu()
	else:
		super(event)


func _return_to_menu() -> void:
	get_tree().change_scene_to_file(MAIN_MENU)

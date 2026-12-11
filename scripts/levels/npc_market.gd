extends "res://scripts/levels/market_round.gd"

const UiFocus := preload("res://scripts/ui/ui_focus.gd")
const MarketMinimap := preload("res://scripts/ui/market_minimap/market_minimap.gd")
const MAIN_MENU := "res://scenes/ui/main_menu.tscn"
const CHARACTER_CARD := preload("res://scenes/ui/spectator_character_card.tscn")
const TOP_ROW_SIZE := 3
const DIRECTOR_SHOT_SECONDS := 3.0
const DIRECTOR_ZOOM := 2.1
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
var _director_target: Npc
var _shot_left := 0.0
var _overview_zoom := 1.0


func _ready() -> void:
	super()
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
		(card.get_node("Name") as Label).text = npc.preference.nickname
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
	var name_text := "观战 · %s" % selected_npc.preference.nickname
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
		"%s %s" % [outcome, selected_npc.preference.nickname], MAIN_MENU)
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
	if director_mode:
		_director_target = selected_npc if is_instance_valid(selected_npc) else contestants[0]
		_shot_left = DIRECTOR_SHOT_SECONDS
		camera.process_callback = Camera2D.CAMERA2D_PROCESS_IDLE
	else:
		_director_target = null
		camera.process_callback = Camera2D.CAMERA2D_PROCESS_PHYSICS
		fit_camera()
		camera.force_update_scroll()
	_update_view_hint()


func fit_camera() -> void:
	var current_position := camera.position
	var current_zoom := camera.zoom
	super()
	_overview_zoom = camera.zoom.x
	if director_mode:
		camera.position = current_position
		camera.zoom = current_zoom


func _process(delta: float) -> void:
	if director_mode:
		_update_director(delta)
	super(delta)


func _update_director(delta: float) -> void:
	if phase == Phase.SHOPPING:
		_shot_left -= delta
		if _shot_left <= 0.0 or not is_instance_valid(_director_target):
			_choose_director_target()
	if not is_instance_valid(_director_target):
		return
	var subject := _director_target.global_position
	var rival := _director_target.target as MarketCharacter if is_instance_valid(_director_target.target) else null
	if rival and subject.distance_squared_to(rival.global_position) <= 360.0 * 360.0:
		subject = subject.lerp(rival.global_position, 0.35)
	var weight := 1.0 - exp(-delta * DIRECTOR_CAMERA_SPEED)
	camera.zoom = camera.zoom.lerp(Vector2.ONE * _overview_zoom * DIRECTOR_ZOOM, weight)
	var half_view := get_viewport_rect().size / (2.0 * camera.zoom)
	var min_center := (floor_rect.position + half_view).min(floor_rect.get_center())
	var max_center := (floor_rect.end - half_view).max(floor_rect.get_center())
	var target_center := to_local(subject)
	camera.position = camera.position.lerp(target_center, weight).clamp(min_center, max_center)
	camera.force_update_scroll()


func _choose_director_target() -> void:
	var next: Npc
	var best := -INF
	var first := contestants.find(_director_target) + 1
	for offset in contestants.size():
		var npc := contestants[(first + offset) % contestants.size()]
		if not is_instance_valid(npc):
			continue
		var score := minf(npc.linear_velocity.length() / 400.0, 0.75)
		match npc.action:
			Npc.Action.DASH, Npc.Action.THROW, Npc.Action.STUN: score += 4.0
			Npc.Action.AIM_THROW, Npc.Action.CHECKOUT: score += 3.0
			Npc.Action.HUNT, Npc.Action.CHASE_TRAILER, Npc.Action.ATTACH_CART: score += 2.0
		if npc == _director_target:
			score -= 1.0
		if score > best:
			best = score
			next = npc
	_director_target = next
	_shot_left = DIRECTOR_SHOT_SECONDS
	_update_view_hint()


func _update_view_hint() -> void:
	if director_mode and is_instance_valid(_director_target):
		view_hint.text = "导播模式 · %s · Tab / RB 切换" % _director_target.preference.nickname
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

extends "res://scripts/levels/market_round.gd"

const UiFocus := preload("res://scripts/ui/ui_focus.gd")
const MarketMinimap := preload("res://scripts/ui/market_minimap/market_minimap.gd")
const MAIN_MENU := "res://scenes/ui/main_menu.tscn"
const CHARACTER_CARD := preload("res://scenes/ui/spectator_character_card.tscn")
const TOP_ROW_SIZE := 3

@export var spectator_title: Label
@export var spectator_hud: Control
@export var minimap: MarketMinimap
@export var selection_panel: Control
@export var top_row: HBoxContainer
@export var bottom_row: HBoxContainer
@export var selection_back: BaseButton

## 仍可直接运行场景来测试 AI，主菜单入口先打开选角。
var select_before_round := false
var selected_npc: Npc


func _ready() -> void:
	super()
	if not select_before_round or contestants.is_empty():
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


func _unhandled_input(event: InputEvent) -> void:
	var can_return := selection_panel.visible or (selected_npc != null and phase == Phase.FINISHED)
	if can_return and (event.is_action_pressed(&"ui_cancel") or event.is_action_pressed(&"pause_menu")):
		get_viewport().set_input_as_handled()
		_return_to_menu()
	else:
		super(event)


func _return_to_menu() -> void:
	get_tree().change_scene_to_file(MAIN_MENU)

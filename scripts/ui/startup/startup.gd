extends Control

const LoadingScreen := preload("res://scripts/ui/loading/loading.gd")
const RecordStore := preload("res://scripts/data/records.gd")
const MAIN_MENU_SCENE := "res://scenes/ui/main_menu.tscn"
const TUTORIAL_SCENE := "res://scenes/levels/tutorial_level.tscn"

@export var game_icon: TextureRect
@export var controller_art: TextureRect
@export var controller_hint: Label
@export var continue_hint: Label

var _can_continue := false
var _intro: Tween


func _ready() -> void:
	_intro = create_tween()
	var intro := _intro
	intro.tween_property(game_icon, "modulate:a", 1.0, 0.26)
	intro.parallel().tween_property(game_icon, "scale", Vector2.ONE, 0.34).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	intro.tween_interval(0.55)
	intro.tween_property(game_icon, "modulate:a", 0.0, 0.24)
	intro.tween_property(controller_hint, "modulate:a", 1.0, 0.25)
	intro.tween_interval(0.5)
	intro.tween_property(controller_hint, "position:y", 145.0, 0.52).as_relative().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	intro.parallel().tween_property(controller_art, "position:y", -132.0, 0.52).as_relative().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	intro.parallel().tween_property(controller_art, "modulate:a", 1.0, 0.40).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	intro.tween_callback(_enable_continue)
	intro.tween_property(continue_hint, "modulate:a", 1.0, 0.25)


func _enable_continue() -> void:
	_can_continue = true


func _input(event: InputEvent) -> void:
	if not _can_continue or not event.is_pressed() or event.is_echo():
		return
	if event is InputEventKey or event is InputEventJoypadButton or (
		event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT):
		get_viewport().set_input_as_handled()
		_can_continue = false
		_play_exit()


func _play_exit() -> void:
	if _intro.is_running():
		_intro.kill()
	var outro := create_tween().set_parallel(true)
	outro.tween_property(controller_art, "modulate:a", 0.0, 0.30)
	outro.tween_property(controller_hint, "modulate:a", 0.0, 0.30)
	outro.tween_property(continue_hint, "modulate:a", 0.0, 0.30)
	outro.chain().tween_callback(_open_loading)


func _open_loading() -> void:
	LoadingScreen.open_scene(get_tree(), destination_for(RecordStore.is_tutorial_completed()))


static func destination_for(tutorial_completed: bool) -> String:
	return MAIN_MENU_SCENE if tutorial_completed else TUTORIAL_SCENE

extends Control
## 个人结算界面（抢购失败）：没在规定时间内完成结账，显示 0 收益与未计分的购物车价值。

const LOADING_SCENE := "res://scenes/ui/loading.tscn"
const MENU_SCENE := "res://scenes/ui/main_menu.tscn"
const UiFocus := preload("res://scripts/ui/ui_focus.gd")

## 本局累计收银收益（分）。失败局固定为 0，由对局结束时写入。
@export var score_cents := 0
## 未计分的购物车价值（分），即局末还留在车上的商品价值。
@export var unscored_cents := 92000
## 点击「再来一局」时切换的目标场景；默认走加载页进入正式局，教学关可覆盖为自身路径。
@export var replay_scene := LOADING_SCENE

@export var replay_button: BaseButton
@export var menu_button: BaseButton
@export var score_label: Label
@export var unscored_label: Label
@export var menu_music: AudioStreamPlayer


func _ready() -> void:
	if replay_button:
		replay_button.pressed.connect(_on_replay_pressed)
	if menu_button:
		menu_button.pressed.connect(_on_menu_pressed)
	if menu_music and menu_music.stream and not menu_music.playing:
		menu_music.play()
	apply_result()
	UiFocus.setup([replay_button, menu_button], replay_button)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		_on_menu_pressed()


## 刷新收益与未计分价值；外部改完导出值后可手动再调一次。
func apply_result() -> void:
	if score_label:
		score_label.text = "¥ %s" % format_cents(score_cents)
	if unscored_label:
		unscored_label.text = "¥ %s（未计分）" % format_cents(unscored_cents)


## 92000 分 → "920"（千分位）。
func format_cents(cents: int) -> String:
	var digits := str(roundi(float(cents) / 100.0))
	var out := ""
	while digits.length() > 3:
		out = "," + digits.substr(digits.length() - 3) + out
		digits = digits.substr(0, digits.length() - 3)
	return digits + out


func _on_replay_pressed() -> void:
	get_tree().change_scene_to_file(replay_scene)


func _on_menu_pressed() -> void:
	get_tree().change_scene_to_file(MENU_SCENE)

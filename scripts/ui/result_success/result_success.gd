extends Control
## 个人结算界面（抢购成功）：显示本局促销总价值、历史最高纪录、星级与新纪录，并可再抢一局或返回主菜单。

const LOADING_SCENE := "res://scenes/ui/loading.tscn"
const MENU_SCENE := "res://scenes/ui/main_menu.tscn"
const UiFocus := preload("res://scripts/ui/ui_focus.gd")
## 星级条整宽（5 颗星）。按星数裁剪显示。
const STAR_STRIP_WIDTH := 350.0

## 本局累计收银收益（分）。正式接入时由对局结束写入玩家 settled_score_cents。
@export var score_cents := 128000
## 历史最高纪录（分）。对局结束时由竞技场传入「包含本局后的最高纪录」。
@export var best_cents := 0
## 本局是否破纪录。对局结束时由竞技场传入；单独预览时用场景默认值。
@export var new_record := true
## 点击「再来一局」时切换的目标场景；默认走加载页进入正式局，教学关可覆盖为自身路径。
@export var replay_scene := LOADING_SCENE
## 星级门槛（元）：达到第 i 个门槛多一颗星，最多 5 星。
@export var star_thresholds: Array[int] = [0, 300, 600, 900, 1200]

@export var replay_button: BaseButton
@export var menu_button: BaseButton
@export var score_label: Label
@export var best_label: Label
@export var new_record_badge: Control
## 裁剪星级条的控件，宽度随星数变化。
@export var stars_clip: Control
@export var menu_music: AudioStreamPlayer

var _new_record := false
var _star_count := 0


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


## 根据 score_cents / best_cents 刷新金额、星级和新纪录标记；外部改完导出值后可手动再调一次。
func apply_result() -> void:
	_new_record = new_record or score_cents > best_cents
	_star_count = count_stars(score_cents)
	if score_label:
		score_label.text = "¥ %s" % format_cents(score_cents)
	if best_label:
		best_label.text = "¥ %s" % format_cents(best_cents)
	if new_record_badge:
		new_record_badge.visible = _new_record
	if stars_clip:
		stars_clip.size.x = STAR_STRIP_WIDTH * float(_star_count) / 5.0


func count_stars(cents: int) -> int:
	var yuan := float(cents) / 100.0
	var total := 0
	for threshold in star_thresholds:
		if yuan >= float(threshold):
			total += 1
	return clampi(total, 1, 5)


## 128000 分 → "1,280"（千分位）。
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

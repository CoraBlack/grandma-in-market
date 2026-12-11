extends Control
## 对局 HUD：左上倒计时与累计收益、广播条、设置入口与串联推车。
## 提前打烊时倒计时变红并出现屏幕边缘红光；不做音效。

signal settings_pressed

const SETTINGS_SCENE := "res://scenes/ui/settings.tscn"
const TIME_ICON_NORMAL := preload("res://asserts/texture/ui/hud/hud_time_icon_normal.png")
const TIME_ICON_URGENT := preload("res://asserts/texture/ui/hud/hud_time_icon_urgent.png")
const TIME_ICON_ZERO := preload("res://asserts/texture/ui/hud/hud_time_icon_zero.png")
const URGENT_SECONDS := 10.0
const COLOR_NORMAL := Color(0.96, 0.93, 0.84)
const COLOR_URGENT := Color(0.95, 0.30, 0.25)

@export var time_box: Control
@export var income_box: Control
@export var broadcast_box: Control
@export var time_icon: TextureRect
@export var time_label: Label
@export var income_label: Label
@export var broadcast_label: Label
@export var zone_label: Label
@export var settings_button: BaseButton
@export var ping_label: Label
@export var chain_label: Label
@export var edge_glow: TextureRect
## 是否允许通过 ESC / Start 打开局内暂停设置界面；局末结算阶段关闭。
@export var pause_enabled := true

var _seconds_left := 60.0
var _early_closing := false
var _glow_tween: Tween
var _zone_tween: Tween
var _settings_overlay: CanvasLayer
var _tutorial_broadcast := false
var settings_override: Callable


func _ready() -> void:
	if settings_button:
		settings_button.pressed.connect(_on_settings_pressed)
	set_time(60)
	set_income(0)
	set_cart_chain(0)
	set_early_closing(false)


func set_pause_enabled(enabled: bool) -> void:
	pause_enabled = enabled


func set_ping_ms(milliseconds: int) -> void:
	if ping_label:
		ping_label.text = "Ping %d ms" % milliseconds if milliseconds >= 0 else "Ping —"
		ping_label.show()


func _unhandled_input(event: InputEvent) -> void:
	if not pause_enabled or not is_visible_in_tree():
		return
	if event.is_action_pressed(&"pause_menu") and not event.is_echo():
		get_viewport().set_input_as_handled()
		_on_settings_pressed()


func set_time(seconds: float) -> void:
	_seconds_left = maxf(seconds, 0.0)
	if time_label:
		time_label.text = "%ds" % ceili(_seconds_left)
	_refresh_timer()


func set_income(cents: int) -> void:
	if income_label:
		income_label.text = "¥ %s" % format_cents(cents)


## 收银成功：收益数字跳动并飘出金色 +N；传入 total_cents 时同时刷新总额。
func show_income_delta(delta_cents: int, total_cents := -1) -> void:
	if total_cents >= 0:
		set_income(total_cents)
	_pop_income()
	_float_delta(delta_cents)


## 提前打烊：倒计时切到红色，屏幕边缘红光循环闪动。
func set_early_closing(active: bool) -> void:
	_early_closing = active
	_refresh_timer()
	if edge_glow == null:
		return
	edge_glow.visible = active
	if _glow_tween:
		_glow_tween.kill()
		_glow_tween = null
	if active:
		_glow_tween = create_tween().set_loops()
		_glow_tween.tween_property(edge_glow, "modulate:a", 0.45, 0.45)
		_glow_tween.tween_property(edge_glow, "modulate:a", 0.95, 0.45)
	else:
		edge_glow.modulate.a = 1.0


func set_cart_chain(count: int) -> void:
	if chain_label:
		chain_label.text = "串联推车 %d 节" % count


func set_broadcast_text(text: String) -> void:
	if broadcast_label:
		broadcast_label.text = text


func show_event_broadcast(text: String) -> void:
	set_broadcast_text(text)
	if broadcast_box:
		broadcast_box.show()
		broadcast_box.modulate.a = 0.25
		create_tween().tween_property(broadcast_box, "modulate:a", 1.0, 0.32)


func show_zone_name(zone_name: String) -> void:
	if not zone_label:
		return
	if _zone_tween:
		_zone_tween.kill()
	zone_label.text = zone_name
	zone_label.modulate.a = 0.0
	zone_label.show()
	_zone_tween = create_tween()
	_zone_tween.tween_property(zone_label, "modulate:a", 0.72, 0.18)
	_zone_tween.tween_property(zone_label, "modulate:a", 0.0, 0.82).set_delay(0.20)
	_zone_tween.tween_callback(zone_label.hide)


func set_round_hud_visible(visible_state: bool) -> void:
	if time_box:
		time_box.visible = visible_state
	if income_box:
		income_box.visible = visible_state
	_layout_tutorial_broadcast(visible_state)


func set_tutorial_broadcast_mode(active: bool) -> void:
	_tutorial_broadcast = active
	if broadcast_label:
		broadcast_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if active else TextServer.AUTOWRAP_OFF
		broadcast_label.add_theme_font_size_override("font_size", 24 if active else 28)
	_layout_tutorial_broadcast(time_box.visible if time_box else true)


func _layout_tutorial_broadcast(round_visible: bool) -> void:
	if not broadcast_box:
		return
	if not _tutorial_broadcast:
		broadcast_box.offset_left = 760.0
		broadcast_box.offset_top = 32.0
		broadcast_box.offset_right = 1380.0
		broadcast_box.offset_bottom = 94.0
		if broadcast_label:
			broadcast_label.offset_left = 54.0
			broadcast_label.offset_top = 0.0
			broadcast_label.offset_right = 600.0
			broadcast_label.offset_bottom = 62.0
		return
	if round_visible:
		broadcast_box.offset_left = 760.0
		broadcast_box.offset_right = 1790.0
	else:
		broadcast_box.offset_left = 460.0
		broadcast_box.offset_right = 1460.0
	broadcast_box.offset_top = 28.0
	broadcast_box.offset_bottom = 100.0
	if broadcast_label:
		broadcast_label.offset_left = 54.0
		broadcast_label.offset_top = 4.0
		broadcast_label.offset_right = (broadcast_box.offset_right - broadcast_box.offset_left) - 20.0
		broadcast_label.offset_bottom = 68.0


## 15000 分 → "150"（千分位）。
func format_cents(cents: int) -> String:
	var digits := str(roundi(float(cents) / 100.0))
	var out := ""
	while digits.length() > 3:
		out = "," + digits.substr(digits.length() - 3) + out
		digits = digits.substr(0, digits.length() - 3)
	return digits + out


func _refresh_timer() -> void:
	if time_icon == null:
		return
	if _seconds_left <= 0.0:
		time_icon.texture = TIME_ICON_ZERO
		time_label.add_theme_color_override("font_color", COLOR_URGENT)
	elif _early_closing or _seconds_left <= URGENT_SECONDS:
		time_icon.texture = TIME_ICON_URGENT
		time_label.add_theme_color_override("font_color", COLOR_URGENT)
	else:
		time_icon.texture = TIME_ICON_NORMAL
		time_label.add_theme_color_override("font_color", COLOR_NORMAL)


func _pop_income() -> void:
	if income_label == null:
		return
	income_label.pivot_offset = income_label.size / 2.0
	var tween := create_tween()
	tween.tween_property(income_label, "scale", Vector2(1.18, 1.18), 0.08)
	tween.tween_property(income_label, "scale", Vector2.ONE, 0.12)


func _float_delta(delta_cents: int) -> void:
	if income_label == null:
		return
	var label := Label.new()
	label.text = "+%s" % format_cents(delta_cents)
	label.add_theme_font_size_override("font_size", 44)
	label.add_theme_color_override("font_color", Color(1.0, 0.83, 0.35))
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(label)
	label.position = income_label.global_position - global_position + Vector2(income_label.size.x * 0.55, 6.0)
	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(label, "position:y", label.position.y - 80.0, 1.4)
	tween.tween_property(label, "modulate:a", 0.0, 1.4)
	tween.chain().tween_callback(label.queue_free)


func _on_settings_pressed() -> void:
	settings_pressed.emit()
	if settings_override.is_valid():
		settings_override.call()
		return
	if _settings_overlay != null and is_instance_valid(_settings_overlay) and not _settings_overlay.is_queued_for_deletion():
		return
	var packed := load(SETTINGS_SCENE) as PackedScene
	if packed == null:
		return
	# 对局内：暂停游戏，把设置作为覆盖层打开；设置页返回时恢复本局。
	_settings_overlay = CanvasLayer.new()
	_settings_overlay.layer = 20
	_settings_overlay.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_settings_overlay)
	var settings := packed.instantiate()
	settings.overlay_mode = true
	_settings_overlay.add_child(settings)
	get_tree().paused = true

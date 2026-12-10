@tool
extends Control
## 操作说明界面：以表格列出键鼠/手柄操作，只有「返回」可点击。
## @tool：表格由脚本生成，编辑器里也能直接看到（生成的节点不会被保存，运行时重建）。

const SETTINGS_SCENE := "res://scenes/ui/settings.tscn"
const UiFocus := preload("res://scripts/ui/ui_focus.gd")
const HEADER := ["操作", "键鼠", "手柄"]
const ROWS := [
	["移动", "WASD", "左摇杆"],
	["蓄力冲刺", "长按空格，鼠标瞄准，松手冲刺", "长按 LT，右摇杆瞄准，松手冲刺"],
	["拾取商品 / 挂空车", "鼠标左键点击商品或空车", "A / X"],
	["放下 / 蓄力投掷", "鼠标右键，短按放下，长按后松手投掷", "RT，短按放下，长按后松手投掷"],
	["切换投掷模式", "Tab（经济 / 重击）", "RB"],
	["切车", "短按 Q 断尾车，长按 Q 断全部副车", "十字键下，短按断尾，长按全断"],
	["暂停", "ESC", "Start"],
	["跳过小票打印", "鼠标左键 / 空格", "A"],
]
## 前两列的固定宽度，第三列自动撑满剩余空间。
const COLUMN_MIN_WIDTHS := [330.0, 500.0]
const TEXT_COLOR := Color(0.901961, 0.929412, 0.976471, 1)
const HEADER_COLOR := Color(0.945098, 0.756863, 0.290196, 1)
const HEADER_BG := Color(0.117647, 0.176471, 0.290196, 1)
const ROW_BG := Color(0.101961, 0.156863, 0.247059, 0.55)
const ROW_BG_ALT := Color(0.129412, 0.196078, 0.301961, 0.55)
const LINE_COLOR := Color(0.176471, 0.250980, 0.376471, 1)

@export var rows_container: VBoxContainer
@export var back_button: BaseButton


func _ready() -> void:
	_build_table()
	if Engine.is_editor_hint():
		return
	if back_button:
		back_button.pressed.connect(_on_back_pressed)
	UiFocus.setup([back_button], back_button)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		_on_back_pressed()


func _on_back_pressed() -> void:
	get_tree().change_scene_to_file(SETTINGS_SCENE)


func _build_table() -> void:
	if rows_container == null:
		return
	for child in rows_container.get_children():
		child.queue_free()
	_add_row(HEADER, true, 0)
	for index in ROWS.size():
		_add_row(ROWS[index], false, index)


func _add_row(cells: Array, header: bool, index: int) -> void:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _row_style(header, index))
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows_container.add_child(panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 0)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(row)
	for column in cells.size():
		var label := Label.new()
		label.text = str(cells[column])
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.add_theme_font_size_override("font_size", 32 if header else 28)
		label.add_theme_color_override("font_color", HEADER_COLOR if header else TEXT_COLOR)
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if column < COLUMN_MIN_WIDTHS.size():
			label.custom_minimum_size.x = COLUMN_MIN_WIDTHS[column]
		else:
			label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(label)


func _row_style(header: bool, index: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = HEADER_BG if header else (ROW_BG if index % 2 == 0 else ROW_BG_ALT)
	style.border_width_bottom = 1
	style.border_color = LINE_COLOR
	style.content_margin_left = 16.0
	style.content_margin_right = 16.0
	style.content_margin_top = 12.0
	style.content_margin_bottom = 12.0
	return style

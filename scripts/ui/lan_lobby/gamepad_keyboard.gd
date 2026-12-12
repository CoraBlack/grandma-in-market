extends Control

enum Layout { NAME, ADDRESS, PORT }

const UiFocus := preload("res://scripts/ui/ui_focus.gd")

@export var title: Label
@export var preview: Label
@export var keys: GridContainer
@export var shortcuts: Label

var _field: LineEdit
var _value := ""
var _upper := false
var _letters: Array[Button] = []


func open(field: LineEdit, caption: String, layout: Layout) -> void:
	_field = field
	_value = field.text
	_upper = false
	_letters.clear()
	for key in keys.get_children():
		keys.remove_child(key)
		key.queue_free()
	title.text = caption
	keys.columns = 3 if layout == Layout.PORT else (6 if layout == Layout.ADDRESS else 10)
	var characters := "1234567890"
	match layout:
		Layout.NAME: characters += "qwertyuiopasdfghjkl-zxcvbnm_.@"
		Layout.ADDRESS: characters += "abcdef.:"
	for character in characters:
		var key := _add_key(character, Callable())
		key.pressed.connect(func() -> void: _append(key.text))
		if character >= "a" and character <= "z":
			_letters.append(key)
	if layout == Layout.NAME:
		_add_key("空格", _append.bind(" "))
		_add_key("大小写", _toggle_case)
	_add_key("退格", _backspace)
	_add_key("清空", _clear)
	_add_key("完成", close.bind(true)).name = "Confirm"
	_add_key("取消", close.bind(false)).name = "Cancel"
	_refresh_preview()
	_refresh_shortcuts()
	show()
	_link_keys()
	(keys.get_child(0) as Button).grab_focus()


func handle_shortcut(event: InputEvent) -> bool:
	if event.is_action_pressed(&"ui_cancel"):
		close(false)
		return true
	if not event is InputEventJoypadButton or not event.pressed:
		return false
	match event.button_index:
		JOY_BUTTON_LEFT_SHOULDER:
			if _letters.is_empty():
				return false
			_toggle_case()
		JOY_BUTTON_X:
			_backspace()
		JOY_BUTTON_Y:
			_clear()
		_:
			return false
	return true


func close(commit: bool) -> void:
	var field := _field
	_field = null
	hide()
	if not is_instance_valid(field):
		return
	if commit and field.text != _value:
		field.text = _value
		field.caret_column = _value.length()
		field.text_changed.emit(_value)
	if field.is_visible_in_tree() and field.editable:
		field.grab_focus()


func _add_key(caption: String, action: Callable) -> Button:
	var key := Button.new()
	key.text = caption
	key.custom_minimum_size = Vector2(86, 62)
	key.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	key.add_theme_font_size_override(&"font_size", 26)
	keys.add_child(key)
	if action.is_valid():
		key.pressed.connect(action)
	return key


func _link_keys() -> void:
	var buttons: Array[Control] = []
	buttons.assign(keys.get_children())
	UiFocus.setup(buttons)
	var count := buttons.size()
	var columns := keys.columns
	for i in count:
		var key := buttons[i]
		var column := i % columns
		UiFocus.link(key, SIDE_LEFT, buttons[i if column == 0 else i - 1])
		UiFocus.link(key, SIDE_RIGHT, buttons[i if column == columns - 1 or i == count - 1 else i + 1])
		UiFocus.link(key, SIDE_TOP, buttons[i if i < columns else i - columns])
		var down := mini(i + columns, count - 1) if i - column + columns < count else i
		UiFocus.link(key, SIDE_BOTTOM, buttons[down])
		key.focus_next = key.get_path_to(buttons[(i + 1) % count])
		key.focus_previous = key.get_path_to(buttons[posmod(i - 1, count)])


func _append(character: String) -> void:
	if _field.max_length == 0 or _value.length() < _field.max_length:
		_value += character
		_refresh_preview()


func _backspace() -> void:
	_value = _value.left(-1)
	_refresh_preview()


func _clear() -> void:
	_value = ""
	_refresh_preview()


func _toggle_case() -> void:
	_upper = not _upper
	for key in _letters:
		key.text = key.text.to_upper() if _upper else key.text.to_lower()
	_refresh_shortcuts()


func _refresh_shortcuts() -> void:
	shortcuts.text = "B 取消　　X 退格　　Y 清空"
	if not _letters.is_empty():
		shortcuts.text += "　　LB 大小写（%s）" % ("大写" if _upper else "小写")


func _refresh_preview() -> void:
	preview.text = _value + "▏"

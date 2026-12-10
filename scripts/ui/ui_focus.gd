extends RefCounted
## 为贴图按钮和滑条加上手柄、键盘共用的焦点提示。

const FOCUS_COLOR := Color(1.0, 0.82, 0.38)


static func setup(controls: Array[Control], initial: Control = null) -> void:
	for control in controls:
		if not control:
			continue
		control.focus_mode = Control.FOCUS_ALL
		control.focus_entered.connect(control.queue_redraw)
		control.focus_exited.connect(control.queue_redraw)
		control.draw.connect(_draw_focus.bind(control))
	if initial:
		initial.grab_focus()


static func link(from: Control, side: Side, to: Control) -> void:
	if from and to:
		from.set_focus_neighbor(side, from.get_path_to(to))


static func _draw_focus(control: Control) -> void:
	if control.has_focus():
		control.draw_rect(Rect2(Vector2(3, 3), control.size - Vector2(6, 6)), FOCUS_COLOR, false, 4.0)

extends SceneTree
## 设置界面测试：按钮类型、选中态、全屏时禁用分辨率、循环分辨率、恢复默认与提示。

const SETTINGS := preload("res://scenes/ui/settings.tscn")

var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func run() -> void:
	var scene: Control = SETTINGS.instantiate()
	root.add_child(scene)
	var title: Label = scene.get_node_or_null("Panel/Title")
	check(title != null and title.text == "游戏设置", "Shows the settings title")
	var window: BaseButton = scene.get_node_or_null("Panel/Content/VBox/Rows/ModeButtons/WindowButton")
	var fullscreen: BaseButton = scene.get_node_or_null("Panel/Content/VBox/Rows/ModeButtons/FullscreenButton")
	var resolution: BaseButton = scene.get_node_or_null("Panel/Content/VBox/Rows/ResolutionButton")
	var audio: BaseButton = scene.get_node_or_null("Panel/Content/VBox/Rows/AudioButton")
	var help: BaseButton = scene.get_node_or_null("Panel/Content/VBox/Rows/HelpButton")
	var reset: BaseButton = scene.get_node_or_null("Panel/Content/VBox/Bottom/ResetButton")
	var back: BaseButton = scene.get_node_or_null("Panel/Content/VBox/Bottom/BackButton")
	for button in [window, fullscreen, resolution, audio, help, reset, back]:
		check(button is TextureButton, "Every settings control is a TextureButton")
	check((resolution.get_node("Text") as Label).text == "1920 × 1080", "Starts at the default resolution")
	# 全屏：分辨率按钮禁用、窗口按钮变暗。
	fullscreen.pressed.emit()
	check(bool(scene._settings.get("fullscreen")), "Fullscreen mode is selected")
	check(resolution.disabled, "Resolution is disabled while fullscreen")
	check(window.modulate != Color.WHITE, "The unselected window button is dimmed")
	# 回到窗口：分辨率恢复可点。
	window.pressed.emit()
	check(not bool(scene._settings.get("fullscreen")), "Windowed mode is selected again")
	check(not resolution.disabled, "Resolution is clickable in windowed mode")
	# 点分辨率循环到下一档。
	var before := (resolution.get_node("Text") as Label).text
	resolution.pressed.emit()
	check((resolution.get_node("Text") as Label).text != before, "Resolution cycles through presets")
	# 恢复默认。
	reset.pressed.emit()
	check((resolution.get_node("Text") as Label).text == "1920 × 1080", "Reset restores the default resolution")
	# 音效/操作说明的目标界面还没做，应该弹提示而不是切场景。
	audio.pressed.emit()
	check(scene.toast.visible and scene.toast.text.length() > 0, "Missing sub-screen shows a toast")
	help.pressed.emit()
	check(scene.toast.visible and scene.toast.text.length() > 0, "Help entry shows a toast too")
	scene.free()
	if failures == 0:
		print("settings: mode toggle, resolution lock/cycle, reset and buttons passed")
	quit(1 if failures else 0)

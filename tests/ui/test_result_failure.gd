extends "res://tests/gameplay_test.gd"
## 失败结算界面测试：0 收益、未计分价值、红色警告按钮与返回按钮。

const RESULT := preload("res://scenes/ui/result_failure.tscn")

var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func run() -> void:
	var scene: Control = RESULT.instantiate()
	root.add_child(scene)
	var title: Label = scene.get_node_or_null("Title")
	check(title != null and title.text == "超市打烊啦！", "Shows the closing title")
	var score: Label = scene.get_node_or_null("Receipt/Content/VBox/Score")
	check(score != null and score.text == "¥ 0", "A failed round settles at zero")
	var unscored: Label = scene.get_node_or_null("Receipt/Content/VBox/Unscored")
	check(unscored != null and unscored.text == "¥ 920（未计分）", "Shows the unscored cart value")
	var notice: Label = scene.get_node_or_null("Receipt/Content/VBox/Notice")
	check(notice != null and notice.text == "未在规定时间内完成结账", "Explains why the round failed")
	var replay: BaseButton = scene.get_node_or_null("Buttons/ReplayButton")
	check(replay is TextureButton and replay.custom_minimum_size == Vector2(640, 95),
		"Replay button uses the warning texture button setup")
	check(replay.texture_normal.resource_path.ends_with("ui_btn_warning_normal.png"),
		"Replay uses the red warning button art")
	var menu: BaseButton = scene.get_node_or_null("Buttons/MenuButton")
	check(menu is TextureButton, "Back button uses the texture button setup")
	# 未计分价值为 0 时也要显示成 ¥ 0（未计分）。
	scene.unscored_cents = 0
	scene.apply_result()
	check(unscored.text == "¥ 0（未计分）", "Zero unscored value still formats correctly")
	check(scene.format_cents(92000) == "920", "Amount formatting keeps the thousands separator")
	var consts: Dictionary = scene.get_script().get_script_constant_map()
	check(consts.get("LOADING_SCENE") == "res://scenes/ui/loading.tscn",
		"Replay enters the loading screen before the next round")
	var music: AudioStreamPlayer = scene.get("menu_music")
	var track := music.stream as AudioStreamMP3 if music else null
	check(music != null and track != null
		and track.resource_path == "res://asserts/audio/bgm/bgm_menu.mp3" and track.loop,
		"Result failure uses the looping bgm_menu track")
	check(music != null and music.bus == &"BGM" and music.autoplay and music.playing,
		"Result failure BGM plays automatically on the BGM bus")
	scene.free()
	if failures == 0:
		print("result_failure: title, zero score, unscored cart and buttons passed")
	await finish_suite(1 if failures else 0)

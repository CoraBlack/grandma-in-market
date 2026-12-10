extends "res://tests/gameplay_test.gd"
## 个人结算界面测试：金额格式、星级、新纪录（历史最高显示包含本局后的最高值）。

const RESULT := preload("res://scenes/ui/result_success.tscn")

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
	check(scene.get_node_or_null("Receipt") != null, "Receipt panel exists")
	var score: Label = scene.get_node_or_null("Receipt/Content/VBox/Score")
	check(score != null and score.text == "¥ 1,280", "Shows the total with a thousands separator")
	var best: Label = scene.get_node_or_null("Receipt/Content/VBox/Best")
	check(best != null and best.text == "¥ 1,280", "History shows the updated best on a new record")
	var badge: Control = scene.get_node_or_null("NewRecord")
	check(badge != null and badge.visible, "New record badge shows when the record is beaten")
	var clip: Control = scene.get_node_or_null("StarsClip")
	check(clip != null and is_equal_approx(clip.size.x, 350.0), "Five stars for the mockup score")
	var replay: BaseButton = scene.get_node_or_null("Buttons/ReplayButton")
	var menu: BaseButton = scene.get_node_or_null("Buttons/MenuButton")
	check(replay is TextureButton and menu is TextureButton, "Both buttons use the texture button setup")
	check(replay.custom_minimum_size == Vector2(640, 95), "Replay button keeps its container size")
	# 低于历史最高：历史保持高分，不显示新纪录，星级按本局分数裁剪。
	scene.score_cents = 5000
	scene.best_cents = 30000
	scene.new_record = false
	scene.apply_result()
	check(best.text == "¥ 300", "History keeps the older higher best")
	check(not badge.visible, "No new record when the score is below the best")
	check(scene.count_stars(5000) == 1, "Low score gets exactly one star")
	check(is_equal_approx(clip.size.x, 70.0), "The star strip clips down to one star")
	check(scene.format_cents(128000) == "1,280", "Amount formatting keeps the thousands separator")
	var consts: Dictionary = scene.get_script().get_script_constant_map()
	check(consts.get("LOADING_SCENE") == "res://scenes/ui/loading.tscn",
		"Replay enters the loading screen before the next round")
	var music: AudioStreamPlayer = scene.get("menu_music")
	var track := music.stream as AudioStreamMP3 if music else null
	check(music != null and track != null
		and track.resource_path == "res://asserts/audio/bgm/bgm_menu.mp3" and track.loop,
		"Result success uses the looping bgm_menu track")
	check(music != null and music.bus == &"BGM" and music.autoplay and music.playing,
		"Result success BGM plays automatically on the BGM bus")
	scene.free()
	if failures == 0:
		print("result_success: receipt, updated history, stars and texture buttons passed")
	await finish_suite(1 if failures else 0)

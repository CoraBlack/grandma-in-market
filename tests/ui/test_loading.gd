extends SceneTree
## 加载界面结构测试：进度条/百分比/提示齐全、按钮数为 0、进度按时间平滑前进。

const LOADING := preload("res://scenes/ui/loading.tscn")

var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func run() -> void:
	var scene: Control = LOADING.instantiate()
	root.add_child(scene)
	scene.set_process(false)
	var panel: NinePatchRect = scene.get_node_or_null("ProgressPanel")
	check(panel != null, "Progress panel uses the loading frame")
	var bar: ProgressBar = scene.get_node_or_null("ProgressPanel/ProgressBar")
	check(bar != null and bar.max_value == 100.0 and not bar.show_percentage,
		"Progress bar runs 0..100 without its own percentage label")
	var percent: Label = scene.get_node_or_null("ProgressPanel/Percent")
	check(percent != null, "Percent label exists")
	check(scene.get_node_or_null("ProgressPanel/Hint") != null, "Tip label exists")
	check(scene.get_node_or_null("Background") != null, "Background exists")
	check(scene.get_node_or_null("Grandma") != null, "Grandma art exists")
	check(scene.next_scene == "res://scenes/levels/market_demo.tscn", "Loading screen prepares the relocated game scene")
	var buttons := scene.find_children("*", "BaseButton", true, false)
	check(buttons.is_empty(), "Loading screen has no clickable buttons")
	# 等真实加载结束后，验证进度条按最短展示时间平滑前进。
	var deadline := Time.get_ticks_msec() + 5000
	while ResourceLoader.load_threaded_get_status(scene.next_scene) == ResourceLoader.THREAD_LOAD_IN_PROGRESS \
			and Time.get_ticks_msec() < deadline:
		await process_frame
	check(ResourceLoader.load_threaded_get_status(scene.next_scene) == ResourceLoader.THREAD_LOAD_LOADED,
		"The relocated market scene loads in the background")
	scene.minimum_seconds = 4.0
	scene._process(0.5)
	check(bar.value > 0.0 and bar.value < 100.0, "Progress advances while loading")
	scene._process(0.5)
	check(percent.text.ends_with("%"), "Percent label keeps a percent format")
	check(ResourceLoader.load_threaded_get(scene.next_scene) is PackedScene, "Resolve the loaded market scene")
	scene.free()
	var LoadingScript := preload("res://scripts/ui/loading/loading.gd")
	LoadingScript.pending_next_scene = "res://scenes/levels/tutorial_level.tscn"
	var routed: Control = LOADING.instantiate()
	root.add_child(routed)
	check(routed.next_scene == "res://scenes/levels/tutorial_level.tscn",
		"Loading screen consumes pending_next_scene override")
	check(LoadingScript.pending_next_scene.is_empty(), "pending_next_scene clears after _ready")
	check(ResourceLoader.load_threaded_get(routed.next_scene) is PackedScene, "Resolve the tutorial scene before exit")
	routed.free()
	if failures == 0:
		print("loading: progress bar, percent, tip and no clickable buttons passed")
	quit(1 if failures else 0)

extends Control
## 加载界面：进度条走完后进入指定场景。本界面没有可点击的按钮。

const NEXT_SCENE := "res://scenes/levels/market_demo.tscn"
const LOADING_SCENE_PATH := "res://scenes/ui/loading.tscn"

## 由跳转方（如主菜单）在进入 loading 前写入，进入 _ready 后消费并清空。
static var pending_next_scene := ""

## 进度条与百分比文字由场景注入。
@export var progress_bar: ProgressBar
@export var percent_label: Label
## 加载完成后进入的场景。
@export var next_scene := NEXT_SCENE
## 进度条至少走完的时间，避免加载太快看不清。
@export_range(0.3, 10.0, 0.1) var minimum_seconds := 1.6

## 需要在关卡入树前注入配置的流程可以接管跳转。
var on_loaded: Callable

var _elapsed := 0.0
var _requested := false
var _completed := false


## 通过加载界面跳转到指定目标场景。
static func open_scene(tree: SceneTree, target_scene: String = NEXT_SCENE) -> void:
	if tree == null:
		return
	pending_next_scene = target_scene if not target_scene.is_empty() else NEXT_SCENE
	tree.change_scene_to_file(LOADING_SCENE_PATH)


func _ready() -> void:
	if not pending_next_scene.is_empty():
		next_scene = pending_next_scene
		pending_next_scene = ""
	_requested = ResourceLoader.load_threaded_request(next_scene) == OK


func _process(delta: float) -> void:
	if _completed:
		return
	_elapsed += delta
	var real := 0.0
	var status := ResourceLoader.THREAD_LOAD_INVALID_RESOURCE
	if _requested:
		var progress: Array = []
		status = ResourceLoader.load_threaded_get_status(next_scene, progress)
		if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS and not progress.is_empty():
			real = float(progress[0])
	if status != ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		real = 1.0
	# 真实加载进度和最短展示时间取较小值：资源秒加载完时，进度条按最短时间平滑走到 100%。
	var timed := minf(_elapsed / minimum_seconds, 1.0)
	var shown := minf(real, timed)
	_set_progress(shown)
	if shown >= 1.0 and status != ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		_completed = true
		_go_next()


func _set_progress(value: float) -> void:
	var percent := clampi(roundi(value * 100.0), 0, 100)
	if progress_bar:
		progress_bar.value = percent
	if percent_label:
		percent_label.text = "%d%%" % percent


func _go_next() -> void:
	var packed: PackedScene
	if _requested:
		_requested = false
		packed = ResourceLoader.load_threaded_get(next_scene) as PackedScene
	if on_loaded.is_valid():
		on_loaded.call(packed)
	elif packed:
		get_tree().change_scene_to_packed(packed)
	else:
		get_tree().change_scene_to_file(next_scene)


func _exit_tree() -> void:
	if _requested:
		_release_request.call_deferred(get_tree(), next_scene)


static func _release_request(tree: SceneTree, path: String) -> void:
	# 离房时让加载界面立即退出，后台任务完成后再释放请求。
	var status := ResourceLoader.load_threaded_get_status(path)
	while status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		await tree.process_frame
		status = ResourceLoader.load_threaded_get_status(path)
	if status != ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
		ResourceLoader.load_threaded_get(path)

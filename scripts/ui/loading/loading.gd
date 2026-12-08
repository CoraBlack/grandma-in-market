extends Control
## 加载界面：从主菜单点「开始抢购」后进入，进度条走完后加载并进入对局。本界面没有可点击的按钮。

const NEXT_SCENE := "res://tests/market_demo/market_demo.tscn"

## 进度条与百分比文字由场景注入。
@export var progress_bar: ProgressBar
@export var percent_label: Label
## 加载完成后进入的场景。
@export var next_scene := NEXT_SCENE
## 进度条至少走完的时间，避免加载太快看不清。
@export_range(0.3, 10.0, 0.1) var minimum_seconds := 1.6

var _elapsed := 0.0
var _requested := false
var _completed := false


func _ready() -> void:
	_requested = ResourceLoader.load_threaded_request(next_scene) == OK
	if not _requested:
		_set_progress(1.0)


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
		elif status == ResourceLoader.THREAD_LOAD_LOADED:
			real = 1.0
	# 真实加载进度和最短展示时间取较小值：资源秒加载完时，进度条按最短时间平滑走到 100%。
	var timed := minf(_elapsed / minimum_seconds, 1.0)
	var shown := minf(real, timed)
	_set_progress(shown)
	if shown >= 1.0 and (not _requested or status != ResourceLoader.THREAD_LOAD_IN_PROGRESS):
		_completed = true
		_go_next()


func _set_progress(value: float) -> void:
	var percent := clampi(roundi(value * 100.0), 0, 100)
	if progress_bar:
		progress_bar.value = percent
	if percent_label:
		percent_label.text = "%d%%" % percent


func _go_next() -> void:
	if _requested:
		var packed := ResourceLoader.load_threaded_get(next_scene) as PackedScene
		if packed:
			get_tree().change_scene_to_packed(packed)
			return
	get_tree().change_scene_to_file(next_scene)

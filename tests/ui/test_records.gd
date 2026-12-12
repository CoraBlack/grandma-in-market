extends SceneTree
## 本地最高纪录测试：判定逻辑必测；能写盘时再验证存档往返。

const Records := preload("res://scripts/data/records.gd")
## 测试写在项目内（沙箱下 user:// 不可写），真实游戏仍使用 user://grandma_record.cfg。
const TEST_PATH := "res://tests/.tmp_record_test.cfg"

var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func clear() -> void:
	var dir := DirAccess.open("res://tests")
	if dir and dir.file_exists(".tmp_record_test.cfg"):
		dir.remove(".tmp_record_test.cfg")


func run() -> void:
	var first: Dictionary = Records.decision(1000, 0)
	check(first.get("previous", -1) == 0 and first.get("new_record", false) and first.get("best", -1) == 1000,
		"The first score becomes the record")
	var lower: Dictionary = Records.decision(800, 1000)
	check(lower.get("previous", -1) == 1000 and not lower.get("new_record", true)
		and lower.get("best", -1) == 1000, "A lower score does not overwrite the record")
	var higher: Dictionary = Records.decision(1500, 1000)
	check(higher.get("previous", -1) == 1000 and higher.get("new_record", false)
		and higher.get("best", -1) == 1500, "A higher score replaces the record")
	# 存档往返：仅在当前环境可写盘时验证（DSH 沙箱下会跳过）。
	clear()
	var probe := FileAccess.open(TEST_PATH, FileAccess.WRITE)
	if probe == null:
		print("records: write access unavailable here; persistence round-trip skipped")
	else:
		probe.close()
		clear()
		var legacy := ConfigFile.new()
		legacy.set_value("record", "best_cents", 1000)
		check(legacy.save(TEST_PATH) == OK, "Write a legacy save file")
		check(Records.load_best(TEST_PATH, Records.Mode.EIGHT_PLAYERS) == 1000,
			"The legacy record remains the eight-player record")
		check(Records.load_best(TEST_PATH, Records.Mode.FOUR_PLAYERS) == 0, "Four-player starts with its own empty record")
		Records.submit(800, TEST_PATH)
		var four := Records.submit(800, TEST_PATH, Records.Mode.FOUR_PLAYERS)
		check(four.new_record and four.previous == 0 and four.best == 800,
			"An eight-player record does not block a four-player record")
		check(Records.load_best(TEST_PATH) == 1000, "A four-player record does not replace the eight-player record")
		check(not Records.is_tutorial_completed(TEST_PATH), "Tutorial starts uncompleted")
		Records.mark_tutorial_completed(true, TEST_PATH)
		Records.submit(1500, TEST_PATH, Records.Mode.FOUR_PLAYERS)
		var eight := Records.submit(1200, TEST_PATH, Records.Mode.EIGHT_PLAYERS)
		check(eight.new_record and eight.previous == 1000 and eight.best == 1200,
			"A four-player record does not block an eight-player record")
		check(Records.load_best(TEST_PATH, Records.Mode.FOUR_PLAYERS) == 1500
			and Records.load_best(TEST_PATH) == 1200, "Both records round-trip independently")
		check(Records.is_tutorial_completed(TEST_PATH), "Tutorial completion persists")
		clear()
	if failures == 0:
		print("records: decision logic and persistence passed")
	quit(1 if failures else 0)

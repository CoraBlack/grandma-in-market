extends RefCounted
## 本地最高纪录的存取（user:// 下的 ConfigFile），供局末结算使用。

enum Mode { EIGHT_PLAYERS, FOUR_PLAYERS }

const SAVE_PATH := "user://grandma_record.cfg"
const SECTION := "record"
const KEY := "best_cents"
const FOUR_PLAYER_KEY := "four_player_best_cents"
const TUTORIAL_SECTION := "tutorial"
const TUTORIAL_KEY := "completed"


static func load_best(path := SAVE_PATH, mode := Mode.EIGHT_PLAYERS) -> int:
	var config := ConfigFile.new()
	if config.load(path) != OK:
		return 0
	return int(config.get_value(SECTION, _best_key(mode), 0))


static func save_best(cents: int, path := SAVE_PATH, mode := Mode.EIGHT_PLAYERS) -> void:
	var config := ConfigFile.new()
	config.load(path)
	config.set_value(SECTION, _best_key(mode), cents)
	config.save(path)


static func _best_key(mode: Mode) -> String:
	return FOUR_PLAYER_KEY if mode == Mode.FOUR_PLAYERS else KEY


## 读取新手教程是否已完成（首次启动用于判断是否自动进入教学关）。
static func is_tutorial_completed(path := SAVE_PATH) -> bool:
	var config := ConfigFile.new()
	if config.load(path) != OK:
		return false
	return bool(config.get_value(TUTORIAL_SECTION, TUTORIAL_KEY, false))


## 写入新手教程完成标记；写入失败时静默忽略以免阻塞流程。
static func mark_tutorial_completed(completed := true, path := SAVE_PATH) -> void:
	var config := ConfigFile.new()
	config.load(path)
	config.set_value(TUTORIAL_SECTION, TUTORIAL_KEY, completed)
	config.save(path)


## 纯逻辑：用本局分数和历史纪录算出结果，不落盘。
static func decision(cents: int, previous: int) -> Dictionary:
	return {"previous": previous, "best": maxi(previous, cents), "new_record": cents > previous}


## 提交一局成绩：返回 {previous, best, new_record}；破纪录时自动写入存档。
static func submit(cents: int, path := SAVE_PATH, mode := Mode.EIGHT_PLAYERS) -> Dictionary:
	var previous := load_best(path, mode)
	var result := decision(cents, previous)
	if result.new_record:
		save_best(cents, path, mode)
	return result

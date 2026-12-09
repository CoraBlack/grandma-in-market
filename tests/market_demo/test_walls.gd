extends SceneTree
## 边界墙回归测试：验证 ArenaWalls 在高速冲刺与撞角情况下不会穿墙越界。

const DEMO := preload("res://tests/market_demo/market_demo.tscn")
const TUTORIAL := preload("res://scenes/levels/tutorial_level.tscn")

var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _dash_toward(player: RigidBody2D, start: Vector2, velocity: Vector2, frames: int) -> Vector2:
	player.freeze = false
	player.linear_velocity = Vector2.ZERO
	player.global_position = start
	await physics_frame
	player.linear_velocity = velocity
	for _i in frames:
		await physics_frame
	return player.global_position


func _verify_arena_bounds(scene: PackedScene, label: String) -> void:
	var arena: Node = scene.instantiate()
	root.add_child(arena)
	await process_frame
	await process_frame
	var player: RigidBody2D = arena.player
	var rect: Rect2 = arena.floor_rect
	var cases := [
		{&"name": "top", &"start": Vector2(rect.size.x * 0.5, 64.0), &"vel": Vector2(0.0, -2400.0)},
		{&"name": "bottom", &"start": Vector2(rect.size.x * 0.5, rect.size.y - 64.0), &"vel": Vector2(0.0, 2400.0)},
		{&"name": "left", &"start": Vector2(64.0, rect.size.y * 0.5), &"vel": Vector2(-2400.0, 0.0)},
		{&"name": "right", &"start": Vector2(rect.size.x - 64.0, rect.size.y * 0.5), &"vel": Vector2(2400.0, 0.0)},
		{&"name": "top_left", &"start": Vector2(64.0, 64.0), &"vel": Vector2(-2000.0, -2000.0)},
		{&"name": "bottom_right", &"start": rect.size - Vector2(64.0, 64.0), &"vel": Vector2(2000.0, 2000.0)},
	]
	for case_data in cases:
		var final_pos := await _dash_toward(player, case_data[&"start"], case_data[&"vel"], 20)
		check(rect.has_point(final_pos), "%s: %s dash stayed inside floor_rect (%s)" % [label, case_data[&"name"], final_pos])
	arena.free()


func run() -> void:
	await _verify_arena_bounds(DEMO, "MarketDemo")
	await _verify_arena_bounds(TUTORIAL, "TutorialLevel")
	if failures == 0:
		print("walls: high-speed dashes stay inside arena bounds")
	quit(1 if failures else 0)

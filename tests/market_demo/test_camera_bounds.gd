extends SceneTree
## 相机边界测试：验证 MarketDemo 的玩家相机不会看到关卡地图外区域。

const DEMO := preload("res://tests/market_demo/market_demo.tscn")

var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func run() -> void:
	var demo: Node = DEMO.instantiate()
	root.add_child(demo)
	await process_frame
	await process_frame
	var camera: Camera2D = demo.camera
	var map_bounds := Rect2(-96.0, -96.0, demo.arena_size.x + 192.0, demo.arena_size.y + 192.0)
	check(camera.limit_left == -96 and camera.limit_top == -96, "Camera clamps top-left to -96")
	check(camera.limit_right == demo.arena_size.x + 96 and camera.limit_bottom == demo.arena_size.y + 96,
		"Camera clamps bottom-right to arena_size + 96")
	check(camera.limit_smoothed, "Camera enables limit_smoothed")
	var corners := [
		Vector2.ZERO,
		Vector2(demo.floor_rect.size.x, 0.0),
		Vector2(0.0, demo.floor_rect.size.y),
		demo.floor_rect.size,
	]
	for corner in corners:
		demo.player.global_position = corner
		demo.player.reset_physics_interpolation()
		camera.force_update_scroll()
		camera.reset_smoothing()
		camera.reset_physics_interpolation()
		await physics_frame
		await process_frame
		var visible_rect: Rect2 = demo.visible_field()
		check(map_bounds.grow(0.5).encloses(visible_rect),
			"Camera view %s stays inside map bounds %s at corner %s" % [visible_rect, map_bounds, corner])
	demo.free()
	if failures == 0:
		print("camera_bounds: player camera stays inside map bounds")
	quit(1 if failures else 0)

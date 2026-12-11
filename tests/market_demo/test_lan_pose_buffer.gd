extends SceneTree

const PoseBuffer := preload("res://scripts/network/lan_pose_buffer.gd")
const LanMarket := preload("res://scripts/network/lan_market.gd")

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var market := LanMarket.new()
	var item := LanMarket.ItemScene.instantiate() as ShopItem
	var id := market._register(item)
	var poses: PoseBuffer = market._poses
	var arrivals := [
		[1_000_000, 2_000_000, 0.0],
		[1_050_000, 2_063_000, 5.0],
		# 1.10 秒的快照丢失，随后收到乱序和重复的快照。
		[1_150_000, 2_150_000, 15.0],
		[1_200_000, 2_203_000, 20.0],
		[1_175_000, 2_210_000, 17.5],
		[1_200_000, 2_215_000, 80.0],
	]
	for frame in range(26):
		var now := 2_000_000 + frame * 10_000
		while not arrivals.is_empty() and arrivals[0][1] <= now:
			var packet: Array = arrivals.pop_front()
			var accepted := poses.push(id, packet[0], Vector2(packet[2], 0.0), [Vector2(0, -packet[2]), packet[2] / 10.0, true])
			if packet[1] >= 2_210_000:
				_check(not accepted, "Out-of-order and duplicate samples are ignored")
			poses.observe_clock(packet[0], packet[1])
		var render_time := poses.playback_time(now, 0.01)
		market._render_poses(render_time)
		var expected := maxf(0.0, (now - 2_100_000) * 0.0001)
		_check(is_equal_approx(item.position.x, expected), "Steady motion advances evenly between network packets")
		_check(is_equal_approx(item.icon.position.y, -expected), "Thrown item height follows the playback clock")
		_check(is_equal_approx(item.icon.rotation, expected / 10.0), "Thrown item rotation interpolates")
	market._render_poses(1_400_000)
	_check(item.position == Vector2(20, 0), "An empty buffer holds the last confirmed pose")
	poses.push(id, 1_450_000, Vector2(400, 0), [Vector2.ZERO, 0.0, false])
	market._render_poses(1_420_000)
	_check(item.position == Vector2(400, 0), "A teleport snaps to the new position")
	market._unregister(id)
	_check(poses.entity_ids().is_empty(), "Despawn removes pose history")
	var cart := LanMarket.CartScene.instantiate() as MarketCart
	var cart_id := market._register(cart)
	poses.push(cart_id, 0, Vector2.ZERO, [false, Vector2.from_angle(deg_to_rad(170))])
	poses.push(cart_id, 50_000, Vector2.ZERO, [false, Vector2.from_angle(deg_to_rad(-170))])
	market._render_poses(25_000)
	_check(cart.travel_heading.is_equal_approx(Vector2.LEFT), "Cart heading takes the short path across the angle boundary")
	market._unregister(cart_id)
	cart.free()
	for sample in range(20):
		poses.push(2, sample * 50_000, Vector2(sample, 0), [])
	_check(poses.bracket(2, 0)[0].position == Vector2(8, 0), "History keeps only the latest twelve samples")
	item.free()
	market.free()
	if failures == 0:
		print("lan_pose_buffer: irregular arrival, loss, reordering, interpolation and reset passed")
	quit(0 if failures == 0 else 1)


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr(message)

extends "res://tests/gameplay_test.gd"
## 角色眩晕头部四帧动画测试：覆盖玩家与 NPC 的冲撞眩晕、道具砸晕、帧循环及解晕恢复。
## 跑法：Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/market_demo/test_stun_visual.gd

const DEMO := preload("res://tests/market_demo/market_demo.tscn")
const Arena := preload("res://tests/npc_market/npc_market.gd")
const ItemData := preload("res://scripts/items/shop_item/shop_item_data.gd")

var failures := 0


func _initialize() -> void:
	run_tests.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func run_tests() -> void:
	var arena: Arena = DEMO.instantiate()
	arena.spawner.enable_shelves = false
	arena.spawner.editable_config().scatter_product_count = 0
	arena.checkout_rect = Rect2()
	root.add_child(arena)
	arena.set_physics_process(false)
	var player := arena.player
	var npc := arena.contestants[0]
	player.freeze = false
	npc.active = true
	npc.decision_left = 30.0

	for actor: MarketCharacter in [player, npc]:
		var normal_tex := actor.head_sprite.texture
		check(normal_tex != null and normal_tex.resource_path.ends_with("shared/head.png"),
			"角色初始头部贴图为 shared/head.png")
		check(actor.visual_root.get_child(2) == actor.head_sprite, "Head 保持在角色四层第 3 层")

		# 1. 冲撞致晕测试（含四帧循环与解晕复原）
		actor.stun(0.55)
		check(actor.head_sprite.texture == MarketCharacter.STUNNED_HEAD_FRAMES[0],
			"眩晕开始瞬间切换到 head_stunned_01.png")
		var seen := {actor.head_sprite.texture.resource_path: true}
		while actor.stun_left > 0.0:
			await physics_frame
			if actor.stun_left > 0.0:
				seen[actor.head_sprite.texture.resource_path] = true
		for frame_tex in MarketCharacter.STUNNED_HEAD_FRAMES:
			check(seen.has(frame_tex.resource_path), "眩晕动画播放了 %s" % frame_tex.resource_path.get_file())
		check(actor.head_sprite.texture == normal_tex, "眩晕结束后头部恢复为正常贴图")

		# 清空受击保护后测试道具砸晕
		actor.recovery_left = 0.0
		var apple: ItemData = arena.products[0]
		actor.hit_by_item(apple, Vector2.RIGHT * 400.0, actor.cart.throw_rules)
		check(actor.stun_left > 0.0 and actor.head_sprite.texture == MarketCharacter.STUNNED_HEAD_FRAMES[0],
			"被商品砸晕时同样触发晕眩头部贴图")
		while actor.stun_left > 0.0:
			await physics_frame
		check(actor.head_sprite.texture == normal_tex, "商品砸晕结束后头部恢复为正常贴图")
		actor.recovery_left = 0.0

	arena.free()
	print("stun_visual: %s" % ("all checks passed" if failures == 0 else "%d failures" % failures))
	await finish_suite(1 if failures > 0 else 0)

extends SceneTree
## TileMapLayer 版地图场景的 headless 测试。
## 跑法：Godot_v4.7.2-stable_win64_console.exe --headless --path . \
##       --script res://tests/map/test_market_scene.gd

const MAP_SCENE := preload("res://scenes/map/market_map.tscn")
const Puddles := preload("res://scripts/map/puddles.gd")

var checks := 0
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(condition: bool, description: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(description)


func run() -> void:
	var map := MAP_SCENE.instantiate() as Node2D
	check(map != null, "地图场景能实例化")
	if not map:
		finish()
		return
	root.add_child(map)
	await process_frame
	check(map.name == "NewMarketMap", "根节点是 NewMarketMap")
	for layer_name in ["Wall", "Floor", "FreshZone", "DailyZone", "ApplianceZone", "BakeryZone",
			"Aisles", "PromoPlaza", "EntranceAndCheckout", "Door", "Puddles"]:
		var layer := map.get_node_or_null(layer_name) as TileMapLayer
		check(layer != null and not layer.get_used_cells().is_empty(), "%s 层具有地砖" % layer_name)
	var floor_layer := map.get_node_or_null("Floor") as TileMapLayer
	check(floor_layer != null and floor_layer.get_used_rect() == Rect2i(0, 0, 71, 42)
		and floor_layer.get_used_cells().size() == 71 * 42, "地面要铺满 71×42 格")
	var zones := {
		"FreshZone": [Rect2i(1, 1, 32, 15), Vector2i(3, 1)],
		"ApplianceZone": [Rect2i(38, 1, 32, 15), Vector2i(5, 1)],
		"DailyZone": [Rect2i(1, 21, 32, 15), Vector2i(4, 1)],
		"BakeryZone": [Rect2i(38, 21, 32, 15), Vector2i(2, 1)],
	}
	for zone_name in zones:
		var zone := map.get_node_or_null(zone_name) as TileMapLayer
		var bounds: Rect2i = zones[zone_name][0]
		check(zone != null and zone.get_used_rect() == bounds, "%s 位于预定分区" % zone_name)
		check(zone != null and zone.get_cell_atlas_coords(bounds.get_center()) == zones[zone_name][1],
			"%s 使用对应地砖" % zone_name)
	var plaza := map.get_node_or_null("PromoPlaza") as TileMapLayer
	check(plaza != null and plaza.get_used_rect() == Rect2i(33, 16, 5, 5), "促销区位于十字通道中央")
	var door := map.get_node_or_null("Door") as TileMapLayer
	check(door != null and door.get_used_rect() == Rect2i(33, 42, 5, 1), "大门位于底边中央")
	var puddles := map.get_node_or_null("Puddles") as Puddles
	check(puddles != null and puddles.is_in_group(Puddles.GROUP_NAME), "积水层加入 puddles 组")
	check(puddles != null and puddles.contains_point(Vector2(432, 224))
		and puddles.contains_point(Vector2(752, 352)), "生鲜区的两处积水均可检测")
	check(map.get_node_or_null("Fixtures/CounterLeft") != null
		and map.get_node_or_null("Fixtures/CounterRight") != null, "底边有两座收银台")
	finish()


func finish() -> void:
	print("地图场景测试：%d 项检查，%d 项失败" % [checks, failures])
	quit(0 if failures == 0 else 1)

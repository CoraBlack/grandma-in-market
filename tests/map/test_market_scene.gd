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
	check(map.name == "MarketMap", "根节点是 MarketMap")
	var layers := {}
	for child in map.get_children():
		if child is TileMapLayer:
			layers[child.name] = child
	for layer_name in ["Wall", "Floor", "Zones", "Aisles", "Plaza", "Functions", "Door"]:
		check(layers.has(layer_name), "缺少 TileMapLayer：%s" % layer_name)
	var floor_layer: TileMapLayer = layers.get("Floor")
	var zones: TileMapLayer = layers.get("Zones")
	check(floor_layer != null and floor_layer.get_used_cells().size() == 120 * 64,
		"地面要铺满 120×64 格")
	if zones:
		check(zones.get_cell_atlas_coords(Vector2i(10, 10)) == Vector2i(3, 1), "生鲜区用青色地砖")
		check(zones.get_cell_atlas_coords(Vector2i(70, 10)) == Vector2i(4, 1), "日用区用灰色地砖")
		check(zones.get_cell_atlas_coords(Vector2i(10, 45)) == Vector2i(5, 1), "家电区用蓝色地砖")
		check(zones.get_cell_atlas_coords(Vector2i(70, 45)) == Vector2i(2, 1), "烘焙区用紫色地砖")
		# 日用/烘焙和左边两个区同宽（53 格），右侧延伸到入口/收银处下面。
		check(zones.get_cell_atlas_coords(Vector2i(110, 10)) == Vector2i(4, 1), "日用区要向右延伸")
		check(zones.get_cell_atlas_coords(Vector2i(110, 45)) == Vector2i(2, 1), "烘焙区要向右延伸")
	var plaza: TileMapLayer = layers.get("Plaza")
	if plaza:
		# 鸡蛋区四个角要盖住相邻区域的内角（检查图的四个对角方向）。
		check(plaza.get_cell_atlas_coords(Vector2i(53, 26)) == Vector2i(6, 0), "鸡蛋区左上角要覆盖到生鲜区")
		check(plaza.get_cell_atlas_coords(Vector2i(65, 26)) == Vector2i(6, 0), "鸡蛋区右上角要覆盖到日用区")
		check(plaza.get_cell_atlas_coords(Vector2i(53, 38)) == Vector2i(6, 0), "鸡蛋区左下角要覆盖到家电区")
		check(plaza.get_cell_atlas_coords(Vector2i(65, 38)) == Vector2i(6, 0), "鸡蛋区右下角要覆盖到烘焙区")
	for layer_name in ["Aisles", "Plaza", "Functions", "Door", "Puddles"]:
		var layer: TileMapLayer = layers.get(layer_name)
		check(layer != null and layer.get_used_cells().size() > 0, "%s 层要有格子" % layer_name)
	var puddles: Puddles = layers.get("Puddles") as Puddles
	check(puddles != null and puddles.is_in_group(Puddles.GROUP_NAME), "Puddles 层挂载积水脚本并加入 puddles 组")
	check(puddles != null and puddles.contains_point(Vector2(1104, 368)), "生鲜区积水格子包含世界坐标点")
	check(map.get_node_or_null("Camera2D") != null, "保留预览相机")
	finish()


func finish() -> void:
	print("地图场景测试：%d 项检查，%d 项失败" % [checks, failures])
	quit(0 if failures == 0 else 1)

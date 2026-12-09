class_name MarketPuddles
extends TileMapLayer
## 生鲜区积水层：提供圆形碰撞判定并注册到 puddles 组，供角色在物理帧检测进水状态。

const GROUP_NAME := &"puddles"


func _ready() -> void:
	add_to_group(GROUP_NAME)


func contains_point(world_position: Vector2) -> bool:
	return get_cell_source_id(local_to_map(to_local(world_position))) != -1


func contains_circle(world_position: Vector2, radius: float) -> bool:
	var local_pos := to_local(world_position)
	var scale_axes := global_transform.get_scale().abs()
	var scale_min := maxf(minf(scale_axes.x, scale_axes.y), 0.001)
	var local_radius := maxf(0.0, radius) / scale_min
	var cell_size := Vector2(tile_set.tile_size) if tile_set else Vector2(32, 32)
	var margin := Vector2(local_radius, local_radius)
	var min_cell := local_to_map(local_pos - margin)
	var max_cell := local_to_map(local_pos + margin)
	var radius_sq := local_radius * local_radius
	for x in range(min_cell.x, max_cell.x + 1):
		for y in range(min_cell.y, max_cell.y + 1):
			var cell := Vector2i(x, y)
			if get_cell_source_id(cell) == -1:
				continue
			var center := map_to_local(cell)
			var rect := Rect2(center - cell_size * 0.5, cell_size)
			if local_pos.distance_squared_to(local_pos.clamp(rect.position, rect.end)) <= radius_sq:
				return true
	return false

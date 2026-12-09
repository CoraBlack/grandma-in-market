class_name ArenaWalls
extends StaticBody2D
## 用四面无限半平面围住可行走场地，防止高速冲刺时穿墙越界。

const WALL_SPECS := [
	{&"name": &"Top", &"normal": Vector2.DOWN},
	{&"name": &"Bottom", &"normal": Vector2.UP},
	{&"name": &"Left", &"normal": Vector2.RIGHT},
	{&"name": &"Right", &"normal": Vector2.LEFT},
]


## 根据场地矩形创建或更新四面 WorldBoundaryShape2D 碰撞边界。
func fit_rect(rect: Rect2) -> void:
	var positions := [
		Vector2(0.0, rect.position.y),
		Vector2(0.0, rect.end.y),
		Vector2(rect.position.x, 0.0),
		Vector2(rect.end.x, 0.0),
	]
	for index in WALL_SPECS.size():
		var spec: Dictionary = WALL_SPECS[index]
		var wall_name: StringName = spec[&"name"]
		var collider := get_node_or_null(NodePath(wall_name)) as CollisionShape2D
		if not collider:
			collider = CollisionShape2D.new()
			collider.name = wall_name
			add_child(collider)
		var boundary := collider.shape as WorldBoundaryShape2D
		if not boundary:
			boundary = WorldBoundaryShape2D.new()
			collider.shape = boundary
		boundary.normal = spec[&"normal"]
		boundary.distance = 0.0
		collider.position = positions[index]

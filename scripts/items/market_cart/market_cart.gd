@tool
class_name MarketCart
extends RigidBody2D
## 可尾接在玩家身后的物理购物车车厢，通过 Line2D 施加双向弹簧阻尼牵引力。

signal broken_off(cart: MarketCart)
signal cargo_changed

const GROUP_NAME := &"market_carts"
const OBSTACLE_MASK := 1
const OBSTACLE_OPPOSE_DOT := -0.35
const SNAG_TENSION_ACCEL_CAP := 280.0
const SNAG_BRAKE_DECEL := 1400.0
const BAUMGARTE_FACTOR := 0.2
const REEL_IN_CLEARANCE := 2.0
const REEL_IN_TIMEOUT := 2.5
const REFERENCE_CRUISE_SPEED := 301.0
const CLICK_BOUNDS := Rect2(-14.0, -10.0, 28.0, 21.0)
const Item := preload("res://scripts/items/shop_item/shop_item.gd")
const ItemData := preload("res://scripts/items/shop_item/shop_item_data.gd")
const Grid := preload("res://scripts/characters/shop_interaction/cart_grid.gd")

@export_group("车厢属性")
## 空车自重（千克），决定车厢的刚体物理质量、牵引惯性与碰撞动量。
@export_range(0.1, 100.0, 0.1, "or_greater", "suffix:kg") var empty_cart_weight := 5.0:
	set(value):
		empty_cart_weight = maxf(0.1, value)
		if is_node_ready() and not Engine.is_editor_hint():
			_sync_mass()
## 单节子车厢的存储网格行列尺寸（默认 2×2 = 4 格，可配置）。
@export var grid_size := Vector2i(2, 2):
	set(value):
		grid_size = Vector2i(maxi(1, value.x), maxi(1, value.y))
## 兼容读取当前车厢提供的额外容量格数（等于 grid_size.x × grid_size.y）。
var extra_capacity: int:
	get: return grid_size.x * grid_size.y
## 单节车厢附加的减速权重系数（备用微调参数；实际减速统一按车链总重 M_total 计算）。
@export_range(0.0, 1.0, 0.01) var slowdown_ratio := 0.1
## 每秒自然滑行减少的速度，控制散落状态下的滑行停止距离。
@export_range(0.0, 3000.0, 1.0, "or_greater", "suffix:px/s²") var deceleration := 140.0
## 挂接拖行时每节车厢自身的滚动阻尼，较小以避免挂满多节重车时总阻尼超过主车推力。
@export_range(0.0, 500.0, 1.0, "or_greater", "suffix:px/s²") var attached_deceleration := 20.0
## 挂接状态下车轮的横向抓地阻尼系数，抑制转弯后无休止横向摆动。
@export_range(0.0, 40.0, 0.5, "or_greater") var lateral_grip := 8.0
## 首尾连接点相对车体碰撞圆中心的偏移距离；为 0 时自动取碰撞圆半径。
@export_range(0.0, 64.0, 0.5, "or_greater", "suffix:px") var anchor_offset := 12.0
## 二维行驶朝向追随牵引或运动方向的最大角速度。
@export_range(1.0, 60.0, 0.5, "or_greater", "suffix:rad/s") var turn_speed := 18.0
## 水平速度超过此值才翻转车厢贴图的左右朝向。
@export_range(0.0, 50.0, 0.1, "or_greater", "suffix:px/s") var facing_deadzone := 1.0

@export_group("连接线配置")
## 连接 Line2D 直线的最大有效长度（前车末尾中心到本车前端中心的最大间距）。
@export_range(4.0, 512.0, 1.0, "or_greater", "suffix:px") var link_max_length := 36.0:
	set(value):
		link_max_length = maxf(4.0, value)
		if _current_max_length < link_max_length:
			_current_max_length = link_max_length
## 软绳自然松弛长度；接近最大长度时仅在拉紧末端缓冲，停车不回弹对撞。
@export_range(0.0, 256.0, 1.0, "or_greater", "suffix:px") var link_slack_length := 32.0
## 连接 Line2D 直线的渲染颜色。
@export var link_color := Color(0.86, 0.91, 0.96, 0.95):
	set(value):
		link_color = value
		_sync_link_style()
## 连接 Line2D 直线的渲染像素宽度。
@export_range(0.5, 24.0, 0.5, "or_greater", "suffix:px") var link_width := 3.5:
	set(value):
		link_width = value
		_sync_link_style()
## 远距离原位尾接后，将临时绳长上限平滑收紧至最大长度的速度。
@export_range(10.0, 2000.0, 5.0, "or_greater", "suffix:px/s") var reel_in_speed := 260.0
## 远距离/前方尾接收绳归位期间的半透明视觉提示透明度，归位完成后自动恢复为 1.0。
@export_range(0.1, 1.0, 0.05) var reel_in_alpha := 0.65

@export_group("牵引与断连")
## 软绳拉伸后沿牵引方向产生双向拉力的弹簧刚度系数。
@export_range(1.0, 5000.0, 5.0, "or_greater") var spring_stiffness := 140.0
## 沿牵引方向的相对速度阻尼系数，默认设为过阻尼以抑制往复震荡。
@export_range(0.0, 500.0, 1.0, "or_greater") var spring_damping := 65.0
## 单根连接线弹簧允许施加的最大拉力上限，低于玩家推力以防多车厢极端挤压时锁死玩家。
@export_range(100.0, 20000.0, 50.0, "or_greater") var max_link_force := 4500.0
## 绕货架障碍物卡阻时的断裂拉伸倍率；受阻且间距超过「当前绳长上限 × 此倍率」时卡断。
@export_range(1.05, 4.0, 0.05, "or_greater") var break_length_ratio := 1.35
## 连线被货架障碍物卡阻且持续绷紧拉扯达到此秒数时判定为绕障卡断。
@export_range(0.02, 3.0, 0.01, "or_greater", "suffix:s") var snag_break_seconds := 0.06
## 检测两车之间牵引走廊是否刮蹭到货架拐角的判定半径（需小于车体碰撞半径以避免平直墙面误判）。
@export_range(0.5, 11.0, 0.5, "suffix:px") var link_snag_radius := 6.0
## 其他角色冲撞本节车厢时的撞断相对接近速度阈值；达到后从本节车厢处断开。
@export_range(10.0, 2000.0, 5.0, "or_greater", "suffix:px/s") var impact_break_speed := 140.0
## 副车断开后对原主人的禁止重新吸附冷却秒数（其他角色可立即抢走）。
@export_range(0.0, 5.0, 0.1, "or_greater", "suffix:s") var reattach_cooldown := 1.0

@export_group("穿过地面商品")
## 接触地面商品期间的速度衰减系数（每秒），按接触商品总重与本车质量之比缩放。
@export_range(0.0, 20.0, 0.1, "or_greater") var goods_drag := 4.0
## 同时穿过多件商品时的每秒速度衰减上限。
@export_range(0.0, 8.0, 0.1, "or_greater") var max_goods_drag := 2.0
## 经过地面商品时向两侧拨开商品的横向冲量。
@export_range(0.0, 500.0, 5.0, "or_greater") var goods_side_impulse := 120.0

@export_group("场景节点")
## 用于左右水平镜像翻转的视觉根节点。
@export var visual_root: Node2D
## 购物车贴图精灵节点。
@export var icon: Sprite2D
## 车厢圆形物理碰撞体。
@export var body_shape: CollisionShape2D
## 绘制前车末尾中心到本车前端中心连线的 Line2D 节点。
@export var link_line: Line2D:
	set(value):
		link_line = value
		_sync_link_style()

var front_vehicle: RigidBody2D
var owner_character: MarketCharacter
var travel_heading := Vector2.LEFT
## 绑定在该车厢内的商品列表与网格占位矩形；断链后不散落地面，随车保留。
var held_items: Array[ItemData] = []
var item_rects: Array[Rect2i] = []

var _current_max_length := 36.0
var _reeling_in := false
var _reel_in_elapsed := 0.0
var _reel_in_exemptions: Array[PhysicsBody2D] = []
var _last_snagged := false
var _snag_elapsed := 0.0
var _pending_impact_break := false
var _former_owner: MarketCharacter
var _reattach_cooldown_left := 0.0
var _obstacle_normals: Array[Vector2] = []
var _shoved_goods: Dictionary[int, bool] = {}
var _next_center_side := 1.0
var _previous_center := Vector2.INF
var _previous_speed := 0.0
var _goods_query := PhysicsShapeQueryParameters2D.new()
var _snag_shape := CircleShape2D.new()
var _snag_query := PhysicsShapeQueryParameters2D.new()


func _ready() -> void:
	_sync_link_style()
	if link_line:
		link_line.hide()
		link_line.clear_points()
	if Engine.is_editor_hint():
		return
	add_to_group(GROUP_NAME)
	_goods_query.collision_mask = 2
	if body_shape:
		_goods_query.shape = body_shape.shape
	_snag_shape.radius = link_snag_radius
	_snag_query.shape = _snag_shape
	_snag_query.collision_mask = OBSTACLE_MASK
	_sync_mass()


func _sync_mass() -> void:
	mass = maxf(0.1, cart_weight())


func cargo_weight() -> float:
	var total := 0.0
	for data in held_items:
		total += data.weight
	return total


func cart_weight() -> float:
	return empty_cart_weight + cargo_weight()


func slot_limit() -> int:
	return grid_size.x * grid_size.y


func used_slots() -> int:
	var total := 0
	for data in held_items:
		total += data.slots
	return total


func savings_cents() -> int:
	var total := 0
	for data in held_items:
		total += data.savings_cents()
	return total


## 收银结算：清空车厢商品（不生成地面商品），保留车体与挂接状态。
func clear_cargo() -> void:
	if held_items.is_empty() and item_rects.is_empty():
		return
	held_items.clear()
	item_rects.clear()
	if is_node_ready() and not Engine.is_editor_hint():
		_sync_mass()
	cargo_changed.emit()


func can_fit(data: ItemData) -> bool:
	return not Grid.with_item(held_items, item_rects, data, grid_size).is_empty()


func try_add_item(data: ItemData) -> bool:
	var layout := Grid.with_item(held_items, item_rects, data, grid_size)
	if layout.is_empty():
		return false
	held_items.append(data)
	item_rects = layout
	if is_node_ready() and not Engine.is_editor_hint():
		_sync_mass()
	cargo_changed.emit()
	return true


func row_order() -> Array:
	var order := range(item_rects.size())
	order.sort_custom(func(a: int, b: int) -> bool:
		var first := item_rects[a].position
		var second := item_rects[b].position
		return first.x < second.x if first.y == second.y else first.y < second.y)
	return order


func apply_offer(data: ItemData, offer: Grid.Offer) -> Array[ItemData]:
	var removed: Array[ItemData] = []
	for i in range(offer.removed.size() - 1, -1, -1):
		removed.append(held_items.pop_at(offer.removed[i]))
		item_rects.remove_at(offer.removed[i])
	held_items.append(data)
	item_rects = offer.layout
	if is_node_ready() and not Engine.is_editor_hint():
		_sync_mass()
	cargo_changed.emit()
	return removed


func pop_item_at(index: int) -> ItemData:
	var data: ItemData = held_items.pop_at(index)
	item_rects.remove_at(index)
	if is_node_ready() and not Engine.is_editor_hint():
		_sync_mass()
	cargo_changed.emit()
	return data


func set_cargo_state(new_items: Array[ItemData], new_rects: Array[Rect2i], emit_signal := true) -> void:
	held_items = new_items.duplicate()
	item_rects = new_rects.duplicate()
	if is_node_ready() and not Engine.is_editor_hint():
		_sync_mass()
	if emit_signal:
		cargo_changed.emit()


func _sync_link_style() -> void:
	if not link_line:
		return
	link_line.default_color = link_color
	link_line.width = link_width


func is_attached() -> bool:
	return is_instance_valid(front_vehicle) and is_instance_valid(owner_character)


func is_reeling_in() -> bool:
	return _reeling_in


func cart_radius() -> float:
	if not body_shape or not (body_shape.shape is CircleShape2D):
		return 12.0
	var axes := body_shape.global_transform.get_scale().abs()
	return (body_shape.shape as CircleShape2D).radius * maxf(axes.x, axes.y)


func effective_anchor_offset() -> float:
	return anchor_offset if anchor_offset > 0.0 else cart_radius()


func front_anchor_global() -> Vector2:
	var center := body_shape.global_position if body_shape else global_position
	return center + travel_heading * effective_anchor_offset()


func rear_anchor_global() -> Vector2:
	var center := body_shape.global_position if body_shape else global_position
	return center - travel_heading * effective_anchor_offset()


func can_attach_for(candidate_owner: MarketCharacter) -> bool:
	if is_attached() or is_queued_for_deletion():
		return false
	if _reattach_cooldown_left > 0.0 and is_instance_valid(_former_owner) and candidate_owner == _former_owner:
		return false
	return true


func can_interact(from: Vector2, radius: float) -> bool:
	return (not is_attached() and not is_queued_for_deletion()
		and global_position.distance_squared_to(from) <= radius * radius)


func contains_point(world_point: Vector2) -> bool:
	if icon and CLICK_BOUNDS.has_point(icon.to_local(world_point)):
		return true
	var radius := cart_radius()
	return global_position.distance_squared_to(world_point) <= radius * radius


func attach_to(lead_vehicle: RigidBody2D, head_owner: MarketCharacter) -> void:
	_clear_reel_in_state()
	front_vehicle = lead_vehicle
	owner_character = head_owner
	_former_owner = null
	_reattach_cooldown_left = 0.0
	_snag_elapsed = 0.0
	_pending_impact_break = false
	_obstacle_normals.clear()
	var center := body_shape.global_position if body_shape else global_position
	var to_lead := _front_center_global() - center
	if to_lead.length_squared() > 1.0:
		travel_heading = to_lead.normalized()
		if absf(travel_heading.x) > 0.15:
			_set_facing_right(travel_heading.x > 0.0)
	var initial_gap := _center_gap()
	_current_max_length = maxf(link_max_length, initial_gap)
	_last_snagged = false
	var train_bodies := _collect_own_train_bodies()
	if initial_gap > link_max_length or _is_blocked_by_own_train(train_bodies):
		_begin_reel_in(train_bodies)
	_sync_link_style()
	update_link_visual()
	if link_line:
		link_line.show()


func detach() -> void:
	_clear_reel_in_state()
	if is_instance_valid(owner_character) and reattach_cooldown > 0.0:
		_former_owner = owner_character
		_reattach_cooldown_left = reattach_cooldown
	else:
		_former_owner = null
		_reattach_cooldown_left = 0.0
	front_vehicle = null
	owner_character = null
	_last_snagged = false
	_snag_elapsed = 0.0
	_pending_impact_break = false
	_current_max_length = link_max_length
	if link_line:
		link_line.hide()
		link_line.clear_points()


func _exit_tree() -> void:
	_clear_reel_in_state()


func _collect_own_train_bodies() -> Array[PhysicsBody2D]:
	var bodies: Array[PhysicsBody2D] = []
	var cursor: RigidBody2D = front_vehicle
	var guard := 0
	while is_instance_valid(cursor) and guard < 32:
		if not bodies.has(cursor):
			bodies.append(cursor)
		if cursor is MarketCart:
			cursor = (cursor as MarketCart).front_vehicle
		else:
			break
		guard += 1
	if is_instance_valid(owner_character) and not bodies.has(owner_character):
		bodies.append(owner_character)
	return bodies


func _begin_reel_in(train_bodies: Array[PhysicsBody2D]) -> void:
	_reeling_in = true
	_reel_in_elapsed = 0.0
	for body in train_bodies:
		if is_instance_valid(body) and body != self and not _reel_in_exemptions.has(body):
			add_collision_exception_with(body)
			_reel_in_exemptions.append(body)
	if visual_root:
		visual_root.modulate.a = reel_in_alpha


func _clear_reel_in_state() -> void:
	_reeling_in = false
	_reel_in_elapsed = 0.0
	for body in _reel_in_exemptions:
		if is_instance_valid(body):
			remove_collision_exception_with(body)
	_reel_in_exemptions.clear()
	if visual_root:
		visual_root.modulate.a = 1.0


func _finish_reel_in(current_distance: float) -> void:
	_clear_reel_in_state()
	_snag_elapsed = 0.0
	_current_max_length = maxf(link_max_length, current_distance)


func _body_center(body: PhysicsBody2D) -> Vector2:
	if body is MarketCart and (body as MarketCart).body_shape:
		return (body as MarketCart).body_shape.global_position
	if body is MarketCharacter and (body as MarketCharacter).body_shape:
		return (body as MarketCharacter).body_shape.global_position
	return body.global_position


func _body_radius(body: PhysicsBody2D) -> float:
	if body is MarketCart:
		return (body as MarketCart).cart_radius()
	if body is MarketCharacter:
		return (body as MarketCharacter).cart_radius()
	return 12.0


func _front_heading() -> Vector2:
	if front_vehicle is MarketCart:
		return (front_vehicle as MarketCart).travel_heading
	if front_vehicle is MarketCharacter:
		return (front_vehicle as MarketCharacter).travel_heading
	return travel_heading


func _reel_in_dock_point() -> Vector2:
	var dock_offset := effective_anchor_offset() + minf(link_max_length * 0.5, maxf(6.0, link_slack_length * 0.4))
	return _front_target_global() - _front_heading() * dock_offset


func _is_blocked_by_own_train(train_bodies: Array[PhysicsBody2D]) -> bool:
	var own_center := body_shape.global_position if body_shape else global_position
	var dock_point := _reel_in_dock_point()
	var own_radius := cart_radius()
	for body in train_bodies:
		if not is_instance_valid(body) or body == self:
			continue
		var other_center := _body_center(body)
		var closest := Geometry2D.get_closest_point_to_segment(other_center, own_center, dock_point)
		if closest.distance_to(other_center) < own_radius + _body_radius(body):
			return true
	return false


func _is_overlapping_own_train() -> bool:
	var own_center := body_shape.global_position if body_shape else global_position
	var own_radius := cart_radius()
	for body in _reel_in_exemptions:
		if not is_instance_valid(body):
			continue
		var min_dist := own_radius + _body_radius(body) + REEL_IN_CLEARANCE
		if own_center.distance_squared_to(_body_center(body)) < min_dist * min_dist:
			return true
	return false


func _step_reel_in_physics(delta: float, distance: float) -> void:
	_reel_in_elapsed += delta
	var own_center := body_shape.global_position if body_shape else global_position
	var dock_point := _reel_in_dock_point()
	var to_dock := dock_point - own_center
	var dock_dist := to_dock.length()

	var approach_speed := minf(dock_dist * 8.0, reel_in_speed)
	var desired_velocity := front_vehicle.linear_velocity
	if dock_dist > 0.5:
		desired_velocity += (to_dock / dock_dist) * approach_speed
	var steer_force := (desired_velocity - linear_velocity) * mass * 12.0
	apply_central_force(steer_force.limit_length(max_link_force))

	if _is_overlapping_own_train():
		return
	var settled := distance <= link_max_length and not _is_blocked_by_own_train(_reel_in_exemptions)
	if settled or _reel_in_elapsed >= REEL_IN_TIMEOUT:
		_finish_reel_in(distance)


func update_link_visual() -> void:
	if not link_line:
		return
	if not is_attached():
		link_line.hide()
		link_line.clear_points()
		return
	link_line.show()
	link_line.points = PackedVector2Array([_front_target_global(), front_anchor_global()])


func _front_anchor_offset() -> float:
	if front_vehicle is MarketCart:
		return (front_vehicle as MarketCart).effective_anchor_offset()
	if front_vehicle is MarketCharacter:
		return (front_vehicle as MarketCharacter).cart_radius()
	return 12.0


func _link_body_span() -> float:
	return _front_anchor_offset() + effective_anchor_offset()


func _center_gap() -> float:
	var own_center := body_shape.global_position if body_shape else global_position
	return maxf(0.0, _front_center_global().distance_to(own_center) - _link_body_span())


func is_constraint_active() -> bool:
	return is_attached() and not _reeling_in and not _last_snagged


## 返回当前链接用于 PGS 迭代约束的中心连线向量与相对最大长度的余量（负值表示剩余松弛量，用于预测性止动防高速过冲）。
func constraint_data() -> Dictionary:
	var own_center := body_shape.global_position if body_shape else global_position
	var offset := _front_center_global() - own_center
	var center_dist := offset.length()
	if center_dist <= 0.001:
		return {}
	var max_center_dist := _link_body_span() + _current_max_length
	return {
		"pull_dir": offset / center_dist,
		"excess": center_dist - max_center_dist,
	}


## 按连接直线推进本节车厢与前车之间的双向弹簧阻尼与断连检测；返回 false 表示触发了卡断或撞断。
## 刚性最大长度的速度冲量约束由玩家链式多轮 PGS 求解器统一收敛施加，避免多节互相扯动。
func step_link_physics(delta: float) -> bool:
	if not is_attached():
		return false
	if _pending_impact_break:
		_pending_impact_break = false
		return false

	var own_center := body_shape.global_position if body_shape else global_position
	var center_offset := _front_center_global() - own_center
	var center_dist := center_offset.length()
	var body_span := _link_body_span()
	var distance := maxf(0.0, center_dist - body_span)

	if _reeling_in:
		_last_snagged = false
		_step_reel_in_physics(delta, distance)
		return true

	if _current_max_length > link_max_length:
		var shrunk := move_toward(_current_max_length, link_max_length, reel_in_speed * delta)
		_current_max_length = maxf(link_max_length, minf(shrunk, maxf(distance, link_max_length)))

	var pull_dir := center_offset / center_dist if center_dist > 0.001 else travel_heading
	var line_cut := _is_corridor_blocked_by_obstacle()
	var body_snagged := _is_body_blocked_against(pull_dir)
	var snagged := line_cut or body_snagged
	_last_snagged = snagged

	var rel_velocity := front_vehicle.linear_velocity - linear_velocity
	var separating_speed := rel_velocity.dot(pull_dir)
	var slack := minf(link_slack_length, _current_max_length)

	if line_cut:
		linear_velocity = linear_velocity.move_toward(Vector2.ZERO, SNAG_BRAKE_DECEL * delta)

	if distance > slack:
		var stretch := distance - slack
		var tension := clampf(stretch * spring_stiffness + separating_speed * spring_damping, 0.0, max_link_force)
		if snagged:
			tension = minf(tension, front_vehicle.mass * SNAG_TENSION_ACCEL_CAP)
		var force := pull_dir * tension
		if not line_cut:
			apply_central_force(force)
		front_vehicle.apply_central_force(-force)

	if snagged:
		if distance >= _current_max_length * break_length_ratio:
			return false
		if distance > minf(slack, _current_max_length * 0.45) and separating_speed >= -20.0:
			_snag_elapsed += delta
			if _snag_elapsed >= snag_break_seconds:
				return false
		else:
			_snag_elapsed = move_toward(_snag_elapsed, 0.0, delta)
	else:
		_snag_elapsed = 0.0

	return true


func _front_target_global() -> Vector2:
	if front_vehicle is MarketCart:
		return (front_vehicle as MarketCart).rear_anchor_global()
	if front_vehicle is MarketCharacter:
		return (front_vehicle as MarketCharacter).rear_anchor_global()
	return front_vehicle.global_position


func _front_center_global() -> Vector2:
	if front_vehicle is MarketCart and (front_vehicle as MarketCart).body_shape:
		return (front_vehicle as MarketCart).body_shape.global_position
	if front_vehicle is MarketCharacter and (front_vehicle as MarketCharacter).body_shape:
		return (front_vehicle as MarketCharacter).body_shape.global_position
	return front_vehicle.global_position


func _is_corridor_blocked_by_obstacle() -> bool:
	var from_center := _front_center_global()
	var to_center := body_shape.global_position if body_shape else global_position
	var motion := to_center - from_center
	if motion.length_squared() <= 1.0:
		return false
	var space := get_world_2d().direct_space_state
	_snag_shape.radius = minf(link_snag_radius, maxf(1.0, cart_radius() - 1.5))
	_snag_query.transform = Transform2D(0.0, from_center)
	_snag_query.motion = Vector2.ZERO
	if not space.intersect_shape(_snag_query, 1).is_empty():
		return true
	_snag_query.motion = motion
	var sweep := space.cast_motion(_snag_query)
	return sweep[0] < 1.0


func _is_body_blocked_against(pull_dir: Vector2) -> bool:
	for normal in _obstacle_normals:
		if normal.dot(pull_dir) < OBSTACLE_OPPOSE_DOT:
			return true
	return false


func _set_facing_right(face_right: bool) -> void:
	if not visual_root:
		return
	if face_right != (visual_root.transform.determinant() < 0.0):
		visual_root.transform = visual_root.transform * Transform2D.FLIP_X


func _notify_impact_break() -> void:
	if is_attached():
		broken_off.emit(self)


func _cross_ground_goods(state: PhysicsDirectBodyState2D) -> void:
	if not body_shape or not body_shape.shape:
		return
	var pose := state.transform * body_shape.transform
	var center := pose.origin
	var speed := state.linear_velocity.length()
	var start := _previous_center
	if not start.is_finite() or start.distance_to(center) > maxf(speed, _previous_speed) * state.step * 2.0 + 2.0:
		start = center
		_shoved_goods.clear()
	_previous_center = center
	_previous_speed = speed
	var radius := maxf(1.0, cart_radius())
	var steps := maxi(1, ceili(start.distance_to(center) / radius))
	var heading := state.linear_velocity.normalized()
	for i in range(1, steps + 1):
		pose.origin = start.lerp(center, float(i) / steps)
		var touching: Dictionary[int, bool] = {}
		var combined_mass := 0.0
		for item in _ground_goods_at(state.get_space_state(), pose):
			var id := item.get_instance_id()
			combined_mass += item.mass
			var shoved: bool = _shoved_goods.get(id, false)
			if not shoved and speed > 1.0:
				_brush_aside(item, pose.origin, heading, speed)
				shoved = true
			touching[id] = shoved
		_shoved_goods = touching
		var drag := minf(max_goods_drag, goods_drag * combined_mass / mass)
		state.linear_velocity *= exp(-drag * state.step / steps)


func _ground_goods_at(space: PhysicsDirectSpaceState2D, pose: Transform2D) -> Array[Item]:
	_goods_query.transform = pose
	var goods: Array[Item] = []
	var excluded: Array[RID] = []
	while true:
		_goods_query.exclude = excluded
		var hits := space.intersect_shape(_goods_query, 32)
		for hit in hits:
			var item := hit.collider as Item
			if hit.rid in excluded:
				continue
			excluded.append(hit.rid)
			if item and not item.in_flight and not item.is_queued_for_deletion():
				goods.append(item)
		if hits.size() < 32:
			break
	return goods


func _brush_aside(item: Item, center: Vector2, heading: Vector2, speed: float) -> void:
	var side := Vector2(-heading.y, heading.x)
	var offset := side.dot(item.global_position - center)
	var sign_side := signf(offset)
	if absf(offset) < 0.5:
		sign_side = _next_center_side
		_next_center_side *= -1
	item.apply_central_impulse(side * sign_side * goods_side_impulse * minf(speed / REFERENCE_CRUISE_SPEED, 2.0))


func _integrate_forces(state: PhysicsDirectBodyState2D) -> void:
	if Engine.is_editor_hint():
		return
	_cross_ground_goods(state)
	var center := (state.transform * body_shape.transform).origin if body_shape else state.transform.origin

	if is_attached():
		var to_lead := _front_center_global() - center
		if to_lead.length_squared() > 4.0:
			travel_heading = Vector2.from_angle(
				rotate_toward(travel_heading.angle(), to_lead.angle(), turn_speed * state.step)
			)
		if not _reeling_in and lateral_grip > 0.0 and not state.linear_velocity.is_zero_approx():
			var forward_vel := travel_heading * state.linear_velocity.dot(travel_heading)
			var lateral_vel := state.linear_velocity - forward_vel
			state.linear_velocity = forward_vel + lateral_vel * exp(-lateral_grip * state.step)
		if absf(state.linear_velocity.x) > facing_deadzone:
			_set_facing_right(state.linear_velocity.x > 0.0)
		elif absf(travel_heading.x) > 0.15:
			_set_facing_right(travel_heading.x > 0.0)
	else:
		if state.linear_velocity.length() > facing_deadzone:
			travel_heading = Vector2.from_angle(
				rotate_toward(travel_heading.angle(), state.linear_velocity.angle(), turn_speed * state.step)
			)
		if absf(state.linear_velocity.x) > facing_deadzone:
			_set_facing_right(state.linear_velocity.x > 0.0)

	if _reattach_cooldown_left > 0.0:
		_reattach_cooldown_left = maxf(0.0, _reattach_cooldown_left - state.step)
		if _reattach_cooldown_left <= 0.0:
			_former_owner = null
	var active_decel := attached_deceleration if is_attached() else deceleration
	state.linear_velocity = state.linear_velocity.move_toward(Vector2.ZERO, active_decel * state.step)

	_obstacle_normals.clear()
	for index in state.get_contact_count():
		var collider := state.get_contact_collider_object(index)
		var normal := state.get_contact_local_normal(index)
		if collider is StaticBody2D:
			_obstacle_normals.append(normal)
		elif is_attached() and collider is MarketCharacter and collider != owner_character:
			var own_vel := state.get_contact_local_velocity_at_position(index)
			var other_vel := state.get_contact_collider_velocity_at_position(index)
			var closing := (other_vel - own_vel).dot(normal)
			if closing >= impact_break_speed:
				_pending_impact_break = true
				_notify_impact_break.call_deferred()

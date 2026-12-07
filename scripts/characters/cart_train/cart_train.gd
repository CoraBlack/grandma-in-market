class_name CartTrain
extends Node2D
## 角色身后的链式购物车车厢组件。玩家与 NPC 共用：负责尾接、断连与整条车链的约束求解。

signal sub_carts_changed
signal train_cargo_changed
signal cart_selection_changed

const Sound := preload("res://scripts/characters/character_audio.gd")
const CHAIN_CONSTRAINT_ITERATIONS := 6

## 角色身后最多可同时尾接的子购物车车厢数量。
@export_range(0, 16, 1, "or_greater") var max_sub_carts := 3
## 副车空重折算系数（M_total 计算中每节副车空重的权重，默认 1.0）。
@export_range(0.0, 2.0, 0.05, "or_greater") var trailer_weight_factor := 1.0
## 可选：指定场景中存放子购物车的父节点；未指定时自动在同物理世界中检索散落车厢。
@export var carts_parent: Node2D
## 拥有这条车链的角色（车头）。
@export var character: MarketCharacter

var sub_carts: Array[MarketCart] = []
## 当前选中的车厢序号：0 表示主车，1..sub_carts.size() 表示对应副车厢。
var selected_cart_index := 0


func cart_count() -> int:
	return 1 + sub_carts.size()


func select_cart(index: int) -> void:
	var clamped := clampi(index, 0, sub_carts.size())
	if clamped != selected_cart_index:
		selected_cart_index = clamped
		cart_selection_changed.emit()


func cycle_selected_cart(step: int) -> void:
	var total := cart_count()
	if total < 2 or step == 0:
		return
	var next := posmod(selected_cart_index + step, total)
	if next != selected_cart_index:
		selected_cart_index = next
		cart_selection_changed.emit()


## 切车规则一：保留 cart_index 所在车厢，断开其身后的全部尾续副车厢。
func cut_behind_index(cart_index: int) -> bool:
	var start_sub_index := clampi(cart_index, 0, sub_carts.size())
	if start_sub_index >= sub_carts.size():
		return false
	detach_sub_carts_at(start_sub_index)
	return true


## 切车规则一（按当前选中游标）：从当前选中的车厢起保留本身，断开其后所有车厢。
func cut_selected_cart_trailing() -> bool:
	return cut_behind_index(selected_cart_index)


## 切车规则二：断开全部副车厢，仅保留主车。
func cut_all_sub_carts() -> bool:
	if sub_carts.is_empty():
		return false
	detach_sub_carts_at(0)
	return true


func can_attach_more_carts() -> bool:
	return sub_carts.size() < max_sub_carts


func extra_slots() -> int:
	var total := 0
	for sub_cart in sub_carts:
		if is_instance_valid(sub_cart):
			total += sub_cart.slot_limit()
	return total


func train_weight() -> float:
	var total := 0.0
	for sub_cart in sub_carts:
		if is_instance_valid(sub_cart):
			total += sub_cart.empty_cart_weight * trailer_weight_factor + sub_cart.cargo_weight()
	return total


func attached_drag_force() -> float:
	var total := 0.0
	for sub_cart in sub_carts:
		if is_instance_valid(sub_cart):
			total += sub_cart.mass * sub_cart.attached_deceleration
	return total


func train_cargo_weight() -> float:
	var total := 0.0
	for sub_cart in sub_carts:
		if is_instance_valid(sub_cart):
			total += sub_cart.cargo_weight()
	return total


func train_used_slots() -> int:
	var total := 0
	for sub_cart in sub_carts:
		if is_instance_valid(sub_cart):
			total += sub_cart.used_slots()
	return total


func train_savings_cents() -> int:
	var total := 0
	for sub_cart in sub_carts:
		if is_instance_valid(sub_cart):
			total += sub_cart.savings_cents()
	return total


func _on_sub_cart_cargo_changed() -> void:
	train_cargo_changed.emit()


func _interaction_origin() -> Vector2:
	return character.cart.global_position


func _interaction_radius() -> float:
	return character.cart.pickup_radius


func available_ground_carts() -> Array[MarketCart]:
	return _available_ground_carts()


func _available_ground_carts() -> Array[MarketCart]:
	var available: Array[MarketCart] = []
	if carts_parent:
		for child in carts_parent.get_children():
			var sub_cart := child as MarketCart
			if sub_cart and not sub_cart.is_attached() and not sub_cart.is_queued_for_deletion():
				available.append(sub_cart)
	var own_world := get_world_2d()
	for node in get_tree().get_nodes_in_group(MarketCart.GROUP_NAME):
		var sub_cart := node as MarketCart
		if (sub_cart and sub_cart.get_world_2d() == own_world
				and not sub_cart.is_attached() and not sub_cart.is_queued_for_deletion()
				and not available.has(sub_cart)):
			available.append(sub_cart)
	return available


func try_attach_cart(candidate: MarketCart) -> bool:
	if not can_attach_more_carts() or not is_instance_valid(candidate):
		return false
	if not candidate.can_attach_for(character) or not candidate.can_interact(_interaction_origin(), _interaction_radius()):
		return false
	var lead: RigidBody2D = character if sub_carts.is_empty() else sub_carts[-1]
	if not candidate.broken_off.is_connected(detach_sub_carts_from):
		candidate.broken_off.connect(detach_sub_carts_from)
	if not candidate.cargo_changed.is_connected(_on_sub_cart_cargo_changed):
		candidate.cargo_changed.connect(_on_sub_cart_cargo_changed)
	sub_carts.append(candidate)
	candidate.attach_to(lead, character)
	character.cart.sfx.play(Sound.Cue.PICKUP)
	sub_carts_changed.emit()
	return true


func try_attach_cart_at(world_position: Vector2) -> bool:
	if not can_attach_more_carts():
		return false
	var candidates := _available_ground_carts()
	for index in range(candidates.size() - 1, -1, -1):
		var candidate := candidates[index]
		if candidate.contains_point(world_position) and try_attach_cart(candidate):
			return true
	return false


func nearest_attachable_cart() -> MarketCart:
	if not can_attach_more_carts():
		return null
	var origin := _interaction_origin()
	var nearest: MarketCart
	var best_distance := INF
	for candidate in _available_ground_carts():
		if not candidate.can_attach_for(character) or not candidate.can_interact(origin, _interaction_radius()):
			continue
		var distance := origin.distance_squared_to(candidate.global_position)
		if distance < best_distance:
			nearest = candidate
			best_distance = distance
	return nearest


func detach_sub_carts_from(from_cart: MarketCart) -> void:
	var start_index := sub_carts.find(from_cart)
	if start_index >= 0:
		detach_sub_carts_at(start_index)


func detach_sub_carts_at(start_index: int) -> void:
	if start_index < 0 or start_index >= sub_carts.size():
		return
	for index in range(sub_carts.size() - 1, start_index - 1, -1):
		var detached: MarketCart = sub_carts.pop_at(index)
		if is_instance_valid(detached):
			if detached.broken_off.is_connected(detach_sub_carts_from):
				detached.broken_off.disconnect(detach_sub_carts_from)
			if detached.cargo_changed.is_connected(_on_sub_cart_cargo_changed):
				detached.cargo_changed.disconnect(_on_sub_cart_cargo_changed)
			detached.detach()
	var selection_updated := false
	if selected_cart_index > sub_carts.size():
		selected_cart_index = sub_carts.size()
		selection_updated = true
	character.cart.sfx.play(Sound.Cue.DROP)
	sub_carts_changed.emit()
	if selection_updated:
		cart_selection_changed.emit()


func _physics_process(delta: float) -> void:
	if sub_carts.is_empty() or not character or character.freeze:
		return
	for index in sub_carts.size():
		var sub_cart := sub_carts[index]
		if not is_instance_valid(sub_cart) or not sub_cart.is_inside_tree():
			detach_sub_carts_at(index)
			break
		if not sub_cart.step_link_physics(delta):
			detach_sub_carts_at(index)
			break
	_solve_chain_constraints(delta)
	_update_link_visuals()


func _process(_delta: float) -> void:
	_update_link_visuals()


func _update_link_visuals() -> void:
	for sub_cart in sub_carts:
		if is_instance_valid(sub_cart):
			sub_cart.update_link_visual()


## 对整条车链做多轮投影高斯-赛德尔速度约束，避免多节车厢相互扯动与高速过冲。
func _solve_chain_constraints(delta: float) -> void:
	var link_count := sub_carts.size()
	var constraints: Array[Dictionary] = []
	constraints.resize(link_count)
	var any_active := false
	for index in link_count:
		var sub_cart := sub_carts[index]
		if sub_cart.is_constraint_active():
			var data := sub_cart.constraint_data()
			if not data.is_empty():
				constraints[index] = data
				any_active = true
	if not any_active:
		return

	var bodies: Array[RigidBody2D] = [character]
	for sub_cart in sub_carts:
		bodies.append(sub_cart)
	var body_count := bodies.size()
	var initial_velocities: Array[Vector2] = []
	var velocities: Array[Vector2] = []
	var inv_masses: Array[float] = []
	initial_velocities.resize(body_count)
	velocities.resize(body_count)
	inv_masses.resize(body_count)
	for index in body_count:
		var body := bodies[index]
		initial_velocities[index] = body.linear_velocity
		velocities[index] = body.linear_velocity
		inv_masses[index] = 0.0 if body.freeze else 1.0 / maxf(body.mass, 0.001)

	var accumulated := PackedFloat32Array()
	accumulated.resize(link_count)
	var inv_dt := 1.0 / maxf(delta, 0.001)
	for _iter in CHAIN_CONSTRAINT_ITERATIONS:
		for index in link_count:
			var data := constraints[index]
			if data.is_empty():
				continue
			var pull_dir: Vector2 = data.pull_dir
			var excess: float = data.excess
			var inv_mass_sum := inv_masses[index] + inv_masses[index + 1]
			if inv_mass_sum <= 0.0:
				continue
			var sep_speed := (velocities[index] - velocities[index + 1]).dot(pull_dir)
			var bias := excess * (MarketCart.BAUMGARTE_FACTOR if excess > 0.0 else 1.0) * inv_dt
			var delta_j := (sep_speed + bias) / inv_mass_sum
			var old_j := accumulated[index]
			var new_j := maxf(0.0, old_j + delta_j)
			var applied_j := new_j - old_j
			if is_zero_approx(applied_j):
				continue
			accumulated[index] = new_j
			velocities[index] -= pull_dir * (applied_j * inv_masses[index])
			velocities[index + 1] += pull_dir * (applied_j * inv_masses[index + 1])

	for index in body_count:
		var dv := velocities[index] - initial_velocities[index]
		if not dv.is_zero_approx():
			bodies[index].apply_central_impulse(dv * bodies[index].mass)


func _exit_tree() -> void:
	for sub_cart in sub_carts:
		if is_instance_valid(sub_cart):
			if sub_cart.broken_off.is_connected(detach_sub_carts_from):
				sub_cart.broken_off.disconnect(detach_sub_carts_from)
			if sub_cart.cargo_changed.is_connected(_on_sub_cart_cargo_changed):
				sub_cart.cargo_changed.disconnect(_on_sub_cart_cargo_changed)
			sub_cart.detach()
	sub_carts.clear()

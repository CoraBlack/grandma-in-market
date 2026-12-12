extends Node
## 房主运行市场。访客只显示同步来的角色、商品、车链和本地界面。

const Player := preload("res://scripts/characters/player.gd")
const PlayerScene := preload("res://scenes/characters/player.tscn")
const Npc := preload("res://scripts/characters/npc_grandma/npc_grandma.gd")
const Item := preload("res://scripts/items/shop_item/shop_item.gd")
const ItemScene := preload("res://scenes/items/shop_item.tscn")
const CartScene := preload("res://scenes/items/market_cart.tscn")
const PoseBuffer := preload("res://scripts/network/lan_pose_buffer.gd")
const SNAPSHOT_INTERVAL := 1.0 / 30.0
const POSES_PER_PACKET := 12
const ITEMS_PER_MESSAGE := 20
const SHOPPING := 1

enum Entity { ITEM, CART }

var authoritative := false
var _session: Node
var _arena: Node2D
var _round_id := 0
var _slots: Array
var _people: Dictionary[int, MarketCharacter] = {}
var _names: Dictionary[int, String] = {}
var _tags: Dictionary[int, Label] = {}
var _ranking_ids: Dictionary[MarketCharacter, int] = {}
var _entity_ids: Dictionary[int, int] = {}
var _entities: Dictionary[int, RigidBody2D] = {}
var _next_id := 1
var _poses := PoseBuffer.new()
var _inventories: Dictionary[int, Dictionary] = {}
var _product_definitions: Dictionary[ShopItemData, Array] = {}
var _products: Dictionary[Array, ShopItemData] = {}
var _links: Array = []
var _event: Array = []
var _remote_clock_stamp := -1
var _update_left := 0.0
var _ping_left := 0.0
var _menu: CanvasLayer
var _resume: Button


func configure(session: Node, arena: Node2D, id: int, slots: Array) -> void:
	_session = session
	_arena = arena
	_round_id = id
	_slots = slots
	authoritative = session.hosting
	if not authoritative:
		process_priority = -10


func spawn_shoppers(zones: Array[Dictionary]) -> void:
	for seat in _slots.size():
		var entry: Dictionary = _slots[seat]
		var peer_id: int = entry.id
		var shopper: MarketCharacter
		if peer_id < 0:
			shopper = _arena.make_npc(entry.profile, seat, zones)
		else:
			shopper = _spawn_human(peer_id, entry.name)
		_arena.add_shopper(shopper, seat, _slots.size())
		_people[peer_id] = shopper
		_ranking_ids[shopper] = peer_id
		_register(shopper)
		if shopper is Player and shopper != _arena.player:
			shopper.set_process_input(false)
			shopper.set_process_unhandled_input(false)
			shopper.set_process(false)
			shopper.cart.set_process(false)
		if not authoritative:
			_make_replica(shopper)
			shopper.cart_train.set_physics_process(false)
			shopper.cart_train.set_process(false)
			if shopper != _arena.player:
				shopper.set_process(false)
				shopper.cart.set_process(false)


func _spawn_human(peer_id: int, username: String) -> Player:
	var local: bool = peer_id == _session.local_id()
	var player: Player = _arena.player if local else PlayerScene.instantiate()
	player.freeze = true
	player.allow_ready_charge = false
	_names[peer_id] = username
	if local:
		_arena.player_marker.text = username + "（你）"
		if not authoritative:
			player.network_input = _session
			player.camera.process_callback = Camera2D.CAMERA2D_PROCESS_IDLE
	else:
		player.remote_controlled = true
		player.cart.remote_controlled = true
		player.cart.show_item_info = false
		player.camera.enabled = false
		player.get_node("Hud").hide()
		var tag: Label = _arena.player_marker.duplicate()
		tag.text = username
		player.add_child(tag)
		_tags[peer_id] = tag
	return player


func name_tag(shopper: MarketCharacter) -> Label:
	return _tags.get(_ranking_ids.get(shopper, 0))


func arena_built() -> void:
	_arena.hud.settings_override = _toggle_menu
	_arena.hud.set_ping_ms(_session.ping_ms())
	_make_menu()
	_session.arena_loaded(self, _round_id)


func show_setup_error(message: String) -> void:
	_session.round_failed.call_deferred(message)


func begin_round() -> void:
	if authoritative:
		for shopper in _people.values():
			if shopper is Player:
				shopper.allow_ready_charge = true
		_arena.set_physics_process(true)
	else:
		_arena.player.network_can_charge = true


func open_market() -> void:
	for shopper in _people.values():
		if shopper is Player:
			shopper.allow_ready_charge = false
			shopper.freeze = false


func freeze_players() -> void:
	for shopper in _people.values():
		var player := shopper as Player
		if not player:
			continue
		player.allow_ready_charge = false
		player.network_can_charge = false
		player.network_shopping = false
		player.freeze = true
		player.linear_velocity = Vector2.ZERO
		player.cart.sfx.set_motion(0.0)
		player.set_network_menu(true)


func drive_player(peer_id: int, direction: Vector2) -> void:
	var player := _people.get(peer_id) as Player
	if player:
		player.network_drive(direction)


func control_player(peer_id: int, action: int, aim: Vector2, point: Vector2) -> void:
	var player := _people.get(peer_id) as Player
	if player:
		player.network_action(action, aim, point)


func remove_player(peer_id: int) -> void:
	var player := _people.get(peer_id) as Player
	if not player:
		return
	player.cart.spill_all()
	player.cart_train.cut_all_sub_carts()
	_forget_shopper(peer_id, player)


func _forget_shopper(peer_id: int, shopper: MarketCharacter) -> void:
	_people.erase(peer_id)
	_tags.erase(peer_id)
	_ranking_ids.erase(shopper)
	_inventories.erase(peer_id)
	_arena.shoppers.erase(shopper)
	_arena._checkout_inside.erase(shopper)
	shopper.queue_free()


func ranking_id(shopper: MarketCharacter) -> int:
	return _ranking_ids[shopper]


func display_name(peer_id: int) -> String:
	return _names[peer_id]


func _process(delta: float) -> void:
	if _session.state != _session.State.PLAYING:
		return
	_ping_left -= delta
	if _ping_left <= 0.0:
		_arena.hud.set_ping_ms(_session.ping_ms())
		_ping_left = 0.5
	if not authoritative:
		_render_poses(_poses.playback_time(Time.get_ticks_usec(), delta))
		_arena._check_player_zone()
	_update_left -= delta
	if _update_left > 0.0:
		return
	_update_left = SNAPSHOT_INTERVAL - fposmod(-_update_left, SNAPSHOT_INTERVAL)
	if authoritative:
		sync_world()
		_send_poses()
	else:
		var direction := Input.get_vector(&"drive_left", &"drive_right", &"drive_up", &"drive_down")
		_session.send_input(Vector2.ZERO if _menu.visible else direction)


func _register(body: RigidBody2D) -> int:
	var instance := body.get_instance_id()
	if _entity_ids.has(instance):
		return _entity_ids[instance]
	var id := _next_id
	_next_id += 1
	_entity_ids[instance] = id
	_entities[id] = body
	return id


func _id_of(body: RigidBody2D) -> int:
	return _entity_ids.get(body.get_instance_id(), 0) if is_instance_valid(body) else 0


func sync_world() -> void:
	var present := {}
	for character in _people.values():
		present[_id_of(character)] = true
	var added: Array = []
	var links: Array = []
	var removed := PackedInt32Array()
	for child in _arena.carts.get_children():
		var cart := child as MarketCart
		if cart and not cart.is_queued_for_deletion():
			_register_dynamic(cart, Entity.CART, present, added)
	for child in _arena.items.get_children():
		var item := child as Item
		if item and not item.is_queued_for_deletion():
			_register_dynamic(item, Entity.ITEM, present, added)
	for id in _entities.keys():
		if not present.has(id):
			removed.append(id)
			_unregister(id)
		elif _entities[id] is MarketCart:
			var cart := _entities[id] as MarketCart
			if cart.is_attached():
				links.append([id, _id_of(cart.front_vehicle), _id_of(cart.owner_character)])
	var captions := {}
	for npc in _arena.contestants:
		captions[_id_of(npc)] = npc.caption.text
	var event := [_arena._round_event, _arena.event_announcement, captions]
	if not added.is_empty() or not removed.is_empty() or links != _links or event != _event:
		# 先生成所有实体，再发送依赖它们的车链和库存。
		for index in range(0, added.size(), ITEMS_PER_MESSAGE):
			_session.publish_world(added.slice(index, index + ITEMS_PER_MESSAGE), PackedInt32Array(), [], [])
		_session.publish_world([], removed, links, event)
		_links = links
		_event = event
	for peer_id in _people:
		if peer_id > _session.HOST_ID:
			_sync_inventory(peer_id, _people[peer_id])


func _register_dynamic(body: RigidBody2D, kind: Entity, present: Dictionary, added: Array) -> void:
	var is_new := _id_of(body) == 0
	var id := _register(body)
	present[id] = true
	if not is_new:
		return
	var item := body as Item
	var definition := _definition(item.data) if item else []
	added.append([id, kind, body.position, definition, _appearance(body)])


func _unregister(id: int) -> void:
	_entities.erase(id)
	var instance: Variant = _entity_ids.find_key(id)
	if instance != null:
		_entity_ids.erase(instance)
	_poses.erase(id)


func _definition(product: ShopItemData) -> Array:
	if not _product_definitions.has(product):
		_product_definitions[product] = [
			product.item_name, product.category, product.price, product.discount_percent,
			product.weight, product.length, product.width, product.texture.resource_path,
			product.throw_spin_speed,
		]
	return _product_definitions[product]


func _decode(definition: Array) -> ShopItemData:
	if not _products.has(definition):
		var product := ShopItemData.new()
		product.item_name = definition[0]
		product.category = definition[1]
		product.price = definition[2]
		product.discount_percent = definition[3]
		product.weight = definition[4]
		product.length = definition[5]
		product.width = definition[6]
		var path: String = definition[7]
		if path.begins_with("res://asserts/") and ResourceLoader.exists(path, "Texture2D"):
			product.texture = load(path) as Texture2D
		product.throw_spin_speed = definition[8]
		_products[definition] = product
	return _products[definition]


func apply_world(added: Array, removed: PackedInt32Array, links: Array, event: Array) -> void:
	for entry: Array in added:
		var id: int = entry[0]
		var body: RigidBody2D
		var parent: Node2D
		if entry[1] == Entity.ITEM:
			body = ItemScene.instantiate()
			(body as Item).data = _decode(entry[3])
			parent = _arena.items
		else:
			body = CartScene.instantiate()
			parent = _arena.carts
		body.position = entry[2]
		parent.add_child(body)
		_make_replica(body)
		_entities[id] = body
		_apply_appearance(body, entry[4])
	for id in removed:
		var body := _entities.get(id) as RigidBody2D
		if body is MarketCharacter:
			_forget_shopper(ranking_id(body), body)
		elif body:
			body.queue_free()
		_unregister(id)
	if event.is_empty():
		return
	_apply_links(links)
	if event[0] != _arena._round_event:
		_arena.show_round_event(event[0], event[1])
	for id in event[2]:
		var npc := _entities.get(id) as Npc
		if npc and npc.caption.text != event[2][id]:
			npc.caption.text = event[2][id]
			npc.caption.reset_size()


func _make_replica(body: RigidBody2D) -> void:
	body.freeze = true
	body.collision_layer = 0
	body.collision_mask = 0
	body.set_physics_process(false)
	body.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF


func _apply_links(links: Array) -> void:
	for body in _entities.values():
		var cart := body as MarketCart
		if cart:
			cart.front_vehicle = null
			cart.owner_character = null
	for entry: Array in links:
		var cart := _entities.get(entry[0]) as MarketCart
		if cart:
			cart.front_vehicle = _entities.get(entry[1]) as RigidBody2D
			cart.owner_character = _entities.get(entry[2]) as MarketCharacter


func _appearance(body: RigidBody2D) -> Array:
	var shopper := body as MarketCharacter
	if shopper:
		return [shopper.visual_root.transform.determinant() < 0.0, shopper.travel_heading, shopper._stun_frame_index, shopper.linear_velocity.length()]
	var cart := body as MarketCart
	if cart:
		return [cart.visual_root.transform.determinant() < 0.0, cart.travel_heading]
	var item := body as Item
	return [item.icon.position, item.icon.rotation, item.in_flight]


func _apply_appearance(body: RigidBody2D, appearance: Array, next: Array = [], weight := 0.0) -> void:
	var later := appearance if next.is_empty() else next
	var shopper := body as MarketCharacter
	if shopper:
		_apply_facing(shopper.visual_root, appearance[0])
		shopper.travel_heading = _lerp_heading(appearance[1], later[1], weight)
		var frame: int = appearance[2]
		shopper.head_sprite.texture = shopper.STUNNED_HEAD_FRAMES[frame] if frame >= 0 else shopper._normal_head_texture
		shopper.cart.sfx.set_motion(lerpf(appearance[3], later[3], weight))
		return
	var cart := body as MarketCart
	if cart:
		_apply_facing(cart.visual_root, appearance[0])
		cart.travel_heading = _lerp_heading(appearance[1], later[1], weight)
		return
	var item := body as Item
	var icon_position: Vector2 = appearance[0]
	item.icon.position = icon_position.lerp(later[0], weight)
	item.icon.rotation = lerp_angle(appearance[1], later[1], weight)
	item.in_flight = appearance[2]


func _lerp_heading(from: Vector2, to: Vector2, weight: float) -> Vector2:
	return Vector2.from_angle(lerp_angle(from.angle(), to.angle(), weight))


func _apply_facing(visual: Node2D, flipped: bool) -> void:
	if flipped != (visual.transform.determinant() < 0.0):
		visual.transform = visual.transform * Transform2D.FLIP_X


func _send_poses() -> void:
	var stamp := Time.get_ticks_usec()
	var batch: Array = []
	for id in _entities:
		var body := _entities[id]
		if body is Item and body.shelf_bound:
			continue
		batch.append([id, body.position, _appearance(body)])
		if batch.size() >= POSES_PER_PACKET:
			_session.publish_motion(stamp, _arena.phase, _arena.remaining, batch)
			batch = []
	if not batch.is_empty():
		_session.publish_motion(stamp, _arena.phase, _arena.remaining, batch)


func apply_motion(stamp: int, phase: int, remaining: float, poses: Array) -> void:
	_poses.observe_clock(stamp, Time.get_ticks_usec())
	if stamp > _remote_clock_stamp:
		_remote_clock_stamp = stamp
		if _arena.phase != phase and phase == SHOPPING:
			_arena.hud.set_broadcast_text("今日特价，手慢无！")
			_arena.round_music.play()
			_arena.player.network_shopping = true
		_arena.phase = phase
		_arena.remaining = remaining
		_arena.update_clock()
		_arena._sync_hud()
	for entry: Array in poses:
		var id: int = entry[0]
		var body := _entities.get(id) as RigidBody2D
		if body and _poses.push(id, stamp, entry[1], entry[2]) and body == _arena.player:
			var player := body as Player
			var stunned: bool = entry[2][2] >= 0
			player.network_can_charge = not stunned
			player.network_shopping = _arena.phase == SHOPPING and not stunned
			if stunned and (player.charging or player._cutting or player.cart.press_started_ms >= 0):
				player._cancel_network_action()


func _render_poses(stamp: int) -> void:
	for id in _poses.entity_ids():
		var body := _entities[id]
		var samples := _poses.bracket(id, stamp)
		var earlier := samples[0]
		var later := samples[1]
		var weight := 0.0 if earlier == later else clampf(
			float(stamp - earlier.stamp) / float(later.stamp - earlier.stamp), 0.0, 1.0)
		body.position = earlier.position.lerp(later.position, weight)
		_apply_appearance(body, earlier.appearance, later.appearance, weight)
	for body in _entities.values():
		if body is MarketCart:
			body.update_link_visual()


func _sync_inventory(peer_id: int, shopper: Player) -> void:
	var stock: Array = []
	for product in shopper.cart.held_items:
		stock.append(_definition(product))
	var train := PackedInt32Array()
	for cart in shopper.cart_train.sub_carts:
		train.append(_id_of(cart))
	var data := {
		"stock": stock, "cells": shopper.cart.item_rects.duplicate(), "train": train,
		"mode": shopper.cart.throw_mode, "score": shopper.settled_score_cents,
	}
	if data != _inventories.get(peer_id, {}):
		_inventories[peer_id] = data
		_session.publish_inventory(peer_id, data)


func apply_inventory(data: Dictionary) -> void:
	var player: Player = _arena.player
	var cart := player.cart
	var train: Array[MarketCart] = []
	for id in data.train:
		var trailer := _entities.get(id) as MarketCart
		if trailer:
			train.append(trailer)
	var train_changed := train != player.cart_train.sub_carts
	player.cart_train.sub_carts.assign(train)
	var stock: Array[ShopItemData] = []
	for definition in data.stock:
		stock.append(_decode(definition))
	var stock_changed := stock != cart.held_items
	if stock_changed:
		cart.cancel_use()
		if stock.size() > cart.held_items.size():
			cart.sfx.play(cart.Sound.Cue.PICKUP)
	cart.held_items.assign(stock)
	cart.item_rects.assign(data.cells)
	cart.set_throw_mode(data.mode)
	if train_changed:
		player.cart_train.sub_carts_changed.emit()
	cart.inventory_changed.emit()
	cart.selection_changed.emit()
	var gained: int = data.score - player.settled_score_cents
	player.settled_score_cents = data.score
	if gained > 0:
		_arena.hud.show_income_delta(gained, data.score)


func finish_game(rankings: Array[Dictionary]) -> void:
	sync_world()
	var summaries := {}
	for peer_id in _people:
		if peer_id > 0:
			var shopper := _people[peer_id]
			summaries[peer_id] = {
				"score": shopper.settled_score_cents, "base": shopper.settled_base_cents,
				"adjustment": shopper.settled_event_adjustment_cents, "count": shopper.checkout_count,
				"unscored": shopper.cart.savings_cents(), "items": shopper.settled_item_summary(),
			}
	_session.finish_game(rankings, summaries)


func show_results(rankings: Array, summary: Dictionary) -> void:
	_menu.hide()
	if not authoritative:
		_render_poses(_remote_clock_stamp)
		_arena.freeze_round()
	_arena.results_data.assign(rankings)
	_arena.results.hide()
	_arena.update_clock()
	var receipt := _arena.receipt_scene.instantiate() as Control
	receipt.score_cents = summary.get("score", 0)
	receipt.base_cents = summary.get("base", 0)
	receipt.bonus_cents = receipt.score_cents - receipt.base_cents
	receipt.event_adjustment_cents = summary.get("adjustment", 0)
	receipt.checkout_count = summary.get("count", 0)
	receipt.unscored_cents = summary.get("unscored", 0)
	receipt.item_entries.assign(summary.get("items", []))
	receipt.set_rankings(_arena.results_data, _session.local_id())
	receipt.rankings_completed = _session.return_to_room if authoritative else _session.leave_room
	receipt.rankings_complete_text = "返回大厅" if authoritative else "离开房间"
	_arena._show_result_overlay(receipt)


func _toggle_menu() -> void:
	if _session.state not in [_session.State.LOADING, _session.State.PLAYING]:
		return
	_menu.visible = not _menu.visible
	_arena.player.set_network_menu(_menu.visible)
	if _menu.visible:
		_resume.grab_focus()


func _make_menu() -> void:
	_menu = CanvasLayer.new()
	_menu.layer = 20
	add_child(_menu)
	var shade := ColorRect.new()
	shade.color = Color(0.04, 0.07, 0.12, 0.79)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_menu.add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.add_child(center)
	var options := VBoxContainer.new()
	options.custom_minimum_size.x = 300
	options.add_theme_constant_override("separation", 16)
	center.add_child(options)
	_resume = _menu_button(options, "继续游戏", _toggle_menu)
	_menu_button(options, "离开房间", _session.leave_room)
	_menu.hide()


func _menu_button(parent: Container, title: String, pressed: Callable) -> Button:
	var button := Button.new()
	button.text = title
	button.custom_minimum_size.y = 56
	button.add_theme_font_size_override("font_size", 28)
	button.pressed.connect(pressed)
	parent.add_child(button)
	return button

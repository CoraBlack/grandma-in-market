extends SceneTree

const Market := preload("res://scripts/levels/market_round.gd")
const Session := preload("res://scripts/network/lan_session.gd")
const Solo := preload("res://scenes/levels/market_demo.tscn")
const Four := preload("res://scenes/levels/market_four.tscn")
const Spectator := preload("res://scenes/levels/npc_market.tscn")

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var first := _lineup(Solo, 314)
	var repeat := _lineup(Solo, 314)
	var other := _lineup(Solo, 628)
	_check(first == repeat, "The same seed reproduces both draws")
	_check(first.names != other.names, "NPC names are independently shuffled each round")
	_check(first.positions != other.positions and first.player_position != other.player_position,
		"A new seed can put the player and NPCs in different slots")
	_check(_lineup(Spectator, 314) == _lineup(Spectator, 314), "Spectator mode also reproduces seeded draws")
	var four := _lineup(Four, 314)
	var other_four := _lineup(Four, 628)
	_check(four == _lineup(Four, 314) and four.profile_indices != other_four.profile_indices,
		"Four-player solo draws a different reproducible lineup from different seeds")
	_check(four.names.size() == 3, "Four-player solo uses three distinct NPC profiles")
	var room := Session.new()
	room.room_capacity = 4
	room.members.assign({1: "Host", 2: "Guest"})
	var slots := room._make_slots(314)
	_check(four.profile_indices.slice(0, 2) == [slots[2].profile, slots[3].profile],
		"Four-player solo and LAN use the same draw to fill NPC seats")
	room.free()
	if failures == 0:
		print("round_assignments: unique names and slots, seeded replay and variation passed")
	quit(0 if failures == 0 else 1)


func _lineup(scene: PackedScene, seed_value: int) -> Dictionary:
	var market := scene.instantiate() as Market
	market.random_seed = seed_value
	root.add_child(market)
	var positions := {}
	var names := {}
	var expected := PackedStringArray()
	for profile in market.profiles:
		expected.append(profile.nickname)
	for shopper in market.shoppers:
		_check(market.spawn_rect.has_point(shopper.position) and not positions.has(shopper.position),
			"Each participant starts in its own slot in the entrance")
		positions[shopper.position] = true
	var ordered_positions: Array[Vector2] = []
	var profile_indices: Array[int] = []
	for npc in market.contestants:
		var nickname: String = npc.display_nickname()
		_check(expected.has(nickname) and not names.values().has(nickname),
			"Each name comes from the existing pool and is used once")
		names[npc.preference.tag] = nickname
		ordered_positions.append(npc.position)
		profile_indices.append(market.profiles.find(npc.preference))
		if not market.four_player:
			_check(is_equal_approx(npc.attack_desire_scale, 1.0), "Other modes keep their existing combat balance")
	var result := {"names": names, "positions": ordered_positions,
		"player_position": market.player.position if market.player else Vector2.INF, "profile_indices": profile_indices}
	market.free()
	return result


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr(message)

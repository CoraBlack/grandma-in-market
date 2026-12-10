extends "res://tests/gameplay_test.gd"

const Keyboard := preload("res://tests/keyboard_input.gd")
const Sound := preload("res://scripts/characters/character_audio.gd")
const C := Sound.Cue
const PLAYER := preload("res://scenes/characters/player.tscn")
const NPC := preload("res://scenes/characters/npc_grandma.tscn")
const APPLE := preload("res://resources/items/apple.res")
const RICE := preload("res://resources/items/rice.res")

# Count calls at the actual playback boundary, including multiple attempts in one physics tick.
class Recorder extends Sound:
	var cues := []
	func play(cue: Cue) -> void:
		cues.append(cue)
		super(cue)

var failures := 0
var world: Node2D
var items: Node2D
var player = PLAYER.instantiate()
var npc = NPC.instantiate()
var player_audio: Recorder
var npc_audio: Recorder


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func expect(audio: Recorder, cues: Array, message: String) -> void:
	check(audio.cues == cues, "%s: got %s, expected %s" % [message, audio.cues, cues])
	audio.cues.clear()


func record(actor: MarketCharacter) -> Recorder:
	var node := actor.cart.sfx
	var local := node.local_player
	node.set_script(Recorder)
	node.local_player = local
	return node as Recorder


func ticks(count: int) -> void:
	for tick in count:
		await physics_frame


func trigger(value: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.device = 2
	event.axis = JOY_AXIS_TRIGGER_RIGHT
	event.axis_value = value
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func give(actor: MarketCharacter, goods: ShopItemData) -> void:
	check(actor.cart.try_pick_up(actor.cart.spawn_item(goods, actor.position)), "Set up carried goods")


func pressed(audio: Recorder, cue: Sound.Cue) -> bool:
	return (audio.get_node(str(Sound.Cue.keys()[cue])) as AudioStreamPlayer2D).playing


func test_inventory_and_charges() -> void:
	var cart = player.cart
	var far_item = cart.spawn_item(APPLE, Vector2(300, 300))
	check(not cart.try_pick_up(far_item), "Distant goods refuse pickup")
	expect(player_audio, [], "Spawning and a failed pickup are silent")
	for i in 4:
		give(player, APPLE)
	check(not cart.try_pick_up(cart.spawn_item(RICE, player.position)), "Full cart rejects rice")
	check(player_audio.cues.size() == 4 and player_audio.cues.count(C.PICKUP) == 4, "Only the four successful pickups sound")
	player_audio.cues.clear()
	var rice = cart.spawn_item(RICE, player.position)
	check(cart.try_pick_up(rice, true) and not cart.try_pick_up(rice), "Upgrade once by replacing two apples")
	expect(player_audio, [C.DROP, C.PICKUP], "One batch drop and one pickup for an exchange")
	trigger(0.9)
	trigger(0.0)
	expect(player_audio, [C.DROP], "A short RT tap only drops")
	trigger(0.9)
	while not cart.is_aiming():
		await process_frame
	cart._process(0.0)
	cart._process(0.0)
	# Start the short dash windup while the throw windup is already audible.
	Keyboard.send_key(KEY_SPACE, true)
	Keyboard.send_key(KEY_SPACE, true, true)
	expect(player_audio, [C.THROW_CHARGE, C.DRIVE_CHARGE], "Charge each held action once")
	check(pressed(player_audio, C.DRIVE_CHARGE) and pressed(player_audio, C.THROW_CHARGE),
		"Both windups are playing before the keyboard release")
	await ticks(2)
	Keyboard.send_key(KEY_SPACE, false)
	check(not pressed(player_audio, C.DRIVE_CHARGE) and pressed(player_audio, C.THROW_CHARGE), "Drive release leaves throw windup audible")
	trigger(0.0)
	expect(player_audio, [C.DASH, C.THROW], "Keyboard launch and RT throw each sound on release")
	check(not pressed(player_audio, C.THROW_CHARGE), "Releasing the item stops its windup")
	trigger(0.9)
	while not cart.is_aiming():
		await process_frame
	cart._process(0.0)
	Keyboard.send_key(KEY_SPACE, true)
	check(pressed(player_audio, C.DRIVE_CHARGE) and pressed(player_audio, C.THROW_CHARGE),
		"Both windups are playing before the pad disconnects")
	Input.joy_connection_changed.emit(2, false)
	check(player.charging and cart.press_started_ms < 0
		and pressed(player_audio, C.DRIVE_CHARGE) and not pressed(player_audio, C.THROW_CHARGE),
		"Pad removal only cancels the pad windup")
	trigger(0.0)
	player.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	Keyboard.send_key(KEY_SPACE, false)
	expect(player_audio, [C.THROW_CHARGE, C.DRIVE_CHARGE], "Cancelled inputs have no release sound")
	cart.spill_all()
	cart.spill_all()
	expect(player_audio, [C.DROP], "A whole cart spills once; an empty cart stays quiet")
	player.freeze = true
	player.allow_ready_charge = true
	Keyboard.send_key(KEY_SPACE, true)
	Keyboard.send_key(KEY_SPACE, false)
	expect(player_audio, [C.DRIVE_CHARGE], "Early countdown release only cancels the preload")
	player.freeze = false


func test_npc_actions() -> void:
	player.linear_velocity = Vector2.ZERO
	npc.linear_velocity = Vector2.RIGHT * 20
	npc.set_action(npc.Action.PICK)
	var destination: Vector2 = npc.position + Vector2.RIGHT * 1500
	for i in ceili(npc.charge_seconds * 60) + 2:
		npc.steer(destination, npc.cruise_speed, 0, 1.0 / 60.0)
	expect(npc_audio, [C.DRIVE_CHARGE, C.DASH], "The travel boost charges once and launches")
	npc.begin_dash(Vector2.RIGHT, player)
	expect(npc_audio, [C.DASH], "An immediate attack dash has no invented windup")
	npc.linear_velocity = Vector2.ZERO
	player.position = npc.position + Vector2.RIGHT * 180
	give(npc, APPLE)
	expect(npc_audio, [C.PICKUP], "NPC pickup")
	for interrupted in [true, false]:
		npc.throw_held_seconds = 0
		npc.pending_ammo = APPLE
		npc.set_action(npc.Action.AIM_THROW, player)
		npc.advance_throw(npc.cart.throw_rules.hold_seconds * 0.5)
		expect(npc_audio, [], "NPC waits for the throw threshold")
		npc.advance_throw(npc.cart.throw_rules.hold_seconds * 0.5 + 0.001)
		npc.advance_throw(0.001)
		expect(npc_audio, [C.THROW_CHARGE], "NPC throw windup sounds once")
		if interrupted:
			npc.set_action(npc.Action.WAIT)
			check(not pressed(npc_audio, C.THROW_CHARGE), "An abandoned NPC throw stops charging")
		else:
			npc.advance_throw(npc.cart.throw_rules.charge_seconds)
			expect(npc_audio, [C.THROW], "Actual AI release throws the item")


func collide(a: MarketCharacter, b: MarketCharacter, speed: float) -> void:
	a.position = Vector2(300, 300)
	b.position = Vector2(346, 300)
	for actor in [a, b]:
		actor.linear_velocity = Vector2.ZERO
		actor.stun_left = 0
		actor.recovery_left = 0
		actor.deceleration = 0
	await ticks(3)
	a.linear_velocity = Vector2.RIGHT * speed
	await ticks(22)


func test_impacts() -> void:
	for item in items.get_children():
		item.free()
	for actor in [npc, player]:
		give(actor, APPLE)
		give(actor, APPLE)
	player_audio.cues.clear()
	npc_audio.cues.clear()
	await collide(player, npc, 100)
	expect(player_audio, [], "A low-speed graze is quiet")
	expect(npc_audio, [], "The NPC also skips the graze")
	await collide(player, npc, 320)
	expect(player_audio, [C.RAM_HIT], "Player ram produces one contact sound")
	expect(npc_audio, [C.DROP], "Stunned NPC spills its cargo without a stun cue")
	await collide(npc, player, 320)
	expect(player_audio, [C.STUN, C.RAM_HIT, C.DROP], "NPC ram stuns the player and spills once")
	expect(npc_audio, [], "The other cart does not duplicate contact audio")
	player.hit_by_item(APPLE, Vector2.LEFT * 350, npc.cart.throw_rules)
	expect(player_audio, [], "A second hit during stun is quiet")
	player.stun_left = 0
	player.recovery_left = 1
	player.hit_by_item(APPLE, Vector2.LEFT * 350, npc.cart.throw_rules)
	expect(player_audio, [], "A protected cart is quiet")
	player.recovery_left = 0
	player.hit_by_item(APPLE, Vector2.LEFT * 350, npc.cart.throw_rules)
	expect(player_audio, [C.STUN], "A projectile stuns an empty player without a cargo sound")
	npc.hit_by_item(APPLE, Vector2.LEFT * 350, player.cart.throw_rules)
	expect(npc_audio, [], "A projectile stunning an empty NPC is silent at the victim")
	var ballast: ShopItemData = APPLE.duplicate()
	ballast.weight = npc.mass
	give(npc, ballast)
	npc_audio.cues.clear()
	await collide(player, npc, 190)
	expect(player_audio, [C.SIDE_PUSH], "Only one sideways contact cue for a weak attacker")
	expect(npc_audio, [], "The heavy defender does not double the sound")
	give(player, ballast)
	player_audio.cues.clear()
	# Matching inward speeds in the next contact give identical powers.
	player.position = Vector2(300, 300)
	npc.position = Vector2(350, 300)
	player.linear_velocity = Vector2.ZERO
	npc.linear_velocity = Vector2.ZERO
	await ticks(3)
	player.linear_velocity = Vector2.RIGHT * 180
	npc.linear_velocity = Vector2.LEFT * 180
	await ticks(12)
	expect(player_audio, [C.SIDE_PUSH], "Balanced carts share a single sideways cue")
	expect(npc_audio, [], "No second cue on a balanced contact")


func test_move_loop() -> void:
	var voice := npc_audio.get_node("MOVE_LOOP") as AudioStreamPlayer2D
	check((voice.stream as AudioStreamOggVorbis).loop, "The cart roll sound loops")
	npc_audio.set_motion(0.0)
	check(not voice.playing, "A parked cart is silent")
	npc_audio.set_motion(60.0)
	check(voice.playing, "A rolling cart plays the loop")
	var slow_db := voice.volume_db
	npc_audio.set_motion(400.0)
	check(voice.volume_db > slow_db, "A faster cart is louder")
	npc_audio.set_motion(5.0)
	check(not voice.playing, "Slowing to a stop ends the loop")
	var player_voice := player_audio.get_node("MOVE_LOOP") as AudioStreamPlayer2D
	player_audio.set_motion(400.0)
	check(player_voice.volume_db > voice.volume_db, "The local cart is louder than NPCs at equal speed")
	player_audio.set_motion(0.0)


func run() -> void:
	world = Node2D.new()
	items = Node2D.new()
	world.add_child(items)
	player_audio = record(player)
	npc_audio = record(npc)
	for actor in [player, npc]:
		actor.cart.items_parent = items
		world.add_child(actor)
	npc.position = Vector2(1200, 500)
	root.add_child(world)
	npc.active = true
	npc.set_physics_process(false)
	await ticks(3)
	check(player_audio.has_node("STUN") and not npc_audio.has_node("STUN"), "Only the local player owns a stun voice")
	check(root.get_audio_listener_2d().get_parent() == player_audio, "Listen at the local cart")
	var bus := AudioServer.get_bus_index(&"SFX")
	check(bus > 0 and AudioServer.get_bus_effect(bus, 0) is AudioEffectHardLimiter, "Limit the shared SFX mix")
	await test_inventory_and_charges()
	test_npc_actions()
	await test_impacts()
	test_move_loop()
	# Scene teardown must dispose of a live windup as well as the current listener.
	npc_audio.set_charge(C.DRIVE_CHARGE, true)
	var old_voice: WeakRef = weakref(npc_audio.get_node("DRIVE_CHARGE"))
	world.free()
	check(old_voice.get_ref() == null and root.get_audio_listener_2d() == null, "Teardown releases the charge and the listener")
	if failures == 0:
		print("character_audio: player and NPC actions, independent charges, contact and stun routing passed")
	await finish_suite(1 if failures else 0)

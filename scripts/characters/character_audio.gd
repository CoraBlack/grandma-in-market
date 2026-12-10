extends Node2D
## 每辆车自带声源。长按声各占独立声道，以便弹射与投掷分别取消。

enum Cue { PICKUP, DROP, DASH, THROW, RAM_HIT, SIDE_PUSH, STUN, DRIVE_CHARGE, THROW_CHARGE, CHECKOUT, MOVE_LOOP, SPLASH, PICKUP_BLOCKED }
const CHARGE := preload("res://asserts/audio/sfx/sfx_charge.ogg")
const STREAMS := {
	Cue.PICKUP: preload("res://asserts/audio/sfx/sfx_pickup.ogg"),
	Cue.DROP: preload("res://asserts/audio/sfx/sfx_drop.ogg"),
	Cue.DASH: preload("res://asserts/audio/sfx/sfx_dash.wav"),
	Cue.THROW: preload("res://asserts/audio/sfx/sfx_throw.wav"),
	Cue.RAM_HIT: preload("res://asserts/audio/sfx/sfx_ram_hit.ogg"),
	Cue.SIDE_PUSH: preload("res://asserts/audio/sfx/sfx_side_push.ogg"),
	Cue.STUN: preload("res://asserts/audio/sfx/sfx_stun.wav"),
	Cue.DRIVE_CHARGE: CHARGE,
	Cue.THROW_CHARGE: CHARGE,
	Cue.CHECKOUT: preload("res://asserts/audio/sfx/sfx_checkout.ogg"),
	Cue.MOVE_LOOP: preload("res://asserts/audio/sfx/sfx_cart_move_loop.ogg"),
	Cue.SPLASH: preload("res://asserts/audio/sfx/sfx_splash.ogg"),
	Cue.PICKUP_BLOCKED: preload("res://asserts/audio/alts/sfx_checkout_scanner_beep.wav"),
}
## 车速超过此值才播放滚动声，达到巡航速度参考值时音量最大。
const MOVE_MIN_SPEED := 30.0
const MOVE_FULL_SPEED := 300.0
const MOVE_QUIET_DB := -18.0
## 提高入水瞬间的溅水声，让它在车轮声和背景音乐中更容易听清。
const SPLASH_GAIN_DB := 5.0

## 本地玩家居中播放，并将附近角色的听点设在自己的车上。
@export var local_player := false
@export_range(-40.0, 0.0, 0.5, "suffix:dB") var player_volume_db := -6.0
## NPC 相对玩家的音量衰减，随后再按距离衰减。
@export_range(0.0, 30.0, 0.5, "suffix:dB") var npc_reduction_db := 6.0
@export_range(1.0, 5000.0, 10.0, "or_greater", "suffix:px") var hearing_distance := 1000.0

var _voices: Dictionary[Cue, AudioStreamPlayer2D] = {}
var _charging: Dictionary[Cue, bool] = {}


func _ready() -> void:
	if local_player:
		var listener := AudioListener2D.new()
		add_child(listener)
		listener.make_current()
	for cue: Cue in STREAMS:
		if cue in [Cue.STUN, Cue.PICKUP_BLOCKED] and not local_player:
			continue
		var voice := AudioStreamPlayer2D.new()
		voice.name = Cue.keys()[cue]
		voice.stream = STREAMS[cue]
		voice.bus = &"SFX"
		voice.max_distance = hearing_distance
		voice.volume_db = player_volume_db if local_player else player_volume_db - npc_reduction_db
		voice.panning_strength = 0.0 if local_player else 1.0
		voice.max_polyphony = 1 if cue in [Cue.DRIVE_CHARGE, Cue.THROW_CHARGE, Cue.MOVE_LOOP, Cue.SPLASH] else 2
		if cue == Cue.SPLASH:
			voice.volume_db += SPLASH_GAIN_DB
		elif cue == Cue.PICKUP_BLOCKED:
			voice.volume_db -= 8.0
			voice.pitch_scale = 0.75
			voice.max_polyphony = 1
		add_child(voice)
		_voices[cue] = voice


func _exit_tree() -> void:
	for voice in _voices.values():
		voice.stop()
	_charging.clear()


func play(cue: Cue) -> void:
	var voice: AudioStreamPlayer2D = _voices.get(cue)
	if voice:
		voice.play()


## 根据当前车速启停滚动循环声，并按速度调节音量。
func set_motion(speed: float) -> void:
	var voice: AudioStreamPlayer2D = _voices.get(Cue.MOVE_LOOP)
	if not voice:
		return
	if speed < MOVE_MIN_SPEED:
		if voice.playing:
			voice.stop()
		return
	var ratio := clampf((speed - MOVE_MIN_SPEED) / (MOVE_FULL_SPEED - MOVE_MIN_SPEED), 0.0, 1.0)
	var base_db := player_volume_db if local_player else player_volume_db - npc_reduction_db
	voice.volume_db = base_db + lerpf(MOVE_QUIET_DB, 0.0, ratio)
	if not voice.playing:
		voice.play()


func set_charge(cue: Cue, active: bool) -> void:
	if active == _charging.has(cue):
		return
	if active:
		_charging[cue] = true
		play(cue)
	else:
		_charging.erase(cue)
		_voices[cue].stop()

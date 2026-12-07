extends Node2D
## 每辆车自带声源。长按声各占独立声道，以便弹射与投掷分别取消。

enum Cue { PICKUP, DROP, DASH, THROW, RAM_HIT, SIDE_PUSH, STUN, DRIVE_CHARGE, THROW_CHARGE, CHECKOUT }
const CHARGE := preload("res://asserts/audio/sfx/sfx_charge.wav")
const STREAMS := {
	Cue.PICKUP: preload("res://asserts/audio/sfx/sfx_pickup.wav"),
	Cue.DROP: preload("res://asserts/audio/sfx/sfx_drop.wav"),
	Cue.DASH: preload("res://asserts/audio/sfx/sfx_dash.wav"),
	Cue.THROW: preload("res://asserts/audio/sfx/sfx_throw.wav"),
	Cue.RAM_HIT: preload("res://asserts/audio/sfx/sfx_ram_hit.wav"),
	Cue.SIDE_PUSH: preload("res://asserts/audio/sfx/sfx_side_push.wav"),
	Cue.STUN: preload("res://asserts/audio/sfx/sfx_stun.wav"),
	Cue.DRIVE_CHARGE: CHARGE,
	Cue.THROW_CHARGE: CHARGE,
	Cue.CHECKOUT: preload("res://asserts/audio/sfx/sfx_checkout.wav"),
}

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
		if cue == Cue.STUN and not local_player:
			continue
		var voice := AudioStreamPlayer2D.new()
		voice.name = Cue.keys()[cue]
		voice.stream = STREAMS[cue]
		voice.bus = &"SFX"
		voice.max_distance = hearing_distance
		voice.volume_db = player_volume_db if local_player else player_volume_db - npc_reduction_db
		voice.panning_strength = 0.0 if local_player else 1.0
		voice.max_polyphony = 1 if cue in [Cue.DRIVE_CHARGE, Cue.THROW_CHARGE] else 2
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


func set_charge(cue: Cue, active: bool) -> void:
	if active == _charging.has(cue):
		return
	if active:
		_charging[cue] = true
		play(cue)
	else:
		_charging.erase(cue)
		_voices[cue].stop()

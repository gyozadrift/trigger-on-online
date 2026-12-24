# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Node

const CUES := {
	"genyo":preload("res://battle_frontend/art/audio/genyo.wav"),
	"mantis":preload("res://battle_frontend/art/audio/mantis.wav"),
	"scorpion_roll":preload("res://battle_frontend/art/audio/scorpion_roll.wav"),
	"scorpion_step":preload("res://battle_frontend/art/audio/scorpion_step.wav"),
	"scorpion_snap":preload("res://battle_frontend/art/audio/scorpion_snap.wav"),
	"scorpion_brace":preload("res://battle_frontend/art/audio/scorpion_brace.wav"),
	"pad_set":preload("res://battle_frontend/art/audio/pad_set.wav"),
	"pad_break":preload("res://battle_frontend/art/audio/pad_break.wav"),
	"chameleon":preload("res://battle_frontend/art/audio/chameleon.wav"),
	"starmaker":preload("res://battle_frontend/art/audio/starmaker.wav"),
	"shield_lower":preload("res://battle_frontend/art/audio/shield_lower.wav"),
	"contact_metal":preload("res://battle_frontend/art/audio/contact_metal.wav"),
	"contact_wood":preload("res://battle_frontend/art/audio/contact_wood.wav"),
	"gun_hound":preload("res://battle_frontend/art/audio/hound.wav"),
	"gun_viper":preload("res://battle_frontend/art/audio/viper.wav"),
	"gun_meteor":preload("res://battle_frontend/art/audio/meteor.wav"),
	"cube_scatter":preload("res://battle_frontend/art/audio/cube_scatter.wav"),
	"composite_ready":preload("res://battle_frontend/art/audio/composite_ready.wav"),
	"fusion_asteroid_asteroid":preload("res://battle_frontend/art/audio/fusion_asteroid_asteroid.wav"),
	"fusion_asteroid_viper":preload("res://battle_frontend/art/audio/fusion_asteroid_viper.wav"),
	"fusion_asteroid_hound":preload("res://battle_frontend/art/audio/fusion_asteroid_hound.wav"),
	"fusion_asteroid_meteor":preload("res://battle_frontend/art/audio/fusion_asteroid_meteor.wav"),
	"fusion_viper_asteroid":preload("res://battle_frontend/art/audio/fusion_viper_asteroid.wav"),
	"fusion_viper_viper":preload("res://battle_frontend/art/audio/fusion_viper_viper.wav"),
	"fusion_viper_hound":preload("res://battle_frontend/art/audio/fusion_viper_hound.wav"),
	"fusion_viper_meteor":preload("res://battle_frontend/art/audio/fusion_viper_meteor.wav"),
	"fusion_hound_asteroid":preload("res://battle_frontend/art/audio/fusion_hound_asteroid.wav"),
	"fusion_hound_viper":preload("res://battle_frontend/art/audio/fusion_hound_viper.wav"),
	"fusion_hound_hound":preload("res://battle_frontend/art/audio/fusion_hound_hound.wav"),
	"fusion_hound_meteor":preload("res://battle_frontend/art/audio/fusion_hound_meteor.wav"),
	"fusion_meteor_asteroid":preload("res://battle_frontend/art/audio/fusion_meteor_asteroid.wav"),
	"fusion_meteor_viper":preload("res://battle_frontend/art/audio/fusion_meteor_viper.wav"),
	"fusion_meteor_hound":preload("res://battle_frontend/art/audio/fusion_meteor_hound.wav"),
	"fusion_meteor_meteor":preload("res://battle_frontend/art/audio/fusion_meteor_meteor.wav"),
	"asteroid":preload("res://battle_frontend/art/audio/asteroid.wav"),
	"viper":preload("res://battle_frontend/art/audio/viper.wav"),
	"hound":preload("res://battle_frontend/art/audio/hound.wav"),
	"egret":preload("res://battle_frontend/art/audio/egret.wav"),
	"lightning":preload("res://battle_frontend/art/audio/lightning.wav"),
	"ibis":preload("res://battle_frontend/art/audio/ibis.wav"),
	"handgun":preload("res://battle_frontend/art/audio/handgun.wav"),
	"assault_rifle":preload("res://battle_frontend/art/audio/assault_rifle.wav"),
	"shotgun":preload("res://battle_frontend/art/audio/shotgun.wav"),
	"gatling_cannon":preload("res://battle_frontend/art/audio/gatling_cannon.wav"),
	"grenade_gun":preload("res://battle_frontend/art/audio/grenade_gun.wav"),
	"meteor":preload("res://battle_frontend/art/audio/meteor.wav"),
	"meteor_blast":preload("res://battle_frontend/art/audio/meteor_blast.wav"),
	"senku":preload("res://battle_frontend/art/audio/senku.wav"),
	"escudo":preload("res://battle_frontend/art/audio/escudo.wav"),
	"escudo_drop":preload("res://battle_frontend/art/audio/escudo_drop.wav"),
	"shield":preload("res://battle_frontend/art/audio/shield.wav"),
	"guard":preload("res://battle_frontend/art/audio/guard.wav"),
	"guard_break":preload("res://battle_frontend/art/audio/guard_break.wav"),
	"kogetsu":preload("res://battle_frontend/art/audio/kogetsu.wav"),
	"grasshopper":preload("res://battle_frontend/art/audio/grasshopper.wav"),
	"spider":preload("res://battle_frontend/art/audio/spider.wav"),
	"pin":preload("res://battle_frontend/art/audio/pin.wav"),
	"body":preload("res://battle_frontend/art/audio/body.wav"),
	"cover":preload("res://battle_frontend/art/audio/cover.wav"),
	"blade_hit":preload("res://battle_frontend/art/audio/blade_hit.wav"),
	"land":preload("res://battle_frontend/art/audio/land.wav"),
	"bailout":preload("res://battle_frontend/art/audio/bailout.wav"),
	"incoming":preload("res://battle_frontend/art/audio/incoming.wav"),
	"confirm":preload("res://battle_frontend/art/audio/confirm.wav"),
	"swap":preload("res://battle_frontend/art/audio/swap.wav"),
	"ui_press":preload("res://battle_frontend/art/audio/ui_press.wav"),
	"water_enter":preload("res://battle_frontend/art/audio/water_enter.wav"),
	"water_exit":preload("res://battle_frontend/art/audio/water_exit.wav"),
	"swim_stroke":preload("res://battle_frontend/art/audio/swim_stroke.wav"),
	"wire_snag":preload("res://battle_frontend/art/audio/wire_snag.wav"),
	"breach":preload("res://battle_frontend/art/audio/breach.wav"),
	"support_land":preload("res://battle_frontend/art/audio/support_land.wav"),
	"raygust":preload("res://battle_frontend/art/audio/raygust.wav"),
	"raygust_mode":preload("res://battle_frontend/art/audio/raygust_mode.wav"),
	"thruster":preload("res://battle_frontend/art/audio/thruster.wav"),
	"lead_fire":preload("res://battle_frontend/art/audio/lead_fire.wav"),
	"lead_attach":preload("res://battle_frontend/art/audio/lead_attach.wav"),
	"shield_fixed":preload("res://battle_frontend/art/audio/shield_fixed.wav"),
	"escudo_break":preload("res://battle_frontend/art/audio/escudo_break.wav"),
	"cube_form":preload("res://battle_frontend/art/audio/cube_form.wav"),
	"scorpion":preload("res://battle_frontend/art/audio/scorpion.wav"),
	"cloth_toggle":preload("res://battle_frontend/art/audio/cloth_toggle.wav"),
	"ice_crack":preload("res://battle_frontend/art/audio/ice_crack.wav"),
	"pane_break":preload("res://battle_frontend/art/audio/pane_break.wav"),
}
const ALTERNATE_TAKES := {
	"body":preload("res://battle_frontend/art/audio/body_b.wav"),
	"guard":preload("res://battle_frontend/art/audio/guard_b.wav"),
	"cover":preload("res://battle_frontend/art/audio/cover_b.wav"),
	"grasshopper":preload("res://battle_frontend/art/audio/grasshopper_b.wav"),
	"asteroid":preload("res://battle_frontend/art/audio/asteroid_b.wav"),
	"hound":preload("res://battle_frontend/art/audio/hound_b.wav"),
	"viper":preload("res://battle_frontend/art/audio/viper_b.wav"),
	"meteor":preload("res://battle_frontend/art/audio/meteor_b.wav"),
	"handgun":preload("res://battle_frontend/art/audio/handgun_b.wav"),
	"assault_rifle":preload("res://battle_frontend/art/audio/assault_rifle_b.wav"),
	"shotgun":preload("res://battle_frontend/art/audio/shotgun_b.wav"),
	"grenade_gun":preload("res://battle_frontend/art/audio/grenade_gun_b.wav"),
	"gatling_cannon":preload("res://battle_frontend/art/audio/gatling_cannon_b.wav"),
	"kogetsu":preload("res://battle_frontend/art/audio/kogetsu_b.wav"),
	"blade_hit":preload("res://battle_frontend/art/audio/blade_hit_b.wav"),
	"scorpion":preload("res://battle_frontend/art/audio/scorpion_b.wav"),
}
const FIELD_UNIT := 4.8
const FIELD_REACH := 40.0
const SOUND_SPEED := 343.0
# Leave room for the second onset when a swing reaches an agent or Shield.
const CUE_GAIN_DB := {"kogetsu":-9.0,"blade_hit":1.0,"guard":-0.5,"guard_break":-0.5,
	"gun_viper":-11.5,"gun_hound":-14.0,"gun_meteor":-13.0,"lead_fire":-12.0,"gun_fusion":-10.0,
	"cube_scatter":-6.0,"composite_ready":-7.0,"scorpion_brace":-8.0,"scorpion_step":-6.0,"scorpion_snap":0.0,
	"shield_lower":-8.0,"pad_set":-7.5}
# Near-field details can yield a busy channel to the main stroke, barrel or impact.
const DETAIL_CUES := ["gun_viper","gun_hound","gun_meteor","gun_fusion","lead_fire","cube_scatter","composite_ready",
	"genyo","shield_lower","scorpion_brace","scorpion_step","pad_set"]
# Range and reference distance for the game's outdoor mix, in field metres.
const CARRY := {"egret":Vector2(195,14),"lightning":Vector2(130,10),"lead_fire":Vector2(24,4),
	"ibis":Vector2(310,19),"meteor_blast":Vector2(170,16),"handgun":Vector2(57,6),
	"assault_rifle":Vector2(72,7),"shotgun":Vector2(74,8),"gatling_cannon":Vector2(84,7.5),
	"grenade_gun":Vector2(75,8),"cloth_toggle":Vector2(7.0,2.2),
	"cube_form":Vector2(13.0,3.5),"pane_break":Vector2(36.0,5.0),"ice_crack":Vector2(42.0,5.5),
	"gun_viper":Vector2(24,3.5),"gun_hound":Vector2(24,3.5),"gun_meteor":Vector2(28,4),
	"cube_scatter":Vector2(20,5.5),"composite_ready":Vector2(15,3.5),"fusion":Vector2(47,5),"gun_fusion":Vector2(30,4),
	"genyo":Vector2(11,3),"mantis":Vector2(29,5),"scorpion_brace":Vector2(9,3),
	"scorpion_step":Vector2(15,3.6),"scorpion_roll":Vector2(17,3.6),"scorpion_snap":Vector2(21,4.2),
	"pad_set":Vector2(11,3),"pad_break":Vector2(22,4),"shield_lower":Vector2(14,3)}
var traveling: Array[Dictionary] = []
var sound_clock := 0.0
var arena_active := false
var audience_listener: AudioListener3D
var voices: Array[AudioStreamPlayer3D] = []
var local_feedback := AudioStreamPlayer.new()
var incoming_voice := AudioStreamPlayer.new()
var swap_voice := AudioStreamPlayer.new()
var variation := RandomNumberGenerator.new()
var next_voice := 0
var next_alternate := {}
var has_listener := false
func _voice(unit: float, reach: float, gain: float) -> AudioStreamPlayer3D:
	var voice := AudioStreamPlayer3D.new()
	voice.bus = &"Effects"
	voice.unit_size = unit
	voice.max_distance = reach
	voice.panning_strength = 1.5
	voice.max_db = -2.0
	voice.volume_db = gain
	add_child(voice)
	return voice

func play_cue(kind: String, strength: float) -> void:
	var voice := local_feedback
	if kind=="incoming":
		voice = incoming_voice
	elif kind=="swap":
		voice = swap_voice
	voice.stream = CUES[kind]
	voice.volume_linear = strength
	if has_listener:
		voice.play()

func _mix_family(kind: String) -> String:
	if kind.begins_with("fusion_"): return "fusion"
	if kind.begins_with("gun_fusion_"): return "gun_fusion"
	return kind

func _sample_key(kind: String) -> String:
	return kind.trim_prefix("gun_") if kind.begins_with("gun_fusion_") else kind

func play_at(kind: String, point: Vector3) -> void:
	if not has_listener or not arena_active or not CUES.has(_sample_key(kind)):
		return
	# The overhead broadcast monitors the entire field. At field level each
	# discharge and impact travels independently from its point of emission.
	if not audience_listener and kind!="bailout":
		var ear:=get_viewport().get_camera_3d()
		if not ear: return
		var distance:=ear.get_camera_transform().origin.distance_to(point)
		var reach:float=CARRY.get(_mix_family(kind),Vector2(FIELD_REACH,FIELD_UNIT)).x
		if distance>SOUND_SPEED/Engine.physics_ticks_per_second:
			traveling.append({"kind":kind,"point":point,"born":sound_clock,"reach":reach})
			return
	_play_world(kind,point)

func _play_world(kind: String, point: Vector3) -> void:
	var stream: AudioStream = CUES[_sample_key(kind)]
	var family := _mix_family(kind)
	if kind=="blade_hit" and not audience_listener:
		var ear:=get_viewport().get_camera_3d()
		if ear and ear.global_position.distance_squared_to(point)<49.0:
			# A nearby scored cut can fall on the tail of a volley. Preserve the
			# muzzle attack and position; soften only the short tails already playing.
			for firing in voices:
				if firing.playing and firing.get_meta(&"cue","") in ["asteroid","assault_rifle","cover"] and firing.global_position.distance_squared_to(point)<144.0:
					firing.volume_db=minf(firing.volume_db,-11.0)
	if kind=="guard_break":
		for firing in voices:
			if firing.playing and firing.stream in [CUES.ibis,CUES.meteor_blast] and firing.global_position.distance_squared_to(point)<144.0:
				# A close heavy report continues across the impact. Leave the
				# attack intact, then make room for the panel's fragment tail.
				firing.volume_db = -14.0
	if kind=="scorpion_snap":
		for guard_voice in voices:
			if guard_voice.playing and guard_voice.get_meta(&"cue","")=="guard" and guard_voice.global_position.distance_squared_to(point)<1.0:
				guard_voice.volume_db = minf(guard_voice.volume_db,-5.0)
	# Pellets landing together on one patch of wall get a single close impact.
	if kind in ["cover","contact_wood","contact_metal","body","guard","pane_break","ice_crack","cube_form","shield_lower"]:
		for playing in voices:
			if playing.playing and playing.get_meta(&"cue","")==kind and playing.get_playback_position()<0.055:
				if playing.global_position.distance_squared_to(point)<1.0:
					return
	# Reclaim the oldest detail before a barrel report or hit. Quiet ammunition
	# details can be skipped under load while the frame still sounds normally.
	var index := -1
	var lowest := 3
	var priority := 0 if family in DETAIL_CUES else 1
	for offset in voices.size():
		var candidate := (next_voice+offset)%voices.size()
		var current := voices[candidate]
		if not current.playing:
			index = candidate
			break
		if current.stream in [CUES.bailout,CUES.guard_break]: continue
		var current_priority := 0 if current.get_meta(&"cue","") in DETAIL_CUES else 1
		if current_priority<=priority and current_priority<lowest:
			index = candidate
			lowest = current_priority
	if index<0:
		return
	var voice := voices[index]
	voice.set_meta(&"cue",family)
	next_voice = (index+1)%voices.size()
	var alternate: AudioStream = ALTERNATE_TAKES.get(kind.trim_prefix("gun_"))
	if alternate:
		if next_alternate.get(kind,false): stream = alternate
		next_alternate[kind] = stream!=alternate
	voice.stream = stream
	voice.volume_db = CUE_GAIN_DB.get(family,-4.0)
	if not audience_listener:
		var carry:Vector2=CARRY.get(family,Vector2(FIELD_REACH,10.0 if kind=="guard_break" else FIELD_UNIT))
		voice.max_distance = carry.x
		voice.unit_size = carry.y
	voice.global_position = point
	voice.pitch_scale = variation.randf_range(0.96,1.04)
	voice.bus = _world_bus(point)
	voice.play()

func _physics_process(dt: float) -> void:
	sound_clock+=dt
	if traveling.is_empty(): return
	var ear:=get_viewport().get_camera_3d()
	if not ear:
		traveling.clear()
		return
	var listener_position:=ear.get_camera_transform().origin
	for i in range(traveling.size()-1,-1,-1):
		var wave:Dictionary=traveling[i]
		var radius:float=(sound_clock-wave.born)*SOUND_SPEED
		var distance:float=listener_position.distance_to(wave.point)
		if radius>=distance and distance<=wave.reach:
			_play_world(wave.kind,wave.point)
			traveling.remove_at(i)
		elif radius>=wave.reach:
			traveling.remove_at(i)

func _ready() -> void:
	has_listener = DisplayServer.get_name()!="headless"
	for voice: AudioStreamPlayer in [local_feedback,incoming_voice,swap_voice]:
		voice.bus = &"Effects"
		add_child(voice)
	for i in 12:
		voices.append(_voice(FIELD_UNIT,FIELD_REACH,-4.0))

func set_arena_active(active: bool) -> void:
	arena_active=active
	if not active:
		traveling.clear()
		for voice in voices:
			voice.stop()

var world_bus := Callable()

func _world_bus(source: Vector3) -> StringName:
	return world_bus.call(source) if world_bus.is_valid() else &"Effects"


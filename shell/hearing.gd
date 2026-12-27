# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Node3D
# What this seat hears of fighters and shots it is not shown. The worker says
# ["heard", half second, [[sound, eighths of a turn clockwise from north, third of its reach,
# 1 above or -1 below, 1 past a wall], ...]] and no place, so each is played from a made-up
# one: that way from the ear, in the middle of that third.

const STEP_REACH := 16.0 # Frozen main.gd: a walking step. The worker's third is of the step's own reach.
# One step both heard and drawn, as its fighter comes into view or leaves it, is at most
# this far apart (seconds); a walking fighter's own steps are 0.25 apart.
const SAME_STEP := 0.15
# The worker does not say which composite; frozen gives all of them this reach.
const NAMED := {"fusion":"fusion_asteroid_asteroid"}

var sound: Node             # sound.gd of the field pack.
var snowy := false          # The field lies under snow (its weather can come after the field).
var walls := {}             # Made-up places past a wall, for `bus`, with when each was made.
var last_step := -INF
var voices: Array[AudioStreamPlayer3D] = []
var takes := {"step_":[],"snow_step_":[]}
var foot := 0
var variation := RandomNumberGenerator.new()

func _ready() -> void:
	for i in 4:
		# As the rig's own (city_walk_actor.gd::bind), so a step is as loud heard as drawn.
		var voice := AudioStreamPlayer3D.new()
		voice.unit_size = 3.6
		voice.panning_strength = 1.5
		voice.max_db = -2.0
		voice.max_distance = STEP_REACH
		add_child(voice)
		voices.append(voice)
	for ground: String in takes:
		for side: String in ["left","right"]:
			var base := "res://battle_frontend/art/audio/"+ground+side
			takes[ground].append([load(base+".wav"),load(base+"_b.wav")])

static func made_up(ear: Vector3, eighth: int, third: int, level: int, reach: float) -> Vector3:
	var turn := eighth*PI/4.0
	return ear+Vector3(sin(turn),level*0.6,-cos(turn)).normalized()*reach*(third+0.5)/3.0

# The bus a sound at a place plays through. Two ears on speakers tell left from right only, so
# what is behind the eye loses some of its high tones. An overview has nothing behind it.
static func bus(source: Vector3, eye: Camera3D, wall: bool) -> StringName:
	# The player's own sounds stay in front, however near the camera is pushed.
	var rear := eye.projection==Camera3D.PROJECTION_PERSPECTIVE and (eye.global_transform.affine_inverse()*source).z>1.0
	if wall: return &"Past a wall to the rear" if rear else &"Past a wall"
	return &"To the rear" if rear else &"Effects"

# `unseen`: the bodies of the fighters out of view. One may have been drawn taking this very step.
func hear(item: Array, tick: int, eye: Camera3D, feet: Vector3, unseen: Array, bus_for: Callable) -> void:
	# Held up on its stream for half a second or more: over.
	if item.size()!=3 or int(item[1])*30+60<tick: return
	var now := Time.get_ticks_usec()/1000000.0
	for place: Vector3 in walls.keys():
		# The farthest report takes 0.75 s to arrive (sound.gd::play_at).
		if now-float(walls[place])>1.5: walls.erase(place)
	for cue: Array in item[2]:
		var kind: String = NAMED.get(cue[0],cue[0])
		var step := kind=="step"
		if step and _just_drawn(int(cue[1]),now,feet,unseen): continue
		var reach: float = STEP_REACH if step else sound.CARRY.get(sound._mix_family(kind),Vector2(sound.FIELD_REACH,0)).x
		var at := made_up(eye.global_position,int(cue[1]),int(cue[2]),int(cue[3]),reach)
		if int(cue[4])==1: walls[at] = now
		else: walls.erase(at)
		if step:
			last_step = now
			_step(at,bus_for.call(at))
		else: sound.play_at(kind,at)

func _just_drawn(eighth: int, now: float, feet: Vector3, unseen: Array) -> bool:
	for rig: Node3D in unseen:
		if now-rig.stepped>SAME_STEP: continue
		var way: Vector3 = rig.pictured-feet
		if absf(angle_difference(atan2(way.x,-way.z),eighth*PI/4.0))<PI*0.375: return true
	return false

func _step(at: Vector3, through: StringName) -> void:
	var voice := voices[0]
	voices.append(voices.pop_front())
	foot = 1-foot
	voice.global_position = at
	voice.bus = through
	voice.stream = takes["snow_step_" if snowy else "step_"][foot][variation.randi_range(0,1)]
	# As city_walk_actor.gd::present, whose pitch goes by the fighter: here it is not known.
	voice.pitch_scale = 0.94+0.015*variation.randi_range(0,5)+variation.randf_range(-0.055,0.055)
	voice.volume_db = -5.0+variation.randf_range(-1.3,0.3)
	voice.play()

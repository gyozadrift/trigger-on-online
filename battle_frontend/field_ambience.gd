# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends AudioStreamPlayer

const Surface := preload("res://battle_frontend/field_surface.gd")
const TOWN := preload("res://battle_frontend/art/ambience/town_air.wav")
const OPEN_AIR := preload("res://battle_frontend/art/ambience/open_air.wav")
const WINTER := preload("res://battle_frontend/art/ambience/snow_air.wav")
const RAIN := preload("res://battle_frontend/art/audio/river_storm.wav")
const ROOM := preload("res://battle_frontend/art/ambience/room_air.wav")
const ROOF_RAIN := preload("res://battle_frontend/art/ambience/rain_on_roof.wav")
const WATER := preload("res://battle_frontend/art/ambience/channel_water.wav")
const BIRDS := [preload("res://battle_frontend/art/ambience/courtyard_sparrow.wav"),preload("res://battle_frontend/art/ambience/canopy_tit.wav")]
const BRANCHES := preload("res://battle_frontend/art/ambience/branch_wind.wav")
const RUNOFF := preload("res://battle_frontend/art/ambience/eaves_runoff.wav")
const VENT := preload("res://battle_frontend/art/ambience/vent_breath.wav")

var indoor := AudioStreamPlayer.new()
var water := AudioStreamPlayer3D.new()
var rooftop_air := AudioStreamPlayer3D.new()
var detail := AudioStreamPlayer3D.new()
var rng := RandomNumberGenerator.new()
var stage_name := ""
var weather := ""
var time_of_day := ""
var world
var shelter := 0.0
var river_gain := 0.0
var clear_city := false
var fan_gain := 0.0
var next_probe := 0.0
var next_detail := 0.0
var last_bird := -1

func _ready() -> void:
	bus = &"Ambience"
	indoor.bus = bus
	for point: AudioStreamPlayer3D in [water,rooftop_air,detail]:
		point.bus = bus
		point.max_db = -4.0
		point.panning_strength = 1.10
		add_child(point)
	water.unit_size = 9.0
	water.max_distance = 68.0
	rooftop_air.stream = TOWN
	rooftop_air.unit_size = 1.5
	rooftop_air.max_distance = 5.0
	rooftop_air.max_db = -20.0
	detail.unit_size = 7.0
	detail.max_distance = 37.0
	add_child(indoor)
	for bed: AudioStreamWAV in [TOWN,OPEN_AIR,WINTER,RAIN,ROOM,ROOF_RAIN,WATER]:
		bed.loop_mode = AudioStreamWAV.LOOP_FORWARD
		bed.loop_end = roundi(bed.get_length()*bed.mix_rate)

func configure(field: String, condition: String, daylight: String, simulation) -> void:
	silence()
	stage_name = field
	weather = condition
	time_of_day = daylight
	world = simulation
	clear_city = condition=="Clear" and (field.begins_with("Cityscape ") or field in ["Exhibition Hall","Industrial Area"])
	if weather=="Rainstorm":
		stream = RAIN
	elif weather=="Snow":
		stream = WINTER
	else:
		stream = OPEN_AIR
	indoor.stream = ROOF_RAIN if weather=="Rainstorm" else ROOM
	water.stream = WATER

func begin() -> void:
	volume_linear = 0.0 if clear_city else db_to_linear(-10.0)
	play()
	indoor.volume_linear = 0.0
	indoor.play()
	if stage_name=="Riverbank A":
		water.volume_db = -80.0
		water.play()
	next_probe = 0.0
	next_detail = rng.randf_range(4.0,13.0)

func silence() -> void:
	stop()
	indoor.stop()
	water.stop()
	rooftop_air.stop()
	rooftop_air.volume_linear = 0.0
	detail.stop()
	shelter = 0.0
	river_gain = 0.0
	fan_gain = 0.0
	last_bird = -1

func advance(dt: float, ear: Vector3, overview: bool) -> void:
	if not playing or not world or not world.rank_stage: return
	next_probe -= dt
	if next_probe<=0.0:
		next_probe = 0.18
		shelter = 0.0 if overview else _shelter_at(ear)
		if stage_name=="Riverbank A": _place_water(ear,overview)
		if clear_city and time_of_day=="Day": _place_rooftop_air(ear,overview)
	var night := time_of_day=="Night"
	var outside_db := -9.0 if weather=="Rainstorm" else (-11.5 if night else -8.0)
	var weight := 1.0-exp(-dt*3.1)
	if not clear_city:
		volume_linear = lerpf(volume_linear,db_to_linear(outside_db)*lerpf(1.0,0.13,shelter),weight)
	var interior := smoothstep(0.6,1.0,shelter) if clear_city else shelter
	var roof_db := -22.0 if clear_city else (-9.0 if weather=="Rainstorm" else -8.0)
	if stage_name=="Riverbank A" and weather!="Rainstorm" and river_gain>0.5: interior=0.0
	indoor.volume_linear = lerpf(indoor.volume_linear,db_to_linear(roof_db)*interior,weight)
	if stage_name=="Riverbank A":
		water.volume_linear = lerpf(water.volume_linear,river_gain,weight)
	if rooftop_air.playing:
		rooftop_air.volume_linear = lerpf(rooftop_air.volume_linear,fan_gain,weight)
		if fan_gain==0.0 and rooftop_air.volume_linear<0.001: rooftop_air.stop()
	next_detail -= dt
	if next_detail<=0.0 and not detail.playing:
		next_detail = rng.randf_range(14.0,35.0) if night or weather=="Snow" else rng.randf_range(10.0,27.0)
		if not overview: _play_detail(ear)

func _place_rooftop_air(ear: Vector3, overview: bool) -> void:
	fan_gain = 0.0
	if overview or shelter>=1.0: return
	var source: Vector3 = world.rank_stage.nearest_rooftop_fan(ear,rooftop_air.max_distance)
	if not source.is_finite(): return
	# The roof screens the fan from listeners below its edge.
	var below := smoothstep(0.2,1.5,source.y-ear.y)
	if below>=1.0: return
	fan_gain = db_to_linear(-21.0)*(1.0-below)*(1.0-shelter)
	rooftop_air.global_position = source
	if not rooftop_air.playing:
		rooftop_air.volume_linear = 0.0
		rooftop_air.play()

func _shelter_at(ear: Vector3) -> float:
	var covered := 0
	var at := Vector2(ear.x,ear.z)
	for offset: Vector2 in [Vector2.ZERO,Vector2.LEFT,Vector2.RIGHT,Vector2.UP,Vector2.DOWN]:
		if world.rank_stage.height_at(at+offset*1.3,0.0,INF,false,-128.0)>ear.y+0.18:
			covered += 1
		elif clear_city and offset==Vector2.ZERO:
			# A roof beside the camera should not bring indoor ventilation onto the sidewalk.
			return 0.0
	return float(covered)/5.0

func _place_water(ear: Vector3, overview: bool) -> void:
	var stage = world.rank_stage
	var z := clampf(ear.z,stage.bounds.position.y,stage.bounds.end.y)
	var y: float = world.conditions.water_level()
	var banks := Surface.flood_bounds(z,y)
	var source := Vector2(clampf(ear.x,banks.x+1.6,banks.y-1.6),z)
	var frozen: bool = world.ice.active
	if frozen and not world.ice.broken.is_empty(): source=world.ice.nearest_opening(source)
	water.global_position = Vector3(source.x,y,source.y)
	var distance := ear.distance_to(water.global_position)
	river_gain = (1.0-smoothstep(8.0,62.0,distance))*db_to_linear(-3.0 if weather=="Rainstorm" else -5.0)
	if frozen and world.ice.broken.is_empty(): river_gain*=0.10
	if ear.y<y and Surface.in_water(Vector2(ear.x,ear.z),y): river_gain*=0.35
	if overview: river_gain*=0.22

func _play_detail(ear: Vector3) -> void:
	var at := Vector2(ear.x,ear.z)
	var candidates: Array = world.rank_stage.candidates(world.rank_stage.structure_bins,Rect2(at-Vector2.ONE*30.0,Vector2.ONE*60.0))
	var stream_choice: AudioStream
	var perch := Vector3.ZERO
	var matches := 0
	for owner: AABB in candidates:
		var unit: Dictionary = world.rank_stage.structures[owner]
		if unit.get("ruined",false): continue
		var sample: AudioStream
		var p := owner.get_center()
		p.y = owner.end.y
		if unit.kind=="tree" and shelter<=0.4:
			if weather=="Clear" and time_of_day=="Day":
				sample = BIRDS[1-last_bird] if last_bird>=0 else BIRDS[rng.randi_range(0,1)]
			else:
				sample = BRANCHES
		elif weather=="Rainstorm" and (unit.has("window_seed") or unit.kind=="pavilion"):
			# Runoff falls from a roof edge, including the halls' long eaves.
			var on_edge := at.clamp(Vector2(owner.position.x,owner.position.z),Vector2(owner.end.x,owner.end.z))
			if owner.has_point(Vector3(ear.x,owner.get_center().y,ear.z)):
				var dx := minf(at.x-owner.position.x,owner.end.x-at.x)
				var dz := minf(at.y-owner.position.z,owner.end.z-at.y)
				if dx<dz: on_edge.x = owner.position.x if at.x<p.x else owner.end.x
				else: on_edge.y = owner.position.z if at.y<p.z else owner.end.z
			p.x=on_edge.x
			p.z=on_edge.y
			sample = RUNOFF
		elif stage_name=="Industrial Area" and unit.kind=="chimney":
			sample = VENT
		else: continue
		if ear.distance_squared_to(p)>30.0*30.0: continue
		matches+=1
		if rng.randi_range(1,matches)==1:
			stream_choice=sample
			perch=p
	if not stream_choice: return
	if stream_choice in BIRDS: last_bird=BIRDS.find(stream_choice)
	detail.global_position = perch
	detail.stream = stream_choice
	detail.pitch_scale = rng.randf_range(0.94,1.06)
	detail.volume_db = rng.randf_range(-5.5,-3.5)-shelter*8.0
	detail.play()

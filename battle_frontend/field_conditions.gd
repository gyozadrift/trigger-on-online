# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const WEATHER := ["Clear","Rainstorm","Snow"]
const TIMES := ["Day","Night"]
const PRINT_LIFE := 22.0
const TRIP_DURATION := 4.0/3.0
const WATER_LINE := preload("res://battle_frontend/field_surface.gd").WATER_Y
const STORM_RISE := .74
const CHANNEL := preload("res://battle_frontend/field_surface.gd").CHANNEL
const CORE_EDGE := 13.0
const SHORE_EDGE := 21.0

var weather := "Clear"
var time := "Day"
var tracks: Array[Dictionary] = []

func identification_range() -> float:
	var limit := 51.0 if weather=="Rainstorm" else (83.0 if weather=="Snow" else INF)
	return minf(limit,36.0 if weather=="Rainstorm" else 46.0) if time=="Night" else limit

func footprint(actor: Dictionary,previous: Vector2,clock: float) -> void:
	if weather!="Snow" or actor.air_height>0.03 or actor.get("swimming",false):
		return
	var delta := Vector2(actor.pos)-previous
	var distance := float(actor.get("snow_step",0.0))+delta.length()
	if distance>=0.63:
		distance=fmod(distance,0.63)
		var dir := delta.normalized()
		var side := -int(actor.get("snow_foot",-1))
		actor.snow_foot=side
		var p := Vector2(actor.pos)+dir.orthogonal()*0.112*side
		tracks.append({"pos":p,"feet":actor.elevation,"dir":dir,"born":clock,"maker":actor.id})
	actor.snow_step=distance

func weathered_speed() -> float:
	return 0.73 if weather=="Snow" else 1.0

func water_current(x := 0.0) -> Vector2:
	var shore := smoothstep(CORE_EDGE,SHORE_EDGE,absf(x))
	var speed := lerpf(3.8,0.80,shore) if weather=="Rainstorm" else lerpf(0.22,0.10,shore)
	return Vector2(0,speed)

func swimming_speed() -> float:
	return 2.05 if weather=="Rainstorm" else 2.68

func water_level() -> float:
	return WATER_LINE+STORM_RISE if weather=="Rainstorm" else WATER_LINE

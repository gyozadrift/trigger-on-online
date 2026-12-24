# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const CAST_COST := {"Asteroid":1.1,"Viper":1.65,"Hound":1.5,"Meteor":4.8,
    "Egret":1.55,"Lightning":1.2,"Ibis":3.0,"Kogetsu":0.0,"Scorpion":0.24,"Grasshopper":1.6,
    "Spider":0.32,"Escudo":14.0,"Shield":0.26,"Chameleon":1.2,"Bagworm":0.30,"Raygust":0.30,"Genyo":1.50}
const BAIL_OUT_SHARE := 0.36
const STANDARD_GEAR_SHARE := 0.12
const CHIP_RESERVE := 0.12
const RAW_PER_POINT := 36.0
const PAD_REDIRECT_SURCHARGE := 1.5
const RETURN_RESERVE := 0.5
const THRUSTER_COST := 2.30
const LEAD_COST := 1.50
const GUARD_HOLD_COST := 0.49
const VIPER_PRESET := [Vector2(0.28, 0.25), Vector2(1.00, 0.25), Vector2.RIGHT]
const RIFLES := {
	"Egret":{"reach":1100.0,"speed":100.0,"power":45.0},
	"Lightning":{"reach":260.0,"speed":164.0,"power":25.0},
	"Ibis":{"reach":400.0,"speed":73.0,"power":66.0}
}
const METEOR_REACH := 54.0
const HOUND_REACH := 39.0
const NEUTRAL := 6
const STARMAKER_COST := 0.75
const Catalog := preload("res://client/fitting_catalog.gd")

static func level(actor: Dictionary,key: String) -> int:
	return int(actor.get("stats",{}).get(key,NEUTRAL))

static func factor(actor: Dictionary,key: String,strength: float) -> float:
	var offset := float(level(actor,key)-NEUTRAL)
	return 1.0+strength*offset/(absf(offset)+9.0)

static func bends(skill: int) -> int:
	return clampi(2+floori(skill/2.0),2,8)

static func flight_path(path: Array,skill: int) -> Array:
	var limit := bends(skill)
	if path.size()<=limit+1:
		return path
	var usable := path.slice(0,limit)
	usable.append(Vector2.RIGHT)
	return usable

static func index_for(role: String, main_on_left: bool) -> int:
	var main_index := 0 if main_on_left else 1
	return main_index if role=="main" else 1-main_index

static func role_at(index: int, main_on_left: bool) -> String:
	return "main" if index==index_for("main",main_on_left) else "sub"

static func fitted_chips(main_slots: Array,sub_slots: Array) -> int:
	return main_slots.size()-main_slots.count("")+sub_slots.size()-sub_slots.count("")

static func combat_reserve(trion_rating: int,chip_count: int) -> float:
	return maxf(0.0,trion_rating*(1.0-BAIL_OUT_SHARE-STANDARD_GEAR_SHARE)-chip_count*CHIP_RESERVE)

static func capacity(actor: Dictionary) -> float:
	var slots := fitted_chips(actor.get("main_slots",[actor.get("main","")]),actor.get("sub_slots",[actor.get("sub","")]))
	return RETURN_RESERVE+RAW_PER_POINT*combat_reserve(level(actor,"trion"),slots)

static func low_reserve(trion_rating: int,main_slots: Array,sub_slots: Array) -> bool:
	return combat_reserve(trion_rating,fitted_chips(main_slots,sub_slots))<=0.4001

static func can_fit(trion_rating: int,main_slots: Array,sub_slots: Array) -> bool:
	return combat_reserve(trion_rating,fitted_chips(main_slots,sub_slots))>0.0001

static func price(actor: Dictionary, trigger: String, alternate: bool, opening: bool, senku: bool) -> float:
	if (trigger=="Shield" or trigger=="Bagworm") and not opening:
		return 0.0
	if trigger=="Spider" and alternate:
		return 0.0
	var base: float = 3.7 if senku else CAST_COST.get(trigger,0.0)
	if trigger=="Grasshopper" and (actor.get("air_height",0.0)>=0.01 or actor.get("vertical_speed",0.0)!=0.0 or actor.has("water_pad_velocity")):
		base += PAD_REDIRECT_SURCHARGE*(1+int(actor.get("pad_redirects",0)))
	if trigger=="Asteroid" and alternate:
		base *= 1.16
	if trigger=="Shield":
		base *= (1.55 if alternate else 1.0)/factor(actor,"support",0.85)
	return base

static func cost_text(raw_cost: float,scale: float) -> String:
	var cost := raw_cost*scale
	return "<0.01" if cost>0.0 and cost<0.005 else "%.2f"%cost

static func allocation(actor: Dictionary) -> Vector3:
	var rating := level(actor,"trion")
	var chips := fitted_chips(actor.get("main_slots",[actor.get("main","")]),actor.get("sub_slots",[actor.get("sub","")]))
	return Vector3(BAIL_OUT_SHARE*rating,STANDARD_GEAR_SHARE*rating,chips*CHIP_RESERVE)

static func available(actor: Dictionary) -> float:
	return (capacity(actor)-RETURN_RESERVE)/RAW_PER_POINT

static func meteor_power(actor: Dictionary) -> float:
	var rating := float(level(actor,"trion"))/NEUTRAL
	return 34.0*(0.72+0.28*pow(rating,1.5))

static func meteor_reach(actor: Dictionary) -> float:
	return METEOR_REACH*factor(actor,"trion",0.60)

static func rifle(actor: Dictionary, name_: String) -> Dictionary:
	var profile: Dictionary = RIFLES[name_].duplicate()
	# Each trion rifle routes its user's extra trion to a different attribute.
	match name_:
		"Egret":
			var scale := factor(actor,"trion",0.90)
			profile.reach *= scale
		"Lightning": profile.speed *= factor(actor,"trion",0.85)
		"Ibis":
			var trion := float(level(actor,"trion"))
			profile.power = maxf(45.0+3.5*trion,profile.power*pow(trion/NEUTRAL,0.83))
	# At Skill 5 the final disk has a 1.6 m radius; each three Skill halves it.
	profile.edge_radius = 1.6*pow(0.5,(level(actor,"skill")-5.0)/3.0)
	return profile

static func upkeep(actor: Dictionary,chip: String,wide := false,projected := false) -> float:
	if chip=="Chameleon":
		return 1.35
	if chip=="Bagworm":
		return 0.012
	if chip=="Bagworm Tag":
		return 0.003
	if chip=="Shield":
		return GUARD_HOLD_COST*(1.85 if wide else 1.0)*(1.4 if projected else 1.0)/factor(actor,"support",0.85)
	return 0.0

static func formation_cost(carried_rifle: String,chip: String) -> float:
	return 0.85 if chip in Catalog.SNIPERS and carried_rifle!=chip else 0.0

const RIFLE_SPREAD_SEGMENTS := 16

static func rifle_spread_radius(profile: Dictionary,distance: float) -> float:
	if distance<=0.0 or distance>profile.reach: return 0.0
	# Collision sweeps straight between the quadratic samples. Project this
	# same chord when the scope or AI asks about a point between samples.
	var segment := distance/float(profile.reach)*RIFLE_SPREAD_SEGMENTS
	var lower := floorf(segment)
	var upper := lower+1.0
	return profile.edge_radius*lerpf(lower*lower,upper*upper,segment-lower)/float(RIFLE_SPREAD_SEGMENTS*RIFLE_SPREAD_SEGMENTS)

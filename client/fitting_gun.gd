# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const FORMS := ["Handgun","Assault Rifle","Shotgun","Gatling Cannon","Grenade Gun"]
const AMMO := {
	"Handgun":["Asteroid","Viper","Hound","Meteor"],
	"Assault Rifle":["Asteroid","Viper","Hound","Meteor"],
	"Shotgun":["Asteroid"],
	"Gatling Cannon":["Asteroid"],
	"Grenade Gun":["Meteor"]
}
const ASTEROID_RANGE := 24.0
const VIPER_RANGE := 29.0
const RANGE_ASSIST := 1.20
const PROFILES := {
	"Handgun":{"interval":0.29,"power":16.0,"speed":34.0,"range":0.94,"charge":0.92,"formation":0.55},
	"Assault Rifle":{"interval":0.18,"power":10.0,"speed":36.0,"range":1.0,"charge":0.65,"formation":0.85},
	"Shotgun":{"interval":0.84,"power":7.0,"speed":32.0,"range":0.82,"charge":2.0,"formation":0.90},
	"Gatling Cannon":{"interval":0.115,"power":7.0,"speed":33.0,"range":1.0,"charge":0.53,"formation":1.30},
	"Grenade Gun":{"range":1.0,"charge":1.08,"formation":1.10}
}
const METEOR := {
	"Handgun":{"interval":1.20,"power":0.72,"speed":27.0,"range":0.76,"radius":0.76,"edge":0.76},
	"Assault Rifle":{"interval":0.90,"power":0.55,"speed":29.52,"range":0.82,"radius":0.65,"edge":0.65},
	"Grenade Gun":{"interval":1.70,"power":0.88,"speed":25.0,"range":1.0,"radius":0.90,"edge":1.0}
}
const Allocation := preload("res://client/fitting_allocation.gd")
const Armory := preload("res://client/fitting_readout.gd")

static func _bound(form: String, chip: String, binding: Variant) -> bool:
	if not AMMO.has(form) or chip not in AMMO[form]: return false
	# Before explicit bindings only the launcher used Meteor as gun ammunition.
	if binding==null: return chip!="Meteor" or form=="Grenade Gun"
	return binding is Array and chip in binding

static func valid_preset(value: Variant) -> bool:
	return Allocation.valid_preset(value)

static func preset_value(value: Variant) -> Vector3i:
	if valid_preset(value): return Vector3i(int(value[0]),int(value[1]),int(value[2]))
	return Allocation.BALANCED

static func migrate_slots(form: String, slots: Array, binding: Variant = null) -> Array:
	var fitted := []
	for chip: String in slots:
		fitted.append([4,4,4] if _bound(form,chip,binding) else null)
	return fitted

static func slots_issue(form: String, slots: Array, gun_slots: Array) -> String:
	if gun_slots.size()!=4 or slots.size()!=4: return "Check this hand's four slots."
	if not form.is_empty() and not AMMO.has(form): return "Choose a gun type for this hand."
	var types := []
	for i in slots.size():
		if gun_slots[i]==null: continue
		if form.is_empty(): return "Choose a gun type for this hand."
		var chip: String = slots[i]
		if chip not in AMMO[form]: return "%s cannot fire %s."%[form,chip]
		if not valid_preset(gun_slots[i]): return "Set 12 points of power, speed and range for %s."%chip
		if chip not in types: types.append(chip)
	if types.size()>2: return "Each gun can use two bullet types."
	if types.is_empty() and not form.is_empty(): return "Fit a Gunner bullet on this hand."
	return ""

static func _slot_for(actor: Dictionary, hand: String, chip: String, slot: int) -> int:
	var bank: Array = actor.get(hand+"_slots",[])
	if slot>=0: return slot if slot<bank.size() and bank[slot]==chip else -1
	var active: int = actor.get(hand+"_slot_index",-1)
	if active>=0 and active<bank.size() and bank[active]==chip: return active
	return bank.find(chip)

static func form_for(actor: Dictionary, hand: String, chip: String, slot := -1) -> String:
	var form: String = actor.get(hand+"_gun","")
	if not AMMO.has(form) or chip not in AMMO[form]: return ""
	if actor.has(hand+"_gun_slots"):
		var index := _slot_for(actor,hand,chip,slot)
		var fitted: Array = actor[hand+"_gun_slots"]
		return form if index>=0 and index<fitted.size() and fitted[index]!=null else ""
	return form if _bound(form,chip,actor.get(hand+"_gun_ammo")) and chip in actor.get(hand+"_slots",[]) else ""

static func preset(actor: Dictionary, hand: String, chip: String, slot := -1) -> Vector3i:
	var fitted: Array = actor.get(hand+"_gun_slots",[])
	if fitted.is_empty(): return Allocation.BALANCED
	var index := _slot_for(actor,hand,chip,slot)
	return preset_value(fitted[index]) if index>=0 and index<fitted.size() else Allocation.BALANCED

static func form_cost(form: String) -> float:
	return PROFILES[form].formation if PROFILES.has(form) else 0.0

static func reach(form: String,chip: String,actor: Dictionary,hand := "",slot := -1) -> float:
	var base: float
	match chip:
		"Asteroid": base = ASTEROID_RANGE
		"Viper": base = VIPER_RANGE
		"Hound": base = Armory.HOUND_REACH
		"Meteor": base = Armory.meteor_reach(actor)*float(METEOR[form].range) if METEOR.has(form) else Armory.meteor_reach(actor)
		_: return 0.0
	if not PROFILES.has(form): return base
	return base*RANGE_ASSIST*float(PROFILES[form].range)*Allocation.multipliers(preset(actor,hand,chip,slot)).z

static func speed(form: String,chip: String,actor: Dictionary = {},hand := "",slot := -1) -> float:
	var scale := Allocation.multipliers(preset(actor,hand,chip,slot)).y
	if chip=="Meteor": return METEOR[form].speed*scale
	var base: float = PROFILES[form].speed*scale
	match chip:
		"Viper": return base*0.82
		"Hound": return base*0.65
	return base

static func power(form: String,chip: String,actor: Dictionary,hand := "",slot := -1) -> float:
	var scale := Allocation.multipliers(preset(actor,hand,chip,slot)).x
	if chip=="Meteor": return Armory.meteor_power(actor)*float(METEOR[form].power)*scale
	var base: float = PROFILES[form].power*scale*Armory.factor(actor,"trion",0.60)
	match chip:
		"Viper": return base*0.90
		"Hound": return base*0.55
	return base

# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const AMMO := {
	"Handgun":["Asteroid","Viper","Hound","Meteor"],
	"Assault Rifle":["Asteroid","Viper","Hound","Meteor"],
	"Shotgun":["Asteroid"],
	"Gatling Cannon":["Asteroid"],
	"Grenade Gun":["Meteor"]
}
static func _bound(form: String, chip: String, binding: Variant) -> bool:
	if not AMMO.has(form) or chip not in AMMO[form]: return false
	# Before explicit bindings only the launcher used Meteor as gun ammunition.
	if binding==null: return chip!="Meteor" or form=="Grenade Gun"
	return binding is Array and chip in binding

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

static func active_form(actor: Dictionary, hand: String) -> String:
	return form_for(actor,hand,actor.get(hand,""))


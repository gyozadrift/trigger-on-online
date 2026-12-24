# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const Hands := preload("res://battle_frontend/trigger_hands.gd")
static func slot_settings(actor: Dictionary, hand: String, index := -1) -> Dictionary:
	if index<0: index = actor.get(hand+"_slot_index",-1)
	if index<0 or index>=4 or not actor.has("match_shooter_slots"): return {}
	var arm := Hands.index_for(hand,actor.get("main_on_left",false))
	return actor.match_shooter_slots[arm*4+index]

static func pieces(actor: Dictionary, hand: String) -> int:
	if actor.has(hand+"_pieces"): return actor[hand+"_pieces"]
	var preset := slot_settings(actor,hand)
	return preset.get("field_pieces",preset.get("pieces",1))


# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const Parameters := preload("res://battle_frontend/agent_parameters.gd")
const ROLL_SKILL := 8
static func lost_legs(actor: Dictionary) -> int:
	var injuries: Dictionary = actor.get("lost_limbs",{})
	return int(injuries.has("left_leg"))+int(injuries.has("right_leg"))

static func leg(actor: Dictionary, hand: String) -> String:
	return actor.get("scorpion_supports",{}).get(hand,"")

static func any_active(actor: Dictionary) -> bool:
	return not actor.get("scorpion_supports",{}).is_empty()

static func can_roll(actor: Dictionary) -> bool:
	return Parameters.level(actor,"skill")>=ROLL_SKILL

static func rolling(actor: Dictionary) -> bool:
	return any_active(actor) and lost_legs(actor)==2 and not actor.get("swimming",false) and can_roll(actor)

static func walking_on_blades(actor: Dictionary) -> bool:
	return any_active(actor) and lost_legs(actor)==2 and not actor.get("swimming",false) and not can_roll(actor)


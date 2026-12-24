# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted
const BRIDGE_Z := 6.0
const Conditions := preload("res://battle_frontend/field_conditions.gd")
const WATER_Y := Conditions.WATER_LINE
const DECK_COLUMNS := 25
const DECK_LANES := [-5.2,-3.45,-1.15,1.15,3.45,5.2]

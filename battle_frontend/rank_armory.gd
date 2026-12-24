# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const RIFLE_HANDLING := {"Lightning":0.70,"Egret":1.0,"Ibis":1.35}
static func rifle_sight_load(actor: Dictionary, drawing_hand := "", drawing_rifle := "") -> float:
	var loads := Vector2.ZERO
	for side in 2:
		var hand := "main" if side==0 else "sub"
		var chip: String = drawing_rifle if hand==drawing_hand else actor[hand]
		if chip in RIFLE_HANDLING and preload("res://battle_frontend/trion_body.gd").can_use(actor,hand,chip):
			loads[side] = RIFLE_HANDLING[chip]
	return maxf(loads.x,loads.y)+0.25*minf(loads.x,loads.y)


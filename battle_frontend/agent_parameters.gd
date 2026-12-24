# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const NEUTRAL := 6
const RIFLES := ["Egret","Lightning","Ibis"]
static func level(actor: Dictionary,key: String) -> int:
	return int(actor.get("stats",{}).get(key,NEUTRAL))

static func factor(actor: Dictionary,key: String,strength: float) -> float:
	var offset := float(level(actor,key)-NEUTRAL)
	return 1.0+strength*offset/(absf(offset)+9.0)

static func bends(skill: int) -> int:
	return clampi(2+floori(skill/2.0),2,8)

# The field card and postmatch file show the same ratings the agent deployed with.
# Range still includes distances actually hit in this match.
static func flight_path(path: Array,skill: int) -> Array:
	var limit := bends(skill)
	if path.size()<=limit+1:
		return path
	var usable := path.slice(0,limit)
	usable.append(Vector2.RIGHT)
	return usable

# This is a bounded career summary of completed player-controlled ranked matches.

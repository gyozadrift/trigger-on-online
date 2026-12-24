# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const BALANCED := Vector3i(4,4,4)
const MIN_SHARE := 1
const MAX_SHARE := 8
const STEP := 0.125
const PIECES := [1,8,27]
const HOUND_TRACKING_DEFAULT := 2
const HOUND_TRACKING_MAX := 4
const FACTORY := {"pieces":1,"tracking":HOUND_TRACKING_DEFAULT,"allocation":[4,4,4],"pattern":0}
const Catalog := preload("res://client/fitting_catalog.gd")

static func read_defaults(raw: Variant) -> Array[Dictionary]:
	var slots: Array[Dictionary] = []
	for id in 8:
		var entry := FACTORY.duplicate(true)
		if raw is Array and id<raw.size() and raw[id] is Dictionary:
			var count: Variant = raw[id].get("pieces")
			var level: Variant = raw[id].get("tracking")
			if count is int or count is float:
				for supported: int in PIECES:
					if count==supported: entry.pieces = supported
			if (level is int or level is float) and level>=0 and level<=HOUND_TRACKING_MAX and level==int(level):
				entry.tracking = int(level)
			var allocation: Variant = raw[id].get("allocation")
			if valid_preset(allocation):
				entry.allocation = [int(allocation[0]),int(allocation[1]),int(allocation[2])]
			var pattern: Variant = raw[id].get("pattern")
			if (pattern is int or pattern is float) and pattern>=0 and pattern<Catalog.HOUND_MODES.size() and pattern==int(pattern):
				entry.pattern = int(pattern)
		slots.append(entry)
	return slots

static func valid_preset(value: Variant) -> bool:
	if not value is Array or value.size()!=3: return false
	var total := 0
	for number: Variant in value:
		if typeof(number) not in [TYPE_INT,TYPE_FLOAT] or not is_finite(float(number)): return false
		if number<MIN_SHARE or number>MAX_SHARE or number!=int(number): return false
		total += int(number)
	return total==BALANCED.x+BALANCED.y+BALANCED.z

static func starting_values(slot: Dictionary) -> Vector3i:
	if not slot.has("allocation"): return BALANCED
	var a: Array = slot.allocation
	return Vector3i(a[0],a[1],a[2])

static func multipliers(shares: Vector3i) -> Vector3:
	return Vector3.ONE + Vector3(shares-BALANCED)*STEP

static func shifted(shares: Vector3i, axis: int, delta: int) -> Vector3i:
	if axis<0 or axis>2 or absi(delta)!=1: return shares
	var desired := shares[axis]+delta
	if desired<MIN_SHARE or desired>MAX_SHARE:
		return shares
	# Draw from the larger remaining share. On a decrease refill the smaller.
	var other := (axis+1)%3
	var last := (axis+2)%3
	if (shares[last]-shares[other])*delta>0:
		other = last
	shares[other] -= delta
	shares[axis] = desired
	return shares

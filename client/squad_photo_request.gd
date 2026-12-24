# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const VIBES := ["Cool","Fun","Cute","Edgy","Sporty","Shy","Elegant","Laid-back","Studious","Bold"]

static func compose(group: Array, captain: String, outfit: Dictionary, dimensions: Vector2i, emblem := "") -> Dictionary:
	# The renderer needs ordinal seats and cosmetics. Names, account identifiers
	# and game state stay in the online client.
	var members := []
	var ids := {}
	var operator := ""
	var uniform := {}
	for key in ["cut","dye","headwear","comms"]:
		if outfit.has(key):
			if typeof(outfit[key]) not in [TYPE_INT,TYPE_FLOAT]: return {}
			uniform[key] = outfit[key]
	for key in ["captain_shoulder","operator_uniform"]:
		if outfit.has(key):
			if not outfit[key] is bool: return {}
			uniform[key] = outfit[key]
	for member: Variant in group:
		if not member is Dictionary: return {}
		var id := str(member.get("recruit_id",""))
		if id.is_empty() or ids.has(id): return {}
		var seat := str(members.size())
		ids[id] = seat
		if member.get("role","")=="operator":
			if not operator.is_empty(): return {}
			operator = seat
		var look := {}
		var source: Variant = member.get("appearance",{})
		if not source is Dictionary: return {}
		for key in ["face","body","skin","hair","hair_tone","iris","frames"]:
			if source.has(key):
				if typeof(source[key]) not in [TYPE_INT,TYPE_FLOAT]: return {}
				look[key] = source[key]
		var vibe: Variant = member.get("vibe","Cool")
		if vibe not in VIBES: return {}
		members.append({"id":seat,"profile":{"vibe":vibe,"appearance":look}})
		for key in ["member_headwear","member_comms"]:
			var overrides: Variant = outfit.get(key,{})
			if not overrides is Dictionary: return {}
			if overrides.has(id):
				if typeof(overrides[id]) not in [TYPE_INT,TYPE_FLOAT]: return {}
				if not uniform.has(key): uniform[key] = {}
				uniform[key][seat] = overrides[id]
	if not ids.has(captain): return {}
	var shot := {"members":members,"captain":ids[captain],"operator":operator,
		"uniform":uniform,"width":dimensions.x,"height":dimensions.y}
	if not emblem.is_empty(): shot.emblem = emblem
	return shot

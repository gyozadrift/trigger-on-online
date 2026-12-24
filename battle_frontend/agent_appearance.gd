# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

# Append to existing choices so old saved indices keep their meaning.
const VIBES := ["Cool","Fun","Cute","Edgy","Sporty","Shy","Elegant","Laid-back","Studious","Bold"]
const PERSONAL := ["face","body","skin","hair","hair_tone","iris","frames"]
const PRACTICE_UNIFORM := {"cut":0,"dye":27}
const BORDER_UNIFORM := {"cut":7,"dye":0,"border_uniform":true}
const MEMBER_HEADWEAR := ["headwear","comms"]
const OPTIONS := {
	"face":["Masculine 1","Feminine 1","Masculine 2","Feminine 2","Feminine 3","Masculine 3"],
	"body":["Masculine · regular","Masculine · lean","Masculine · solid","Feminine · slim","Feminine · athletic","Feminine · full"],
	"hair":["Short","Bob","Swept","Long","Twin tails","Side part","Bowl cut","Shoulder length","Low ponytail","Textured crop"],
	"hair_tone":["Original","Blue-black","Chestnut","Ash blond","Copper","Silver white","Golden blond","Wine red","Indigo","Rose pink"],
	"skin":["Porcelain","Warm beige","Honey","Bronze","Umber"],
	"iris":["Original","Dark brown","Amber","Clear blue","Jade","Violet","Crimson"],
	"frames":["None","Rectangular glasses","Rounded glasses","Slim glasses","Wraparound goggles","Aqua frames","Under-rim glasses"],
	"headwear":["None","Sports visor","Baseball cap","Backward cap","Newsboy cap","Earflap cap","Knit cap"],
	"comms":["None","Rear-band headphones","Overhead headphones","Neck headphones"],
	"cut":["Field jacket","Varsity","Long shell","Cross-panel","Suit and tie","Stand-collar tunic","Open blouson","Two-tone track jacket","Contoured bodysuit","Reinforced stealth suit"],
	"dye":["Azure","Pine","Ivory","Midnight blue","Crimson","Vermilion","Coral","Peach","Amber","Ochre",
		"Lemon","Olive","Lime","Fern","Mint","Seafoam","Turquoise","Sky","Cobalt","Indigo",
		"Lavender","Violet","Plum","Magenta","Rose","Sand","Chestnut","Slate","Graphite","Snow"],
}
const FACE_ORDER := [0,2,5,1,3,4]
# Uniform morphs in the order CompactFit, Frame, Volume and Contour. These retain the
# same joint centers and height for the purchased animation and combat sockets.
const BUILDS := [Vector4(0.18,0,0,0),Vector4(0.06,-0.14,-0.65,0),Vector4(0.05,0.98,0.98,0),
	Vector4(0.78,-0.40,-0.42,0.44),Vector4(0.64,0.50,0.18,0.88),Vector4(0.94,-0.18,0.70,0.54)]
const SKIN := ["fff8f2","f6dfc9","e8c49f","c69a7b","9d7464"]
const DYES := ["30889c","338264","d9e0ca","45628d","ac304a","d84732","f0776b","edaa8c","e3a12c","a57536",
	"e0d45a","78834a","a9c859","599751","77c9a2","8dc7bb","28afb3","77afd4","376bb1","5653a0",
	"b1a2ce","8864b8","794766","bc508f","d98ca5","c4ae87","885a49","768793","454b5a","edf2f2"]
const HAIR := [[],["384050","202532"],["825545","4d3534"],["cbb389","866e54"],["b47255","734438"],
	["c5ccd8","a4acbc"],["edc46f","af884f"],["aa4c66","682c48"],["656caa","3a416e"],["e59eac","aa637d"]]
const IRISES := ["","714939","ce933d","528cc5","6caa82","9270b9","be5263"]

static func from_profile(saved: Variant) -> Dictionary:
	var look := {}
	for key: String in OPTIONS:
		var raw: Variant = saved.get(key,0) if saved is Dictionary else 0
		var valid: bool = (raw is int or raw is float) and is_finite(float(raw)) and float(raw)==floorf(float(raw)) and raw>=0 and raw<OPTIONS[key].size()
		look[key] = int(raw) if valid else 0
	return look

static func for_member(saved: Dictionary, member: int) -> Dictionary:
	if member==0:
		return saved.duplicate()
	return {"dye":saved.dye,"cut":saved.cut,"headwear":saved.get("headwear",0),"comms":saved.get("comms",0)}

static func uniform_from(saved: Variant) -> Dictionary:
	var look := from_profile(saved)
	var uniform := {"cut":look.cut,"dye":look.dye,"headwear":look.headwear,"comms":look.comms,
		"operator_uniform":not (saved is Dictionary and is_same(saved.get("operator_uniform"),false)),
		"captain_shoulder":saved is Dictionary and is_same(saved.get("captain_shoulder"),true)}
	for key: String in MEMBER_HEADWEAR:
		var field := "member_"+key
		var overrides := {}
		if saved is Dictionary and saved.get(field) is Dictionary:
			for id in saved[field]:
				var value: Variant = saved[field][id]
				if id is String and (value is int or value is float) and value>=0 and value<OPTIONS[key].size() and value==floorf(value):
					overrides[id] = int(value)
		uniform[field] = overrides
	return uniform

static func with_uniform(look: Dictionary,uniform: Dictionary,agent_id := "",is_captain := false,is_operator := false) -> Dictionary:
	var dressed := look.duplicate()
	var outfit := uniform_from(uniform)
	dressed.erase("captain_shoulder")
	dressed.erase("operator_uniform")
	dressed.erase("border_uniform")
	if uniform.get("border_uniform",false): dressed.border_uniform = true
	if is_operator and outfit.operator_uniform:
		dressed.merge({"operator_uniform":true,"cut":0,"dye":0,"headwear":0,"comms":0},true)
		return dressed
	dressed.dye = outfit.dye
	dressed.cut = outfit.cut
	if is_captain and outfit.captain_shoulder:
		dressed.captain_shoulder = true
	for key: String in MEMBER_HEADWEAR:
		dressed[key] = outfit["member_"+key].get(agent_id,outfit[key])
	return dressed

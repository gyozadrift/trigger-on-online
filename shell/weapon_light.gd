# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted
# Openings are seen on the weapon itself: one that recovers has no light until it is ready, and the arm whose
# guard broke is dark until it can guard again. Only that it is so is shown, never how long it still lasts.
const LEAST := 0.25     # A gun's stream would only flicker (city_arms.gd::_recovered).
const STROKE := 0.25    # A blade keeps its light while it cuts; a drawn-out Senku or Mantis for longer.
const LONG_STROKE := 0.45
const SENKU := 1
const MANTIS := 7
const MISSED := 3       # Ticks: a view's effects can come in parts.
const LEFT_ARM := 4     # The body shaders' own bits for a part (lead_film.gdshaderinc); the right arm's is the next.
# What the original's shaders of a body gain. All bodies share them, so nothing is built in play. A changed text is
# another program to Godot: its key belongs in transport/studio_shaders.py's SCENE_SOURCES.
const ARMS := "uniform int dark_arms = 0;\n"
const EDITS := [
	["field_kit",ARMS,"\tROUGHNESS = 0.95;","\tROUGHNESS = 0.95;\n\tALBEDO *= (dark_arms & part)!=0 ? 0.30 : 1.0;"],
	["glove",ARMS,"\tROUGHNESS = 1.0;","\tROUGHNESS = 1.0;\n\tALBEDO *= (dark_arms & glove_part)!=0 ? 0.30 : 1.0;"]]
static var _edited := false
static var _unlit := {}  # A weapon's material -> the same without its light.

var rests := {}   # Vector2i(fighter, hand) -> [when its light goes out, when it is ready]. A Vector2 is too coarse for a clock.
var broken := {}  # Fighter -> Vector2i(hand, the last tick it was told).
var _dark := {}   # Fighter -> [its model, whether each hand is out, the hand whose guard is broken].

static func prepare() -> void:
	if _edited: return
	_edited = true
	for edit: Array in EDITS:
		var shader: Shader = load("res://battle_frontend/%s.gdshader" % edit[0])
		assert(shader.code.count(edit[2])==1 and shader.code.count("void vertex() {")==1)
		shader.code = shader.code.replace("void vertex() {",edit[1]+"void vertex() {").replace(edit[2],edit[3])
	# The Raygust's blade ends with its color, whichever the pack holds.
	var blade: Shader = load("res://battle_frontend/raygust_blade.gdshader")
	var code := blade.code.replace("void fragment() {","uniform float lit = 1.0;\nvoid fragment() {")
	blade.code = code.left(code.rfind("}"))+"\tALBEDO = mix(vec3(0.25,0.27,0.29),ALBEDO,lit);\n}\n"

func clear() -> void:
	rests.clear()
	broken.clear()

func rest(id: int, h: int, born: float, wait: float, lit := 0.0) -> void:
	if wait>=LEAST: rests[Vector2i(id,h)] = [born+lit,born+wait]
	else: rests.erase(Vector2i(id,h))

func stroke(id: int, h: int, born: float, wait: float, move: int) -> void:
	rest(id,h,born,wait,LONG_STROKE if move in [SENKU,MANTIS] else STROKE)

# ["broken", fighter, hand, whether it is].
func told(item: Array, tick: int) -> void:
	if item.size()<4 or not item.slice(1,4).all(func(n: Variant) -> bool: return n is int or n is float) or int(item[2]) not in [0,1]: return
	if int(item[3])==1: broken[int(item[1])] = Vector2i(int(item[2]),tick)
	else: broken.erase(int(item[1]))

func out(id: int, h: int, now: float) -> bool:
	var span: Array = rests.get(Vector2i(id,h),[0.0,0.0])
	return now>=span[0] and now<span[1]

func broken_hand(id: int, tick: int) -> int:
	var last: Vector2i = broken.get(id,Vector2i(-1,-MISSED-1))
	return last.x if tick-last.y in range(MISSED+1) else -1

# After the pose, which decides what the hands hold.
func show(id: int, rig, now: float, tick: int) -> void:
	if not rig.actor.alive: return  # Its departure has the materials.
	var hurt := broken_hand(id,tick)
	var dark := [out(id,0,now) or hurt==0,out(id,1,now) or hurt==1]
	var was: Array = _dark.get(id,[null,[false,false],-1])
	if not is_same(was[0],rig.rig): was = [rig.rig,[false,false],-1]
	if hurt!=was[2]:
		var kit: Array = rig.rig.kit.textile
		for cloth: ShaderMaterial in kit+rig.rig.gloves.map(func(glove: MeshInstance3D) -> Material: return glove.material_override):
			cloth.set_shader_parameter("dark_arms",0 if hurt<0 else LEFT_ARM<<hurt)
	for h in 2:
		if dark[h] or was[1][h]: _light(rig.rig,h,not dark[h])
	_dark[id] = [rig.rig,dark,hurt]

static func _light(model: Dictionary, h: int, lit: bool) -> void:
	var steel: MeshInstance3D = model.swords[h].get_node("KogetsuSteel")
	steel.get_node("BladeHalo").visible = lit
	var held: Array[Node] = [steel,model.raygusts[h].get_node("Edge"),model.rifles[h],model.scorpions[h],model.body_scorpions[h]]
	held.append_array(model.scorpions[h].get_children()+model.body_scorpions[h].get_children())
	for part: MeshInstance3D in held:
		if not part.has_meta("lit_by"):
			if lit or part.mesh==null: continue
			part.set_meta("lit_by",[part.material_override])
		var own: Material = part.get_meta("lit_by")[0]
		part.material_override = own if lit else unlit(own if own else part.mesh.surface_get_material(0))
		if lit: part.remove_meta("lit_by")

# The same shader and features, so the same program: only a color differs.
static func unlit(material: Material) -> Material:
	if not _unlit.has(material):
		var gray := material.duplicate() as Material
		if gray is StandardMaterial3D: gray.albedo_color = Color(0.30,0.32,0.35)
		else: gray.set_shader_parameter("lit",0.0)
		_unlit[material] = gray
	return _unlit[material]

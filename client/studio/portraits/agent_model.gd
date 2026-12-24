# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

# Joint hierarchy from the frozen wardrobe's portrait path. Recruits in the
# studio all use unit height; their body selection is fitted by FieldKit.
const CastHead := preload("res://game/cast_head.gd")
const FieldKit := preload("res://game/field_kit.gd")
const Wardrobe := preload("res://game/casual_wardrobe.gd")
const GLOVE := preload("res://game/art/cast/glove.gltf")
const GLOVE_PAINT := preload("res://game/art/cast/skin_42d85fafad.png")
const GLOVE_SHADER := preload("res://game/glove.gdshader")
const ELBOW_OFFSET := Vector3(0,-0.251,0)
const WRIST_OFFSET := Vector3(0,-0.242,-0.006)

func _pivot(parent: Node3D, position: Vector3) -> Node3D:
	var joint := Node3D.new()
	parent.add_child(joint)
	joint.position = position
	return joint

func _glove(wrist: Node3D, side: float, member: int, look: Dictionary) -> MeshInstance3D:
	var hand: Node3D = GLOVE.instantiate()
	wrist.add_child(hand)
	hand.scale.x = -side
	hand.position = Vector3(side*0.013,0.003,0)
	var mesh: MeshInstance3D = hand if hand is MeshInstance3D else hand.find_children("*","MeshInstance3D",true,false)[0]
	var dye := ShaderMaterial.new()
	dye.shader = GLOVE_SHADER
	dye.set_shader_parameter("skin_paint",GLOVE_PAINT)
	dye.set_shader_parameter("complexion",CastHead.complexion(member,look))
	dye.set_shader_parameter("glove_part",4 if side<0 else 8)
	dye.set_shader_parameter("full_glove",look.get("border_uniform",false))
	mesh.material_override = dye
	return mesh

func create(parent: Node3D, actor: Dictionary, _portrait: bool) -> Dictionary:
	var id: int = actor.id
	var member: int = actor.member
	var look: Dictionary = actor.appearance
	var root := _pivot(parent,Vector3.ZERO)
	var body := _pivot(root,Vector3.ZERO)
	var chest := _pivot(body,Vector3.ZERO)
	var head := CastHead.create(chest,id,look)
	var model := {"root":root,"body":body,"chest":chest,"head":head,"appearance":look,
		"member":member,"kit":FieldKit.new(),"motion":{"feet":[{"toe_roll":0.0},{"toe_roll":0.0}]},
		"legs":[],"knees":[],"feet":[],"arms":[],"elbows":[],"wrists":[],"gloves":[]}
	for side: float in [-1.0,1.0]:
		var thigh := _pivot(body,Vector3(side*0.093,0.855,0.010))
		var knee := _pivot(thigh,Vector3(0,-0.415,-0.013))
		model.legs.append(thigh)
		model.knees.append(knee)
		model.feet.append(_pivot(knee,Vector3(0,-0.34,0)))
		var arm := _pivot(chest,Vector3(side*0.169,1.368,0))
		var elbow := _pivot(arm,ELBOW_OFFSET)
		var wrist := _pivot(elbow,WRIST_OFFSET)
		model.arms.append(arm)
		model.elbows.append(elbow)
		model.wrists.append(wrist)
		model.gloves.append(_glove(wrist,side,id,look))
	model.kit.fit(model,actor.team,id,member,look)
	if look.get("operator_uniform",false): Wardrobe.dress_operator(model,look.body)
	return model

# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const UNIFORM = preload("res://battle_frontend/art/field_kit/field_kit.gltf")
const SQUAD_CUTS := preload("res://battle_frontend/art/field_kit/squad_cuts.res")
const TEXTILE = preload("res://battle_frontend/field_kit.gdshader")
const MENS_TROUSERS = preload("res://battle_frontend/art/field_kit/trousers_mens.png")
const DYES := [Color("30889c"),Color("c64e53"),Color("d7a640"),Color("9267cb")]
const FIT := [0.18,0.94,0.00,1.0,0.73,0.12]
const HEM_HEIGHT := [.874,.947,.827,.874,.827,.832,.938,.896,.904,.844]
const SPINE := [["Spine",0.32],["Chest",0.72],["Ribcage",1.0],["Neck",1.0],["Skull",1.0]]
const PIGMENT := preload("res://battle_frontend/cast_head.gd")
const Appearance := preload("res://battle_frontend/agent_appearance.gd")
var rig: Skeleton3D
var bones := {}
var rest := {}
var limbs: Array[Dictionary] = []
var fitted_surfaces := {}
var posed_surfaces := {}
var textile: Array[ShaderMaterial] = []
var neck_material: ShaderMaterial
const CaptainBadge := preload("res://battle_frontend/captain_badge.gd")
var captain_badge: CaptainBadge
var cut: int
var skirt_skin: Skin
var skirt_binds := PackedInt32Array()

func fit_pencil_skirt(skirt: MeshInstance3D,left: int,right: int) -> void:
	skirt_skin = skirt.skin.duplicate()
	skirt.skin = skirt_skin
	skirt_binds = PackedInt32Array([left,right])

func fit(model: Dictionary, team: int, id: int, member: int, look: Dictionary = {}) -> void:
	var costume: Node3D = UNIFORM.instantiate()
	model.body.add_child(costume)
	rig = costume.get_node("Skeleton3D")
	model.uniform = rig.get_node("Uniform")
	cut = int(look.get("cut",team))
	if cut>=4:
		model.uniform.mesh = SQUAD_CUTS
		model.uniform.set_blend_shape_value(6+cut-4,1.0)
	var build: Vector4 = Appearance.BUILDS[look.body] if look.has("body") else Vector4(FIT[id%FIT.size()],0,0,0)
	model.uniform.set_blend_shape_value(0,build.x)
	model.uniform.set_blend_shape_value(3,build.y)
	model.uniform.set_blend_shape_value(4,build.z)
	model.uniform.set_blend_shape_value(5,build.w)
	var dye: Color = Color(Appearance.DYES[look.dye]) if look.has("dye") else DYES[team]
	var mens_trousers: bool = look.body<3 if look.has("body") else PIGMENT.uses_mens_kit(id)
	if cut==1 or cut==2:
		model.uniform.set_blend_shape_value(cut,1.0)
	# Imported bounds describe the bind stance. Feet and hands can travel
	# further than that in a cut, sprint or launch.
	model.uniform.custom_aabb = AABB(Vector3(-1.0,-0.33,-1.0),Vector3(2.0,2.32,2.0))
	for i in rig.get_bone_count():
		var name := rig.get_bone_name(i)
		bones[name] = i
		rest[name] = rig.get_bone_global_rest(i)
	for part: MeshInstance3D in costume.find_children("*","MeshInstance3D",true,false):
		for i in part.mesh.get_surface_count():
			var source: StandardMaterial3D = part.mesh.surface_get_material(i)
			var material := ShaderMaterial.new()
			material.shader = TEXTILE
			material.set_shader_parameter("piece",["Skin","Jersey","Trousers","Trainers"].find(source.resource_name))
			material.set_shader_parameter("team",cut)
			if look.get("border_uniform",false):
				material.set_shader_parameter("border_uniform",true)
			material.set_shader_parameter("squad",dye)
			material.set_shader_parameter("complexion",PIGMENT.complexion(id,look))
			if source.resource_name=="Skin": neck_material=material
			var weave := source.albedo_texture
			if source.resource_name=="Trousers" and mens_trousers:
				weave = MENS_TROUSERS
			material.set_shader_parameter("weave",weave)
			if source.resource_name=="Jersey":
				if look.get("captain_shoulder",false):
					captain_badge = CaptainBadge.new()
					captain_badge.fit(part,i,fitted_points(part,i),rig)
				material.set_shader_parameter("jersey_number",member+1)
				material.set_shader_parameter("panels",preload("res://battle_frontend/art/squad-jacket.png"))
			part.set_surface_override_material(i,material)
			textile.append(material)
	for i in 2:
		var side := "L" if i==0 else "R"
		var shoe: Node3D = costume.get_node("Trainer"+side)
		shoe.reparent(model.feet[i],false)
		limbs.append({"shoulder":bones["Clavicle"+side],"rest":rest["Clavicle"+side],
			"hem":bones["Hem"+side],"hem_rest":rest["Hem"+side],
			"arm":bones["Arm"+side],"forearm":bones["Forearm"+side],"hand":bones["Hand"+side],
			"elbow_fold":bones["ElbowFold"+side],"knee_fold":bones["KneeFold"+side],"trainer":shoe,
			"thigh":bones["Thigh"+side],"shin":bones["Shin"+side],"foot":bones["Foot"+side]})

func animate(model: Dictionary) -> void:
	posed_surfaces.clear()
	# The pelvis is the skeleton's coordinate system. Distribute the chest
	# action across the spine before following the motion solver's wrists and feet.
	var chest: Transform3D = model.chest.transform
	var chest_rotation := chest.basis.orthonormalized()
	var head_rotation := (model.head as Node3D).basis.orthonormalized()
	# The shirt and the rigid scalp meet in the moving head's coordinates.
	# Recompute their common section after each pose, including look-up and swim.
	neck_material.set_shader_parameter("mesh_to_chin",Projection(model.head.global_transform.affine_inverse()*rig.global_transform))
	for pair in SPINE:
		var name: String = pair[0]
		var fraction: float = pair[1]
		var target: Transform3D = rest[name]
		target.origin = target.origin.lerp(chest*target.origin,fraction)
		target.basis = Basis.IDENTITY.slerp(chest_rotation,fraction)
		if name=="Neck" or name=="Skull":
			var local := Transform3D(Basis.IDENTITY.slerp(head_rotation,0.57 if name=="Neck" else 1.0),Vector3.ZERO)
			var chin: Vector3 = model.head.position
			target.origin = chest*(chin+local.basis*(rest[name].origin-chin))
			target.basis = chest_rotation*local.basis
		rig.set_bone_global_pose(bones[name],target)
	for i in 2:
		var joints := limbs[i]
		var shoulder: Transform3D = chest*joints.rest
		var upper: Transform3D = chest*model.arms[i].transform
		var elbow: Transform3D = upper*model.elbows[i].transform
		# The clavicle leads a raised hand, keeping the armpit and shoulder
		# continuous through both a high guard and a relaxed running arm.
		var shoulder_turn := shoulder.basis.get_rotation_quaternion()
		var arm_turn := upper.basis.get_rotation_quaternion()
		shoulder.basis = Basis(shoulder_turn.slerp(arm_turn,0.18))*Basis.from_scale(shoulder.basis.get_scale())
		shoulder.origin += (upper.origin-chest*Vector3(-0.169 if i==0 else 0.169,1.368,0))*0.55
		rig.set_bone_global_pose(joints.shoulder,shoulder)
		rig.set_bone_global_pose(joints.arm,upper)
		rig.set_bone_global_pose(joints.forearm,elbow)
		rig.set_bone_global_pose(joints.elbow_fold,_fold_pose(upper,elbow))
		rig.set_bone_global_pose(joints.hand,elbow*model.wrists[i].transform)
		var thigh: Transform3D = model.legs[i].transform
		# Height of the upper thigh where it meets the front of the coat.
		# A longer coat starts lower, so it picks up the advancing knee earlier.
		var down := -thigh.basis.y.normalized()
		var horizontal := Vector2(down.x,down.z).length()
		var hem_height: float = HEM_HEIGHT[cut]
		var contact := thigh.origin.y+(0.095*down.y+0.081)/maxf(horizontal,0.01)
		if cut in [1,6,8]:
			# The gathered rib sits above the hip. A knee raised past horizontal
			# lifts the same-side band clear of the forward trouser fold.
			contact += 0.055*smoothstep(-0.12,0.18,down.y)
		var lift := clampf(contact+0.010-hem_height,0.0,0.145)*smoothstep(0.16,0.48,horizontal)
		var hem: Transform3D = joints.hem_rest
		hem.origin += Vector3(down.x*0.14,1.0,down.z*0.18)*lift
		rig.set_bone_global_pose(joints.hem,hem)
		var knee: Transform3D = thigh*model.knees[i].transform
		rig.set_bone_global_pose(joints.thigh,thigh)
		rig.set_bone_global_pose(joints.shin,knee)
		rig.set_bone_global_pose(joints.knee_fold,_fold_pose(thigh,knee))
		rig.set_bone_global_pose(joints.foot,knee*model.feet[i].transform)
		joints.trainer.set_blend_shape_value(0,model.motion.feet[i].toe_roll)
	if skirt_skin: _drape_skirt(model)
	if captain_badge: captain_badge.place(rig,chest)

func _drape_skirt(model: Dictionary) -> void:
	# Fabric moves forward with the thigh but hangs down under gravity. Copying
	# the thigh pitch also tips the back of the hem down between the knees.
	const THIGH_TILT := .08
	var scale_y := rig.global_basis.get_scale().y
	var knee_height: float = (model.knees[0].global_position.y+model.knees[1].global_position.y)*.5
	for i in 2:
		var bone: int = limbs[i].thigh
		var thigh := rig.global_transform*rig.get_bone_global_pose(bone)
		var fabric := thigh*rig.get_bone_global_rest(bone).affine_inverse()
		var knee_rise := knee_height-rig.get_bone_global_rest(limbs[i].shin).origin.y*scale_y
		fabric.basis.x.y *= THIGH_TILT
		fabric.basis.z.y *= THIGH_TILT
		fabric.basis.y.y = lerpf(scale_y,fabric.basis.y.y,THIGH_TILT)
		fabric.origin.y = lerpf(knee_rise,fabric.origin.y,THIGH_TILT)
		skirt_skin.set_bind_pose(skirt_binds[i],thigh.affine_inverse()*fabric)

func _fold_pose(parent: Transform3D, child: Transform3D) -> Transform3D:
	var mid := parent.basis.get_rotation_quaternion().slerp(child.basis.get_rotation_quaternion(),0.5)
	return Transform3D(Basis(mid)*Basis.from_scale(child.basis.get_scale()),child.origin)

func cut_contact(uniform: MeshInstance3D, heel: Vector3, tip: Vector3) -> Variant:
	return cut_edge_contact(uniform,PackedVector3Array([heel,tip]))

func cut_edge_contact(uniform: MeshInstance3D, world_edge: PackedVector3Array, material := "Jersey") -> Variant:
	if not posed_surfaces.has(material):
		_skin_surface(uniform,material)
	if not posed_surfaces.has(material): return null
	var surface: Dictionary = posed_surfaces[material]
	var points: PackedVector3Array = surface.points
	var edge := rig.global_transform.affine_inverse()*world_edge
	var indices: PackedInt32Array = fitted_surfaces[material].indices
	for segment in range(1,edge.size()):
		var start := edge[segment-1]
		var end := edge[segment]
		if not surface.bounds.intersects(AABB(start,end-start).abs().grow(0.0001)):
			continue
		var nearest := INF
		var result: Variant = null
		for i in range(0,indices.size(),3):
			var hit: Variant = Geometry3D.segment_intersects_triangle(start,end,points[indices[i]],points[indices[i+1]],points[indices[i+2]])
			if hit!=null and start.distance_squared_to(hit)<nearest:
				nearest = start.distance_squared_to(hit)
				result = rig.to_global(hit)
		if result!=null:
			return result
	return null

# The costume fit is static. Skin its vertices only once for each displayed
# pose, even when several blade segments or two attackers query the garment.
func _skin_surface(uniform: MeshInstance3D, material: String) -> void:
	var mesh: ArrayMesh = uniform.mesh
	if not fitted_surfaces.has(material):
		for i in mesh.get_surface_count():
			if mesh.surface_get_material(i).resource_name==material:
				fitted_surfaces[material] = _fitted_surface(uniform,i)
				break
	if fitted_surfaces.has(material):
		posed_surfaces[material] = _pose_surface(uniform,fitted_surfaces[material])

static func fitted_points(item: MeshInstance3D,surface: int) -> PackedVector3Array:
	var mesh: ArrayMesh = item.mesh
	var source: PackedVector3Array = mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
	var fitted := source.duplicate()
	var morphs := mesh.surface_get_blend_shape_arrays(surface)
	for shape in morphs.size():
		var weight := item.get_blend_shape_value(shape)
		if is_zero_approx(weight): continue
		var points: PackedVector3Array = morphs[shape][Mesh.ARRAY_VERTEX]
		for v in source.size(): fitted[v] += (points[v]-source[v])*weight
	return fitted

func _fitted_surface(item: MeshInstance3D,surface: int) -> Dictionary:
	var arrays := item.mesh.surface_get_arrays(surface)
	return {"points":fitted_points(item,surface),"joints":arrays[Mesh.ARRAY_BONES],
		"weights":arrays[Mesh.ARRAY_WEIGHTS],"indices":arrays[Mesh.ARRAY_INDEX]}

func dressed_points(item: MeshInstance3D,surface: int) -> PackedVector3Array:
	return _pose_surface(item,_fitted_surface(item,surface)).points

func _pose_surface(uniform: MeshInstance3D,surface: Dictionary) -> Dictionary:
	var matrices: Array[Transform3D] = []
	var skin := uniform.skin
	for bind in skin.get_bind_count():
		var bone := skin.get_bind_bone(bind)
		if bone<0:
			bone = bones[skin.get_bind_name(bind)]
		matrices.append(rig.get_bone_global_pose(bone)*skin.get_bind_pose(bind))
	var points: PackedVector3Array = surface.points
	var joints: PackedInt32Array = surface.joints
	var weights: PackedFloat32Array = surface.weights
	var posed := PackedVector3Array()
	var bounds := AABB()
	posed.resize(points.size())
	for v in points.size():
		var vertex := Vector3.ZERO
		for w in range(v*4,v*4+4):
			if weights[w]>0:
				vertex += (matrices[joints[w]]*points[v])*weights[w]
		posed[v] = vertex
		bounds = AABB(vertex,Vector3.ZERO) if v==0 else bounds.expand(vertex)
	return {"points":posed,"bounds":bounds}

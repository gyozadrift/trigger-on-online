# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const SURFACE = preload("res://battle_frontend/cast_face.gdshader")
const Look := preload("res://battle_frontend/agent_appearance.gd")
const Headwear := preload("res://battle_frontend/agent_headwear.gd")
const FaceGear := preload("res://battle_frontend/border_face_gear.gd")
const HAIR_SAMPLE_MALE = preload("res://battle_frontend/art/cast/short.gltf")
const FUMIRIYA = preload("res://battle_frontend/art/cast/swept.gltf")
const CAST := [
	HAIR_SAMPLE_MALE,
	preload("res://battle_frontend/art/cast/bob.gltf"),
	FUMIRIYA,
	preload("res://battle_frontend/art/cast/long.gltf"),
	preload("res://battle_frontend/art/cast/cropped.gltf"),
	FUMIRIYA,
]
const REN := preload("res://battle_frontend/art/cast/ren.gltf")
# Upper ear roots measured on the expression skin, in head coordinates.
# The sculpted Ren head shares the original short head's ears.
const EAR_ROOT := {
	HAIR_SAMPLE_MALE: Vector3(.092,.1253,.022), REN: Vector3(.092,.1253,.022),
	FUMIRIYA: Vector3(.092,.1252,.019), CAST[1]: Vector3(.093,.1123,.043),
	CAST[3]: Vector3(.093,.1137,.040), CAST[4]: Vector3(.093,.1139,.040),
}
const NEW_CUTS := [preload("res://battle_frontend/art/cast/side_part.gltf"),preload("res://battle_frontend/art/cast/pixie.gltf"),
	preload("res://battle_frontend/art/cast/shoulder_length.gltf"),preload("res://battle_frontend/art/cast/low_ponytail.gltf"),
	preload("res://battle_frontend/art/cast/crew_cut.gltf")]
const COMPLEXION := ["fff8f2","fff6f2","f5e0d0","fff6f1","e3c4ae","f6e9da",
	"eed4c2","f9e5d6","fff6ef","dfbfa8","f4ded0","fff0df","e8cbbc","fae9dd","ebd6c5","f7eada"]
const HAIR_TONES := {
	2:["925648","583847"],5:["6a707f","45465a"],6:["684a47","423840"],
	7:["32394b","242936"],8:["5a525f","373745"],9:["876a50","544439"],
	10:["3d414a","2a2b37"],11:["865646","503e40"],12:["646a78","424753"],
	13:["675146","443944"],14:["383b4a","28283b"],15:["614957","3c303f"]}
static var cap_meshes := {}
static var fitted_scalps := {}

static func _fit_nape(scalp: MeshInstance3D, face: MeshInstance3D, under_swept_hair: bool) -> void:
	var original := scalp.mesh as ArrayMesh
	var fit_key := [original,under_swept_hair]
	if not fitted_scalps.has(fit_key):
		# The skin of the face and the back of the head share a cut edge.
		# Moving either side alone opens a view behind the ears into the eyes.
		var face_points := {}
		for s in face.mesh.get_surface_count():
			if face.mesh.surface_get_material(s).resource_name.ends_with("_SKIN"):
				for p: Vector3 in face.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]:
					var column := floori(p.x*1000.)
					if not face_points.has(column): face_points[column]=PackedVector3Array()
					face_points[column].append(p)
		var fitted := ArrayMesh.new()
		for surface in original.get_surface_count():
			var arrays := original.surface_get_arrays(surface)
			var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
			for i in points.size():
				var p := points[i]
				if _on_face_seam(p,face_points): continue
				if under_swept_hair and p.z>-.010 and p.y>.025:
					# These two cuts expose the ears but cover the cranium
					# behind them. Seat that surface inside the short cards.
					var ty := clampf((p.y-.025)/.035,0,1)
					var tz := clampf((p.z+.010)/.040,0,1)
					var fy := ty*ty*(3.0-2.0*ty)
					var fz := tz*tz*(3.0-2.0*tz)
					var amount := .10*fy*fz
					var radial := Vector3(p.x,0,p.z-.025)
					var dy := .10*fz*6.0*ty*(1.0-ty)/.035
					var dz := .10*fy*6.0*tz*(1.0-tz)/.040
					var squash := Basis(Vector3.RIGHT*(1.0-amount),Vector3.UP-radial*dy,Vector3.BACK*(1.0-amount)-radial*dz)
					normals[i] = (squash.inverse().transposed()*normals[i]).normalized()
					p -= radial*amount
					points[i] = p
				if p.y>=.078: continue
				# The imported scalp ends in an open ring behind the chin.
				# Ease that rim inside the skinned neck while preserving the occiput.
				var t := clampf((p.y-.010)/.068,0,1)
				var k := 1.0-t*t*(3.0-2.0*t)
				# The free ring seats inside the throat behind the pivot, including
				# when the chin is fully raised. Its front edge was protruding.
				var shift := Vector3(-.40*p.x,-.003,-.92*p.z+.006)
				points[i] += k*shift
				var slope := -6.0*t*(1.0-t)/.068
				var bend := Basis(Vector3.RIGHT*(1.0-.40*k),Vector3.UP+shift*slope,Vector3.BACK*(1.-.92*k))
				normals[i] = (bend.inverse().transposed()*normals[i]).normalized()
			arrays[Mesh.ARRAY_VERTEX] = points
			arrays[Mesh.ARRAY_NORMAL] = normals
			fitted.add_surface_from_arrays(original.surface_get_primitive_type(surface),arrays)
			fitted.surface_set_material(surface,original.surface_get_material(surface))
		fitted_scalps[fit_key] = fitted
	scalp.mesh = fitted_scalps[fit_key]

static func _on_face_seam(point: Vector3,columns: Dictionary) -> bool:
	# Imported surfaces quantize their positions independently.
	const EPSILON := .00015
	for column in range(floori((point.x-EPSILON)*1000.),floori((point.x+EPSILON)*1000.)+1):
		for other: Vector3 in columns.get(column,[]):
			if point.distance_squared_to(other)<=EPSILON*EPSILON: return true
	return false

static func head_for(id: int) -> PackedScene:
	return CAST[id%CAST.size()]

static func uses_mens_kit(id: int) -> bool:
	var head := head_for(id)
	return head==HAIR_SAMPLE_MALE or head==FUMIRIYA

static func skin_color(id: int) -> Color:
	# Match the midtone of the face painting under the same directional light.
	return Color("f3d6bf") * Color(COMPLEXION[id])

class FaceRig extends Node3D:
	var expression: MeshInstance3D
	var blink_clock := 0.0
	var blink_interval := 3.7
	var exertion := 0.0
	var uses := Vector2i.ZERO
	var main_subject: Dictionary
	var locks: Array[ShaderMaterial] = []
	var sway := Vector2.ZERO
	var drift := Vector2.ZERO
	var last_place := Vector2.ZERO
	var last_yaw := 0.0
	var headwear: MeshInstance3D
	var comms: MeshInstance3D

	func set_hooded(raised: bool) -> void:
		if headwear: headwear.visible = not raised
		if comms: comms.visible = not raised
		for mat in locks: mat.set_shader_parameter("hooded",raised)

	func act(actor: Dictionary, dt: float, hit: float) -> void:
		var now := Vector2i(actor.get("main_use",0), actor.get("sub_use",0))
		var place: Vector2 = actor.pos
		var yaw := global_rotation.y
		if not is_same(main_subject,actor):
			main_subject = actor
			uses = now
			exertion = 0.0
			last_place = place
			last_yaw = yaw
			sway = Vector2.ZERO
			drift = Vector2.ZERO
		if dt > 0.0:
			var travel := (place-last_place)/dt
			var local_travel := global_basis.inverse()*Vector3(travel.x,0,travel.y)
			var turn := clampf(angle_difference(last_yaw,yaw)/dt,-5.0,5.0)
			var rest := (Vector2(-local_travel.x,-local_travel.z)*0.004+Vector2(turn*0.004,0)).limit_length(0.029)
			# Limit the integration step when focus returns after a long frame.
			var step := minf(dt,0.04)
			drift = (drift+(rest-sway)*180.0*step)*exp(-12.0*step)
			sway += drift*step
			for mat in locks:
				mat.set_shader_parameter("sway",sway)
		last_place = place
		last_yaw = yaw
		if now != uses:
			exertion = 1.0
			uses = now
		exertion = maxf(0.0,exertion-dt*2.1)
		blink_clock = fmod(blink_clock+dt,blink_interval)
		var blink := 1.0-smoothstep(0.014,0.082,absf(blink_clock-0.16))
		expression.set_blend_shape_value(0,maxf(blink,hit*1.4))
		expression.set_blend_shape_value(1,0.16+0.40*exertion)
		expression.set_blend_shape_value(2,exertion*0.14+hit*0.36)

static func create(chest: Node3D, id: int, look: Dictionary = {}) -> Node3D:
	var rig := FaceRig.new()
	chest.add_child(rig)
	rig.position = Vector3(0,1.474,-0.010)
	rig.blink_clock = 0.8+float(id)*0.44
	rig.blink_interval = 3.6+float((id*3)%7)*0.17
	var face_id := int(look.get("face",id))
	var hair_id := int(look.get("hair",face_id))
	var headwear := int(look.get("headwear",0))
	var comms := int(look.get("comms",0))
	var iris := int(look.get("iris",0))
	var face_source: PackedScene = REN if look.has("face") and face_id==5 else head_for(face_id)
	var hair_source: PackedScene = NEW_CUTS[hair_id-5] if look.has("hair") and hair_id>=5 else head_for(hair_id)
	var avatar: Node3D = face_source.instantiate()
	rig.add_child(avatar)
	if hair_source!=face_source:
		var donor: Node3D = hair_source.instantiate()
		var old_hair := avatar.find_child("Hair",true,false) as MeshInstance3D
		var hairpiece := donor.find_child("Hair",true,false) as MeshInstance3D
		var scalp := avatar.find_child("Scalp",true,false) as MeshInstance3D
		var donor_scalp := donor.find_child("Scalp",true,false) as MeshInstance3D
		var native := donor_scalp.get_aabb()
		var target := scalp.get_aabb()
		var fit := target.size / native.size
		old_hair.free()
		hairpiece.owner = null
		hairpiece.reparent(avatar,false)
		hairpiece.position = target.get_center()-native.get_center()*fit
		hairpiece.scale = fit
		donor.free()
	var fitted_hair := avatar.find_child("Hair",true,false) as MeshInstance3D
	if hair_source==CAST[1]:
		# The bob covers the ears. Leave clearance for a wider wearer's helix.
		fitted_hair.scale.x *= 1.04
	elif hair_source in [HAIR_SAMPLE_MALE,FUMIRIYA,NEW_CUTS[0]]:
		# Fit the inner nape cards over the scalp, pivoting at the fringe.
		fitted_hair.position.z += .036*.082*fitted_hair.scale.z
		fitted_hair.scale.z *= 1.036
	# The donor fit above uses the original cranium for every hairstyle.
	_fit_nape(avatar.find_child("Scalp",true,false) as MeshInstance3D,avatar.find_child("Expression",true,false) as MeshInstance3D,hair_source in [FUMIRIYA,NEW_CUTS[0]])
	var ring: Vector3 = Headwear.SHORT_RING if face_source in [HAIR_SAMPLE_MALE,FUMIRIYA,REN] else Headwear.LONG_RING
	var hair_finish: ShaderMaterial
	for part: MeshInstance3D in avatar.find_children("*","MeshInstance3D",true,false):
		if part.find_blend_shape_by_name("Blink")>=0:
			rig.expression = part
		for i in part.mesh.get_surface_count():
			var original: StandardMaterial3D = part.get_active_material(i)
			var label := original.resource_name
			var skin := "_SKIN" in label
			var hair := "_HAIR" in label
			var base := original.albedo_color
			if skin:
				base *= complexion(id,look)
			var tone := int(look.get("hair_tone",0))
			if hair and tone>0:
				var primary := not label.ends_with("_02") if tone>=5 else label.ends_with("01")
				base = Color(Look.HAIR[tone][0 if primary else 1])
			elif hair and look.has("hair") and hair_id==5:
				base = Color("715347") if label.ends_with("01") else Color("453831")
			elif hair and HAIR_TONES.has(id) and not look.has("hair"):
				base = Color(HAIR_TONES[id][0 if label.ends_with("01") else 1])
			var finish := ShaderMaterial.new()
			finish.shader = SURFACE
			finish.set_shader_parameter("illustration",original.albedo_texture)
			finish.set_shader_parameter("tint",base)
			finish.set_shader_parameter("skin",skin)
			finish.set_shader_parameter("nape",part.name=="Scalp")
			finish.set_shader_parameter("hair",hair)
			if iris>0 and "EyeIris" in label:
				finish.set_shader_parameter("colored_iris",true)
				finish.set_shader_parameter("iris_tone",Color(Look.IRISES[iris]))
			if hair_source in [FUMIRIYA,NEW_CUTS[0]] and hair and label.ends_with("_02"):
				finish.set_shader_parameter("nape_overlap",.010)
			if hair:
				rig.locks.append(finish)
				if hair_finish==null: hair_finish = finish
				if tone>=5:
					# The short and twin-tail sheets are painted almost black. Other
					# sheets are light grey or paint their second layer in a strong hue.
					var dark_paint := hair_source in [HAIR_SAMPLE_MALE,CAST[4],NEW_CUTS[4]]
					finish.set_shader_parameter("hair_midtone",.17 if dark_paint else .86)
				if headwear or comms in [1,2]:
					finish.set_shader_parameter("headwear",headwear)
					finish.set_shader_parameter("comms",comms)
					finish.set_shader_parameter("band_ring",ring)
					finish.set_shader_parameter("hair_offset",part.position)
					finish.set_shader_parameter("hair_scale",part.scale)
			part.set_surface_override_material(i,finish)
		if not look.has("hair") and id in [5,8,11,13] and part.name.begins_with("Hair"):
			part.scale = Vector3(-0.97,0.95,1.0)
			part.position.y = 0.009
	if look.has("hair") and hair_id in [6,9]:
		# Short cuts expose the close-cropped layer beneath the longer locks.
		# Fit that layer to the wearer's temples, ears and nape.
		if not cap_meshes.has(face_source):
			var cap_mesh := ArrayMesh.new()
			for part: MeshInstance3D in avatar.find_children("*","MeshInstance3D",true,false):
				for i in part.mesh.get_surface_count():
					if "_SKIN" in part.mesh.surface_get_material(i).resource_name:
						var geometry := part.mesh.surface_get_arrays(i)
						cap_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,geometry)
			cap_meshes[face_source] = cap_mesh
		var cap := MeshInstance3D.new()
		cap.name = "CroppedUnderlayer"
		cap.mesh = cap_meshes[face_source]
		var fitted: ShaderMaterial = hair_finish.duplicate()
		fitted.set_shader_parameter("undercut",true)
		fitted.set_shader_parameter("scalp_tint",complexion(id,look))
		cap.material_override = fitted
		avatar.add_child(cap)
	var frames := int(look.get("frames",int(id in [5,10,15])))
	if frames==1:
		_glasses(rig,EAR_ROOT[face_source])
	elif frames>=2:
		var eyewear := MeshInstance3D.new()
		eyewear.name = "Eyewear"
		# The three longer crania have their iris centers 8–10 mm lower
		# and 12–16 mm farther from the front of the head socket.
		eyewear.position = Vector3(0,-.012,.010) if ring==Headwear.LONG_RING else Vector3(0,-.003,0)
		eyewear.mesh = FaceGear.eyewear(frames,EAR_ROOT[face_source]-eyewear.position)
		rig.add_child(eyewear)
	if headwear:
		rig.headwear = MeshInstance3D.new()
		rig.headwear.name = "Headwear"
		rig.headwear.mesh = Headwear.mesh_for(2 if headwear==3 else headwear,ring)
		rig.headwear.material_override = Headwear.material_for(Color(Look.DYES[look.get("dye",0)]))
		if headwear==3:
			rig.headwear.rotation.y = PI
			rig.headwear.position.z = 2.*ring.z
		rig.add_child(rig.headwear)
	if comms:
		rig.comms = MeshInstance3D.new()
		rig.comms.name = "Comms"
		rig.comms.mesh = FaceGear.headphones(ring,comms,headwear)
		rig.comms.material_override = Headwear.material_for(Color(Look.DYES[look.get("dye",0)]))
		if comms==3:
			# Follow the shoulders when the wearer looks over either one.
			chest.add_child(rig.comms)
			rig.comms.position = rig.position
		else:
			rig.add_child(rig.comms)
	return rig

static func complexion(id: int, look: Dictionary) -> Color:
	return Color(preload("res://battle_frontend/agent_appearance.gd").SKIN[look.skin]) if look.has("skin") else Color(COMPLEXION[id])

static func _glasses(rig: Node3D,ear_root: Vector3) -> void:
	var frame := SurfaceTool.new()
	frame.begin(Mesh.PRIMITIVE_TRIANGLES)
	frame.set_color(Color.WHITE)
	var metal := StandardMaterial3D.new()
	metal.albedo_color = Color("364553")
	metal.metallic = 0.29
	metal.roughness = 0.38
	metal.cull_mode = BaseMaterial3D.CULL_DISABLED
	frame.set_material(metal)
	var rim := [Vector3(0.010,0.117,-0.096),Vector3(0.024,0.123,-0.096),
		Vector3(0.059,0.124,-0.085),Vector3(0.079,0.119,-0.076),
		Vector3(0.075,0.103,-0.077),Vector3(0.068,0.091,-0.081),
		Vector3(0.028,0.087,-0.093),Vector3(0.017,0.091,-0.096),Vector3(0.010,0.117,-0.096)]
	for side: float in [-1.0,1.0]:
		var mirror := Vector3(side,1,1)
		for i in range(1,rim.size()):
			_rim_segment(frame,rim[i-1]*mirror,rim[i]*mirror,0.0025 if i<=3 else 0.00155)
		FaceGear.add_temple(frame,rim[3],ear_root,side,.0023,Color.WHITE)
		_rim_segment(frame,rim[0]*mirror,Vector3(0,0.120,-0.100),0.0021)
	var specs := MeshInstance3D.new()
	specs.name = "Eyewear"
	specs.mesh = frame.commit()
	rig.add_child(specs)

static func _rim_segment(frame: SurfaceTool, start: Vector3, end: Vector3, radius: float) -> void:
	var axis := start.direction_to(end)
	var u := axis.cross(Vector3.UP).normalized()
	var v := axis.cross(u)
	for i in 6:
		var a := u*cos(TAU*i/6.0)+v*sin(TAU*i/6.0)
		var b := u*cos(TAU*(i+1)/6.0)+v*sin(TAU*(i+1)/6.0)
		for corner in [[start,a],[end,a],[end,b],[start,a],[end,b],[start,b]]:
			frame.set_normal(corner[1])
			frame.add_vertex(corner[0]+corner[1]*radius)

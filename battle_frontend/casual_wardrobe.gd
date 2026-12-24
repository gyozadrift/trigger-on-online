# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const Cloth := preload("res://battle_frontend/casual_cloth.gdshader")
const Tailoring := preload("res://battle_frontend/casual_tailoring.gd")
const Neckline := preload("res://battle_frontend/casual_neckline.gd")
const Footwear := preload("res://battle_frontend/casual_footwear.gd")
const VIBES := preload("res://battle_frontend/agent_appearance.gd").VIBES
enum Look { BLOUSON, TUNIC, RUGBY, CHECK_VEST, CABLE, SAILOR, RIDER, CROP_RIDER, TRACK, RUNNER,
	SHAWL, DUFFLE, TOPCOAT, WRAP, CAMP, CHORE, ARGYLE, OXFORD, STADIUM, PEA_COAT, OPERATOR_SLACKS, OPERATOR_SKIRT }
enum Shoe { COURT, CANVAS, MARY_JANE, BOOT, RUNNING, LOAFER, OPERATOR_LOAFER, OPERATOR_PUMP }
enum Column { NAME, COLORS, HEM, EASE, TROUSER, SKIRT, FOOTWEAR }
# Outer fabric, underlayer, bottom, trim, shoe upper. Hem and skirt drops are metres.
const LOOKS := [
	["Ink blouson",["30495a","c3beb0","9e9f8c","979d96","d6cbb8"],0.074,0.095,0.35,0.0,Shoe.COURT],
	["Slate tunic",["41495c","cec0a7","67695e","a2a5a3","8c5547"],-0.095,0.065,0.60,0.0,Shoe.COURT],
	["Striped rugby",["22475b","d4c2a0","9b7954","a34e3d","5e3f39"],0.033,0.10,0.34,0.0,Shoe.CANVAS],
	["Checker vest",["754b58","d9ccb8","535361","c69c77","8b5647"],0.091,0.073,-0.20,0.43,Shoe.CANVAS],
	["Honey cable cardigan",["ab8b64","cbc7b8","5a6a5c","775340","bcac90"],0.011,0.19,0.27,0.0,Shoe.COURT],
	["Rose sailor knit",["b8878b","dcc5b0","766357","6e3948","734841"],0.059,0.14,-0.24,0.49,Shoe.MARY_JANE],
	["Graphite rider",["3d3942","858b83","65636b","a29c8c","503a32"],0.098,0.019,-0.19,0.0,Shoe.BOOT],
	["Oxblood biker",["743e49","b9aa98","343f4b","a39990","624c40"],0.118,0.03,-0.30,0.38,Shoe.BOOT],
	["Cobalt warmup",["324e74","cdc7ad","455267","ad9754","b8b8ae"],0.053,0.11,0.13,0.0,Shoe.RUNNING],
	["Relay windbreaker",["486c65","bcbca6","3a414d","c98560","628780"],0.067,0.14,-0.27,0.0,Shoe.RUNNING],
	["Oat shawl cardigan",["aaa38e","5a6055","685548","866a45","815b46"],-0.081,0.24,0.36,0.0,Shoe.BOOT],
	["Heather duffle",["716a7f","c4b7a9","515d65","b39871","af9b8b"],-0.169,0.12,0.36,0.0,Shoe.CANVAS],
	["Navy tailored coat",["303e4f","97856b","70737a","b8a487","674639"],0.006,0.047,0.29,0.52,Shoe.LOAFER],
	["Belted wrap coat",["aa8767","c5b9a7","775c53","655048","895945"],0.012,0.06,-0.24,0.61,Shoe.LOAFER],
	["Sea-glass camp shirt",["5d776c","c7c1ab","a49b7d","3d514a","a99d80"],-0.040,0.173,0.70,0.0,Shoe.CANVAS],
	["Indigo chore coat",["4c697e","cbbd96","9a9485","98835a","b3a389"],-0.084,0.22,0.79,0.0,Shoe.CANVAS],
	["Argyle vest",["41574e","b9c2be","867566","ae987b","765846"],0.078,0.035,0.24,0.0,Shoe.LOAFER],
	["Oxford and tartan",["6a5161","d6c8ae","4d5558","8f9b87","6c4c45"],0.067,0.066,-0.27,0.50,Shoe.LOAFER],
	["Stadium jacket",["853e43","c7b89d","4b5667","b59c68","745248"],0.055,0.154,0.35,0.0,Shoe.BOOT],
	["Saffron pea coat",["aa8052","53575b","645f58","403b38","60463a"],-0.078,0.11,0.53,0.0,Shoe.BOOT],
	["Border Operator · slacks",["252d3d","ebe9e5","2a3040","cc8a32","29252c"],-0.009,0.009,0.28,0.0,Shoe.OPERATOR_LOAFER],
	["Border Operator · skirt",["252d3d","ebe9e5","2a3040","cc8a32","29252c"],-0.009,0.009,0.0,0.466,Shoe.OPERATOR_PUMP],
]

static func design_id(vibe: String,body_build: int) -> int:
	return maxi(0,VIBES.find(vibe))*2 + int(body_build>=3)

static func dress(model: Dictionary,vibe: String,body_build: int) -> void:
	_dress(model,design_id(vibe,body_build),body_build)

static func dress_operator(model: Dictionary,body_build: int) -> void:
	_dress(model,Look.OPERATOR_SKIRT if body_build>=3 else Look.OPERATOR_SLACKS,body_build)

static func _dress(model: Dictionary,style: int,body_build: int) -> void:
	var design: Array = LOOKS[style]
	var original: MeshInstance3D = model.uniform
	var garment := MeshInstance3D.new()
	garment.name = "OperatorJacket" if style in [Look.OPERATOR_SKIRT,Look.OPERATOR_SLACKS] else "CasualOutfit"
	model.dressed_jacket = garment
	garment.set_meta("design",design[Column.NAME])
	var ribcage := _bind(model,"Ribcage")
	var neck_joint := _bind(model,"Neck")
	garment.mesh = _fitted_mesh(model,design,style,body_build,ribcage,neck_joint)
	garment.skin = original.skin
	garment.skeleton = original.skeleton
	garment.custom_aabb = original.custom_aabb
	original.get_parent().add_child(garment)
	for i in original.mesh.get_surface_count():
		var material: ShaderMaterial = original.get_surface_override_material(i)
		var piece: int = material.get_shader_parameter("piece")
		if piece==0:
			var neck := _fabric(style,0,material)
			neck.set_shader_parameter("complexion",material.get_shader_parameter("complexion"))
			garment.set_surface_override_material(i,neck)
			model.kit.neck_material=neck
		else:
			garment.set_surface_override_material(i,_fabric(style,piece,material))
		if piece==1:
			_add_underlayer(garment,i,original.mesh.surface_get_arrays(i),style,material,ribcage,neck_joint)
			var finish: String = {
				Look.BLOUSON:"utility",Look.TUNIC:"tunic",Look.RUGBY:"rugby",Look.CHECK_VEST:"shirt",
				Look.CABLE:"cardigan",Look.SAILOR:"sailor",Look.TRACK:"track",Look.RUNNER:"runner",
				Look.RIDER:"biker",Look.CROP_RIDER:"biker",Look.SHAWL:"shawl",Look.DUFFLE:"duffle",
				Look.TOPCOAT:"lapels",Look.WRAP:"wrap",Look.CAMP:"camp",Look.CHORE:"chore",
				Look.ARGYLE:"shirt",Look.OXFORD:"bow",Look.STADIUM:"varsity",Look.PEA_COAT:"lapels",
				Look.OPERATOR_SLACKS:"operator",Look.OPERATOR_SKIRT:"operator_blazer"}[style]
			Tailoring.new().attach(garment,i,finish,design[Column.COLORS])
	original.hide()
	if design[Column.SKIRT]>0.0:
		var skirt := MeshInstance3D.new()
		skirt.name = "CoatSkirt" if style in [Look.TOPCOAT,Look.WRAP] else "Skirt"
		skirt.mesh = _skirt(model,body_build,style,design[Column.SKIRT])
		skirt.skin = original.skin
		skirt.skeleton = original.skeleton
		skirt.custom_aabb = original.custom_aabb
		skirt.material_override = _fabric(style,4)
		original.get_parent().add_child(skirt)
		if style==Look.OPERATOR_SKIRT:
			model.kit.fit_pencil_skirt(skirt,_bind(model,"ThighL"),_bind(model,"ThighR"))
	if style in [Look.CHECK_VEST,Look.SAILOR,Look.CROP_RIDER,Look.WRAP,Look.OXFORD,Look.RUNNER,Look.OPERATOR_SKIRT]:
		var tights := MeshInstance3D.new()
		tights.name = "Legwear"
		tights.mesh = _legwear(model,body_build,style==Look.RUNNER,style==Look.OPERATOR_SKIRT)
		tights.skin = original.skin
		tights.skeleton = original.skeleton
		tights.custom_aabb = original.custom_aabb
		tights.material_override = _fabric(style,6)
		original.get_parent().add_child(tights)
	for limb: Dictionary in model.kit.limbs:
		var shoe: MeshInstance3D = limb.trainer
		var footwear: int = design[Column.FOOTWEAR]
		Footwear.new().fit(shoe,footwear,design[Column.COLORS],style in [Look.RIDER,Look.CROP_RIDER])
	for hand: MeshInstance3D in model.gloves:
		var glove: ShaderMaterial = hand.material_override
		var bare := StandardMaterial3D.new()
		bare.albedo_texture = glove.get_shader_parameter("skin_paint")
		bare.albedo_color = glove.get_shader_parameter("complexion")
		hand.material_override = bare

static func _add_underlayer(outer: MeshInstance3D,surface: int,raw: Array,style: int,source: ShaderMaterial,ribcage: int,neck_joint: int) -> void:
	var arrays := outer.mesh.surface_get_arrays(surface)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var arms: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	for i in points.size():
		var p := points[i]
		var axis := signf(p.x)*0.169*arms[i].g
		p.x = axis+(p.x-axis)*0.865
		p.z *= 0.84
		# A short jacket can sit above a visible shirt tail. A longer outer
		# garment falls over a tucked shirt at the waist.
		var skirt := (1.0-arms[i].g)*(1.0-smoothstep(0.87,1.12,p.y))
		p.y -= skirt*(0.035 if style in [Look.BLOUSON,Look.CROP_RIDER,Look.CHECK_VEST,Look.CAMP,Look.STADIUM] else -0.024)
		points[i] = p
	arrays[Mesh.ARRAY_VERTEX] = points
	Neckline.cut(arrays,raw,true,ribcage,neck_joint,style==Look.OPERATOR_SKIRT)
	var shirt := MeshInstance3D.new()
	shirt.name = "Underlayer"
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	shirt.mesh = mesh
	shirt.skin = outer.skin
	shirt.skeleton = outer.skeleton
	shirt.custom_aabb = outer.custom_aabb
	shirt.material_override = _fabric(style,7,source)
	outer.get_parent().add_child(shirt)

static func _fabric(style: int,piece: int,source: ShaderMaterial = null) -> ShaderMaterial:
	var design: Array = LOOKS[style]
	var paint := ShaderMaterial.new()
	paint.shader = Cloth
	paint.set_shader_parameter("look",style)
	paint.set_shader_parameter("piece",piece)
	paint.set_shader_parameter("shoe",design[Column.FOOTWEAR])
	var colors: Array = design[Column.COLORS]
	for i in colors.size():
		paint.set_shader_parameter(["outer","inner","bottom","trim","leather"][i],Color(colors[i]))
	if source: paint.set_shader_parameter("weave",source.get_shader_parameter("weave"))
	return paint

static func _fitted_mesh(model: Dictionary,design: Array,style: int,body_build: int,ribcage: int,neck_joint: int) -> ArrayMesh:
	var original: MeshInstance3D = model.uniform
	var build_fit: float = preload("res://battle_frontend/agent_appearance.gd").BUILDS[body_build].z
	var fitted := ArrayMesh.new()
	for i in original.mesh.get_surface_count():
		var arrays: Array = original.mesh.surface_get_arrays(i)
		var source: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var points := source.duplicate()
		var morphs: Array = original.mesh.surface_get_blend_shape_arrays(i)
		# Use only personal body shapes. Squad jacket cut never enters a casual outfit.
		for shape: int in [0,3,4,5]:
			var weight := original.get_blend_shape_value(shape)
			if is_zero_approx(weight): continue
			var morph: PackedVector3Array = morphs[shape][Mesh.ARRAY_VERTEX]
			for v in points.size(): points[v] += (morph[v]-source[v])*weight
		var surface: String = original.mesh.surface_get_material(i).resource_name
		var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		for v in points.size():
			var p := points[v]
			var rest := source[v]
			if surface=="Skin":
				# Seat the bottom of the skinned neck inside the shirt facing.
				var base := 1.0-smoothstep(1.405,1.463,rest.y)
				p.x *= 1.0-.28*base
				p.z *= 1.0-.27*base
				var flare := smoothstep(1.38,1.41,p.y)*(1.0-smoothstep(1.448,1.478,p.y))
				p.x -= signf(p.x)*maxf(0.0,absf(p.x)-.043)*.65*flare
			elif surface=="Jersey":
				var sleeve := colors[v].g
				var drop := (1.0-smoothstep(0.86,1.24,rest.y))*(1.0-sleeve)
				var ease: float = design[Column.EASE]*(1.0-smoothstep(1.32,1.45,rest.y))
				p.x += (p.x-signf(p.x)*0.169*sleeve)*ease
				p.z *= 1.0+ease*0.85
				p.y += design[Column.HEM]*drop
				# Fit the sleeve opening around the wrist, then allow volume
				# again above it. The field jacket's gauntlet covers the palm.
				var cuff := sleeve*(1.0-smoothstep(0.88,1.045,rest.y))
				p.x = lerpf(p.x,signf(p.x)*0.163,cuff*0.41)
				p.z = lerpf(p.z,-0.010,cuff*0.39)
				p.y += 0.021*cuff
				# Ribbed hems pull back in below a blouson; straight-cut
				# thermals and the double-breasted coat fall past the waist.
				var rib := style in [Look.BLOUSON,Look.CABLE,Look.TRACK,Look.RUNNER,Look.STADIUM]
				if rib:
					p.x *= 1.0-0.095*drop
					p.z *= 1.0-0.085*drop
				if style in [Look.TUNIC,Look.DUFFLE,Look.PEA_COAT]:
					p.x *= 1.0+0.065*drop
					p.z *= 1.0+0.046*drop
				if style==Look.DUFFLE:
					# Round the coat over the advancing thigh. The source jersey
					# is cut for the waist and otherwise lies inside the trousers.
					var spread := (1.0-smoothstep(0.88,1.11,rest.y))*(1.0-sleeve)
					p.x *= 1.0+0.12*spread
					p.z = (p.z-0.010)*(1.0+0.68*spread)+0.010
					p.y = lerpf(p.y,0.717+(rest.y-0.861)*1.08,spread*0.80)
				if style in [Look.TOPCOAT,Look.WRAP]:
					p.x *= 1.0-0.12*drop
					p.z *= 1.0-0.13*drop
				if style in [Look.OPERATOR_SLACKS,Look.OPERATOR_SKIRT]:
					# The tailored jacket falls from its side darts to a level hip hem.
					# Remove the field shell's turned-under elastic band and balloon sleeves.
					var waist := (1.-smoothstep(.00,.17,absf(rest.y-1.065)))*(1.-sleeve)
					p.x *= 1.-.135*waist
					p.z *= 1.-.085*waist
					var hip := (1.-smoothstep(.94,1.065,rest.y))*(1.-sleeve)
					var axis := Vector2(p.x,p.z-.010)
					var rise := clampf(rest.y-.87,0.,.16)
					var size := Vector2(.171+.008*build_fit-.13*rise,.119+.006*build_fit-.085*rise)
					var edge := (axis/size).normalized()*size
					p.x = lerpf(p.x,edge.x,hip)
					p.z = lerpf(p.z,edge.y+.010,hip)
					p.y = lerpf(p.y,.902+.42*maxf(0.,rest.y-.895),hip)
					if style==Look.OPERATOR_SKIRT:
						# The shaped waist joins two cloth panels above the skirt.
						# Gentle ease across the upper front lets the lapels lie flat.
						var waist_seam := (1.-smoothstep(.012,.105,absf(rest.y-1.064)))*(1.-sleeve)
						p.x *= 1.-.045*waist_seam
						p.z *= 1.-.035*waist_seam
						var bust := smoothstep(1.09,1.21,rest.y)*(1.-smoothstep(1.29,1.39,rest.y))
						p.z -= .008*bust*(1.-sleeve)*(1.-smoothstep(-.060,-.015,p.z))
					var lower_arm := sleeve*(1.-smoothstep(1.13,1.36,rest.y))
					p.x = lerpf(p.x,signf(p.x)*.163,.22*lower_arm)
					p.z = lerpf(p.z,-.005,.25*lower_arm)
				colors[v].b = clampf(p.y-0.55,0.0,1.0)
			elif surface=="Trousers":
				var width: float = design[Column.TROUSER]
				var leg := (1.0-smoothstep(0.57,0.87,rest.y))*(1.0-colors[v].b)
				p.x += (p.x-signf(p.x)*0.093)*width*leg
				p.z += (p.z-0.008)*width*leg
				# Square the trouser break without broadening the fitting at
				# the knee. Pressed and denim hems have different profiles.
				var flare := (1.0-smoothstep(0.12,0.37,rest.y))*leg
				if style in [Look.TUNIC,Look.CHORE,Look.CAMP,Look.TOPCOAT,Look.PEA_COAT]:
					p.x += (p.x-signf(p.x)*0.093)*0.21*flare
					p.z += (p.z-0.008)*0.16*flare
				if style==Look.OPERATOR_SLACKS and colors[v].b<.5:
					# Straight pressed legs bridge the knee and drape over the instep.
					var fall := 1.-smoothstep(.62,.82,rest.y)
					var centre := Vector2(signf(rest.x)*.093,.015)
					var radii := Vector2(.057,.059)+Vector2(.012,.017)*smoothstep(.12,.68,rest.y)
					var planar := Vector2(p.x,p.z)-centre
					var outline := (planar/radii).normalized()
					var pressed := centre+radii*outline
					p.x = lerpf(p.x,pressed.x,fall*.93)
					p.z = lerpf(p.z,pressed.y,fall*.93)
					var cuff := 1.-smoothstep(.125,.26,rest.y)
					p.y = lerpf(p.y,.064+.50*maxf(rest.y-.080,0.)-.006*outline.y,cuff)
				elif style in [Look.CHORE,Look.CAMP] and colors[v].b<.5:
					# Wide trousers fall from the shin. The pointed instep on the
					# field trousers belongs beneath a trainer, outside the hem.
					var hem := 1.-smoothstep(.135,.39,rest.y)
					var centre := Vector2(signf(p.x)*.093,.008)
					var outline := (Vector2(p.x,p.z)-centre).normalized()
					var cuff := centre+outline*Vector2(.071,.065)
					p.x=lerpf(p.x,cuff.x,hem)
					p.z=lerpf(p.z,cuff.y,hem)
					p.y=lerpf(p.y,.107+maxf(rest.y-.079,0.)*.76,hem)
				elif style==Look.RIDER:
					# The drainpipe leg tucks into the leather shaft and opens
					# above its rim rather than cutting through the heel.
					var tuck := 1.-smoothstep(.245,.326,rest.y)
					var centre := Vector2(signf(p.x)*.093,.004)
					var radii := Vector2(.036,.039)
					var section := (Vector2(p.x,p.z)-centre)/radii
					if section.length_squared()>1.:
						var inside := centre+section.normalized()*radii
						p.x=lerpf(p.x,inside.x,tuck)
						p.z=lerpf(p.z,inside.y,tuck)
			points[v] = p
		arrays[Mesh.ARRAY_VERTEX] = points
		arrays[Mesh.ARRAY_COLOR] = colors
		if surface=="Jersey" and style in [Look.OPERATOR_SLACKS,Look.OPERATOR_SKIRT]:
			# The field shell has separate left/right tails that lift with the
			# thighs. A hip-length jacket has one facing all around the hem.
			var left_hem := _bind(model,"HemL")
			var right_hem := _bind(model,"HemR")
			var pelvis := _bind(model,"Pelvis")
			var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
			for k in bones.size():
				if bones[k]==left_hem or bones[k]==right_hem: bones[k] = pelvis
			arrays[Mesh.ARRAY_BONES] = bones
		if surface=="Jersey" and style not in [Look.DUFFLE,Look.RUNNER]:
			Neckline.cut(arrays,original.mesh.surface_get_arrays(i),false,ribcage,neck_joint)
		fitted.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	return fitted

static func _bind(model: Dictionary,bone_name: String) -> int:
	var skin: Skin = model.uniform.skin
	for i in skin.get_bind_count():
		if skin.get_bind_name(i)==bone_name or skin.get_bind_bone(i)==model.kit.bones[bone_name]: return i
	return -1

static func _legwear(model: Dictionary,build: int,running_shorts: bool,dress_shoes: bool) -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var radii := [Vector2(0.055,0.034),Vector2(0.095,0.031),Vector2(0.14,0.030),Vector2(0.225,0.042),
		Vector2(0.29,0.054),Vector2(0.335,0.054),Vector2(0.405,0.046),Vector2(0.449,0.043),
		Vector2(0.52,0.050),Vector2(0.60,0.063),Vector2(0.69,0.073),Vector2(0.77,0.076)]
	if running_shorts:
		radii.resize(10)
		radii.append_array([Vector2(0.641,0.068),Vector2(0.641,0.080),Vector2(0.646,0.082),
			Vector2(0.658,0.083),Vector2(0.71,0.086),Vector2(0.75,0.091),Vector2(0.79,0.095),
			Vector2(0.83,0.093),Vector2(0.89,0.090),Vector2(0.965,0.085)])
	var pump_last := preload("res://battle_frontend/operator_loafer.gd").new() if dress_shoes else null
	if dress_shoes:
		pump_last.pump = true
		radii.insert(6,Vector2(.365,.050))
		radii.insert(5,Vector2(.315,.055))
		radii.insert(4,Vector2(.255,.0485))
		radii.insert(3,Vector2(.20,.037))
		radii.insert(3,Vector2(.18,.033))
		radii.insert(2,Vector2(.124,.030))
		radii.push_front(Vector2(.032,.027))
	var fit: float = preload("res://battle_frontend/agent_appearance.gd").BUILDS[build].z
	var segments := 48 if dress_shoes else 24
	var count := 0
	var pelvis := _bind(model,"Pelvis")
	for sign_x: float in [-1.0,1.0]:
		var side := "L" if sign_x<0.0 else "R"
		var thigh := _bind(model,"Thigh"+side)
		var shin := _bind(model,"Shin"+side)
		var foot := _bind(model,"Foot"+side) if dress_shoes else 0
		var shoe_bind := Transform3D.IDENTITY
		if dress_shoes:
			var limb: Dictionary = model.kit.limbs[0 if sign_x<0. else 1]
			shoe_bind = model.kit.rest["Foot"+side] * limb.trainer.transform
			pump_last.inner_side = -sign_x
		for i in radii.size():
			var ring: Vector2 = radii[i]
			var thigh_weight := smoothstep(0.39,0.49,ring.x)
			var waist_weight := smoothstep(0.71,0.85,ring.x) if running_shorts else 0.0
			var depth := 0.010+0.015*smoothstep(0.15,0.27,ring.x)*(1.0-smoothstep(0.39,0.53,ring.x))
			for j in segments+1:
				var t := TAU*j/segments
				var n := Vector3(sin(t),0,-cos(t))
				var radius := ring.y*(1.0+0.10*fit)
				if not dress_shoes: tool.set_normal(n)
				tool.set_uv(Vector2(float(j)/segments,ring.x))
				var instep := 1.-smoothstep(.070,.18,ring.x) if dress_shoes else 0.
				tool.set_bones(PackedInt32Array([thigh,shin,pelvis,foot]))
				tool.set_weights(PackedFloat32Array([thigh_weight*(1.0-waist_weight),1.0-thigh_weight-instep,waist_weight,instep]))
				var point := Vector3(0.094*sign_x+n.x*radius,ring.x,depth+1.14*n.z*radius)
				if dress_shoes and ring.x<.225:
					# Match the foot at the opening and the calf at the top.
					# A pitched foot has a rounded instep and a narrow Achilles.
					var edge: Vector3 = shoe_bind * pump_last.pump_stocking_edge(t)
					var rise := inverse_lerp(.032,.225,ring.x)
					var calf_radius := .042*(1.+.10*fit)
					var calf_z := .010+.015*smoothstep(.15,.27,.225)
					var calf := Vector3(.094*sign_x+n.x*calf_radius,.225,calf_z+n.z*calf_radius*1.14)
					var middle := Vector3(.094*sign_x+n.x*calf_radius*.83,.192,.010+n.z*calf_radius*.90)
					var instep_curve := edge.lerp(middle,.52)
					instep_curve.x = lerpf(edge.x,middle.x,.27)
					instep_curve.z += .007*maxf(0.,-n.z)-.005*maxf(0.,n.z)
					point = edge.bezier_interpolate(instep_curve,middle,calf,rise)
					point.x += n.x*.003*pow(sin(PI*rise),2.)*absf(n.x)
					if i==0:
						point.y -= .0007
				if running_shorts:
					# At the rise the two sewn tubes meet at the centre seam.
					# A continuous front avoids the pointed overlap at the crotch.
					var rise := smoothstep(0.70,0.83,ring.x)
					var hip := Vector3(sign_x*maxf(0.0,n.x*sign_x)*(0.166+0.012*fit),ring.x,0.008+n.z*(0.099+0.009*fit))
					point = point.lerp(hip,rise)
				tool.add_vertex(point)
				if i<radii.size()-1 and j<segments:
					for index in [count,count+1,count+segments+1,count+segments+1,count+1,count+segments+2]: tool.add_index(index)
				count += 1
	if dress_shoes: tool.generate_normals()
	return tool.commit()

static func _skirt(model: Dictionary,body_build: int,style: int,length: float) -> ArrayMesh:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uv := PackedVector2Array()
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	var indices := PackedInt32Array()
	var pelvis := _bind(model,"Pelvis")
	var left := _bind(model,"ThighL")
	var right := _bind(model,"ThighR")
	var waist := 1.032 if style in [Look.TOPCOAT,Look.WRAP] else 0.995
	var fit: float = preload("res://battle_frontend/agent_appearance.gd").BUILDS[body_build].z
	var coat := style in [Look.TOPCOAT,Look.WRAP]
	var slit := 0.31 if style==Look.TOPCOAT else 0.0
	var divisions := 112
	for layer in 7:
		var t := layer/6.0
		for segment in divisions+1:
			var u := float(segment)/divisions
			# Both woven coat fronts have their own edge. The wrap overlaps
			# across the front hip, opening towards the walking knee.
			var theta := lerpf(-0.54+0.20*t,TAU-0.22,u) if style==Look.WRAP else lerpf(slit,TAU-slit,u)
			var ax := sin(theta)
			var az := -cos(theta)
			var fullness := 0.069 if style in [Look.SAILOR,Look.CHECK_VEST] else 0.047
			var count := 8 if coat or style==Look.SAILOR else 14
			var angle := theta*count+0.33
			var fall := smoothstep(0.14,0.89,t)
			var amplitude := (0.007 if coat else 0.014)*fall
			var pleat := amplitude*cos(angle)
			var radius := 0.146+fit*0.014+smoothstep(0,0.22,t)*0.029+t*fullness+pleat*t
			var width := radius + (0.012 if coat else 0.0)
			var depth := 0.114+fit*0.012+smoothstep(0,0.23,t)*0.018+t*fullness*0.70+pleat*t
			if style==Look.OPERATOR_SKIRT:
				# A straight office skirt fits under the jacket and narrows slightly below the hip.
				var hip := smoothstep(.04,.30,t)
				var taper := smoothstep(.34,1.,t)
				width = .132+.012*fit+.056*hip-.025*taper
				depth = .080+.010*fit+.051*hip-.008*taper
				# Cloth spans the two thighs as one panel. An ellipse narrows
				# too quickly around an advancing thigh. Inside the jacket the
				# oval waistband stays beneath its facing at the back and sides.
				var under_jacket := 1.-smoothstep(.20,.43,t)
				width -= .008*under_jacket
				depth -= .015*under_jacket
				var panel := lerpf(.66,1.04,under_jacket)
				ax = signf(ax)*pow(absf(ax),panel)
				az = signf(az)*pow(absf(az),panel)
				amplitude = 0.0
			if style in [Look.SAILOR,Look.OXFORD]:
				# Fit the waistband beneath the knit before the skirt opens
				# over the hips. The bottom rows keep their pleated silhouette.
				var waistband := 1.0-smoothstep(.06,.45,t)
				depth -= .043*waistband
				width -= .015*waistband
			if style==Look.TOPCOAT:
				# The solid build needs additional walking ease in front
				# of the thigh while the side seams retain their fall.
				var ease := maxf(0.0,fit)*smoothstep(0.08,0.33,t)
				width += 0.014*ease
				depth += 0.035*ease*maxf(0.0,-az)
			if style==Look.WRAP and u<0.16:
				var facing := 0.010*(1.0-smoothstep(0,0.16,u))
				width += facing
				depth += facing
			vertices.append(Vector3(ax*width,waist-t*length,az*depth+0.009))
			var crease := -amplitude*count*sin(angle)/maxf(0.10,width)
			normals.append(Vector3(ax-crease*cos(theta),0.105,az-crease*sin(theta)).normalized())
			uv.append(Vector2(u,t))
			var follow := 0.63*smoothstep(0.12,0.85,t)
			var right_side := smoothstep(-0.65,0.65,ax)
			if style==Look.OPERATOR_SKIRT:
				follow = .97*smoothstep(.12,.74,t)
				right_side = smoothstep(-.43,.43,ax)
			bones.append_array(PackedInt32Array([pelvis,left,right,0]))
			weights.append_array(PackedFloat32Array([1.0-follow,follow*(1.0-right_side),follow*right_side,0.0]))
			if layer<6 and segment<divisions:
				var a := vertices.size()-1
				var b := a+divisions+1
				indices.append_array(PackedInt32Array([a,b,a+1,b,b+1,a+1]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_BONES] = bones
	arrays[Mesh.ARRAY_WEIGHTS] = weights
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	return mesh

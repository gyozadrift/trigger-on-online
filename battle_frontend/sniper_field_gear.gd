# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted


static var mantle_mesh: ArrayMesh
static var hood_mesh: ArrayMesh
static var tag_mesh: ArrayMesh

static func bagworm_tag() -> ArrayMesh:
	if tag_mesh!=null: return tag_mesh
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cord := Color("566068")
	for side in [-1.0,1.0]:
		triangle(surface,Vector3(side*0.069,0.122,0.050),Vector3(side*0.074,0.122,0.050),Vector3(0,0.017,0),cord)
	var rim := PackedVector2Array([Vector2(-.018,.024),Vector2(.018,.024),Vector2(.024,.016),Vector2(.024,-.020),Vector2(.017,-.030),Vector2(-.017,-.030),Vector2(-.024,-.020),Vector2(-.024,.016)])
	for i in rim.size():
		var a := Vector3(rim[i].x,rim[i].y,0)
		var b := Vector3(rim[(i+1)%rim.size()].x,rim[(i+1)%rim.size()].y,0)
		triangle(surface,Vector3(0,0,-0.003),a,b,Color("bed3ce"))
	triangle(surface,Vector3(-.013,.011,-.004),Vector3(-.008,.013,-.004),Vector3(.014,-.013,-.004),cord)
	tag_mesh=colored_mesh(surface)
	return tag_mesh

static func colored_mesh(surface: SurfaceTool) -> ArrayMesh:
	var finish := StandardMaterial3D.new()
	finish.vertex_color_use_as_albedo = true
	finish.vertex_color_is_srgb = true
	finish.roughness = 0.76
	finish.cull_mode = BaseMaterial3D.CULL_DISABLED
	surface.set_material(finish)
	return surface.commit()

static func triangle(surface: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, color: Color) -> void:
	var normal := (b-a).cross(c-a).normalized()
	for vertex: Vector3 in [a,b,c]:
		surface.set_normal(normal)
		surface.set_color(color)
		surface.add_vertex(vertex)

static func rifle(name_: String) -> ArrayMesh:
	return preload("res://battle_frontend/gunner_props.gd").mesh_for(name_)

static func cloak() -> ArrayMesh:
	if mantle_mesh:
		return mantle_mesh
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	# The rear hem follows the ankles. A center vent and open front clear the stride.
	const PANELS := 56
	for i in PANELS:
		var rows: Array[PackedVector3Array] = []
		for n in [i,i+1]:
			var angle := lerpf(-PI+0.48,PI-0.48,float(n)/PANELS)
			var across := sin(angle)
			var back := cos(angle)
			var vent := maxf(back,0.0)*exp(-16.0*across*across)
			var hem := .112+.024*sin(4.0*angle+.4)+.010*sin(9.0*angle)-.018*back+.075*maxf(0.0,-back)+.08*vent
			var points := PackedVector3Array()
			var subdivisions := [0,2,2,4,4,5,9,9,1]
			var ring := 0
			for spec: Vector4 in [Vector4(1.48,.106,.103,0),Vector4(1.405,.176,.123,.15),
					Vector4(1.33,.225,.150,.3),Vector4(1.18,.241,.164,.5),
					Vector4(1.01,.249,.176,.7),Vector4(.82,.263,.188,.85),
					Vector4(lerpf(.82,hem,.5),.290,.209,.94),
					Vector4(hem+.015,.324,.236,1.0),Vector4(hem,.322,.233,1.0)]:
				var depth := 0.011+0.027*spec.w
				var split := (.019 if i>=PANELS/2 else -.019)*(1.0-smoothstep(hem,.72,spec.x))*vent
				var point := Vector3(spec.y*across+split,spec.x,spec.z*back+depth)
				# A stride bends the panel around a knee or elbow. Long triangles
				# between cloth rings otherwise cut straight through that bend.
				if not points.is_empty():
					var previous := points[-1]
					var steps: int = subdivisions[ring]
					for j in range(1,steps):
						points.append(previous.lerp(point,float(j)/steps))
				points.append(point)
				ring+=1
			rows.append(points)
		for row in rows[0].size()-1:
			var tone := Color("627565")
			if row==rows[0].size()-2: tone = Color("506456")
			for corner: Vector2i in [Vector2i(0,0),Vector2i(1,0),Vector2i(0,1),Vector2i(1,0),Vector2i(1,1),Vector2i(0,1)]:
				var v: Vector3 = rows[corner.x][row+corner.y]
				var normal := Vector3(v.x/0.27,0.12 if row>1 else 0.72,(v.z-0.025)/0.17).normalized()
				surface.set_uv(Vector2(lerpf(-PI+.48,PI-.48,float(i+corner.x)/PANELS),0))
				surface.set_normal(normal)
				surface.set_color(tone)
				surface.add_vertex(v)
	# Short underarm panels overlap the split front. Each ends in an open
	# cuff so the forearm and the hand can move independently of the cloak.
	var cuff := [Vector2(0.082,0.005),Vector2(0.067,0.077),Vector2(0.030,0.118),
		Vector2(-0.020,0.119),Vector2(-0.090,0.115),Vector2(-0.175,0.115),
		Vector2(-0.253,0.115),Vector2(-0.268,0.113),Vector2(-0.268,0.098)]
	for side: float in [-1.0,1.0]:
		surface.set_uv(Vector2(side,1.0))
		var socket := Vector3(side*0.169,1.368,0.0)
		for ring in cuff.size()-1:
			for segment in 16:
				var tone := Color("607362")
				if ring>=cuff.size()-3: tone = Color("3e5147")
				for corner: Vector2i in [Vector2i(0,0),Vector2i(1,0),Vector2i(0,1),Vector2i(1,0),Vector2i(1,1),Vector2i(0,1)]:
					var a := TAU*(segment+corner.x)/16.0
					var section: Vector2 = cuff[ring+corner.y]
					var radius := section.y*(1.0+0.027*cos(4.0*a))
					var outward := Vector3(cos(a),0,sin(a))
					var normal := (outward+Vector3.UP*maxf(section.x,0.0)*15.0).normalized()
					surface.set_normal(normal)
					surface.set_color(tone)
					surface.add_vertex(socket+outward*radius+Vector3.UP*section.x)
	surface.index()
	mantle_mesh = colored_mesh(surface)
	return mantle_mesh

static func hood() -> ArrayMesh:
	if hood_mesh: return hood_mesh
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Rings run from the folded face opening over the crown to the nape.
	# Each ring defines the width, bottom, crown and depth in head coordinates.
	var sections := [Vector4(0.098,-0.037,0.211,-0.091),Vector4(0.107,-0.047,0.220,-0.124),
		Vector4(0.122,-0.066,0.237,-0.123),Vector4(0.141,-0.071,0.272,-0.066),
		Vector4(0.147,-0.077,0.283,0.023),Vector4(0.136,-0.085,0.267,0.100),
		Vector4(0.106,-0.087,0.207,0.151),Vector4(0.070,-0.093,0.131,0.174),
		Vector4(0.019,-0.092,-0.046,0.184),Vector4(0.002,-0.093,-0.087,0.181)]
	var rings: Array[PackedVector3Array] = []
	for section: Vector4 in sections:
		var ring := PackedVector3Array()
		for i in 32:
			var a := TAU*i/32.0
			var crown := cos(a)
			var fold := 0.006*cos(7*a)*(1.0-smoothstep(0.0,0.8,crown))
			var y := lerpf(section.y,section.z,(crown+1)*0.5)
			var z := section.w-0.014*maxf(0.0,crown)+0.025*maxf(0.0,-crown)
			ring.append(Vector3(sin(a)*(section.x+fold),y,z))
		rings.append(ring)
	for row in rings.size()-1:
		for i in 32:
			var tone := Color("56665b").lightened(0.025*absf(sin(i*PI/8.0)))
			if row==0: tone=Color("33463d")
			elif row==1: tone=Color("788879")
			for vertex: Vector2i in [Vector2i(0,0),Vector2i(0,1),Vector2i(1,1),Vector2i(0,0),Vector2i(1,1),Vector2i(1,0)]:
				var point: Vector3=rings[row+vertex.x][(i+vertex.y)%32]
				var normal := Vector3(point.x/0.14,(point.y-0.091)/0.18,(point.z-0.025)/0.16).normalized()
				surface.set_normal(normal)
				surface.set_color(tone)
				surface.add_vertex(point)
	# A flat-felled center seam continues down the back to the draped hood tip.
	for row in range(2,rings.size()-1):
		var a: Vector3 = rings[row][0]
		var b: Vector3 = rings[row+1][0]
		var lift := Vector3(0,0.0015,0.002)
		var span := Vector3.RIGHT*minf(0.0045,sections[row].x)
		triangle(surface,a+lift-span,b+lift-span,a+lift+span,Color("47584d"))
		triangle(surface,a+lift+span,b+lift-span,b+lift+span,Color("47584d"))
	hood_mesh=colored_mesh(surface)
	return hood_mesh

static func drape(model: Dictionary,actor: Dictionary,dt: float,continuous: bool) -> void:
	var material: ShaderMaterial = model.mantle.material_override
	var local: Transform3D = model.chest.global_transform.affine_inverse()
	var scabbards := 0
	for side in 2:
		var sheath: Node3D = model.scabbards[side]
		if sheath.visible:
			scabbards |= 1<<side
			material.set_shader_parameter("sheath_left" if side==0 else "sheath_right",sheath.global_transform.affine_inverse()*model.mantle.global_transform)
	material.set_shader_parameter("scabbards",scabbards)
	material.set_shader_parameter("crouch",float(actor.get("crouch_amount",0.0)))
	material.set_shader_parameter("shoulder_l",model.arms[0].transform)
	material.set_shader_parameter("shoulder_r",model.arms[1].transform)
	var velocity: Vector2 = actor.get("travel_velocity",Vector2.ZERO)
	var breeze := local.basis*Vector3(-velocity.x,0,-velocity.y)
	var target := Vector2(breeze.x,breeze.z).limit_length(8.0)*0.035
	var previous: Vector2 = model.get("cape_drag",Vector2.ZERO) if continuous else Vector2.ZERO
	model.cape_drag = previous.lerp(target,1.0-exp(-9.0*dt))
	material.set_shader_parameter("drag",model.cape_drag)
	material.set_shader_parameter("rifle_side", Vector2(float(model.rifles[0].visible),float(model.rifles[1].visible)))
	var rig: Skeleton3D = model.kit.rig
	for bone: String in ["Spine","Chest","Ribcage"]:
		var center := rig.get_bone_global_pose(model.kit.bones[bone]).origin
		material.set_shader_parameter(bone.to_lower(),local*rig.to_global(center))
	for entry: Array in [["arm","arms"],["elbow","elbows"],["wrist","wrists"],["hip","legs"],["knee","knees"],["ankle","feet"]]:
		for side in 2:
			material.set_shader_parameter(entry[0]+("_l" if side==0 else "_r"),local*model[entry[1]][side].global_position)
	for side in 2:
		var palm: MeshInstance3D = model.gloves[side]
		material.set_shader_parameter("palm_"+("l" if side==0 else "r"),local*palm.to_global(palm.get_aabb().get_center()))

static func projected_offhand(actor: Dictionary, rifle_side: int) -> bool:
	var hands := preload("res://battle_frontend/trigger_hands.gd")
	var bank := hands.role_at(rifle_side,actor.get("main_on_left",false))
	var other := hands.role_at(1-rifle_side,actor.get("main_on_left",false))
	if actor[bank] not in ["Ibis","Egret"] or actor.get(bank+"_held_gun","")!="": return false
	if preload("res://battle_frontend/gunner.gd").active_form(actor,other)!="": return false
	return actor[other]=="Shield" or actor[other] in preload("res://battle_frontend/trigger_catalog.gd").SHOOTERS

static func support_side(model: Dictionary, actor: Dictionary, field_actor: Dictionary) -> int:
	var rifle_side := -1
	for i in 2:
		if model.rifles[i].visible and not actor.get("lost_limbs",{}).has("left_arm" if i==0 else "right_arm"):
			if rifle_side>=0:
				return -1
			rifle_side = i
	if rifle_side<0:
		return -1
	var supporting := 1-rifle_side
	var role := preload("res://battle_frontend/trigger_hands.gd").role_at(supporting,actor.get("main_on_left",false))
	if actor.get("lost_limbs",{}).has("left_arm" if supporting==0 else "right_arm"):
		return -1
	if preload("res://battle_frontend/trion_body.gd").occupies_grip(field_actor,role,field_actor[role]):
		return -1
	if not projected_offhand(actor,rifle_side) and (actor[role]=="Kogetsu" or model.motion.cube_hold[supporting]>0.01 or (actor[role]!="Bagworm" and model.motion.actions[supporting]>0.13)):
		return -1
	return supporting

static func _brace_joints(shoulder: Vector3,socket: Vector3,basis: Basis,side: float,upper: float,lower: float,scale: float) -> PackedVector3Array:
	var excess := shoulder.distance_to(socket)-(upper+lower)*0.977
	if excess>0.0:
		socket += basis.z*minf(excess*1.65,0.21*scale)
	var axis := shoulder.direction_to(socket)
	var distance := clampf(shoulder.distance_to(socket),absf(upper-lower)+0.002,upper+lower-0.001)
	var pole := (basis*Vector3(side*0.52,-0.88,0.33)).slide(axis).normalized()
	var along := (upper*upper+distance*distance-lower*lower)/(2.0*distance)
	return PackedVector3Array([shoulder+axis*along+pole*sqrt(maxf(0.0,upper*upper-along*along)),shoulder+axis*distance])

static func fit_brace_volumes(arms: PackedVector3Array,rifle_side: int,pitch: float) -> void:
	var basis := Basis(Vector3.RIGHT,pitch)
	var grip := rifle_side*4
	# In the dressed rig the rifle mount is 45 mm down the firing wrist,
	# inside the glove and just forward of its centre line.
	var mount := arms[grip+2].lerp(arms[grip+3],0.57)+basis*Vector3(0,0,-0.017)
	var support := (1-rifle_side)*4
	var side := 1.0 if rifle_side==0 else -1.0
	var palm_axis := basis*Vector3(-side*0.20,0.47,-0.86).normalized()
	var socket := mount+basis*Vector3(side*0.024,0.034,-0.23)-palm_axis*0.071
	var joints := _brace_joints(arms[support],socket,basis,side,0.251,0.242,1.0)
	arms[support+1]=joints[0]
	arms[support+2]=joints[1]
	arms[support+3]=joints[1]+palm_axis*0.061

static func brace(model: Dictionary,supporting: int) -> void:
	var rifle: MeshInstance3D = model.rifles[1-supporting]
	var arm: Node3D = model.arms[supporting]
	var elbow: Node3D = model.elbows[supporting]
	var wrist: Node3D = model.wrists[supporting]
	var side := -1.0 if supporting==0 else 1.0
	var basis := rifle.global_basis.orthonormalized()
	var scale: float = model.body.scale.y
	var palm_axis := basis*Vector3(-side*0.20,0.47,-0.86).normalized()
	var socket_local := Vector3(side*0.024,0.034,-0.23)
	if rifle.mesh.get_meta("gun_form","")=="Handgun":
		socket_local = Vector3(side*0.036,-0.028,-0.021)
	var socket := rifle.to_global(socket_local)-palm_axis*0.071*scale
	var upper := float(elbow.position.length())*scale
	var lower := float(wrist.position.length())*scale
	var joints := _brace_joints(arm.global_position,socket,basis,side,upper,lower,scale)
	var rotation := Quaternion(arm.global_position.direction_to(elbow.global_position),arm.global_position.direction_to(joints[0]))
	arm.global_basis = Basis(rotation)*arm.global_basis
	rotation = Quaternion(elbow.global_position.direction_to(wrist.global_position),elbow.global_position.direction_to(joints[1]))
	elbow.global_basis = Basis(rotation)*elbow.global_basis
	rotation = Quaternion((-wrist.global_basis.y).normalized(),palm_axis)
	wrist.global_basis = Basis(rotation)*wrist.global_basis

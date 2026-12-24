# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends SubViewportContainer

const Wardrobe := preload("res://game/agent_model.gd")
const Appearance := preload("res://game/agent_appearance.gd")
const Pose := preload("res://game/portrait_pose.gd")
const Casual := preload("res://game/casual_wardrobe.gd")

var viewport := SubViewport.new()
var gallery := Node3D.new()
var figures := Node3D.new()
var camera := Camera3D.new()
var actors: Array[Dictionary] = []
var half_width := 0.48
var frame_center_x := 0.0
var headroom := 2.02
var frame_center_y := 0.89

# Floor marks in camera order. The captain owns the central foreground mark. Back-row
# shoulders can overlap the front row without shoes or jackets intersecting.
const MARKS := {
	1: [Vector2.ZERO],
	2: [Vector2.ZERO,Vector2(.47,.36)],
	3: [Vector2(-.61,.32),Vector2(0,0),Vector2(.61,.24)],
	4: [Vector2(-.92,.38),Vector2(-.48,.19),Vector2(0,-.10),Vector2(.52,.25)],
	5: [Vector2(-.75,.43),Vector2(-.38,.22),Vector2(0,-.10),Vector2(.37,.46),Vector2(.75,.16)],
}
const EXPRESSION := {
	"Cool":Vector2(.24,0), "Fun":Vector2(.30,.46), "Cute":Vector2(.48,.08),
	"Edgy":Vector2(.13,0), "Sporty":Vector2(.40,.13), "Shy":Vector2(.13,0),
	"Elegant":Vector2(.32,0), "Laid-back":Vector2(.38,.07),
	"Studious":Vector2(.21,0), "Bold":Vector2(.29,.30),
}
const STANDING_CAMERA_SLOPE := .096

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	stretch = true
	viewport.own_world_3d = true
	viewport.msaa_3d = Viewport.MSAA_2X
	# A held photo renders once. Supersample the fine painted eyes and hair edges.
	viewport.scaling_3d_scale = 2.0
	add_child(viewport)
	viewport.add_child(gallery)
	gallery.add_child(figures)
	var studio := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("263b49")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("e0e9f6")
	env.ambient_light_energy = 0.30
	studio.environment = env
	gallery.add_child(studio)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-42,151,0)
	key.light_energy = 0.41
	key.light_color = Color("fff7ef")
	key.shadow_enabled = true
	key.directional_shadow_max_distance = 12.0
	gallery.add_child(key)
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-25,-35,0)
	rim.light_energy = 0.085
	rim.light_color = Color("c9eef2")
	gallery.add_child(rim)
	var floor_mesh := MeshInstance3D.new()
	var floor_plane := PlaneMesh.new()
	floor_plane.size = Vector2(60,35)
	floor_mesh.mesh = floor_plane
	var floor_mat := ShaderMaterial.new()
	floor_mat.shader = preload("res://game/portrait_floor.gdshader")
	floor_mesh.material_override = floor_mat
	floor_mesh.position.y = -0.011
	gallery.add_child(floor_mesh)
	var sweep := MeshInstance3D.new()
	var wall := QuadMesh.new()
	wall.size = Vector2(30,14)
	sweep.mesh = wall
	var backdrop := ShaderMaterial.new()
	backdrop.shader = preload("res://game/portrait_backdrop.gdshader")
	sweep.material_override = backdrop
	sweep.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sweep.position = Vector3(0,0,-10.5)
	camera.add_child(sweep)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	gallery.add_child(camera)
	camera.current = true
	resized.connect(_frame)
	_frame()

func _clear() -> void:
	for person in figures.get_children(): person.free()
	actors.clear()
	half_width = 0.48
	frame_center_x = 0.0
	headroom = 2.02
	frame_center_y = .89

func show_agent(agent: Dictionary, uniform: Dictionary={}, is_captain := false) -> void:
	_clear()
	if not agent.is_empty():
		await _add(agent,0,Vector2.ZERO,"Captain",uniform,uniform.is_empty(),is_captain)
		if _fit_canceled(): return
		_measure_frame()
	_frame()

# Standalone studio and wardrobe poses are synchronous. Roster cards can
# yield between fit attempts while keeping the same poses and contact tests.
func _slice_fit() -> void:
	pass

func _expose_materials() -> void:
	pass

func _fit_canceled() -> bool:
	return false

func show_squad(branch,squad: Dictionary,uniform_override: Dictionary={}) -> void:
	_clear()
	if not squad.is_empty() and not squad.members.is_empty():
		var uniform: Dictionary = squad.get("uniform",{}) if uniform_override.is_empty() else uniform_override
		var members: Array = squad.members
		var captain: String = squad.captain
		# In a pair the captain stands on the left, leaving the waving arm on
		# the outside. Larger groups center the captain between the flanks.
		var left_count := 0 if members.size()==2 else ceili((members.size()-1)/2.0)
		var captain_index := members.find(captain)
		var marks: Array = MARKS[members.size()]
		var by_mark: Array = []
		by_mark.resize(marks.size())
		for i in members.size():
			await _slice_fit()
			if _fit_canceled(): return
			_place_member(i,members,captain_index,left_count,squad.operator,uniform,branch,by_mark)
		frame_center_x = -(marks.front().x+marks.back().x)*0.5
		half_width = (marks.back().x-marks.front().x)*0.5+0.39
		if members.size()>1:
			await _pose_together(by_mark)
			await _slice_fit()
			if _fit_canceled(): return
			preload("res://game/portrait_group_spacing.gd").settle(by_mark)
			if members.size()==3:
				await _slice_fit()
				if _fit_canceled(): return
				preload("res://game/portrait_group_spacing.gd").clear_trio_gestures(by_mark,_camera_slope())
		_measure_frame()
	_frame()

func _place_member(i: int,members: Array,captain: int,center: int,operator: String,uniform: Dictionary,branch,row: Array) -> void:
	var id: String = members[i]
	var flank := i-int(i>captain)
	var index := center if i==captain else (flank if flank<center else flank+1)
	var mark: Vector2 = MARKS[members.size()][index]
	var role := "Operator" if id==operator else ("Captain" if i==captain else "Member")
	_add(branch.agents[id],i,Vector2(-mark.x,mark.y),role,uniform,false,i==captain)
	row[index] = actors.back()


func _add(agent: Dictionary,member: int,place: Vector2,role: String,uniform: Dictionary,casual: bool,is_captain := false) -> void:
	var profile: Dictionary = agent.profile
	var look := Appearance.from_profile(profile.get("appearance",{}))
	look = Appearance.with_uniform(look,{} if casual else uniform,agent.get("id",""),is_captain,not casual and role=="Operator")
	var vibe: String = profile.get("vibe","Cool")
	if vibe not in Pose.TABLET: vibe = "Cool"
	var actor := {"id":member,"branch_id":agent.get("id",""),"member":member,"team":0,"pos":Vector2.ZERO,"appearance":look}
	var model := Wardrobe.new().create(figures,actor,true)
	model.root.position = Vector3(place.x,0,place.y)
	if casual:
		await _expose_materials()
		if _fit_canceled(): return
		Casual.dress(model,vibe,look.body)
		await _expose_materials()
		if _fit_canceled(): return
	Pose.dress_pose(model,vibe,role)
	var source := Pose.POSES.get_animation(vibe+"_"+role)
	model.portrait_shoulders = [source.track_get_key_value(18,0),source.track_get_key_value(19,0)]
	var expression: Vector2 = EXPRESSION[vibe]
	var face: MeshInstance3D = model.head.expression
	if vibe=="Shy":
		face.set_blend_shape_value(face.find_blend_shape_by_name("Mouth"),0.)
	if look.face==5:
		_light_ren_portrait(model)
	face.set_blend_shape_value(face.find_blend_shape_by_name("Smile"),expression.x)
	face.set_blend_shape_value(face.find_blend_shape_by_name("Laugh"),expression.y*(.68 if role=="Operator" else 1.0))
	actors.append({"id":agent.get("id",""),"role":role,"vibe":vibe,"model":model})

func _light_ren_portrait(model: Dictionary) -> void:
	for part: MeshInstance3D in model.head.find_children("*","MeshInstance3D",true,false):
		for i in part.mesh.get_surface_count():
			var mat := part.get_active_material(i) as ShaderMaterial
			if mat and mat.get_shader_parameter("skin"):
				mat.set_shader_parameter("studio_skin",true)
	# The face and jacket use separate skin paintings. Match the exposed neck
	# to the soft facial fill, retaining the color of the selected complexion.
	var jacket: MeshInstance3D = model.get("dressed_jacket",model.uniform)
	for i in jacket.mesh.get_surface_count():
		var mat := jacket.get_surface_override_material(i) as ShaderMaterial
		if mat and mat.get_shader_parameter("piece")==0:
			var tint: Color = mat.get_shader_parameter("complexion")
			mat.set_shader_parameter("complexion",tint*Color(.82,.80,.80))

func _pose_together(row: Array) -> void:
	if row.size()==5 and row[2].role!="Operator":
		for entry: Dictionary in row: entry.model.root.position.x *= 1.24
	if row.size()==3 and row[0].role=="Operator":
		# Place the two field agents within reach of their standing shoulder
		# gesture. The Operator takes the outside mark with the tablet.
		row[1].model.root.position.z = -.04
		row[2].model.root.position = Vector3(-.36,0,.10)
	if row.size()<5: _place_operator_with_group(row)
	var seen := {}
	for i in row.size():
		var model: Dictionary = row[i].model
		var vibe: String = row[i].vibe
		if vibe=="Laid-back" and row[i].role=="Captain":
			# The solo elbow at the nape crosses a friend's cheek in a tight
			# group. Rest that hand inside the open collar for the group shot.
			Pose._gesture(model,1,Vector3(.063,1.25,-.14),Vector3(-.30,.79,.18),
				Vector3.BACK,Vector3(.36,-.97,-.08))
		if row[i].role=="Member" and seen.has(vibe):
			# Same-vibe friends need only one speaker. Let the next respond
			# with a listening posture drawn from the quiet RelaxIdle take.
			var side: int = int(i>=row.size()/2.0)
			_rest_arm(model,side)
			if int(seen[vibe])%2==1: _rest_arm(model,1-side)
		seen[vibe] = int(seen.get(vibe,0))+1
		var offset: float = model.root.position.x-frame_center_x
		var inward := signf(offset)
		var rear: bool = model.root.position.z>0.13
		model.root.rotation.y = inward*deg_to_rad(23.0 if rear else 13.0)
		if row[i].role=="Operator":
			model.root.rotation.y = inward*.085
		# Bend about the waist, not the soles. The outside friends lean toward
		# their neighbor while leaving their weight on the photographed stance.
		var roll := inward*deg_to_rad(4.2 if rear else 2.3)
		var waist := Vector3(0,.96,0)
		var lean := Basis(Vector3.BACK,roll)
		model.chest.position = waist+lean*(model.chest.position-waist)
		model.chest.basis = lean*model.chest.basis
		# Keep a front-row agent's face toward the lens. Rear-row friends
		# keep more of their inward glance.
		model.head.rotate_object_local(Vector3.UP,-model.root.rotation.y*(.35 if rear else .72))
		if vibe=="Shy" and row[i].role=="Member":
			# Keep the inward glance, then lift the eyes under the fringe to the group lens.
			var glance: Vector3 = model.head.global_rotation
			glance.x = minf(atan(_camera_slope()),deg_to_rad(6.0))
			glance.y = clampf(glance.y,-.23,.23)
			model.head.global_basis = Basis.from_euler(glance)*Basis.from_scale(model.head.global_basis.get_scale())
		model.kit.animate(model)
	var linked_arms := {}
	if row.size()==3 and row[0].role=="Operator":
		await _link_neighbors(row[1],row[2],linked_arms)
	if row.size()>=4:
		await _link_neighbors(row[0],row[1],linked_arms)
	await _slice_fit()
	if _fit_canceled(): return
	# Check the final positions, including the raised sleeve of a taller
	# friend. A reach may hide a face even when its palm lands on the jacket.
	for entry: Dictionary in row:
		if entry.role=="Operator": continue
		for side in 2:
			if _covers_face(entry.model,side,row,linked_arms.get(entry.id,-1)==side):
				_rest_arm(entry.model,side)
				entry.model.kit.animate(entry.model)
	for i in range(1,row.size()):
		await _slice_fit()
		if _fit_canceled(): return
		_clear_neighboring_glove(row[i-1],row[i])
		_clear_neighboring_glove(row[i],row[i-1])
	if row.size()==5:
		for i in [0,4]:
			var friend: Dictionary = row[i]
			var neighbor: Dictionary = row[1 if i==0 else 3]
			if friend.role!="Member" or friend.model.has("portrait_support") or neighbor.model.get("portrait_support","")==friend.id: continue
			if friend.vibe in ["Shy","Elegant"] and (neighbor.role=="Operator" or seen.size()==1):
				# A quiet flank member facing a tablet or another speaker
				# settles both hands on their own jacket, visible in profile.
				for side in 2:
					friend.model.arms[side].position = friend.model.portrait_shoulders[side]
					Pose._pocket(friend.model,side)
				friend.model.kit.animate(friend.model)
	for entry: Dictionary in row:
		var model: Dictionary = entry.model
		if model.has("supported_ponytail"):
			preload("res://game/portrait_hair_contact.gd").drape_low_ponytail(model.supported_ponytail.receiver)
			model.erase("supported_ponytail")
	# The five-person shoulder rest was fitted on these standing marks. Moving
	# the Operator first changes the receiver's turn and shoulder silhouette.
	# Move the two linked friends together once their pose is set.
	if row.size()==5: _place_operator_with_group(row)

func _place_operator_with_group(row: Array) -> void:
	# Keep the captain's mark. Narrow only the spaces either side of the
	# tablet; a linked pair farther along that flank moves together.
	var captain := 0 if row.size()==2 else floori(row.size()*.5)
	for step: int in [-1,1]:
		var offset := Vector3.ZERO
		var end := -1 if step<0 else row.size()
		for i in range(captain+step,end,step):
			var inner: Dictionary = row[i-step]
			var outer: Dictionary = row[i]
			var model: Dictionary = outer.model
			model.root.position += offset
			if inner.role!="Operator" and outer.role!="Operator": continue
			var delta: Vector3 = model.root.position-inner.model.root.position
			var target := Vector3(signf(delta.x)*minf(absf(delta.x),.395),0,
				0. if outer.role=="Operator" else .18)
			model.root.position += target-delta
			offset += target-delta

func _rest_arm(model: Dictionary,side: int) -> void:
	if model.get("support_side",-1)==side:
		model.erase("portrait_support")
		model.erase("support_side")
	if model.has("supported_ponytail") and model.supported_ponytail.side==side:
		model.erase("supported_ponytail")
	var still := Pose.POSES.get_animation("Cool_Member")
	model.arms[side].position = model.portrait_shoulders[side]
	var limbs := [model.arms,model.elbows,model.wrists]
	for i in limbs.size():
		limbs[i][side].quaternion = still.track_get_key_value(3+side+2*i,0)
	model.gloves[side].set_blend_shape_value(0,.10)

func _covers_face(model: Dictionary,side: int,row: Array,check_own: bool) -> bool:
	var sleeve: Array[Vector3] = [model.arms[side].global_position,model.elbows[side].global_position,
		model.wrists[side].global_position,model.wrists[side].to_global(Vector3(0,-.08,0))]
	for entry: Dictionary in row:
		if entry.model.root==model.root and not check_own: continue
		for height: float in [.052,.117]:
			var landmark: Vector3 = entry.model.head.to_global(Vector3(0,height,-.065))
			if _sleeve_crosses(sleeve,landmark): return true
	return false

func _sleeve_crosses(sleeve: Array[Vector3],landmark: Vector3) -> bool:
	var slope := _camera_slope()
	var facial_point := Vector2(landmark.x,landmark.y+landmark.z*slope)
	for i in range(1,sleeve.size()):
		var from := sleeve[i-1]
		var to := sleeve[i]
		if minf(from.z,to.z)>landmark.z+.115: continue
		var a := Vector2(from.x,from.y+from.z*slope)
		var b := Vector2(to.x,to.y+to.z*slope)
		var along := clampf((facial_point-a).dot(b-a)/maxf(a.distance_squared_to(b),.000001),0,1)
		if a.lerp(b,along).distance_to(facial_point)<.147 and lerpf(from.z,to.z,along)<=landmark.z+.115:
			return true
	return false

func _link_neighbors(a: Dictionary,b: Dictionary,linked_arms: Dictionary) -> void:
	var giver: Dictionary = a if a.model.root.position.z>b.model.root.position.z else b
	if giver.role=="Operator": giver = b if giver==a else a
	var partner: Dictionary = b.model if giver==a else a.model
	var m: Dictionary = giver.model
	var side := int(m.chest.to_local(partner.head.global_position).x>0)
	if a.role=="Operator" or b.role=="Operator": return
	var starts := [_standing_pose(m),_standing_pose(partner)]
	var toward := signf(partner.root.position.x-m.root.position.x)
	var foot_mark: Vector3 = m.root.position
	var chest_before: Array[Transform3D] = [m.chest.transform,partner.chest.transform]
	var head_before: Array[Basis] = [m.head.basis,partner.head.basis]
	var gap_before := _buddy_face_gap(m,partner,toward)
	var near_side := int(partner.chest.to_local(m.head.global_position).x>0)
	var receiver: Dictionary = b if giver==a else a
	if receiver.role!="Operator":
		m.root.position.x += toward*.035
		m.root.position.z = move_toward(m.root.position.z,partner.root.position.z,.101)
		# Drop the near elbow to leave room between their bodies.
		var far_anchor: Vector3 = partner.portrait_shoulders[1-near_side]
		if partner.arms[1-near_side].position.distance_to(far_anchor)>.02:
			for i in 2: partner.arms[i].position = partner.portrait_shoulders[i]
			Pose._fit_gesture(partner,receiver.vibe,receiver.role=="Captain")
		_rest_arm(partner,near_side)
		if receiver.vibe=="Sporty": _rest_arm(partner,1-near_side)
	_turn_to_friend(m,-toward*.135)
	if receiver.role!="Operator": _turn_to_friend(partner,toward*.125)
	var gap_after := _buddy_face_gap(m,partner,toward)
	if gap_after<.245 and gap_after<gap_before:
		# Retain the original floor spacing when two independently authored
		# head tilts would put one face behind the other's hair.
		var amount := clampf((gap_before-.245)/(gap_before-gap_after),0,1)
		m.root.position = foot_mark.lerp(m.root.position,amount)
		for i in 2:
			var person: Dictionary = [m,partner][i]
			person.chest.transform = chest_before[i].interpolate_with(person.chest.transform,amount)
			person.head.basis = head_before[i].slerp(person.head.basis,amount)
	m.kit.animate(m)
	partner.kit.animate(partner)
	var far_side := 1-near_side
	if _fits_shoulder_rest(giver,receiver,side,far_side):
		_shoulder_rest(m,side,partner,far_side)
		linked_arms[giver.id] = side
		m.portrait_support = receiver.id
		m.support_side = side
		m.supported_ponytail = {"side":side,"receiver":partner}
		return
	var outward := 1.0 if far_side==1 else -1.0
	var center: Vector3 = partner.arms[far_side].position+Vector3(outward*.025,-.078,-.010)
	var normal: Vector3 = (partner.chest.global_basis*Vector3(outward*.68,.28,-.72)).normalized()
	var spot: Vector3 = partner.chest.to_global(center)
	var surface: Variant = partner.kit.cut_contact(partner.uniform,spot+normal*.16,spot-normal*.13)

	var placed := false
	if surface!=null:
		placed = await _fit_standing_reach(m,side,partner,surface,normal,outward)
		await _slice_fit()
		if _fit_canceled(): return
	if placed:
		linked_arms[giver.id] = side
		m.portrait_support = receiver.id
		m.support_side = side
	else:
		# A failed reach must not leave someone holding an absent forearm.
		# Both people keep their original, complete gestures on their marks.
		_restore_standing_pose(m,starts[0])
		_restore_standing_pose(partner,starts[1])
	m.kit.animate(m)

func _standing_pose(m: Dictionary) -> Dictionary:
	var transforms := {}
	for joint: Node3D in [m.root,m.chest,m.head]+m.arms+m.elbows+m.wrists:
		transforms[joint] = joint.transform
	return {"transforms":transforms,"curl":[m.gloves[0].get_blend_shape_value(0),m.gloves[1].get_blend_shape_value(0)]}

func _restore_standing_pose(m: Dictionary,pose: Dictionary) -> void:
	for joint: Node3D in pose.transforms: joint.transform = pose.transforms[joint]
	for side in 2: m.gloves[side].set_blend_shape_value(0,pose.curl[side])
	m.kit.animate(m)

func _fit_standing_reach(m: Dictionary,side: int,partner: Dictionary,spot: Vector3,normal: Vector3,outward: float) -> bool:
	var spacing := preload("res://game/portrait_group_spacing.gd")
	var receiver := spacing.jacket(partner)
	var home: Vector3 = m.root.position
	var far_arm: Node3D = partner.arms[int(outward>0)]
	# Try the front cuff line, then the top and back of the far sleeve.
	var targets := [{"spot":spot,"normal":normal}]
	for local_point: Vector3 in [Vector3(outward*.030,-.018,.055),Vector3(outward*.048,.037,.042)]:
		var cap_normal: Vector3 = (partner.chest.global_basis*Vector3(outward*.60,.72,.44)).normalized()
		var cap: Vector3 = partner.chest.to_global(far_arm.position+local_point)
		var hit: Variant = partner.kit.cut_contact(partner.uniform,cap+cap_normal*.18,cap-cap_normal*.18)
		if hit!=null: targets.append({"spot":hit,"normal":cap_normal})
	for target: Dictionary in targets:
		for mark: Vector2 in [Vector2(0,.12),Vector2(0,.18),Vector2(.04,.18),Vector2(.08,.18),Vector2(.04,.21),Vector2(0,.06),Vector2.ZERO]:
			await _slice_fit()
			if _fit_canceled(): return false
			m.root.position = home+Vector3(outward*mark.x,0,mark.y)
			var face_clearance := .245 if actors.size()>=4 else .205
			if absf(m.head.global_position.x-partner.head.global_position.x)<face_clearance:
				continue
			if not _rest_on_sleeve(m,side,partner,target.spot,target.normal,outward): continue
			if await _wrap_far_shoulder(m,side,partner,receiver): return true
	m.root.position = home
	return false

func _wrap_far_shoulder(m: Dictionary,side: int,partner: Dictionary,receiver: Dictionary) -> bool:
	var spacing := preload("res://game/portrait_group_spacing.gd")
	var shoulder: Node3D = m.arms[side]
	var elbow: Node3D = m.elbows[side]
	var wrist: Node3D = m.wrists[side]
	var upper := shoulder.global_basis
	var fore := elbow.global_basis
	var hand := wrist.global_transform
	var axis := shoulder.global_position.direction_to(hand.origin)
	var glove: MeshInstance3D = m.gloves[side]
	for degrees: float in [0.,-20.,70.,20.,-45.,45.,-70.,85.,56.]:
		await _slice_fit()
		if _fit_canceled(): return false
		var swing := Basis(axis,deg_to_rad(degrees))
		shoulder.global_basis = swing*upper
		elbow.global_basis = swing*fore
		wrist.global_transform = hand
		m.kit.animate(m)
		if spacing.intersects(spacing.jacket(m),receiver): continue
		var forearm := elbow.global_position.direction_to(hand.origin)
		for flex: float in [0.,16.,-16.,8.,24.,-8.,-24.,32.]:
			wrist.global_basis = hand.basis.rotated(hand.basis.x.normalized(),deg_to_rad(flex))
			if forearm.angle_to(-wrist.global_basis.y)>deg_to_rad(45.): continue
			if _rests_on_visible_sleeve(glove,receiver.shell) and not _glove_crosses_jacket(glove,partner):
				m.kit.animate(m)
				return true
	return false

func _rests_on_visible_sleeve(glove: MeshInstance3D,shell: TriangleMesh) -> bool:
	var direction := Vector3(0,_camera_slope(),-1).normalized()
	for i in glove.mesh.get_surface_count():
		for vertex: Vector3 in _glove_points(glove,i):
			var hit := shell.intersect_segment(vertex+direction*.12,vertex-direction*.12)
			if not hit.is_empty() and vertex.distance_to(hit.position)<.0065: return true
	return false

func _fits_shoulder_rest(giver: Dictionary,receiver: Dictionary,side: int,far_side: int) -> bool:
	# The passive drape also depends on the hair cards and the wearer's scalp fit.
	# Cuts 0 and 3 share the jacket geometry used for this five-person flank.
	var donor: Dictionary = giver.model.appearance
	var partner: Dictionary = receiver.model.appearance
	return (actors.size()==5 and side==0 and far_side==0
		and giver.role=="Member" and receiver.role=="Member"
		and giver.vibe=="Shy" and receiver.vibe=="Sporty"
		and donor.body==1 and donor.face==5 and donor.hair==5
		and partner.body==2 and partner.face==0 and partner.hair==8
		and giver.model.kit.cut in [0,3] and receiver.model.kit.cut in [0,3])

func _shoulder_rest(m: Dictionary,side: int,partner: Dictionary,far_side: int) -> void:
	var flank := -1.0 if side==0 else 1.0
	var far := -1.0 if far_side==0 else 1.0
	# Turn toward the same camera and fit the pair in the receiver's shoulder plane.
	var gaze: Basis = partner.head.global_basis
	partner.root.rotate_y(far*.46)
	partner.head.global_basis = gaze
	partner.kit.animate(partner)
	var across: Vector3 = partner.arms[1-far_side].global_position.direction_to(partner.arms[far_side].global_position).slide(Vector3.UP).normalized()
	var back := across.cross(Vector3.UP)*far
	var upper_axis := (across+back*.31+Vector3.UP*.35).normalized()
	var fore_axis := (across*.65-back-Vector3.UP*.14).normalized()
	m.arms[1-side].position = m.portrait_shoulders[1-side]
	_reaching_arm(m,side)
	var shoulder: Node3D = m.arms[side]
	var elbow: Node3D = m.elbows[side]
	var wrist: Node3D = m.wrists[side]
	var upper_before := shoulder.global_position.direction_to(elbow.global_position)
	var fore_before := elbow.global_position.direction_to(wrist.global_position)
	var upper := Basis(Quaternion(upper_before,upper_axis))*shoulder.global_basis.orthonormalized()
	var fore := Basis(Quaternion(fore_before,fore_axis))*elbow.global_basis.orthonormalized()
	shoulder.global_basis = upper*Basis.from_scale(shoulder.global_basis.get_scale())
	elbow.global_basis = fore*Basis.from_scale(elbow.global_basis.get_scale())
	var fingers := (across*.1462-back*.7475-Vector3.UP*.6480).normalized()
	var palm := (back-across*.18-Vector3.UP*.50).slide(fingers).normalized()*-flank
	wrist.global_basis = Basis(palm,-fingers,palm.cross(-fingers))*Basis.from_scale(wrist.global_basis.get_scale())
	m.gloves[side].set_blend_shape_value(0,.62)
	var cap: Vector3 = partner.arms[far_side].global_position+across*.08333+Vector3.UP*.098+back*.02595
	var offset := cap-wrist.global_position
	shoulder.global_position += Vector3.UP*offset.y
	m.root.global_position += offset.slide(Vector3.UP)
	# Move the hips and free arm clear of each other while the sleeve stays supported.
	var supported := shoulder.global_transform
	gaze = m.head.global_basis
	var hips: Vector3 = m.root.to_global(Vector3(0,.78,0))
	var lean := Basis(Vector3.RIGHT,deg_to_rad(-24.0))*Basis(Vector3.BACK,deg_to_rad(-flank*5.0))
	m.chest.global_position = hips+lean*(m.chest.global_position-hips)
	m.chest.global_basis = lean*m.chest.global_basis
	m.root.rotate_y(deg_to_rad(flank*27.0))
	m.root.global_position += (supported.origin-shoulder.global_position).slide(Vector3.UP)
	# Give the two underarm seams clearance while the draped sleeve stays planted.
	m.root.global_position += partner.root.global_position.direction_to(m.root.global_position).slide(Vector3.UP).normalized()*.0003
	shoulder.global_transform = supported
	m.head.global_basis = gaze
	var free_arm: Node3D = partner.arms[1-far_side]
	free_arm.global_basis = Basis(Vector3.RIGHT,deg_to_rad(10.0))*free_arm.global_basis
	wrist.global_basis = Basis.from_euler(Vector3(-5,6,5)*PI/180.0)*wrist.global_basis
	_rest_hand_on_hip(partner,far_side)
	m.kit.animate(m)
	partner.kit.animate(partner)

func _rest_hand_on_hip(model: Dictionary,side: int) -> void:
	var arm: Node3D = model.arms[side]
	var elbow: Node3D = model.elbows[side]
	var wrist: Node3D = model.wrists[side]
	arm.global_basis = Basis.from_euler(Vector3(-45,-18,-42)*PI/180.0)*arm.global_basis
	var aim: Vector3 = model.chest.to_global(Vector3(.10,.86,-.52))
	var forearm := elbow.global_position.direction_to(wrist.global_position)
	elbow.global_basis = Basis(Quaternion(forearm,elbow.global_position.direction_to(aim)))*elbow.global_basis
	# Let the side of the glove rest on the jacket and curl the fingers around its front.
	var chest: Basis = model.chest.global_basis
	var fingers := (chest*Vector3(.8,-.5,-.15)).normalized()
	var inward := Vector3.RIGHT.rotated(Vector3.UP,deg_to_rad(75.0))
	var palm := (chest*inward).slide(fingers).normalized()
	wrist.global_basis = Basis(palm,-fingers,palm.cross(-fingers))*Basis.from_scale(wrist.global_basis.get_scale())
	model.gloves[side].set_blend_shape_value(0,.35)

func _buddy_face_gap(m: Dictionary,partner: Dictionary,toward: float) -> float:
	var eyes := Vector3(0,.115,-.065)
	return toward*(partner.head.to_global(eyes).x-m.head.to_global(eyes).x)

func _turn_to_friend(m: Dictionary,roll: float) -> void:
	var bend := Basis(Vector3.BACK,roll)
	var waist := Vector3(0,.96,0)
	m.chest.position = waist+bend*(m.chest.position-waist)
	m.chest.basis = bend*m.chest.basis
	m.head.rotate_object_local(Vector3.BACK,roll*.85)

func _rest_on_sleeve(m: Dictionary,side: int,partner: Dictionary,spot: Vector3,normal: Vector3,outward: float) -> bool:
	var flank := 1.0 if side==1 else -1.0
	var chest_inverse: Basis = m.chest.global_basis.inverse()
	var fingers: Vector3 = partner.chest.global_basis*Vector3(outward*.54,-.87,-.21)
	fingers = (chest_inverse*fingers.slide(normal)).normalized()
	var inside := (chest_inverse*-normal).normalized()
	var elbow_hint := Vector3(flank*.15,.85,.57)
	var glove: MeshInstance3D = m.gloves[side]
	glove.set_blend_shape_value(0,.20)
	_reaching_arm(m,side)
	var palm: Vector3 = m.chest.to_local(spot+normal*.016)
	Pose._gesture(m,side,palm,fingers,inside,elbow_hint)
	var forearm: Vector3 = chest_inverse*m.elbows[side].global_position.direction_to(m.wrists[side].global_position)
	fingers = forearm.slide(inside).normalized().lerp(fingers,.30).normalized()
	if forearm.angle_to(fingers)>deg_to_rad(40.0):
		fingers = forearm.slerp(fingers,deg_to_rad(40.0)/forearm.angle_to(fingers))
	Pose._gesture(m,side,palm,fingers,inside,elbow_hint)
	var shell := _jacket_patch(partner,AABB(spot-Vector3.ONE*.18,Vector3.ONE*.36))
	if shell==null: return false
	var gap := _glove_to_sleeve(glove,shell,normal)
	if not is_finite(gap) or absf(gap)>.09: return false
	var wrist: Node3D = m.wrists[side]
	var shift := chest_inverse*(normal*(.0015-gap))
	var target: Vector3 = m.chest.to_local(wrist.global_position)+shift
	var arm_length: float = m.elbows[side].position.length()+wrist.position.length()
	if target.distance_to(m.arms[side].position)>arm_length-.004: return false
	var orientation: Basis = (chest_inverse*wrist.global_basis).orthonormalized()
	Pose._solve_arm(m,side,target,orientation,elbow_hint)
	return true

func _reaching_arm(m: Dictionary,side: int) -> void:
	var reach := Pose.POSES.get_animation("Fun_Member")
	var mirror := Basis.from_scale(Vector3(-1,1,1))
	m.arms[side].position = m.portrait_shoulders[side]
	for joint in 3:
		var arm: Node3D = [m.arms[side],m.elbows[side],m.wrists[side]][joint]
		var basis := Basis(reach.track_get_key_value(4+2*joint,0))
		arm.basis = basis if side==1 else mirror*basis*mirror

func _jacket_patch(partner: Dictionary,region: AABB) -> TriangleMesh:
	var kit = partner.kit
	if not kit.posed_surfaces.has("Jersey"):
		kit._skin_surface(partner.uniform,"Jersey")
	var jacket: Dictionary = kit.posed_surfaces.Jersey
	var local_region: AABB = kit.rig.global_transform.affine_inverse()*region
	if not jacket.bounds.intersects(local_region): return null
	var points: PackedVector3Array = jacket.points
	var indices: PackedInt32Array = kit.fitted_surfaces.Jersey.indices
	var triangles := PackedVector3Array()
	for i in range(0,indices.size(),3):
		var a := points[indices[i]]
		var b := points[indices[i+1]]
		var c := points[indices[i+2]]
		if local_region.intersects(AABB(a,Vector3.ZERO).expand(b).expand(c)):
			triangles.append(a)
			triangles.append(b)
			triangles.append(c)
	var shell := TriangleMesh.new()
	return shell if not triangles.is_empty() and shell.create_from_faces(kit.rig.global_transform*triangles) else null

func _glove_points(glove: MeshInstance3D,i: int) -> PackedVector3Array:
	return glove.global_transform*preload("res://game/field_kit.gd").fitted_points(glove,i)

func _glove_to_sleeve(glove: MeshInstance3D,shell: TriangleMesh,normal: Vector3) -> float:
	var nearest := INF
	for i in glove.mesh.get_surface_count():
		for v: Vector3 in _glove_points(glove,i):
			var hit := shell.intersect_segment(v+normal*.14,v-normal*.14)
			if not hit.is_empty(): nearest = minf(nearest,normal.dot(v-hit.position))
	return nearest

func _clear_neighboring_glove(giver: Dictionary,neighbor: Dictionary) -> void:
	if giver.role=="Operator": return
	var m: Dictionary = giver.model
	var partner: Dictionary = neighbor.model
	var side := int(m.chest.to_local(partner.head.global_position).x>0)
	var glove: MeshInstance3D = m.gloves[side]
	if not _glove_crosses_jacket(glove,partner): return
	# Which hand clears a neighboring waist depends on the lean, build and
	# sleeve of both people. Check the final hang before moving it to the pocket.
	_rest_arm(m,side)
	if _glove_crosses_jacket(glove,partner):
		Pose._pocket(m,side)
		if _glove_crosses_jacket(glove,partner):
			var flank := 1.0 if side==1 else -1.0
			Pose._gesture(m,side,Vector3(flank*.052,1.10,-.162),Vector3(-flank*.75,-.62,0),
				Vector3.BACK,Vector3(flank*.38,-.91,.16))
	m.kit.animate(m)

func _glove_crosses_jacket(glove: MeshInstance3D,partner: Dictionary) -> bool:
	for surface in glove.mesh.get_surface_count():
		var hand := _glove_points(glove,surface)
		var bounds := AABB(hand[0],Vector3.ZERO)
		for v in hand: bounds = bounds.expand(v)
		var shell := _jacket_patch(partner,bounds.grow(.001))
		if shell==null: continue
		var indices: PackedInt32Array = glove.mesh.surface_get_arrays(surface)[Mesh.ARRAY_INDEX]
		for i in range(0,indices.size(),3):
			for j in 3:
				var a := indices[i+j]
				var b := indices[i+(j+1)%3]
				if not shell.intersect_segment(hand[a],hand[b]).is_empty(): return true
	return false

func _measure_frame() -> void:
	var slope := _camera_slope()
	var large_group := actors.size()>=4
	var top := 1.74
	var bottom := 0.0
	for person: Dictionary in actors:
		var model: Dictionary = person.model
		for part: MeshInstance3D in model.head.find_children("*","MeshInstance3D",true,false):
			var box: AABB = part.global_transform*part.get_aabb()
			top = maxf(top,box.end.y+box.end.z*slope)
		for hand: Node3D in model.wrists:
			var depth := hand.global_position.z*slope if large_group else 0.0
			top = maxf(top,hand.global_position.y+depth+.09)
		if not large_group: continue
		for limb: Dictionary in model.kit.limbs:
			var trainer: MeshInstance3D = limb.trainer
			var box: AABB = trainer.global_transform*trainer.get_aabb()
			bottom = minf(bottom,box.position.y+box.position.z*slope)
	headroom = (top-bottom+.16)/sqrt(1.0+slope*slope) if large_group else top+.20
	frame_center_y = (top+bottom)*.5

func _camera_slope() -> float:
	return STANDING_CAMERA_SLOPE

func _frame() -> void:
	if not camera.is_inside_tree(): return
	var aspect := maxf(.25,size.x/maxf(1,size.y))
	camera.size = maxf(headroom,half_width*2.12/aspect)
	var center := Vector3(frame_center_x,frame_center_y,0)
	camera.look_at_from_position(center+Vector3(0,_camera_slope(),-1)*5.0,center)
	# A studio portrait is a held exposure; rerender only after a selection or resize.
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE

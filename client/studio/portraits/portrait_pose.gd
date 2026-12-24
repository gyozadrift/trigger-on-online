# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const POSES: AnimationLibrary = preload("res://game/art/portrait_poses.res")
# Tablet centre at chest height, forward reach, roll and pitch. Each angle is
# measured in the performer's chest frame so props follow the fitted torso.
const TABLET := {
	"Cool":[0.016,1.15,-0.240,-5.0,-34.0],"Fun":[-0.030,1.18,-0.247,8.0,-28.0],
	"Cute":[-0.018,1.185,-0.245,12.0,-24.0],"Edgy":[0.031,1.14,-0.247,-12.0,-32.0],
	"Sporty":[-0.018,1.16,-0.265,6.0,-38.0],"Shy":[0.017,1.18,-0.252,-11.0,-23.0],
	"Elegant":[0.009,1.17,-0.239,-3.0,-33.0],"Laid-back":[-0.028,1.12,-0.242,11.0,-38.0],
	"Studious":[0.008,1.18,-0.246,4.0,-40.0],"Bold":[0.021,1.18,-0.257,-7.0,-29.0],
}
const JOINT_LAYOUT := ["arms","elbows","wrists","legs","knees","feet"]
const PALM := Vector3(0.012,-0.059,-0.008)
# The left glove in tablet space, fitted to its actual pinching surface.
# The thumb bears on the glass. The index and middle fingers support the back.
const TABLET_HAND := Basis(Vector3(.91181,.04520,.40812),
	Vector3(-.40705,-.03125,.91287),Vector3(.05402,-.99849,-.01010))
const TABLET_WIDTH := .287

static func dress_pose(m: Dictionary,vibe: String,role: String) -> void:
	m.waist_pose = vibe+"-"+role
	var pose := POSES.get_animation(vibe+"_"+role)
	var joints: Array = [m.body,m.chest,m.head]
	for group: String in JOINT_LAYOUT: joints.append_array(m[group])
	var height: Vector3 = m.body.scale
	for i in joints.size():
		joints[i].quaternion = pose.track_get_key_value(i,0)
	for i in 5:
		joints[i].position = pose.track_get_key_value(15+i,0)
	m.body.scale = height
	m.body.position *= height
	for i in 2:
		m.motion.feet[i].toe_roll = pose.track_get_key_value(20+i,0)
		m.gloves[i].set_blend_shape_value(0,0.13)
	_direct_body(m,vibe,role)
	if role=="Operator":
		_balance_operator(m,vibe)
		var placement: Array = TABLET[vibe]
		var pad := _tablet()
		m.chest.add_child(pad)
		pad.position = Vector3(placement[0],placement[1],placement[2])
		pad.rotation = Vector3(deg_to_rad(placement[4]),0,deg_to_rad(placement[3]))
		m.tablet = pad
		for side in 2: _support_edge(m,side,pad.transform)
		# A reader drops their chin toward the screen. A teammate listening
		# to the room can keep looking up without counter-rotating the neck.
		var facing: Basis = m.body.basis.orthonormalized()*m.chest.basis*m.head.basis
		var gaze := facing.get_euler()
		var screen: Vector3 = m.root.global_basis.inverse()*m.head.global_position.direction_to(pad.global_position)
		var reading: float = {"Shy":.51,"Studious":.58,"Elegant":.42,"Cute":.28,"Sporty":.30}.get(vibe,.15)
		gaze.x = lerpf(clampf(gaze.x,-.06,.07),asin(clampf(screen.y,-1.,1.)),reading)
		# Keep the eyes visible above the men's collar, even in a deep read.
		var reading_incline := deg_to_rad(-18.)
		if m.appearance.body<3 and gaze.x<reading_incline:
			gaze.x = lerpf(reading_incline,gaze.x,.28)
		gaze.y = lerp_angle(clampf(gaze.y,-.35,.35),atan2(-screen.x,-screen.z),reading)
		m.head.basis = (m.body.basis.orthonormalized()*m.chest.basis).inverse()*Basis.from_euler(gaze)
	else:
		var folded := (vibe=="Shy" or vibe=="Studious" or (vibe=="Edgy" and role=="Captain")
			or (vibe=="Elegant" and role=="Member"))
		if folded:
			# Both shoulder blades travel forward when the arms cross the jacket.
			# Keep the joints seated on the chest and preserve the face landmarks.
			var shoulder := Vector2(.016,.064) if vibe=="Edgy" else Vector2(.018,.0784)
			if vibe=="Shy": shoulder=Vector2(.026,.069) if role=="Captain" else Vector2(.049,.067)
			if vibe=="Studious": shoulder=Vector2(.030,.059) if role=="Captain" else Vector2(.021,.069)
			for side in 2:
				var forward := shoulder.y*.41 if vibe=="Studious" and role=="Captain" and side==1 else shoulder.y
				m.arms[side].position+=Vector3(-shoulder.x if side==0 else shoulder.x,0,-forward)
		_fit_gesture(m,vibe,role=="Captain")
		if vibe=="Edgy" and role=="Captain":
			_clear_opposite_sleeve(m,0,Vector3(0,.996,-.092))
			_clear_opposite_sleeve(m,1,Vector3(0,-.994,.105))
		elif vibe=="Elegant" and role=="Member":
			_clear_opposite_sleeve(m,0,Vector3(0,-.979,-.204))
			_clear_opposite_sleeve(m,1,Vector3(0,.726,-.687))
		elif vibe=="Sporty" and role=="Captain":
			_clear_opposite_sleeve(m,0,Vector3.FORWARD)
		elif vibe=="Studious":
			_clear_opposite_sleeve(m,0 if role=="Captain" else 1,Vector3.DOWN,.004 if role=="Captain" else 0.)
	m.kit.animate(m)

static func _balance_operator(m: Dictionary,vibe: String) -> void:
	# Retain the source's turn and weight-bearing leg. Rotate the ribs
	# about the pelvis to carry a tablet in front of the body.
	var hip: Vector3 = (m.legs[0].position+m.legs[1].position)*.5
	var shoulders: Vector3 = (m.arms[0].position+m.arms[1].position)*.5
	var body: Basis = m.body.basis.orthonormalized()
	var forward := -body.z.slide(Vector3.UP).normalized()
	var right := forward.cross(Vector3.UP)
	var ribs: Node3D = m.chest
	var trunk: Vector3 = body*(ribs.transform*shoulders-hip)
	var angle := atan2(trunk.dot(forward),trunk.y)
	var reading := vibe in ["Studious","Shy","Elegant"]
	var incline := deg_to_rad(4.5 if reading else 2.5)+angle*.13
	var correction := Basis(right,angle-incline)
	var shoulder_line: Vector3 = correction*body*ribs.basis*(m.arms[1].position-m.arms[0].position)
	var roll := atan2(shoulder_line.y,shoulder_line.dot(right))
	correction = Basis(forward,roll*.62)*correction
	var local := body.inverse()*correction*body
	ribs.position = hip+local*(ribs.position-hip)
	ribs.basis = local*ribs.basis

static func _clear_opposite_sleeve(m: Dictionary,side: int,outward: Vector3,trim: float=0.) -> void:
	m.kit.animate(m)
	var distance := preload("res://game/portrait_sleeve_fit.gd").contact_offset(m,side,outward)
	if distance<=.0005: return
	var wrist: Node3D = m.wrists[side]
	var target: Vector3 = m.chest.to_local(wrist.global_position)+outward*(distance+trim)
	var basis: Basis = (m.chest.global_basis.inverse()*wrist.global_basis).orthonormalized()
	var elbow: Vector3 = m.arms[side].position.direction_to(m.chest.to_local(m.elbows[side].global_position))
	_solve_arm(m,side,target,basis,elbow)

# Torso and face can turn in different directions in a candid photograph.
# Rotate about the lower ribs, preserving the performer's spine length and feet.
static func _direct_body(m: Dictionary,vibe: String,role: String) -> void:
	var direction: Vector3 = {
		"Cool":Vector3(0,-13,-3), "Fun":Vector3(-3,12,5), "Cute":Vector3(1,-5,-4),
		"Edgy":Vector3(-1,17,1), "Sporty":Vector3(2,-16,-1), "Shy":Vector3(3,12,4),
		"Elegant":Vector3(-2,-11,-1), "Laid-back":Vector3(-3,16,-3),
		"Studious":Vector3(1,-8,1), "Bold":Vector3(-3,8,2)
	}[vibe]
	direction *= .58 if role=="Operator" else (1.0 if role=="Captain" else -.64)
	var spine: Node3D = m.chest
	var rib := Vector3(0,1.04,0)
	var centre: Vector3 = spine.transform*rib
	spine.basis = Basis.from_euler(direction*PI/180.0)*spine.basis
	spine.position = centre-spine.basis*rib
	var torso: Basis = m.body.basis.orthonormalized()*spine.basis
	var gaze: Vector3 = (torso*m.head.basis).get_euler()
	gaze.y = clampf(gaze.y*.45,-.27,.27)
	gaze.z = clampf(gaze.z*.66,-.16,.16)
	gaze.x = clampf(gaze.x,-.14,.11)
	if vibe=="Shy": gaze += Vector3(-.08,.105,-.025)
	if vibe=="Fun": gaze.z += .08
	m.head.basis = torso.inverse()*Basis.from_euler(gaze)
	if m.head.expression:
		m.head.expression.set_blend_shape_value(1,.24 if vibe in ["Edgy","Studious","Cool"] else .0)
		m.head.expression.set_blend_shape_value(2,.36 if vibe=="Fun" else (.18 if vibe in ["Sporty","Bold"] else .04))

static func _fit_gesture(m: Dictionary,vibe: String,captain: bool) -> void:
	match vibe:
		"Cool":
			_hip(m,1)
			if not captain: _pocket(m,0)
		"Fun":
			var side := 1
			var contact := Vector3(.305,1.585,-.132) if captain else Vector3(.31,1.45,-.135)
			_gesture(m,side,contact,Vector3(.14,1,0),Vector3.FORWARD,Vector3(.96,-.63,-.20))
			m.gloves[side].set_blend_shape_value(0,.02)
			if captain: _hip(m,0)
		"Cute":
			if captain:
				# Keep the tips below the cheek and clear of the hair.
				var cheek: Vector3 = m.head.transform*Vector3(-.116,.063,-.017)
				_gesture(m,0,cheek,Vector3(.24,.79,.57),Vector3.RIGHT,Vector3(-.68,-1,-.34))
			else:
				_gesture(m,1,Vector3(.032,1.318,-.131),Vector3(-.55,.78,.16),Vector3.BACK,Vector3(.54,-.99,-.04))
		"Edgy":
			if captain: _fold_arms(m)
			else:
				_pocket(m,1)
				_gesture(m,0,Vector3(-.067,1.327,-.126),Vector3(.52,.79,.11),Vector3.BACK,Vector3(-.78,-.80,-.25))
		"Sporty":
			if captain:
				# Tighten the cuff of the opposite wrist before training.
				_gesture(m,1,Vector3(-.133,1.087,-.233),Vector3(-.89,-.35,-.12),Vector3.DOWN,Vector3(.80,-.74,-.52))
				var wrist: Vector3 = (m.arms[1].transform*m.elbows[1].transform*m.wrists[1].transform).origin
				_gesture(m,0,wrist+Vector3(-.006,.009,-.034),Vector3(.91,-.35,-.23),Vector3.BACK,Vector3(-.73,-.77,-.48))
				m.head.rotate_object_local(Vector3.RIGHT,-.055)
			else:
				_gesture(m,0,Vector3(-.159,1.293,-.153),Vector3(.23,.84,-.35),Vector3.BACK,Vector3(-.76,-.93,-.35))
				_hip(m,1)
		"Shy":
			if captain:
				# One hand cups the opposite cuff below the fastening of the coat.
				_gesture(m,0,Vector3(-.105,.994,-.276),Vector3(.26,-.96,-.05),Vector3.RIGHT,Vector3(-2.72,-2.73,-3.12))
				_gesture(m,1,Vector3(-.101,1.069,-.302),Vector3(-.86,-.35,.27),Vector3.BACK,Vector3(2.68,-2.75,-3.40))
			else:
				_gesture(m,0,Vector3(-.022,.995,-.233),Vector3(.85,-.46,.08),Vector3.BACK,Vector3(-3.14,-3.44,-2.57))
				_gesture(m,1,Vector3(.018,1.012,-.254),Vector3(-.84,-.52,.08),Vector3.BACK,Vector3(3.20,-3.44,-2.57))
		"Elegant":
			if captain: _clasp(m,1.035)
			else:
				_gesture(m,1,Vector3(-.083,1.159,-.185),Vector3(-.84,-.35,.12),Vector3.BACK,Vector3(4.18,-1.94,-2.30))
				_gesture(m,0,Vector3(.0554,1.082,-.205),Vector3(.92,-.21,.13),Vector3.BACK,Vector3(-4.10,-1.94,-2.57))
		"Laid-back":
			if captain:
				var nape: Vector3 = m.head.transform*Vector3(.103,.047,.066)
				_gesture(m,1,nape,Vector3(-.88,.11,.45),Vector3.DOWN,Vector3(1,.05,.18))
			_pocket(m,0)
			if not captain: _pocket(m,1)
		"Studious":
			if captain:
				var shallow_brow: bool = m.appearance.face in [1,3,4]
				var step_in := .041 if shallow_brow else .033
				var temple: Vector3 = m.head.transform*Vector3(.103-step_in*.7,.089,-.104+step_in*.7)
				_gesture(m,1,temple-Vector3(-.007,.026,.035),Vector3(-.32,.63,.71),Vector3.LEFT,Vector3(.38,-5.62,.316))
				var wrist: Node3D = m.wrists[1]
				wrist.global_basis=Basis(m.head.global_basis.x.normalized(),deg_to_rad(20. if shallow_brow else 15.))*wrist.global_basis
				_take_sleeve(m,0,Vector3(-4.40,-4.35,-3.12))
			else:
				var chin: Vector3 = m.head.transform*Vector3(-.023,-.006,-.104)+Vector3(-.012,.020,-.035)
				_gesture(m,0,chin,Vector3(.46,.83,.14),Vector3.BACK,Vector3(-1.58,-.99,-1.74))
				# Keep the loaded elbow below the hand. The fitted fingertips turn
				# back under the chin; the six face meshes have different jaw depths.
				var pitch: float = [35.,40.,25.,40.,40.,35.][m.appearance.face]
				var wrist: Node3D = m.wrists[0]
				wrist.global_basis = Basis(m.head.global_basis.x.normalized(),deg_to_rad(pitch))*wrist.global_basis
				_take_sleeve(m,1,Vector3(1.50,-.98,-2.11))
		"Bold":
			_hip(m,1)
			if captain: _hip(m,0)

static func _hip(m: Dictionary,side: int) -> void:
	_hand_at_waist(m,side,false)

static func _pocket(m: Dictionary,side: int) -> void:
	_hand_at_waist(m,side,true)

static func _hand_at_waist(m: Dictionary,side: int,pocket: bool) -> void:
	var s := -1.0 if side==0 else 1.0
	var fit: Dictionary = preload("res://game/portrait_waist.gd").fit(m,side,pocket)
	var hand: Transform3D = fit.hand
	var hint := Vector3(s*.45,-.96,.12) if pocket else Vector3(s*.95,-.58,.10)
	var upper: Node3D = m.arms[side]
	var elbow: Node3D = m.elbows[side]
	var base_upper := upper.basis
	var base_elbow := elbow.basis
	_solve_arm(m,side,hand.origin,hand.basis,hint,true)
	var correction := preload("res://game/portrait_waist.gd").settle(m,side,fit.normal)
	if absf(correction)>.0002:
		upper.basis = base_upper
		elbow.basis = base_elbow
		_solve_arm(m,side,hand.origin+fit.normal*correction,hand.basis,hint,true)

static func _clasp(m: Dictionary,y: float) -> void:
	_gesture(m,0,Vector3(-.022,y,-.160),Vector3(.85,-.46,.08),Vector3.BACK,Vector3(-.27,-1.0,.12))
	_gesture(m,1,Vector3(.018,y+.017,-.181),Vector3(-.84,-.52,.08),Vector3.BACK,Vector3(.33,-1.0,.12))

static func _fold_arms(m: Dictionary) -> void:
	_gesture(m,0,Vector3(.118,1.294,-.194),Vector3(.92,.28,.15),Vector3.BACK,Vector3(-1.44,-2.36,-3.43))
	_gesture(m,1,Vector3(-.118,1.215,-.219),Vector3(-.90,.24,.19),Vector3.BACK,Vector3(1.44,-2.34,-3.43))

static func _take_sleeve(m: Dictionary,side: int,elbow_hint: Vector3) -> void:
	var other := 1-side
	var fore: Transform3D = m.arms[other].transform*m.elbows[other].transform
	var to_hand: Vector3 = fore.basis*m.wrists[other].position
	var s := -1.0 if side==0 else 1.0
	var inset := Vector3(0,-.024,-.042) if side==1 else Vector3(0,-.028,-.034)
	var contact := fore.origin+to_hand*.12+inset
	_gesture(m,side,contact,Vector3(-s*.9,.28,.09),Vector3.UP,elbow_hint)

static func _support_edge(m: Dictionary,side: int,tablet: Transform3D) -> void:
	var flank := -1.0 if side==0 else 1.0
	var glove: MeshInstance3D = m.gloves[side]
	glove.set_blend_shape_value(0,.8485)
	var mirror := Basis.from_scale(Vector3(-flank,1,1))
	var hand := mirror*TABLET_HAND*mirror
	var glove_origin := Vector3(flank*(TABLET_WIDTH*.5+.03886),-.034,.03644)
	var wrist: Node3D = m.wrists[side]
	var glove_offset := wrist.to_local(glove.global_position)
	var wrist_point := tablet*(glove_origin-hand*glove_offset)
	_solve_arm(m,side,wrist_point,tablet.basis*hand,Vector3(flank*.18,-1.0,.09),false,.08)

static func _gesture(m: Dictionary,side: int,contact: Vector3,fingers: Vector3,palm_normal: Vector3,elbow_hint: Vector3) -> void:
	var flank := -1.0 if side==0 else 1.0
	var y_axis := -fingers.normalized()
	var x_axis := (palm_normal*-flank).slide(y_axis).normalized()
	var palm_frame := Basis(x_axis,y_axis,x_axis.cross(y_axis))
	var wrist := contact-palm_frame*Vector3(-flank*PALM.x,PALM.y,PALM.z)
	_solve_arm(m,side,wrist,palm_frame,elbow_hint)

static func _solve_arm(m: Dictionary,side: int,wrist_point: Vector3,palm_frame: Basis,elbow_hint: Vector3,resting_hand: bool = false,source_bend: float = .33) -> void:
	var upper: Node3D = m.arms[side]
	var lower: Node3D = m.elbows[side]
	var wrist: Node3D = m.wrists[side]
	var fore := upper.transform*lower.transform
	var hand := fore*wrist.transform
	var axis := upper.position.direction_to(wrist_point)
	var u := lower.position.length()
	var l := wrist.position.length()
	var length := clampf(upper.position.distance_to(wrist_point),absf(u-l)+0.0001,u+l-0.0001)
	var along := (u*u+length*length-l*l)/(2.0*length)
	# Preserve the original hanging elbow plane, then bias it out of the ribs
	# where the tablet pulls the hands toward the body's centre.
	var elbow_direction := elbow_hint.lerp((fore.origin-upper.position).normalized(),source_bend)
	var pole := elbow_direction.slide(axis).normalized()
	var radius := sqrt(maxf(0,u*u-along*along))
	var centre := upper.position+axis*along
	var target := upper.position+axis*length
	if resting_hand:
		# Keep the loaded wrist in line with the forearm by letting the elbow
		# turn only as far as this particular hip and garment require.
		var preferred := palm_frame.y.slide(axis).normalized()
		var fingers := -palm_frame.y
		if preferred.length_squared()>.9 and (centre+pole*radius).direction_to(target).dot(fingers)<cos(deg_to_rad(48.)):
			var low := 0.
			var high := 1.
			for iteration in 8:
				var fraction := (low+high)*.5
				var middle := pole.slerp(preferred,fraction)
				if (centre+middle*radius).direction_to(target).dot(fingers)<cos(deg_to_rad(48.)): low=fraction
				else: high=fraction
			pole = pole.slerp(preferred,high)
	var bend := centre+pole*radius
	var arm_world := Basis(Quaternion(upper.position.direction_to(fore.origin),upper.position.direction_to(bend)))*upper.basis
	var fore_world := Basis(Quaternion(fore.origin.direction_to(hand.origin),bend.direction_to(target)))*fore.basis
	upper.basis = arm_world.orthonormalized()
	lower.basis = (arm_world.inverse()*fore_world).orthonormalized()
	wrist.basis = (fore_world.inverse()*palm_frame).orthonormalized()

static func _finish(color: Color,metallic: float = 0.0) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.metallic = metallic
	mat.roughness = 0.58
	return mat

static func _plate(parent: Node3D,label: String,dimensions: Vector3,at: Vector3,tint: Color,radius: float) -> void:
	var shape := SurfaceTool.new()
	shape.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ring := PackedVector2Array()
	for corner in 4:
		var delta := Vector2(1 if corner in [0,3] else -1,1 if corner in [0,1] else -1)
		var centre := (Vector2(dimensions.x,dimensions.y)*0.5-Vector2.ONE*radius)*delta
		for j in 5:
			ring.append(centre+Vector2.from_angle((corner+j/4.0)*PI/2.0)*radius)
	for i in ring.size():
		var a := ring[i]
		var b := ring[(i+1)%ring.size()]
		var depth := dimensions.z*.5
		var af := Vector3(a.x,a.y,depth)
		var bf := Vector3(b.x,b.y,depth)
		var ab := Vector3(a.x,a.y,-depth)
		var bb := Vector3(b.x,b.y,-depth)
		var outward := Vector3((a+b).x,(a+b).y,0).normalized()
		for v: Vector3 in [Vector3.BACK*depth,bf,af]:
			shape.set_normal(Vector3.BACK)
			shape.add_vertex(v)
		for v: Vector3 in [Vector3.FORWARD*depth,ab,bb]:
			shape.set_normal(Vector3.FORWARD)
			shape.add_vertex(v)
		for v: Vector3 in [af,bf,bb,af,bb,ab]:
			shape.set_normal(outward)
			shape.add_vertex(v)
	var part := MeshInstance3D.new()
	part.name = label
	part.mesh = shape.commit()
	part.material_override = _finish(tint,0.18)
	part.position = at
	parent.add_child(part)

static func _tablet() -> Node3D:
	var pad := Node3D.new()
	pad.name = "OperatorTablet"
	_plate(pad,"Chassis",Vector3(TABLET_WIDTH,.192,.010),Vector3.ZERO,Color("74919a"),.014)
	_plate(pad,"RearCover",Vector3(.280,.185,.001),Vector3(0,0,-.0055),Color("35495c"),.012)
	_plate(pad,"Lens",Vector3(.026,.012,.001),Vector3(.112,.072,-.0065),Color("111d29"),.005)
	_plate(pad,"Badge",Vector3(.049,.006,.0005),Vector3(0,-.013,-.0063),Color("a2c6c4"),.002)
	_plate(pad,"Glass",Vector3(.270,.175,.001),Vector3(0,0,.0055),Color("112636"),.009)
	_plate(pad,"Map",Vector3(.247,.146,.0005),Vector3(0,0,.0063),Color("417079"),.004)
	return pad

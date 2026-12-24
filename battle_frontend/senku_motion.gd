# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const TAKE: Animation = preload("res://battle_frontend/art/senku_cross.res")
const Opener = preload("res://battle_frontend/kogetsu_opener.gd")
const Field = preload("res://battle_frontend/field_performance.gd")
const Hands = preload("res://battle_frontend/trigger_hands.gd")
const RELEASE := 14.0/60.0
const STRIKE_KEY := 21.5/60.0
const END := 0.92
const REST := [Vector3.ZERO,Opener.ELBOW_OFFSET,Opener.WRIST_OFFSET,Vector3(0.093,0.855,0.010),Vector3(0,-0.415,-0.013),Vector3(0,-0.34,0)]

static func bank(a: Dictionary) -> String:
	var selected := ""
	var latest := -INF
	for role: String in ["main","sub"]:
		if not active(a,role): continue
		var start: float = a.get(role+"_cut_at",-INF)
		if start>latest:
			selected = role
			latest = start
	return selected

static func active(a: Dictionary,role: String) -> bool:
	if not a.get(role+"_senku",false) or a.get(role)!="Kogetsu": return false
	var age := float(a.get("pose_clock",0.0))-float(a.get(role+"_cut_at",-INF))
	var limb := "left_arm" if Hands.index_for(role,a.get("main_on_left",false))==0 else "right_arm"
	return age>=0.0 and age<END and not a.get("lost_limbs",{}).has(limb)

static func source_time(age: float) -> float:
	# R3 crosses the aiming line between native frames 21 and 22. Let the
	# shoulder-height preparation read before spreading those fast native keys.
	if age<0.13: return lerpf(0.0,0.22,clampf(age/0.13,0.0,1.0))
	if age<RELEASE: return remap(age,0.13,RELEASE,0.22,STRIKE_KEY)
	if age<0.32: return remap(age,RELEASE,0.32,STRIKE_KEY,0.39)
	if age<0.54: return remap(age,0.32,0.54,0.39,0.49)
	return lerpf(0.49,TAKE.length,clampf((age-0.54)/0.28,0,1))

static func joint(track: int,translation: int,t: float,left: bool,rest: Vector3=Vector3.ZERO) -> Transform3D:
	var rot := Basis(TAKE.rotation_track_interpolate(track,t))
	var pos := TAKE.position_track_interpolate(translation,t) if translation>=0 else rest
	if left:
		rot = Opener.MIRROR*rot*Opener.MIRROR
		pos.x = -pos.x
	return Transform3D(rot,pos)

static func socket(left: bool) -> Transform3D:
	return joint(15,21,0.0,left)

static func _native_axis() -> Vector3:
	var grip := joint(0,16,STRIKE_KEY,false)*joint(1,17,STRIKE_KEY,false)*joint(4,20,STRIKE_KEY,false)
	grip *= joint(6,-1,STRIKE_KEY,false,Opener.ELBOW_OFFSET)*joint(8,-1,STRIKE_KEY,false,Opener.WRIST_OFFSET)*socket(false)
	return (grip.basis*Vector3.FORWARD).normalized()

static var strike_axis := _native_axis()

static func frame(a: Dictionary,role: String,height: float) -> Dictionary:
	var left := Hands.index_for(role,a.get("main_on_left",false))==0
	var age := float(a.pose_clock)-float(a[role+"_cut_at"])
	var t := source_time(age)
	var aim: Vector2 = a[role+"_cut_direction"]
	var axis := strike_axis
	if left: axis.x = -axis.x
	var yaw := Basis(Vector3.UP,atan2(-aim.x,-aim.y)-atan2(-axis.x,-axis.z))
	var pelvis := Transform3D(yaw.scaled(Vector3.ONE*height),Vector3.ZERO)*joint(0,16,t,left)
	var chest := joint(1,17,t,left)
	var joints: Array[Transform3D] = [pelvis,chest,joint(2,18,t,left)]
	var pitch_weight := smoothstep(0.28,STRIKE_KEY,t)*(1.0-smoothstep(STRIKE_KEY,0.43,t))
	var across := Vector3(aim.x,0,aim.y).cross(Vector3.UP).normalized()
	var tilt := Basis(across,(float(a.get(role+"_cut_pitch",0.0))-asin(axis.y))*pitch_weight)
	var chest_axes := (pelvis.basis*chest.basis).orthonormalized()
	for j in Opener.GROUPS.size():
		for side in 2:
			var src := 1-side if left else side
			var rest: Vector3 = REST[j]
			if src==0: rest.x = -rest.x
			var posed := joint(3+j*2+src,19+src if j==0 else -1,t,left,rest)
			if j==0 and src==1: posed.basis = chest_axes.inverse()*tilt*chest_axes*posed.basis
			joints.append(posed)
	# The same brief glint must continue out of the steel as the source hand
	# travels. Aim the whole upper-arm chain at the collision-clipped tip.
	fit_extension(a,role,joints,age)
	return {"joints":joints,"time":t,"weight":smoothstep(0.0,0.095,age)*(1.0-smoothstep(0.82,END,age))}

static func fit_extension(a: Dictionary,role: String,joints: Array[Transform3D],age: float) -> void:
	var lit := 1.0-smoothstep(RELEASE+0.052,RELEASE+0.14,age)
	if lit>0.0 and a.has(role+"_senku_tip"):
		var side := Hands.index_for(role,a.get("main_on_left",false))
		var root := Vector3(a.pos.x,a.get("elevation",0.0)+0.003,a.pos.y)
		var target: Vector3 = a[role+"_senku_tip"]-root
		var torso := joints[0]*joints[1]
		if a.get("swimming",false) or a.get("crouch_amount",0.0)>0.0:
			var height := joints[0].basis.get_scale().y
			var field_pose := Field.swim_frame(a,height) if a.get("swimming",false) else Field.crouch_frame(a,height,a.facing)
			var origin := Opener.crouched_shoulder(joints[0],joints[1],joints[3+side],field_pose,side)
			target -= origin-torso*joints[3+side].origin
		joints[3+side] = aimed_arm(torso,joints[3+side],joints[5+side]*joints[7+side]*socket(side==0),target,lit)

static func aimed_arm(torso: Transform3D,upper: Transform3D,grip: Transform3D,target: Vector3,weight: float) -> Transform3D:
	var chest_axes := torso.basis.orthonormalized()
	var prior := upper.basis
	for step in 2:
		var sword := torso*upper*grip
		var heel := sword*Vector3(0,0,-0.11)
		var axis_now := heel.direction_to(sword*Vector3(0,0.045,-0.982))
		var correction := Basis(Quaternion(axis_now,heel.direction_to(target)))
		upper.basis = chest_axes.inverse()*correction*chest_axes*upper.basis
	upper.basis = prior.slerp(upper.basis,weight)
	return upper

static func equipped_frame(a: Dictionary,role: String,height: float) -> Dictionary:
	var pose:=frame(a,role,height)
	var other := "sub" if role=="main" else "main"
	if not active(a,other): return pose
	var second:=frame(a,other,height)
	var side:=Hands.index_for(other,a.get("main_on_left",false))
	var joints: Array[Transform3D]=pose.joints
	var opposite: Array[Transform3D]=second.joints
	var chest: Basis=(joints[0].basis*joints[1].basis).orthonormalized()
	var other_chest: Basis=(opposite[0].basis*opposite[1].basis).orthonormalized()
	var upper:=joints[3+side]
	upper.basis=chest.inverse()*other_chest*opposite[3+side].basis
	joints[3+side]=upper
	joints[5+side]=opposite[5+side]
	joints[7+side]=opposite[7+side]
	fit_extension(a,other,joints,float(a.pose_clock)-float(a[other+"_cut_at"]))
	pose.second_weight=second.weight
	return pose

static func busy_offhand(a: Dictionary,role: String) -> bool:
	var other := "sub" if role=="main" else "main"
	return a[other] in ["Shield","Raygust","Kogetsu","Egret","Ibis","Lightning"] or float(a.get("pose_clock",0.0))-float(a.get(other+"_cast_at",-INF))<0.35

static func dressed_clavicle(side: int) -> Vector3:
	return Vector3(-0.169 if side==0 else 0.169,1.368,0.0)

static func apply(m: Dictionary,a: Dictionary,role: String) -> void:
	var side := Hands.index_for(role,a.get("main_on_left",false))
	var pose := equipped_frame(a,role,m.body.scale.y)
	var overlay = m.opener
	overlay.last_side = -1
	overlay.link_pose.clear()
	overlay.linking.fill(false)
	overlay.catching_up.fill(false)
	overlay.footwork.sword_side = -1
	overlay.underneath = overlay.snapshot()
	var offhand_basis: Basis = m.arms[1-side].global_basis
	var idle_arm: float = 1.0-m.motion.actions[1-side]
	if busy_offhand(a,role): idle_arm = 0.0
	if pose.has("second_weight"):
		idle_arm=pose.second_weight
		m.senku_hands |= 1<<(1-side)
	var planted := 1.0-maxf(m.motion.effort,m.motion.air_mix)
	for k in pose.joints.size():
		var influence: float = pose.weight
		if k==0 or k>=9: influence *= planted
		elif k>=3 and (k-3)%2!=side: influence *= idle_arm
		var node: Node3D = overlay.joints[k]
		node.transform = node.transform.interpolate_with(pose.joints[k],influence)
	if idle_arm<=0.0:
		var offhand: Node3D = m.arms[1-side]
		offhand.position = offhand.position.lerp(dressed_clavicle(1-side),pose.weight)
		offhand.global_basis = offhand_basis
	for i in 2:
		var src := 1-i if side==0 else i
		m.motion.feet[i].toe_roll = lerpf(m.motion.feet[i].toe_roll,TAKE.blend_shape_track_interpolate(22+src,pose.time),pose.weight*planted)
	m.swords[side].transform = Opener.mix_pose(m.swords[side].transform,socket(side==0),pose.weight)
	if pose.has("second_weight"):
		m.swords[1-side].transform = Opener.mix_pose(m.swords[1-side].transform,socket(side==1),pose.second_weight)
	if planted<1.0:
		# A running pelvis changes the real world-space release angle. Retain
		# the stride and seat each lit blade on its own recorded field hit.
		for i in 2:
			var bank_ := Hands.role_at(i,a.get("main_on_left",false))
			if (int(m.senku_hands) & (1<<i))==0 or not a.has(bank_+"_senku_tip"): continue
			var age := float(a.pose_clock)-float(a[bank_+"_cut_at"])
			var lit := 1.0-smoothstep(RELEASE+0.052,RELEASE+0.14,age)
			if lit<=0.0: continue
			var grip: Transform3D = m.elbows[i].transform*m.wrists[i].transform*m.swords[i].transform
			m.arms[i].transform = aimed_arm(m.chest.global_transform,m.arms[i].transform,grip,a[bank_+"_senku_tip"],lit)

# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const TAKES := preload("res://battle_frontend/art/field_performances.res")
const CROUCH := preload("res://battle_frontend/art/crouch.res")
const FALL := preload("res://battle_frontend/art/river_fall.res")
const REBOUND := preload("res://battle_frontend/art/grasshopper_rebound.res")
const SUPPORT_TAKES := preload("res://battle_frontend/art/scorpion_support.res")
const Support := preload("res://battle_frontend/scorpion_support.gd")
const ROLL_RADIUS := 0.46
const ROLL_CENTER := Vector3(0,1.31,0)
const HIP := Vector3(0,0.855,0.010)
const CROUCH_DIRECTIONS := ["Forward","ForwardRight","Right","BackwardRight","Backward","BackwardLeft","Left","ForwardLeft"]
const REBOUND_DIRECTIONS := ["ArmedDashForward","ArmedDashRight","ArmedDashBackward","ArmedDashLeft"]
const GROUPS := ["arms","elbows","wrists","legs","knees","feet"]
const PAD_RELEASE := 0.16
# The dash performers begin planting their feet again after the push.
const REBOUND_RELEASE := 0.40
const REBOUND_END := 0.54
const REDIRECT_BLEND := 0.13
var saved: Array[Transform3D]=[]

func restore(m: Dictionary) -> void:
	if saved.is_empty(): return
	var index:=0
	for joint: Node3D in [m.body,m.chest,m.head]:
		joint.transform=saved[index]
		index+=1
	for group: String in GROUPS:
		for joint: Node3D in m[group]:
			joint.transform=saved[index]
			index+=1
	saved.clear()

static func _pose(take: Animation,rotation: int,position: int,t: float) -> Transform3D:
	return Transform3D(Basis(take.rotation_track_interpolate(rotation,t)),take.position_track_interpolate(position,t))

static func _pad_age(a: Dictionary,clock: float) -> float:
	if not a.has("pad_steer_at") or _ground_take(a) and a.get("pad_ground_slide",false): return INF
	return clock-float(a.get("pad_action_at",-INF))

static func _ground_take(a: Dictionary) -> bool:
	return a.get("pad_ground_action",true) and not a.get("pad_water_start",false)

static func performing_pad(a: Dictionary) -> bool:
	if a.has("water_pad_velocity"): return true
	var age:=_pad_age(a,a.get("pose_clock",0.0))
	if not is_finite(age) or age<0.0: return false
	var end:=TAKES.get_animation("ArmedJump").length+PAD_RELEASE if _ground_take(a) else REBOUND_END
	return age<end

static func remember_launch_pose(a: Dictionary) -> void:
	# A chained pad interrupts the performer mid-take, sometimes on the raised knee.
	var age:=_pad_age(a,a.get("pose_clock",0.0))
	var previous: Dictionary={}
	var wet: bool = a.get("swimming",false)
	if wet and a.has("pose_clock") or age>=0.0 and is_finite(age) and active(a):
		previous=frame(a,1.0)
	a.pad_water_start = wet
	if previous.is_empty() or previous.weight<=0.0:
		a.erase("pad_entry_pose")
	else:
		previous.at = a.get("pose_clock",0.0)
		if wet: previous.swim_pitch = _spine_pitch(previous.joints,a.facing)
		a.pad_entry_pose=previous

static func active(a: Dictionary) -> bool:
	if a.has("scorpion_kick") or a.get("scorpion_roll_blend",0.0)>0.0 and Support.rolling(a): return true
	if a.get("crouch_amount",0.0)>0.0: return true
	var clock: float=a.get("pose_clock",0.)
	if a.get("swimming",false) or clock<float(a.get("trip_until",-INF)): return true
	if river_drop(a): return true
	return performing_pad(a)

static func frame(a: Dictionary,height: float) -> Dictionary:
	var clock: float=a.get("pose_clock",0.)
	var swimming: bool=a.get("swimming",false)
	var trip:=clock<float(a.get("trip_until",-INF))
	var boost:=_pad_age(a,clock)
	var clip: String
	var t: float
	var weight: float
	var direction: Vector2=a.get("facing",Vector2.UP)
	if swimming:
		return swim_frame(a,height)
	elif trip:
		clip="ArmedDiveRollForward1"
		t=clampf(clock-float(a.trip_at),0.0,TAKES.get_animation(clip).length)
		weight=smoothstep(0.,0.09,t)*(1.0-smoothstep(1.19,1.333,t))
		direction=a.trip_direction
	elif a.has("scorpion_kick"):
		var kick: Dictionary = a.scorpion_kick
		var aim: Vector3 = kick.aim
		direction = Vector2(a.pos).direction_to(Vector2(aim.x,aim.z))
		if direction.is_zero_approx(): direction = a.facing
		var heading := Basis(Vector3.UP,atan2(-direction.x,-direction.y))
		var take := SUPPORT_TAKES.get_animation("ArmedAttackKickL2" if kick.leg=="left_leg" else "ArmedAttackKickR2")
		t = clampf(clock-float(kick.born),0.0,take.length)
		return {"joints":sample(take,t,heading,height),"weight":smoothstep(0.0,0.09,t)*(1.0-smoothstep(0.84,take.length,t)),"carry":true}
	elif a.get("scorpion_roll_blend",0.0)>0.0 and Support.rolling(a):
		direction = a.get("scorpion_roll_direction",direction)
		var heading := Basis(Vector3.UP,atan2(-direction.x,-direction.y))
		var take := SUPPORT_TAKES.get_animation("UnarmedRollForwardLoop")
		t = fposmod(a.get("scorpion_roll_distance",0.0)/(TAU*ROLL_RADIUS*preload("res://battle_frontend/trion_body.gd").height_scale(a)),1.0)*take.length
		var joints := sample(take,t,heading,height)
		# The performer's feet no longer bear weight. Keep the torso between the
		# rolling blades; the scene and hit rig both lower the injured root.
		var hub := joints[0]*joints[1]*ROLL_CENTER
		joints[0].origin += Vector3.UP*((0.64+ROLL_RADIUS)*height)-hub
		return {"joints":joints,"weight":float(a.scorpion_roll_blend),"carry":true,"roll":true}
	elif not _ground_take(a) and boost>=0.0 and boost<REBOUND_END:
		var pose:=rebound_frame(a,boost,height,direction)
		blend_pad_entry(a,pose,height)
		return pose
	elif boost>=0.0 and _ground_take(a) and boost<TAKES.get_animation("ArmedJump").length+PAD_RELEASE:
		clip="ArmedJump"
		t=minf(boost,TAKES.get_animation(clip).length)
		var end:=TAKES.get_animation(clip).length
		# ArmedJump reaches its deepest preparation at the third 60 Hz pose.
		# The held knee and wide final stance are part of the native action.
		weight=smoothstep(0.0,0.035,t)*(1.-smoothstep(end,end+PAD_RELEASE,boost))
	elif river_drop(a):
		t=clock-float(a.river_fall_at)
		var heading:=Basis(Vector3.UP,atan2(-direction.x,-direction.y))
		var joints:=sample(FALL,fposmod(t,FALL.length),heading,height)
		# Vertical travel is already carried by the falling actor. Keep the take's knee
		# and ankle motion relative to the belt during the descent.
		var belt: Vector3=joints[0]*HIP
		joints[0].origin.y+=height*HIP.y-belt.y
		return {"joints":joints,"weight":smoothstep(0.,0.15,t)*smoothstep(0.04,0.48,a.air_height),"carry":true}
	else:
		return crouch_frame(a,height,direction)
	var take:=TAKES.get_animation(clip)
	var heading:=Basis(Vector3.UP,atan2(-direction.x,-direction.y))
	var pose: Dictionary={"joints":sample(take,t,heading,height),"weight":weight}
	if clip=="ArmedJump": pose.pad=true
	return pose

static func blend_pad_entry(a: Dictionary,pose: Dictionary,height: float) -> void:
	if not a.has("pad_entry_pose"): return
	var previous: Dictionary=a.pad_entry_pose
	var age: float=a.pose_clock-float(previous.at)
	var duration := lerpf(REDIRECT_BLEND,0.23,smoothstep(0.65,1.15,absf(previous.get("swim_pitch",0.0))))
	if age>=duration: return
	var blend:=smoothstep(0.0,duration,age)
	var incoming: float=pose.weight*blend
	var outgoing: float=previous.weight*(1.0-blend)
	pose.weight=incoming+outgoing
	if outgoing>0.0:
		var ratio: float=incoming/pose.weight
		var belt: Vector3=(previous.joints[0]*HIP*height).lerp(pose.joints[0]*HIP,ratio)
		for j in pose.joints.size():
			var from: Transform3D=previous.joints[j]
			if j==0: from=from.scaled(Vector3.ONE*height)
			pose.joints[j]=from.interpolate_with(pose.joints[j],ratio)
		pose.joints[0].origin=belt-pose.joints[0].basis*HIP

static func _spine_pitch(joints: Array,facing: Vector2) -> float:
	var spine: Vector3 = joints[0]*joints[1]*Vector3(0,1.368,0)-joints[0]*HIP
	return atan2(Vector2(spine.x,spine.z).dot(facing),spine.y)

static func rebound_frame(a: Dictionary,age: float,height: float,facing: Vector2) -> Dictionary:
	var heading := Basis(Vector3.UP,atan2(-facing.x,-facing.y))
	var travel: Vector2 = a.pad_direction
	var axis: Vector3 = a.get("pad_impulse_axis",Vector3(travel.x,0.0,travel.y))
	var vertical := smoothstep(0.62,0.96,absf(axis.y))
	var joints: Array[Transform3D] = []
	if vertical<1.0:
		var sector := fposmod(facing.angle_to(Vector2(axis.x,axis.z)),TAU)/(PI/2.0)
		var index := floori(sector)%4
		var first := REBOUND.get_animation(REBOUND_DIRECTIONS[index])
		var second := REBOUND.get_animation(REBOUND_DIRECTIONS[(index+1)%4])
		joints = sample(first,age,heading,height,0.0,second,age,sector-floorf(sector))
	if vertical>0.0:
		var rising := axis.y>0.0
		var take := TAKES.get_animation("ArmedJump") if rising else FALL
		# An airborne push starts after the grounded crouch. The actor already
		# supplies the climb or drop, so carry the lifted knee relative to its belt.
		var lift := sample(take,minf(age+0.09,take.length) if rising else age,heading,height)
		lift[0].origin.y += HIP.y*height-(lift[0]*HIP).y
		if joints.is_empty():
			joints = lift
		else:
			for j in joints.size(): joints[j] = joints[j].interpolate_with(lift[j],vertical)
	var previous: Dictionary = a.get("pad_entry_pose",{})
	if previous.has("swim_pitch"):
		# Keep a diving swimmer on the same side of the turn. Direct slerp
		# toward an upright carrier can flip its rotation axis near 180°.
		var pitch: float = previous.swim_pitch
		var elapsed: float = a.pose_clock-previous.at
		var bend := smoothstep(0.65,1.15,absf(pitch))*(1.0-smoothstep(0.0,0.48,elapsed))
		if bend>0.0:
			var belt := joints[0]*HIP
			var turn := (_spine_pitch(joints,facing)-pitch)*bend
			joints[0].basis = Basis(heading.x,turn)*joints[0].basis
			joints[0].origin = belt-joints[0].basis*HIP
	var weight := smoothstep(0.0,0.065,age)*(1.0-smoothstep(REBOUND_RELEASE,REBOUND_END,age))
	var speed: float = a.get("vertical_speed",0.0)
	if speed<=0.0:
		weight *= smoothstep(0.0,maxf(0.22,-speed*0.13),a.get("air_height",0.0))
	return {"joints":joints,"weight":weight,"pad":true}

static func river_drop(a: Dictionary) -> bool:
	if not a.has("river_fall_at") or a.get("air_height",0.0)<=0.0 or a.get("vertical_speed",0.0)>0.0: return false
	var clock: float=a.get("pose_clock",0.)
	var cut:=maxf(a.get("main_cut_at",-INF),a.get("sub_cut_at",-INF))
	return clock-cut>0.95 and clock-float(a.get("paired_cut_at",-INF))>1.05

static func swim_frame(a: Dictionary,height: float) -> Dictionary:
	var age:=float(a.pose_clock)-float(a.swim_at)
	var direction: Vector2=a.get("swim_heading",a.get("move",a.facing) if a.get("swim_moving",false) else a.facing)
	var heading:=Basis(Vector3.UP,atan2(-direction.x,-direction.y))
	var depth:float=a.get("river_level",preload("res://battle_frontend/field_conditions.gd").WATER_LINE)-preload("res://battle_frontend/field_surface.gd").bed_height(a.pos.x,a.pos.y)
	# The boots can take weight as the bed comes up beneath the swimmer.
	var buoyancy:=smoothstep(1.10,1.88,depth)
	var blend:=maxf(a.get("swim_blend",0.0),a.get("swim_dive_stroke",0.0))*buoyancy
	var tread:=TAKES.get_animation("SwimTreadWater")
	var crawl:=TAKES.get_animation("SwimSwim1")
	var joints:Array[Transform3D]
	if blend<1.0:
		joints=sample(tread,fposmod(age,tread.length),heading,height,0.15*height)
	if blend>0.0:
		var pitch: float=a.get("swim_pitch",deg_to_rad(11.0))
		var stroke:=sample(crawl,fposmod(age,crawl.length),heading,height,0.73*height)
		var belt:=stroke[0]*HIP
		stroke[0].basis=Basis(heading.x,pitch)*stroke[0].basis
		stroke[0].origin=belt-stroke[0].basis*HIP
		if joints.is_empty():
			joints=stroke
		else:
			# Both poses have a different root-to-hip offset. Interpolating at the
			# exported origin lifts the belt out of the river halfway into the crawl.
			belt=(joints[0]*HIP).lerp(belt,blend)
			for j in joints.size(): joints[j]=joints[j].interpolate_with(stroke[j],blend)
			joints[0].origin=belt-joints[0].basis*HIP
	var pose := {"joints":joints,"weight":buoyancy*smoothstep(0.0,0.22,age),"carry":true}
	if a.has("water_pad_velocity"):
		pose.pad = true
		var elapsed: float = a.pose_clock-a.pad_action_at
		var remaining: float = a.pad_steer_at-a.pose_clock
		# Kick against the impulse, then glide. Keep a small part of the
		# scull or flutter in the limbs as the push levels off.
		var kick_time := minf(elapsed,0.18)+0.32*maxf(0.0,elapsed-0.18)
		var kick: Array = rebound_frame(a,kick_time,height,a.facing).joints
		var mix := 0.92*smoothstep(0.0,0.20,remaining)
		var belt := (joints[0]*HIP).lerp(kick[0]*HIP,mix)
		belt.y = (joints[0]*HIP).y
		for j in joints.size(): joints[j]=joints[j].interpolate_with(kick[j],mix)
		joints[0].origin=belt-joints[0].basis*HIP
		blend_pad_entry(a,pose,height)
	if a.has("main_water_shot") or a.has("sub_water_shot") or a.get("scoped",false):
		var rotations := preload("res://battle_frontend/dual_gun_pose.gd").water_arms(a,joints)
		if not rotations.is_empty(): pose.water_arms = rotations
	return pose

static func crouch_frame(a: Dictionary,height: float,facing: Vector2) -> Dictionary:
	var heading := Basis(Vector3.UP,atan2(-facing.x,-facing.y))
	var idle := CROUCH.get_animation("ArmedCrouchIdle")
	var seconds := fposmod(float(a.get("pose_clock",0.0)),idle.length)
	var velocity: Vector2 = a.get("gait_velocity",Vector2.ZERO)
	var walk := smoothstep(0.12,1.10,velocity.length())
	var joints: Array[Transform3D] = []
	if walk>0.0:
		var sector := fposmod(facing.angle_to(velocity),TAU)*8.0/TAU
		var index := floori(sector)%8
		var first := CROUCH.get_animation("ArmedCrouchWalk"+CROUCH_DIRECTIONS[index])
		var adjacent := CROUCH.get_animation("ArmedCrouchWalk"+CROUCH_DIRECTIONS[(index+1)%8])
		var phase: float = a.get("gait_phase",0.0)
		joints = sample(first,phase*first.length,heading,height,0.0,adjacent,phase*adjacent.length,sector-floorf(sector))
	if walk<1.0:
		var still := sample(idle,seconds,heading,height)
		if joints.is_empty():
			joints = still
		else:
			for j in joints.size():
				joints[j] = still[j].interpolate_with(joints[j],walk)
	return {"joints":joints,"weight":float(a.get("crouch_amount",0.0)),"crouch":true}

# Keep the actual weapon/gesture orientation as its shoulder descends with the chest.
static func held_arm(a: Dictionary, side: int) -> float:
	var role := preload("res://battle_frontend/trigger_hands.gd").role_at(side,a.get("main_on_left",false))
	if Support.leg(a,role)!="": return 0.0
	var other := "sub" if role=="main" else "main"
	var chip: String = a.get(role,"")
	var catalog := preload("res://battle_frontend/trigger_catalog.gd")
	var clock: float = a.get("pose_clock",0.0)
	var cube := preload("res://battle_frontend/trigger_hands.gd").cube_hold(a,role) if chip in catalog.SHOOTERS else 0.0
	if a.get("swimming",false):
		if preload("res://battle_frontend/kogetsu_dual.gd").active(a): return 1.0
		if preload("res://battle_frontend/senku_motion.gd").active(a,role): return 1.0
		var gun_weight := preload("res://battle_frontend/dual_gun_pose.gd").water_shot_weight(a,role)
		if gun_weight>0.0: return gun_weight
		if (chip in catalog.BLADES and clock-float(a.get(role+"_cut_at",-INF))<0.63) or clock-float(a.get(role+"_cast_at",-INF))<0.38 or clock-float(a.get(role+"_guard_seen",-INF))<0.15: return 1.0
	elif chip in catalog.BLADES or chip in catalog.SNIPERS or a.get(other,"") in catalog.SNIPERS or preload("res://battle_frontend/gunner.gd").active_form(a,role)!="" or preload("res://battle_frontend/gunner.gd").active_form(a,other)!="" or clock-float(a.get(role+"_cast_at",-INF))<0.60 or clock-float(a.get(role+"_guard_seen",-INF))<0.15:
		return 1.0
	return cube

static func _held_weights(a: Dictionary,pose: Dictionary) -> Vector2:
	if pose.has("pad"):
		var held:=Vector2.ZERO
		for side in 2:
			var role:=preload("res://battle_frontend/trigger_hands.gd").role_at(side,a.get("main_on_left",false))
			if a.get(role,"")!="Grasshopper": held[side]=held_arm(a,side)
		return held
	if pose.has("crouch") or pose.has("carry"): return Vector2(held_arm(a,0),held_arm(a,1))
	return Vector2.ZERO

static func sample(take: Animation,t: float,heading: Basis,height: float,lift := 0.0,secondary: Animation = null,secondary_time := 0.0,swim_blend := 0.0) -> Array[Transform3D]:
	var joints: Array[Transform3D]=[]
	for j in 3:
		var pose:=_pose(take,j,16+j,t)
		if secondary: pose=pose.interpolate_with(_pose(secondary,j,16+j,secondary_time),swim_blend)
		if j==0:
			pose=Transform3D(heading.scaled(Vector3.ONE*height),Vector3.UP*lift)*pose
		joints.append(pose)
	for group in GROUPS.size():
		for i in 2:
			var index:=3+group*2+i
			var rotation:=take.rotation_track_interpolate(index,t)
			if secondary: rotation=rotation.slerp(secondary.rotation_track_interpolate(index,secondary_time),swim_blend)
			var origin:=Vector3.ZERO
			if group==0:
				origin=take.position_track_interpolate(19+i,t)
				if secondary: origin=origin.lerp(secondary.position_track_interpolate(19+i,secondary_time),swim_blend)
			elif group==1: origin=preload("res://battle_frontend/kogetsu_opener.gd").ELBOW_OFFSET
			elif group==2: origin=preload("res://battle_frontend/kogetsu_opener.gd").WRIST_OFFSET
			elif group==3: origin=Vector3(-0.093 if i==0 else 0.093,0.855,0.010)
			elif group==4: origin=Vector3(0,-0.415,-0.013)
			else: origin=Vector3(0,-0.34,0)
			joints.append(Transform3D(Basis(rotation),origin))
	return joints

func apply(m: Dictionary,a: Dictionary,_dt: float) -> Dictionary:
	if not active(a): return {}
	var pose:=frame(a,m.body.scale.y)
	var parts: Array=[m.body,m.chest,m.head]
	for group: String in GROUPS: parts.append_array(m[group])
	var held:=_held_weights(a,pose)
	var arm_basis := [m.arms[0].global_basis,m.arms[1].global_basis]
	var center := Vector3.ZERO
	if pose.has("roll"):
		var standing: Vector3 = m.body.transform*m.chest.transform*ROLL_CENTER
		var curled: Vector3 = pose.joints[0]*pose.joints[1]*ROLL_CENTER
		center = standing.lerp(curled,pose.weight)
	for j in parts.size():
		var joint: Node3D=parts[j]
		saved.append(joint.transform)
		var hold: float = held[(j-3)%2] if j>=3 and j<9 else 0.0
		var field_weight: float = pose.weight*(1.0-hold) if j>=5 and j<9 else pose.weight
		joint.transform=joint.transform.interpolate_with(pose.joints[j],field_weight)
		if j>=3 and j<5 and hold>0.0:
			var carried := Transform3D(arm_basis[j-3],joint.global_position)
			joint.global_transform = joint.global_transform.interpolate_with(carried,hold)
	if pose.has("roll"):
		# Blend around the trunk. The authored root is at boot level and would
		# otherwise swing the skull through the floor as the agent tucks.
		m.body.position += center-m.body.transform*m.chest.transform*ROLL_CENTER
	return pose.get("water_arms",{})


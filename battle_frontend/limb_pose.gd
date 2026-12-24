# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const Opener = preload("res://battle_frontend/kogetsu_opener.gd")
const Tracks = preload("res://battle_frontend/arm_pose_tracks.gd")
const RifleDash = preload("res://battle_frontend/rifle_dash_poses.gd")
const Hands = preload("res://battle_frontend/trigger_hands.gd")
const Catalog = preload("res://battle_frontend/trigger_catalog.gd")
const Gunner = preload("res://battle_frontend/gunner.gd")
const Rifles := ["Ibis","Lightning","Egret"]
const HEADINGS := ["front","front_right","right","back_right","back","back_left","left","front_left"]
const BAKED_JOG_SPEED := 4.3

# Adapt field equipment to the purchased blade and firearm performances. The
# caller owns the presentation copy; gameplay IDs stay on the authoritative actor.
static func fit_equipment(actor: Dictionary,state: Dictionary,main_gun: String,sub_gun: String) -> Dictionary:
	if actor.main not in ["Scorpion","Raygust"] and actor.sub not in ["Scorpion","Raygust"] and main_gun=="" and sub_gun=="": return actor
	state.clear()
	state.merge(actor)
	for bank: String in ["main","sub"]:
		var chip: String = actor[bank]
		var gun := main_gun if bank=="main" else sub_gun
		if gun!="":
			state[bank+"_held_gun"] = gun
			state[bank] = "Lightning" if gun=="Handgun" else "Egret"
		elif chip in ["Raygust","Scorpion"]:
			var side := Hands.index_for(bank,actor.get("main_on_left",false))
			var limb := "left_arm" if side==0 else "right_arm"
			if chip=="Scorpion" and (actor.has("mantis_cast") or actor.get("scorpion_supports",{}).has(bank) or actor.get("lost_limbs",{}).has(limb)):
				state[bank] = ""
			else:
				state[bank] = "Shield" if chip=="Raygust" and actor.get(bank+"_ray_guard",false) else "Kogetsu"
		else:
			continue
		if state[bank]!="" and actor.get(bank+"_trigger","")==chip:
			state[bank+"_trigger"] = state[bank]
	return state

# Samples contain shoulder, elbow, wrist and palm for each physical side.
# The source tracks face local -Z and carry the weapon in the right hand.
static func arms(a: Dictionary, pictured_phase := -1.0) -> PackedVector3Array:
	var bank := fitted_bank(a)
	if bank.is_empty():
		var previous := base_arms(a,pictured_phase)
		if previous.is_empty():
			return _loose_shooter_arms(a)
		for hand: String in ["main","sub"]:
			if a.get(hand,"") in ["Egret","Ibis"] and not a.get("swimming",false):
				var rifle_side := Hands.index_for(hand,a.get("main_on_left",false))
				var gear := preload("res://battle_frontend/sniper_field_gear.gd")
				var support_limb := "left_arm" if rifle_side==1 else "right_arm"
				if gear.projected_offhand(a,rifle_side) and not a.get("lost_limbs",{}).has(support_limb):
					gear.fit_brace_volumes(previous,rifle_side,float(a.get("aim_pitch",0.0)))
			if a.get(hand,"")!="Kogetsu":
				continue
			var stage: int = a.get(hand+"_cut_stage",0)
			var age := float(a.get("pose_clock",0.0))-float(a.get(hand+"_cut_at",-INF))
			if age>=0.0 and age<(Opener.END if stage==0 else 0.83):
				continue
			var side := Hands.index_for(hand,a.get("main_on_left",false))
			var track := "double_blade" if a.get("main","")==a.get("sub","") else "blade"
			if side==0: track += "_left"
			var idle: PackedVector3Array = Tracks.tracks[track+"_idle"][0]
			var held: PackedVector3Array = Tracks.tracks[track+"_fitted_idle"][0]
			var weight := 1.0-fitted_travel(a)
			for i in range(side*4,side*4+4):
				previous[i] += (held[i]-idle[i])*weight
		return previous
	var pose := fitted_frame(a,bank,false)
	var travel := fitted_travel(a)
	if travel>0.0:
		var body := fitted_frame(a,bank,true)
		var moving := _cut_body(a,bank)
		if moving.is_empty():
			moving = stride_legs(a)
		var frame := hip_frame(body,moving)
		for i in pose.size():
			pose[i] = pose[i].lerp(frame*pose[i],travel)
	var other := "sub" if bank=="main" else "main"
	var gesture := _held_pose(a,other)
	var clock: float = a.get("pose_clock",0.0)
	if gesture in Rifles or Hands.cube_hold(a,other)>0.0 or clock-float(a.get(other+"_guard_seen",-INF))<0.15 or clock-float(a.get(other+"_cast_at",-INF))<0.6:
		var previous := base_arms(a,pictured_phase)
		var body := fitted_frame(a,bank,true)
		var turn := Basis(body[11],body[12],body[11].cross(body[12])).orthonormalized()
		var start := Hands.index_for(other,a.get("main_on_left",false))*4
		for i in range(start,start+4):
			pose[i] = turn*previous[i]+body[13]
	return pose

# Without a carried weapon the normal standing hitboxes cover the relaxed arms.
# Once a cube is formed, sample the same dressed casting hand used beside a rifle.
static func _loose_shooter_arms(a: Dictionary) -> PackedVector3Array:
	var result := PackedVector3Array()
	for bank: String in ["main","sub"]:
		var chip: String = a.get(bank,"")
		if chip not in Catalog.SHOOTERS: continue
		var weight := Hands.cube_hold(a,bank)
		var age := float(a.get("pose_clock",0.0))-float(a.get(bank+"_cast_at",-INF))
		if weight<=0.0 and not (age<0.60 and a.get(bank+"_trigger","")==chip): continue
		var side := Hands.index_for(bank,a.get("main_on_left",false))
		if result.is_empty():
			# Each cast's offhand is relaxed. Use both offhand samples for the base.
			result = PackedVector3Array(Tracks.tracks["cast_Asteroid"][0])
			var left_cast: PackedVector3Array = Tracks.tracks["cast_Asteroid_left"][0]
			for j in range(4,8): result[j] = left_cast[j]
		_layer_shooter(result,a,bank,side,chip,weight,age)
	return result

static func _layer_shooter(result: PackedVector3Array,a: Dictionary,bank: String,side: int,chip: String,weight: float,age: float) -> void:
	var frames: Array = Tracks.tracks["cast_"+chip+("_left" if side==0 else "")]
	if weight>0.0: _layer_arm(result,side,frames[0],weight)
	if age<0.0 or age>=0.60 or a.get(bank+"_trigger","")!=chip: return
	var duration := float(frames.size()-1)/30.0
	var cast := smoothstep(0.0,0.075,age)*(1.0-smoothstep(duration-0.12,duration,age))
	var direction: Vector3 = a[bank+"_cast_direction"]
	var facing: Vector2 = a.facing
	var yaw := -facing.angle_to(Vector2(direction.x,direction.z))
	var aim := Basis(Vector3.UP,yaw)*Basis(Vector3.RIGHT,asin(clampf(direction.y,-1.0,1.0)))
	_layer_arm(result,side,sample(frames,age*30.0),cast,aim)

# The rig fits its underlying stance once, then overlays the transferred take.
# Headless damage uses the final, separately captured joint positions.
static func base_arms(a: Dictionary, pictured_phase := -1.0) -> PackedVector3Array:
	if preload("res://battle_frontend/dual_gun_pose.gd").active(a):
		return preload("res://battle_frontend/dual_gun_pose.gd").volumes(a,false)
	if a.get("main","")=="Kogetsu" and a.get("sub","")=="Kogetsu":
		var clock: float = a.get("pose_clock",0.0)
		var main_age := clock-float(a.get("main_cut_at",-INF))
		var sub_age := clock-float(a.get("sub_cut_at",-INF))
		if sub_age>=0.0 and sub_age<0.72:
			var sub := _arms(a,pictured_phase,"sub")
			if main_age<0.0 or main_age>=0.72:
				return sub
			var main := _arms(a,pictured_phase,"main")
			var sub_share := Hands.cut_share(sub_age,main_age)
			var sub_index := Hands.index_for("sub",a.get("main_on_left",false))
			for side in 2:
				var base := side*4
				var shoulder := main[base].lerp(sub[base],sub_share)
				# Both shoulders follow one chest. Each elbow and hand follow
				# the range, pitch and phase of their own attacking side.
				var take := sub if side==sub_index else main
				var passive := main if side==sub_index else sub
				var age := sub_age if side==sub_index else main_age
				var bank := "sub" if side==sub_index else "main"
				# A linked cut already begins on its own preceding follow-through.
				# Restarting at the inactive arm of the other take pops the elbow.
				var entry := smoothstep(0.0,0.07,age) if a.get(bank+"_cut_stage",0)==0 else 1.0
				var acting := entry*(1.0-smoothstep(0.52,0.72,age))
				for j in range(1,4):
					var offset := (passive[base+j]-passive[base]).lerp(take[base+j]-take[base],acting)
					main[base+j] = shoulder+offset
				main[base] = shoulder
			return main
	return _arms(a,pictured_phase)

static func _held_pose(a: Dictionary,hand: String) -> String:
	var form := Gunner.active_form(a,hand)
	if form=="": return a.get(hand,"")
	return "Lightning" if form=="Handgun" else "Egret"

static func _arms(a: Dictionary, pictured_phase: float, cut_bank := "main") -> PackedVector3Array:
	var main := _held_pose(a,"main")
	var sub := _held_pose(a,"sub")
	if main!="Kogetsu" and sub!="Kogetsu" and main not in Rifles and sub not in Rifles:
		return PackedVector3Array()
	var profile := "rifle"
	var bank := "main" if main in Rifles else "sub"
	if main=="Kogetsu" or sub=="Kogetsu":
		profile = "double_blade" if main==sub else "blade"
		bank = "main" if main=="Kogetsu" else "sub"
		if main==sub:
			bank = cut_bank
	var flip := Hands.index_for(bank,a.get("main_on_left",false))==0
	var track := profile+"_left" if flip else profile
	var clock: float = a.get("pose_clock",0.0)
	var idle: PackedVector3Array = Tracks.tracks[track+"_idle"][0]
	var pose := idle.duplicate()
	var age: float = clock-float(a.get(bank+"_cut_at",-INF))
	var bearing := 0.0
	var pitch: float = a.get("aim_pitch",0.0) if profile=="rifle" else 0.0
	var cutting := profile!="rifle" and age>=0.0 and age<0.72
	if cutting:
		var stage: int = a.get(bank+"_cut_stage",0)
		var cuts: Array = Tracks.tracks[track+"_cut"+str(stage)]
		# The opener's hilt can traverse its own arm span between 20 Hz
		# samples. Its cache follows each physics tick through release.
		var sample_hz := 60.0 if stage==0 else 20.0
		pose = sample(cuts,age*sample_hz)
		var extended := smoothstep(1.78,2.02,float(a.get(bank+"_cut_range",0.0)))
		if extended>0.0:
			var long := sample(Tracks.tracks["long_"+track+"_cut"+str(stage)],age*sample_hz)
			for i in pose.size():
				pose[i] = pose[i].lerp(long[i],extended)
		var last: float = float(cuts.size()-1)/sample_hz
		if age>last:
			for i in pose.size():
				pose[i] = pose[i].lerp(idle[i],smoothstep(last,0.72,age))
		var facing: Vector2 = a.get("facing",Vector2.UP)
		var heading: Vector2 = a.get(bank+"_cut_direction",facing)
		bearing = -facing.angle_to(heading)
		pitch = a.get(bank+"_cut_pitch",0.0)
		if not a.get(bank+"_cut_guard",{}).is_empty():
			# A blocked strike bends the attacking arm before it reaches the
			# panel. Preserve the shoulder and share the checked wrist with hits.
			var arm := 0 if flip else 4
			var side := -1.0 if flip else 1.0
			var brace := smoothstep(0.07,0.19,age)*(1.0-smoothstep(0.24,0.37,age))
			var shoulder := pose[arm]
			var wrist := shoulder+Vector3(side*0.17,-0.17,-0.14)
			var elbow := shoulder+Vector3(side*0.21,-0.12,0.07)
			var grip := wrist+Vector3(-side*0.018,-0.024,-0.038)
			pose[arm+1] = pose[arm+1].lerp(elbow,brace)
			pose[arm+2] = pose[arm+2].lerp(wrist,brace)
			pose[arm+3] = pose[arm+3].lerp(grip,brace)
	else:
		_locomotion_arms(pose,track,a,pictured_phase)
	var result := PackedVector3Array()
	result.resize(pose.size())
	for i in pose.size():
		var point := pose[i]
		var root := Vector3(0,1.24,0)
		result[i] = root+(point-root).rotated(Vector3.RIGHT,pitch).rotated(Vector3.UP,bearing)
	var travelling: bool = a.get("gait_velocity",Vector2.ZERO)!=Vector2.ZERO or a.get("air_height",0.0)>0.0
	if cutting and travelling:
		_cut_body(a,bank,result)
	if cutting and age>0.54 and (travelling or not is_zero_approx(bearing) or not is_zero_approx(pitch)):
		# Restore the current stride and aim during the release. At the last
		# cached frame a moving player may be on either half of a step.
		var destination := idle.duplicate()
		_locomotion_arms(destination,track,a,pictured_phase)
		var release := smoothstep(0.54,0.72,age)
		for i in result.size():
			result[i] = result[i].lerp(destination[i],release)
	for role: String in ["main","sub"]:
		var rifle := main if role=="main" else sub
		if rifle not in Rifles:
			continue
		var side := Hands.index_for(role,a.get("main_on_left",false))
		var paired: String = sub if role=="main" else main
		var independent := paired=="Kogetsu" or paired in Rifles
		var rifle_aim := Basis(Vector3.RIGHT,float(a.get("aim_pitch",0.0)))
		if independent:
			var ready: PackedVector3Array = Tracks.tracks["rifle_left_idle" if side==0 else "rifle_idle"][0]
			_layer_arm(result,side,ready,1.0,rifle_aim)
		if rifle in ["Egret","Ibis"] and Gunner.active_form(a,role)=="" and a.get(role+"_held_gun","")=="" and not a.get("dashing",false) and not a.get("swimming",false):
			# The source carry was baked below the dressed eye. Shoulder
			# the optic using the same palm targets for field rays and skin.
			var hold := (1.-smoothstep(.25,2.8,Vector2(a.get("gait_velocity",Vector2.ZERO)).length()))*(1.-smoothstep(.0,.12,float(a.get("air_height",0.))))
			var shift := rifle_aim*Vector3(.008 if side==0 else .037,.072 if side==0 else .057,-.052)*hold
			for arm in 2:
				if arm!=side and independent: continue
				var offset := arm*4
				result[offset+1]+=shift*.45
				result[offset+2]+=shift
				result[offset+3]+=shift
		if a.get(role+"_held_gun","")=="Handgun" or Gunner.active_form(a,role)=="Handgun":
			# The captured rifle carry places the support palm under its fore-end.
			# Bring both palms to the shorter prop's grip, preserving the elbow bends.
			var flank := -1.0 if side==0 else 1.0
			var hand := side*4
			var reach := rifle_aim*Vector3(-flank*0.047,-0.048,-0.178)
			result[hand+1] += reach*0.44
			result[hand+2] += reach
			result[hand+3] += reach
			if not independent:
				var support := (1-side)*4
				var seat := result[hand+3]+rifle_aim*Vector3(-flank*0.049,-0.021,-0.010)-result[support+3]
				result[support+1] += seat*0.44
				result[support+2] += seat
				result[support+3] += seat
		var elapsed := clock-float(a.get(role+"_rifle_at",-INF))
		if elapsed<0.0 or elapsed>=0.27 or a.get(role+"_trigger","")!=a.get(role,""):
			continue
		var recoil := smoothstep(0.0,0.035,elapsed)*(1.0-smoothstep(0.042,0.27,elapsed))
		var amount := 0.076 if rifle=="Ibis" else (0.032 if rifle=="Lightning" else 0.052)
		var shift := rifle_aim*Vector3(0,0.29,1)*amount*recoil
		for arm in 2:
			if arm!=side and independent:
				continue
			var base := arm*4
			result[base+1] += shift*0.70
			result[base+2] += shift
			result[base+3] += shift
	# A two-arm weapon take supplies the base stance. The other trigger can
	# still perform its own gesture, including while the weapon is in motion.
	var other := "sub" if bank=="main" else "main"
	var support := Hands.index_for(other,a.get("main_on_left",false))
	# Give the returning sword room past the bracing sleeve.
	var guard_aim := Basis(Vector3.UP,0.48 if support==0 else -0.48) if profile=="blade" else Basis.IDENTITY
	_overlay_hand_gesture(result,a,other,support,guard_aim)
	return result

static func _overlay_hand_gesture(result: PackedVector3Array,a: Dictionary,other: String,support: int,guard_aim: Basis) -> void:
	var clock: float = a.get("pose_clock",0.0)
	var gesture: String = a.get(other,"")
	var since_guard := clock-float(a.get(other+"_guard_seen",-INF))
	if gesture=="Shield" and since_guard<0.15:
		var raised := smoothstep(0.0,0.12,clock-float(a[other+"_guard_opened"]))
		var lowered := smoothstep(0.0,0.15,since_guard)
		var guard: PackedVector3Array = Tracks.tracks["blade_left_guard" if support==1 else "blade_guard"][0]
		_layer_arm(result,support,guard,raised*(1.0-lowered),guard_aim)
	elif gesture in Catalog.SHOOTERS:
		_layer_shooter(result,a,other,support,gesture,Hands.cube_hold(a,other),clock-float(a.get(other+"_cast_at",-INF)))
	elif a.get(other+"_trigger","")==gesture:
		var age_cast := clock-float(a.get(other+"_cast_at",-INF))
		if gesture=="Spider" and age_cast>=0.0 and age_cast<0.46:
			_cast_wire(result,support,age_cast,a[other+"_cast_direction"],a.facing)
		elif age_cast>=0.0 and age_cast<0.6 and gesture=="Escudo":
			var frames: Array = Tracks.tracks["cast_"+gesture+("_left" if support==0 else "")]
			var duration := float(frames.size()-1)/30.0
			var weight := smoothstep(0.0,0.075,age_cast)*(1.0-smoothstep(duration-0.12,duration,age_cast))
			var direction: Vector3 = a[other+"_cast_direction"]
			var facing: Vector2 = a.facing
			var yaw := -facing.angle_to(Vector2(direction.x,direction.z))
			var aim := Basis(Vector3.UP,yaw)
			_layer_arm(result,support,sample(frames,age_cast*30.0),weight,aim)

# Standalone offhand gestures have no two-handed weapon stance to supply arm
# points. Anchor the same captured gesture at the rebounding shoulder for hits
# and for the dressed sleeve. The unused hand continues the airborne performance.
static func rebound_gestures(a: Dictionary,held: Vector2) -> PackedVector3Array:
	var points: PackedVector3Array = Tracks.tracks["cast_Asteroid"][0].duplicate()
	var left_cast: PackedVector3Array = Tracks.tracks["cast_Asteroid_left"][0]
	for j in range(4,8): points[j] = left_cast[j]
	for side in 2:
		if held[side]<=0.0: continue
		var bank := Hands.role_at(side,a.get("main_on_left",false))
		_overlay_hand_gesture(points,a,bank,side,Basis.IDENTITY)
	return points

static func _locomotion_arms(pose: PackedVector3Array, track: String, a: Dictionary, pictured_phase: float) -> void:
	if track.begins_with("rifle") and a.get("dashing",false):
		var facing: Vector2 = a.get("facing",Vector2.UP)
		var direction: Vector2 = a.dash_dir
		var across := direction.dot(Vector2(-facing.y,facing.x))
		var front := direction.dot(facing)
		var name_ := "left_" if track=="rifle_left" else "right_"
		if absf(across)>absf(front):
			name_ += "right" if across>0.0 else "left"
		else:
			name_ += "front" if front>=0.0 else "back"
			if int(a.get("dash_serial",1))%2==0: name_ += "_other"
		var captured := sample(RifleDash.tracks[name_],clampf(float(a.dash_phase)*17.0-1.0,0.0,16.0))
		for i in pose.size():
			pose[i] = captured[i]
		return
	var velocity: Vector2 = a.get("gait_velocity",Vector2.ZERO)
	var effort := smoothstep(0.15,2.75,velocity.length())
	if effort>0.0:
		var phase: float = a.get("gait_phase",0.0) if pictured_phase<0.0 else pictured_phase
		var jog := jog_pose(track+"_run_",velocity,a.get("facing",Vector2.UP),phase)
		for i in pose.size():
			pose[i] = pose[i].lerp(jog[i],effort)
	if a.has("flight_lead") and a.air_height>0.0:
		blend_flight(pose,track,a)

static func _layer_arm(pose: PackedVector3Array, side: int, action: PackedVector3Array, weight: float, aim := Basis.IDENTITY) -> void:
	var base := side*4
	for j in range(1,4):
		var reach := aim*(action[base+j]-action[base])
		pose[base+j] = pose[base+j].lerp(pose[base]+reach,weight)

# Place the same elbow, wrist and palm for rendering and hit detection. Draw
# the hand toward the ribs, extend it to the anchor, then resume the base pose.
static func _cast_wire(pose: PackedVector3Array, side: int, age: float, direction: Vector3, facing: Vector2) -> void:
	var base := side*4
	var sign_x := -1.0 if side==0 else 1.0
	var planar := Vector2(direction.x,direction.z)
	var aim := Vector3(planar.dot(Vector2(-facing.y,facing.x)),direction.y,-planar.dot(facing)).normalized()
	var reach := smoothstep(0.074,0.17,age)
	var chamber := Vector3(sign_x*0.085,-0.16,0.055)
	var hand := chamber.slerp(aim*0.478,reach)
	var axis := hand.normalized() if hand.length_squared()>0.000001 else chamber.normalized()
	var upper := pose[base].distance_to(pose[base+1])
	var lower := pose[base+1].distance_to(pose[base+2])
	var forward := clampf(hand.length(),absf(upper-lower)+0.001,upper+lower-0.001)
	hand = axis*forward
	var along := (upper*upper-lower*lower+forward*forward)/(2.0*forward)
	var pole := Vector3(sign_x*0.55,-0.52,0.64).slide(axis).normalized()
	var elbow := axis*along+pole*sqrt(maxf(0.0,upper*upper-along*along))
	var palm := hand+aim*pose[base+2].distance_to(pose[base+3])
	var weight := smoothstep(0.0,0.070,age)*(1.0-smoothstep(0.285,0.46,age))
	pose[base+1] = pose[base+1].lerp(pose[base]+elbow,weight)
	pose[base+2] = pose[base+2].lerp(pose[base]+hand,weight)
	pose[base+3] = pose[base+3].lerp(pose[base]+palm,weight)

static func sample(frames: Array,time: float,wrap := false) -> PackedVector3Array:
	var low := clampi(floori(time),0,frames.size()-1)
	var high := (low+1)%frames.size() if wrap else mini(low+1,frames.size()-1)
	var weight := clampf(time-low,0.0,1.0)
	var result: PackedVector3Array = frames[low].duplicate()
	for i in result.size():
		result[i] = result[i].lerp(frames[high][i],weight)
	return result

static func jog_pose(path: String,velocity: Vector2,facing: Vector2,phase: float) -> PackedVector3Array:
	var sector := fposmod(facing.angle_to(velocity)*8.0/TAU,8.0)
	var first := floori(sector)
	var time := fposmod(phase,1.0)*24.0
	var pose := sample(Tracks.tracks[path+HEADINGS[first%8]],time,true)
	var weight := sector-first
	if weight>0.001:
		var next := sample(Tracks.tracks[path+HEADINGS[(first+1)%8]],time,true)
		for i in pose.size():
			pose[i] = pose[i].lerp(next[i],weight)
	return pose

static func blend_flight(pose: PackedVector3Array,track: String,a: Dictionary) -> void:
	var flight: Array = Tracks.tracks[track+"_"+a.flight_take+"_"+str(a.flight_lead)]
	var t := clampf(0.5-0.5*float(a.vertical_speed)/a.flight_start_speed,0.0,1.0)
	var bound := sample(flight,t*(flight.size()-1))
	var weight := smoothstep(0.0,0.15,a.air_height)
	for i in pose.size():
		pose[i] = pose[i].lerp(bound[i],weight)

static func placement(model: Dictionary,actor: Dictionary) -> Transform3D:
	var facing: Vector2 = actor.get("facing",Vector2.UP)
	var basis := Basis(Vector3.UP,atan2(-facing.x,-facing.y)).scaled(Vector3.ONE*model.body.scale.y)
	return Transform3D(basis,model.root.global_position)

## During a cut the boots, belt and head move in the same take as the sword.
## The last three points follow the centers of the head, jacket and pelvis.
static func cut_body(a: Dictionary) -> PackedVector3Array:
	var bank := fitted_bank(a)
	if bank.is_empty():
		return base_cut_body(a)
	if a.get(bank+"_cut_stage",0)>0 and not a.get(bank+"_cut_planted",true):
		return base_cut_body(a)
	var pose := fitted_frame(a,bank,true)
	pose.resize(11)
	var travel := fitted_travel(a)
	if travel>0.0:
		var moving := _cut_body(a,bank)
		if moving.is_empty():
			moving = stride_legs(a)
		var frame := hip_frame(pose,moving)
		for i in 8:
			pose[i] = pose[i].lerp(moving[i],travel)
		for i in range(8,11):
			pose[i] = pose[i].lerp(frame*pose[i],travel)
	return pose

static func fitted_bank(a: Dictionary) -> String:
	var clock: float = a.get("pose_clock",0.0)
	var selected := ""
	for bank: String in ["main","sub"]:
		if a.get(bank,"")!="Kogetsu" or not a.has(bank+"_cut_at"):
			continue
		var age := clock-float(a[bank+"_cut_at"])
		var stage: int = a.get(bank+"_cut_stage",0)
		if age<0.0 or age>=(Opener.END if stage==0 else 0.83):
			continue
		if not selected.is_empty():
			return ""
		selected = bank
	if selected.is_empty() or a.get(selected+"_senku",false):
		return ""
	return selected

static func fitted_frame(a: Dictionary,bank: String,body: bool) -> PackedVector3Array:
	var side := Hands.index_for(bank,a.get("main_on_left",false))
	var track := "double_blade" if a.get("main","")==a.get("sub","") else "blade"
	if side==0:
		track += "_left"
	var stage: int = a.get(bank+"_cut_stage",0)
	track += ("_fitted_body_cut" if body else "_fitted_cut")+str(stage)
	var frame := 60.0*(float(a.get("pose_clock",0.0))-float(a[bank+"_cut_at"]))
	# The compact chamber starts on the actor's actual resting shoulder. Both
	# stances converge on the same native R1 pose before the scored cut.
	if stage==0 and frame<9.0 and Hands.resting_support(a.get("id",0))>0.0:
		track += "_other_stance"
	var sample_frame := frame if stage==0 or frame<9.0 else 9.0+(frame-9.0)/3.0
	var result := sample(Tracks.tracks[track],sample_frame)
	var reach := smoothstep(1.80,2.04,float(a.get(bank+"_cut_range",0.0)))
	if reach>0.0:
		var extended := sample(Tracks.tracks["long_"+track],sample_frame)
		for i in result.size():
			result[i] = result[i].lerp(extended[i],reach)
	if stage==1 and frame<18.0:
		# Physics accepts links on discrete ticks. Half a rotation of the
		# returning wrist can lie between two otherwise similar starts.
		var delay := clampf(float(a.get(bank+"_cut_link_age",0.45))*60.0-27.0,0.0,13.0)
		var ticks := roundi(delay)
		var other_stance := not body and Hands.resting_support(a.get("id",0))>0.0
		if ticks>0 or other_stance:
			var name_ := track+"_late"+str(ticks)+("_other_stance" if other_stance else "")
			var delayed := sample(Tracks.tracks[name_],frame)
			if reach>0.0:
				var extended := sample(Tracks.tracks["long_"+name_],frame)
				for j in delayed.size():
					delayed[j] = delayed[j].lerp(extended[j],reach)
			var weight := 1.0-smoothstep(15.0,18.0,frame)
			for j in result.size():
				result[j] = result[j].lerp(delayed[j],weight)
	var facing: Vector2 = a.get("facing",Vector2.UP)
	var heading: Vector2 = a.get(bank+"_cut_direction",facing)
	var guard: Dictionary = a.get(bank+"_cut_guard",{})
	if stage==0 and not guard.is_empty():
		var age := frame/60.0
		var body_rules: Script = load("res://battle_frontend/trion_body.gd")
		var scale_y: float = body_rules.height_scale(a)
		var yaw := Basis(Vector3.UP,atan2(-heading.x,-heading.y))
		var advance := 0.25*reach*smoothstep(0.035,0.19,age)*(1.0-smoothstep(0.30,0.65,age))
		var placement := Vector3(a.pos.x,a.get("elevation",0.0)+0.003-body_rules.posture_drop(a),a.pos.y)
		var origin := Transform3D(yaw.scaled(Vector3.ONE*scale_y),placement+yaw*Vector3.FORWARD*advance)
		var signature := [origin,side,guard.center,guard.normal,guard.radius]
		if guard.get("body_pose_signature",[])!=signature:
			guard.body_pose_signature = signature
			guard.body_pose_stop = Opener.first_panel_time(origin,side,guard)
		var stop: float = guard.body_pose_stop
		var i := clampi(floori(frame),0,Opener.CLOCK.size()-1)
		var source := lerpf(Opener.CLOCK[i],Opener.CLOCK[mini(i+1,Opener.CLOCK.size()-1)],clampf(frame-i,0.0,1.0))
		var blocked := stop*(1.0-smoothstep(0.255,0.745,age))
		if stop>=0.0 and blocked<source:
			var type := "blade_left" if side==0 else "blade"
			var raw := sample(Tracks.tracks[type+("_fitted_body_native" if body else "_fitted_native")],blocked*240.0)
			var underlying := base_cut_body(a) if body else base_arms(a)
			if underlying.is_empty():
				underlying = Tracks.tracks[type+"_body_idle"][0]
			var mix := smoothstep(0.0,0.11,age)*(1.0-smoothstep(0.66,Opener.END,age))
			for j in (11 if body else 8):
				result[j] = underlying[j].lerp(raw[j]+Vector3.FORWARD*advance/scale_y,mix)
	if stage==0 and not facing.is_equal_approx(heading):
		var age := frame/60.0
		var mix := smoothstep(0.0,0.11,age)*(1.0-smoothstep(0.66,Opener.END,age))
		var turn := Basis(Vector3.UP,-facing.angle_to(heading)*mix)
		for i in (11 if body else 8):
			result[i] = turn*result[i]
		if body:
			var old := Basis(result[11],result[12],result[11].cross(result[12])).orthonormalized()
			var moved := turn*old
			result[11] = moved.x
			result[12] = moved.y
			result[13] = turn*result[13]
	return result

static func fitted_travel(a: Dictionary) -> float:
	var velocity: Vector2 = a.get("gait_velocity",Vector2.ZERO)
	return maxf(smoothstep(0.15,2.75,velocity.length()),smoothstep(0.0,0.15,float(a.get("air_height",0.0))))

static func hip_frame(standing: PackedVector3Array, moving: PackedVector3Array) -> Transform3D:
	var across := standing[0].direction_to(standing[4])
	var rotation := Basis(Quaternion(across,moving[0].direction_to(moving[4])))
	var pivot := (standing[0]+standing[4])*0.5
	return Transform3D(rotation,(moving[0]+moving[4])*0.5-rotation*pivot)

static func pelvis_from_hips(moving: PackedVector3Array) -> Transform3D:
	var across := moving[0].direction_to(moving[4])
	var back := across.cross(Vector3.UP).normalized()
	var belt := Basis(across,back.cross(across),back)
	return Transform3D(belt,(moving[0]+moving[4])*0.5-belt*Vector3(0,0.855,0.010))

static func base_cut_body(a: Dictionary) -> PackedVector3Array:
	if preload("res://battle_frontend/dual_gun_pose.gd").active(a):
		return preload("res://battle_frontend/dual_gun_pose.gd").volumes(a,true)
	var main: String = a.get("main","")
	var sub: String = a.get("sub","")
	if main!="Kogetsu" and sub!="Kogetsu":
		return PackedVector3Array()
	var bank := "main" if main=="Kogetsu" else "sub"
	if main==sub:
		var clock: float = a.get("pose_clock",0.0)
		var main_age := clock-float(a.get("main_cut_at",-INF))
		var sub_age := clock-float(a.get("sub_cut_at",-INF))
		if sub_age>=0.0 and sub_age<0.72:
			var sub_pose := _cut_body(a,"sub")
			if main_age<0.0 or main_age>=0.72:
				return sub_pose
			var main_pose := _cut_body(a,"main")
			var share := Hands.cut_share(sub_age,main_age)
			for i in main_pose.size():
				main_pose[i] = main_pose[i].lerp(sub_pose[i],share)
			return main_pose
	return _cut_body(a,bank)

static func _cut_body(a: Dictionary, bank: String, arms_to_place := PackedVector3Array()) -> PackedVector3Array:
	var age := float(a.get("pose_clock",0.0))-float(a.get(bank+"_cut_at",-INF))
	if age<0.0 or age>=0.72:
		return PackedVector3Array()
	var track := "double_blade" if a.get("main","")==a.get("sub","") else "blade"
	if Hands.index_for(bank,a.get("main_on_left",false))==0:
		track += "_left"
	var stage: int = a.get(bank+"_cut_stage",0)
	var suffix := "_body_cut"+str(stage)
	var sample_hz := 60.0 if stage==0 else 20.0
	var cuts: Array = Tracks.tracks[track+suffix]
	var idle: PackedVector3Array = Tracks.tracks[track+"_body_idle"][0]
	var pose := sample(cuts,age*sample_hz)
	var extended := smoothstep(1.78,2.02,float(a.get(bank+"_cut_range",0.0)))
	if extended>0.0:
		var long_pose := sample(Tracks.tracks["long_"+track+suffix],age*sample_hz)
		for i in pose.size():
			pose[i] = pose[i].lerp(long_pose[i],extended)
	var last := float(cuts.size()-1)/sample_hz
	var recovery := smoothstep(last,0.72,age) if last<0.72 else 0.0
	var facing: Vector2 = a.get("facing",Vector2.UP)
	var heading: Vector2 = a.get(bank+"_cut_direction",facing)
	var bearing := -facing.angle_to(heading)
	var velocity: Vector2 = a.get("gait_velocity",Vector2.ZERO)
	var effort := smoothstep(0.15,2.75,velocity.length())
	var flight := smoothstep(0.0,0.15,float(a.get("air_height",0.0)))
	var moving := maxf(effort,flight)
	var transfer := (pose[11]*Hands.cut_transfer_weight(effort,flight)+pose[12]).rotated(Vector3.UP,bearing)*(1.0-recovery)
	pose.resize(11)
	for i in 11:
		pose[i] = idle[i]+(pose[i]-idle[i]).rotated(Vector3.UP,bearing)*(1.0-recovery)
	if moving>0.0:
		var stride := stride_legs(a)
		# Grounded ankles stay in the stride. Airborne ankles are carried
		# with the belt, so their local flight pose follows the cut.
		var hips := (stride[0]+stride[4])*0.5+transfer
		var stride_across := stride[4]-stride[0]
		var cut_across := pose[4]-pose[0]
		var turn_weight := (1.0-0.54*effort)*(1.0-flight)*(1.0-smoothstep(0.36,0.72,age))
		var across := stride_across.slerp(cut_across,turn_weight)
		var drop := 0.0
		if flight<1.0:
			for side in 2:
				var ankle := stride[side*4+2]
				if ankle.y>0.12:
					continue
				var hip := hips+across*(float(side)-0.5)
				var reach_y := sqrt(maxf(0.0,0.7412*0.7412-Vector2(hip.x-ankle.x,hip.z-ankle.z).length_squared()))
				drop = maxf(drop,hip.y-ankle.y-reach_y)
		hips.y -= minf(drop,0.15)*(1.0-flight)
		var pelvis := hips+Vector3.UP*0.055
		var correction := (pelvis-pose[10])*moving
		# The baked arm action was recorded from a standing lunge. A running
		# or airborne cut carries both shoulder sockets with the moving belt.
		if not arms_to_place.is_empty():
			for i in arms_to_place.size():
				arms_to_place[i] += correction
			return arms_to_place
		for center in range(8,11):
			pose[center] += correction
		var pole := Vector3.UP.cross(across).normalized()
		for side in 2:
			var base := side*4
			var hip := hips+across*(float(side)-0.5)
			var ankle := stride[base+2]+transfer*flight
			var axis := hip.direction_to(ankle)
			var length := clampf(hip.distance_to(ankle),0.077,0.754)
			var along := (0.4152*0.4152-0.34*0.34+length*length)/(2.0*length)
			var knee := hip+axis*along+pole.slide(axis).normalized()*sqrt(maxf(0.0,0.4152*0.4152-along*along))
			var leg := [hip,knee,ankle,ankle+stride[base+3]-stride[base+2]]
			for joint in 4:
				pose[base+joint] = pose[base+joint].lerp(leg[joint],moving)
	return pose

static func legs(a: Dictionary) -> PackedVector3Array:
	var cut := cut_body(a)
	return stride_legs(a) if cut.is_empty() else cut.slice(0,8)

static func stride_legs(a: Dictionary,pictured_phase := -1.0) -> PackedVector3Array:
	var main := _held_pose(a,"main")
	var sub := _held_pose(a,"sub")
	var profile := "free"
	var bank := "main"
	if main=="Kogetsu" or sub=="Kogetsu":
		profile = "double_blade" if main==sub else "blade"
		bank = "main" if main=="Kogetsu" else "sub"
	elif main in Rifles or sub in Rifles:
		profile = "rifle"
		bank = "main" if main in Rifles else "sub"
	var mirror := false
	var track := "free_feet_front" if profile=="free" else profile+("_left" if Hands.index_for(bank,a.get("main_on_left",false))==0 else "")+"_feet"
	var idle: PackedVector3Array = Tracks.tracks[track][0]
	var direction: Vector2 = a.get("dash_dir",Vector2.ZERO) if a.get("dashing",false) else a.get("gait_velocity",Vector2.ZERO)
	var result := idle.duplicate()
	if mirror:
		for i in result.size():
			result[i] = idle[(i+4)%8]*Vector3(-1,1,1)
	if a.has("flight_lead") and a.air_height>0.0:
		var equipped := profile
		if profile!="free" and Hands.index_for(bank,a.get("main_on_left",false))==0:
			equipped += "_left"
		blend_flight(result,equipped+"_legs",a)
		return result
	if direction.length_squared()<0.01:
		return result
	var facing: Vector2 = a.get("facing",Vector2.UP)
	var dash: bool = a.get("dashing",false)
	var running: PackedVector3Array
	if dash:
		var front := direction.dot(facing)
		var across := direction.dot(Vector2(-facing.y,facing.x))
		var time := clampf(float(a.get("dash_phase",0.0))*17.0-1.0,0.0,16.0)
		running = sample(Tracks.tracks["feet_dash_"+("front" if front>=0.0 else "back")],time)
		# Forward/backward dodges alternate their leading boot.
		if int(a.get("dash_serial",1))%2==0:
			var mirrored := running.duplicate()
			for i in running.size():
				running[i] = mirrored[(i+4)%8]*Vector3(-1,1,1)
		if absf(across)>0.001:
			var side := sample(Tracks.tracks["feet_dash_"+("right" if across>=0.0 else "left")],time)
			var weight := absf(across)/(absf(across)+absf(front))
			for i in running.size():
				running[i] = running[i].lerp(side[i],weight)
	else:
		running = jog_pose("feet_jog_",direction,facing,a.get("gait_phase",0.0) if pictured_phase<0.0 else pictured_phase)
	var effort := 1.0 if dash else smoothstep(0.18,2.8,direction.length())
	for i in result.size():
		result[i] = result[i].lerp(running[i],effort)
	return result

static func ground_pad_active(a: Dictionary,clock: float) -> bool:
	return a.get("pad_ground_slide",false) and a.get("pad_ground_action",false) and clock<float(a.get("pad_steer_at",-INF))

static func stride(a: Dictionary,displacement: Vector2,dt: float,pad_stride := false) -> void:
	var velocity: Vector2 = a.get("gait_velocity",Vector2.ZERO)
	velocity = velocity.lerp(displacement/maxf(0.00001,dt),1.0-exp(-dt*12.0))
	a.gait_velocity = velocity
	if displacement.is_zero_approx():
		a.gait_still = float(a.get("gait_still",1.0))+dt
		return
	if float(a.get("air_height",0.0))>0.0:
		return
	var facing: Vector2 = a.get("facing",Vector2.UP)
	var forward := smoothstep(0.53,0.93,velocity.normalized().dot(facing))
	var phase: float = a.get("gait_phase",0.0)
	if a.get("gait_still",1.0)>=0.15 and absf(velocity.normalized().dot(facing))>0.75:
		var side := -1
		if a.get("main","")=="Kogetsu" or a.get("sub","")=="Kogetsu":
			var bank := "main" if a.get("main","")=="Kogetsu" else "sub"
			side = 1 if Hands.index_for(bank,a.get("main_on_left",false))==0 else -1
		phase = 0.1 if side*velocity.dot(facing)>=0.0 else 0.6
	# Pad propulsion plays the measured ground stride faster as the body
	# travels. Its planted ankle has exactly the reach of the baked performance.
	var speed := minf(velocity.length(),BAKED_JOG_SPEED) if pad_stride else velocity.length()
	var run := smoothstep(0.15,2.75,speed)
	var length := lerpf(1.12,clampf(1.15+0.23*speed,1.3,2.91),run)
	length = lerpf(length,clampf(1.26+speed*0.31,1.32,3.52),forward*run)
	# The transferred crouch walks move the support ankle roughly 0.73 m per half-cycle.
	length = lerpf(length,1.46,float(a.get("crouch_amount",0.0)))
	a.gait_phase = fposmod(phase+displacement.length()/length,1.0)
	a.gait_still = 0.0

# Keep the authored roll of the grip and weapon. Solve the two rigid sleeve
# sections against the same palm used by flight and the shoulder reticle.
static func fit_arms(model: Dictionary,actor: Dictionary,bracing := -1) -> void:
	var rifle_dash: bool = model.motion.dash_clip!=null and (model.rifles[0].visible or model.rifles[1].visible) and not (model.swords[0].visible or model.swords[1].visible)
	# The dash performer already carries the equipped rifle and places its
	# support hand on the fore-end. Keep that live fit (including aim/recoil).
	if rifle_dash and (bracing>=0 or (model.rifles[0].visible and model.rifles[1].visible)):
		return
	var pictured := actor
	for i in 2:
		var role := Hands.role_at(i,actor.get("main_on_left",false))
		if actor.get(role,"")=="Kogetsu" and actor.has(role+"_cut_at") and model.motion.ages[i]<0.78:
			# Animation previews can advance without a physics tick. A normal
			# frame uses the interpolated physics age tracked by the same solver.
			pictured = actor.duplicate()
			pictured.pose_clock = actor[role+"_cut_at"]+model.motion.ages[i]
			break
	var points := base_arms(pictured,model.motion.phase)
	var rebound_held := Vector2.ONE
	if points.is_empty():
		var field := preload("res://battle_frontend/field_performance.gd")
		if not field.performing_pad(actor): return
		rebound_held = field._held_weights(actor,{"pad":true})
		if rebound_held==Vector2.ZERO: return
		points = rebound_gestures(pictured,rebound_held)
	var frame := placement(model,actor)
	for i in 2:
		if rebound_held[i]<=0.0: continue
		if model.motion.swap_blend[i]>0.0 or (rifle_dash and model.rifles[i].visible):
			continue
		# The free hand can follow the live airborne pose through the full
		# ascent instead of being pulled onto a fixed-height jump sample.
		if actor.get("air_height",0.0)>0.0 and model.swords[1-i].visible and not model.swords[i].visible and not model.rifles[i].visible and bracing!=i and maxf(model.motion.actions[i],model.motion.actions[1-i])<0.001:
			continue
		var offset := i*4
		var upper: Node3D = model.arms[i]
		var elbow: Node3D = model.elbows[i]
		var wrist: Node3D = model.wrists[i]
		var glove: MeshInstance3D = model.gloves[i]
		var rotation := wrist.global_basis
		var palm_offset := glove.to_global(glove.get_aabb().get_center())-wrist.global_position
		var shoulder_target: Vector3 = frame*points[offset]
		var carry := Vector3.ZERO
		if model.swords[i].visible or (model.swords[1-i].visible and model.motion.actions[i]<0.001):
			# The fitted jacket and clavicle follow the live spine. A sparse
			# physics sample can guide the hand without unseating its shoulder.
			var difference := shoulder_target-upper.global_position
			# At rest the cached guard is a single frame. Carry its elbow and
			# wrist with the breathing chest instead of pinning them in space.
			var resting: float = (1.0-model.motion.effort)*(1.0-model.motion.air_mix)*(1.0-maxf(model.motion.actions[0],model.motion.actions[1]))
			carry = -difference.limit_length(0.035*model.body.scale.y)*resting
			difference += carry
			upper.global_position += difference.limit_length(0.014*model.body.scale.y)
		else:
			upper.global_position = shoulder_target
		var goal: Vector3 = frame*points[offset+3]+carry-palm_offset
		var joint_hint: Vector3 = frame*points[offset+1]+carry
		if model.swords[i].visible and model.motion.cut_stage[i]>0 and model.motion.ages[i]<0.08:
			# A held combo can link between two displayed frames. Start the
			# sampled arm where the player last saw its elbow and wrist.
			var entry := smoothstep(0.0,0.08,float(model.motion.ages[i]))
			var scale_y: float = model.body.scale.y
			goal = (upper.global_position+Vector3(model.motion.cut_hand_entry[i])*scale_y).lerp(goal,entry)
			joint_hint = (upper.global_position+Vector3(model.motion.cut_elbow_entry[i])*scale_y).lerp(joint_hint,entry)
		var axis := upper.global_position.direction_to(goal)
		var first := upper.global_position.distance_to(elbow.global_position)
		var second := elbow.global_position.distance_to(wrist.global_position)
		var length := clampf(upper.global_position.distance_to(goal),absf(first-second)+0.001,first+second-0.001)
		var pole := (joint_hint-upper.global_position).slide(axis).normalized()
		if pole.is_zero_approx():
			pole = Vector3.UP.slide(axis).normalized()
		var along := (first*first+length*length-second*second)/(2.0*length)
		var joint := upper.global_position+axis*along+pole*sqrt(maxf(0.0,first*first-along*along))
		var swing := Quaternion(upper.global_position.direction_to(elbow.global_position),upper.global_position.direction_to(joint))
		upper.global_basis = Basis(swing)*upper.global_basis
		swing = Quaternion(elbow.global_position.direction_to(wrist.global_position),elbow.global_position.direction_to(goal))
		elbow.global_basis = Basis(swing)*elbow.global_basis
		wrist.global_basis = rotation
		if model.swords[i].visible:
			model.motion.relax_grip(model,i,true)

# Exact ray-entry time against the capsule swept from joint A to joint B.

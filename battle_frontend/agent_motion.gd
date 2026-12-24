# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const Hands = preload("res://battle_frontend/trigger_hands.gd")
const Catalog = preload("res://battle_frontend/trigger_catalog.gd")
const SOLE_TO_ANKLE := 0.095
const CONTACT_SHADE := preload("res://battle_frontend/boot_contact.gdshader")
const HILT_CANT := 0.46
const BELT := Vector3(0,0.95,0)
const PERFORMANCES: AnimationLibrary = preload("res://battle_frontend/art/agent_performances.res")
const ATHLETE: AnimationLibrary = preload("res://battle_frontend/art/athlete_motion.res")
const ACTION_CLIP := {"Asteroid":"bolt","Viper":"viper","Shield":"shield","Kogetsu":"blade","Spider":"wire","Grasshopper":"leap","Hound":"viper","Escudo":"shield","Meteor":"bolt","Egret":"rifle","Lightning":"rifle","Ibis":"rifle"}
const SWORD_CLIPS := ["blade","blade2","blade3"]
const SWORD_BODIES := ["cut","cut2","cut3"]
const ACTION_TIME := {"Asteroid":0.36,"Viper":0.49,"Shield":0.47,"Kogetsu":0.44,"Spider":0.46,"Grasshopper":0.43,"Hound":0.42,"Escudo":0.52,"Meteor":0.54,"Egret":0.30,"Lightning":0.23,"Ibis":0.46}
# Shoulder-relative wrist and edge keys, mirrored with the wielding hand. Contact
# occurs near 0.49. The hips start unwinding before the wrist crosses the target.
const CUT_TIME := [0.0,0.15,0.25,0.39,0.49,0.61,0.74,0.87,1.0]
# Moments of the cut's clip. Its arm unfolds during 0.33–0.40 of the take.
# Give that passage time on screen and stop before the source returns to idle.
const OPENING_TAKE := [0.0,0.10,0.27,0.338,0.383,0.407,0.435,0.47,0.51]
const CUT_HANDS := [
	[Vector3(-0.034,-0.265,-0.26),Vector3(0.22,-0.19,-0.11),Vector3(0.37,-0.06,0.067),
	Vector3(0.37,-0.005,-0.13),Vector3(0.045,0.005,-0.465),Vector3(-0.24,-0.12,-0.38),
	Vector3(-0.32,-0.19,-0.30),Vector3(-0.30,-0.24,-0.22),Vector3(-0.23,-0.255,-0.15)],
	[Vector3(-0.23,-0.255,-0.15),Vector3(-0.245,-0.255,-0.15),Vector3(-0.28,-0.265,-0.19),
	Vector3(-0.25,-0.30,-0.30),Vector3(-0.095,-0.325,-0.41),Vector3(0.30,-0.065,-0.37),
	Vector3(0.40,0.22,-0.22),Vector3(0.36,0.37,-0.018),Vector3(0.35,0.385,0.025)],
	[Vector3(0.35,0.385,0.025),Vector3(0.34,0.39,0.09),Vector3(0.30,0.395,0.09),
	Vector3(0.23,0.34,-0.19),Vector3(0.038,0.29,-0.40),Vector3(-0.145,0.045,-0.43),
	Vector3(-0.15,-0.15,-0.33),Vector3(-0.15,-0.25,-0.22),Vector3(-0.11,-0.275,-0.18)]]
const CUT_EDGES := [
	[Vector3(-0.16,0.51,-0.85),Vector3(0.43,0.74,-0.39),Vector3(0.76,0.61,0.06),
	Vector3(0.76,0.31,-0.57),Vector3(-0.06,-0.035,-0.998),Vector3(-0.64,-0.22,-0.74),
	Vector3(-0.91,-0.35,-0.21),Vector3(-0.93,-0.36,0.065),Vector3(-0.82,-0.50,0.25)],
	[Vector3(-0.82,-0.50,0.25),Vector3(-0.83,-0.53,0.16),Vector3(-0.85,-0.44,-0.28),
	Vector3(-0.56,-0.22,-0.80),Vector3(-0.015,0.13,-0.99),Vector3(0.65,0.50,-0.58),
	Vector3(0.70,0.68,-0.20),Vector3(0.46,0.80,0.38),Vector3(0.40,0.81,0.43)],
	[Vector3(0.40,0.81,0.43),Vector3(0.33,0.76,0.56),Vector3(0.26,0.69,0.68),
	Vector3(0.30,0.56,-0.78),Vector3(-0.075,-0.22,-0.97),Vector3(-0.37,-0.77,-0.52),
	Vector3(-0.55,-0.80,-0.20),Vector3(-0.61,-0.75,0.09),Vector3(-0.64,-0.73,-0.02)]]
const CUT_SHIFTS := [
	[Vector3(0.01,-0.060,-0.048),Vector3(-0.045,-0.079,-0.055),Vector3(-0.066,-0.102,-0.096),
	Vector3(-0.006,-0.102,-0.222),Vector3(0.064,-0.092,-0.324),Vector3(0.10,-0.087,-0.373),
	Vector3(0.098,-0.090,-0.379),Vector3(0.069,-0.079,-0.352),Vector3(0.038,-0.065,-0.309)],
	[Vector3(0.038,-0.065,-0.309),Vector3(0.058,-0.068,-0.300),Vector3(0.073,-0.072,-0.305),
	Vector3(0.049,-0.079,-0.341),Vector3(-0.019,-0.077,-0.377),Vector3(-0.059,-0.063,-0.386),
	Vector3(-0.075,-0.052,-0.371),Vector3(-0.067,-0.044,-0.348),Vector3(-0.047,-0.040,-0.334)],
	[Vector3(-0.047,-0.040,-0.334),Vector3(-0.060,-0.030,-0.320),Vector3(-0.046,-0.020,-0.319),
	Vector3(0.011,-0.044,-0.341),Vector3(0.067,-0.079,-0.382),Vector3(0.086,-0.102,-0.401),
	Vector3(0.076,-0.108,-0.397),Vector3(0.057,-0.097,-0.368),Vector3(0.039,-0.084,-0.342)]]
# Torso pitch, pelvis yaw, and shoulder yaw relative to the committed bearing.
const CUT_TURNS := [
	[Vector3(-0.13,-0.13,-0.30),Vector3(-0.16,-0.37,-0.73),Vector3(-0.17,-0.44,-0.90),
	Vector3(-0.21,0.02,-0.27),Vector3(-0.26,0.32,0.29),Vector3(-0.27,0.41,0.82),
	Vector3(-0.22,0.37,0.99),Vector3(-0.20,0.27,0.84),Vector3(-0.19,0.22,0.74)],
	[Vector3(-0.19,0.22,0.74),Vector3(-0.23,0.37,0.82),Vector3(-0.31,0.39,0.86),
	Vector3(-0.34,0.045,0.57),Vector3(-0.28,-0.23,-0.09),Vector3(-0.20,-0.43,-0.60),
	Vector3(-0.14,-0.40,-0.87),Vector3(-0.115,-0.35,-0.93),Vector3(-0.10,-0.30,-0.88)],
	[Vector3(-0.10,-0.30,-0.88),Vector3(-0.10,-0.39,-0.92),Vector3(-0.11,-0.42,-0.98),
	Vector3(-0.077,-0.05,-0.65),Vector3(-0.235,0.24,0.01),Vector3(-0.38,0.40,0.51),
	Vector3(-0.42,0.43,0.76),Vector3(-0.38,0.39,0.80),Vector3(-0.29,0.31,0.67)]]
const FREE_HAND := [
	[Vector3(0.035,-0.355,-0.105),Vector3(0.015,-0.31,-0.19),Vector3(-0.055,-0.24,-0.26),
	Vector3(-0.03,-0.245,-0.25),Vector3(0.025,-0.27,-0.18),Vector3(0.070,-0.30,-0.05),
	Vector3(0.062,-0.39,0.065),Vector3(0.055,-0.40,0.062),Vector3(0.048,-0.40,0.044)],
	[Vector3(0.048,-0.40,0.044),Vector3(0.056,-0.38,0.065),Vector3(0.067,-0.34,0.07),
	Vector3(0.09,-0.31,0.068),Vector3(0.055,-0.29,-0.060),Vector3(0.01,-0.29,-0.17),
	Vector3(-0.060,-0.315,-0.21),Vector3(-0.091,-0.33,-0.19),Vector3(-0.092,-0.34,-0.17)],
	[Vector3(-0.092,-0.34,-0.17),Vector3(-0.075,-0.32,-0.18),Vector3(-0.041,-0.30,-0.20),
	Vector3(0.030,-0.25,-0.21),Vector3(0.053,-0.29,-0.11),Vector3(0.07,-0.32,0.01),
	Vector3(0.07,-0.36,0.11),Vector3(0.055,-0.38,0.105),Vector3(0.045,-0.38,0.075)]]
# Rear ankle advance, height and heel roll. The return gathers the rear foot
# beneath the hips so the finisher can push off it.
const CUT_REAR := [
	[Vector3.ZERO,Vector3.ZERO,Vector3(0,0,-0.06),Vector3(0,0,-0.27),Vector3(0,0,-0.47),
	Vector3(0,0,-0.52),Vector3(0,0,-0.40),Vector3(0,0,-0.33),Vector3(0,0,-0.27)],
	[Vector3(0,0,-0.27),Vector3(0.09,0.038,-0.32),Vector3(0.19,0.059,-0.21),
	Vector3(0.28,0.030,-0.11),Vector3(0.31,0.004,-0.04),Vector3(0.31,0,0),
	Vector3(0.31,0,0),Vector3(0.31,0,0),Vector3(0.31,0,0)],
	[Vector3(0.31,0,0),Vector3(0.32,0.030,-0.04),Vector3(0.34,0.044,-0.12),Vector3(0.355,0.012,-0.28),
	Vector3(0.36,0,-0.46),Vector3(0.36,0,-0.52),Vector3(0.36,0,-0.40),Vector3(0.36,0,-0.29),Vector3(0.36,0,-0.18)]]
const PIVOT_SECONDS := 0.13

class Foot:
	var point := Vector3.ZERO
	var takeoff := Vector3.ZERO
	var yaw := 0.0
	var pitch := 0.0
	var toe_roll := 0.0
	var planted := true
	var shadow: MeshInstance3D
	var shading: ShaderMaterial

var feet := [Foot.new(),Foot.new()]
var footfalls: Array[int] = []
var last_lift := 0.0
var land_age := 1.0
var effort := 0.0
var alert := 0.0
var subject: Dictionary
var velocity := Vector2.ZERO
var phase := 0.0
var clock := 0.0
var stopped := 0.0
var start_time := 0.0
var settling := -1
var settle_time := 0.0
var settle_end := Vector3.ZERO
var ages := [1.0,1.0]
var uses := [0,0]
var equipped := ["",""]
var cube_hold := [0.0,0.0]
var swap_blend := [0.0,0.0]
var aim_twist := 0.0
var turn_speed := 0.0
var turn_clip: Animation
var turn_phase := 0.0
var support_side := -1.0
var step_clip: Animation
var dash_clip: Animation
var sprint := 0.0
var forward_gait := 0.0
var retreat_gait := 0.0
var air_height := 0.0
var air_age := 0.0
var air_mix := 0.0
var aerial_lead := 0
var takeoff_speed := 0.0
var flight_phase := 0.0
var landing_reach := 0.0
var air_direction := Vector2.ZERO
var side_clip: Animation
var side_blend := 0.0
var last_lateral := 0.0
var lateral_age := 1.0
var pivot_leg := -1
var pivot_time := 0.0
var pivot_landing := Vector3.ZERO
var pivot_duration := PIVOT_SECONDS
var pivot_phase_offset := 0.0
var pivot_pitch := 0.0
var released_leg := -1
var release_time := 0.0
var support_drop := 0.0
var travel_local := Vector3.ZERO
var momentum := Vector2.ZERO
var lean := Vector2.ZERO
var actions := [0.0,0.0]
var action_sample := [0.0,0.0]
var action_clips: Array[Animation] = [null,null]
var cut_direction: Array[Vector2] = [Vector2.UP,Vector2.UP]
var cut_pitch := [0.0,0.0]
var cut_hold := [0.0,0.0]
var cut_stage := [0,0]
var pictured_cut_hit_at: Array[float] = [-INF,-INF]
var cut_entry: Array[Vector3] = [Vector3.FORWARD,Vector3.FORWARD]
var cut_hand_entry: Array[Vector3] = [Vector3.ZERO,Vector3.ZERO]
var cut_elbow_entry: Array[Vector3] = [Vector3.ZERO,Vector3.ZERO]
var cut_free_entry: Array[Vector3] = [Vector3.ZERO,Vector3.ZERO]
var cut_spine_entry: Array[Quaternion] = [Quaternion.IDENTITY,Quaternion.IDENTITY]
var block_contact: Array[Vector3] = [Vector3.INF,Vector3.INF]
var last_grip: Array[Quaternion] = [Quaternion.IDENTITY,Quaternion.IDENTITY]
var grip_ready := [false,false]
var last_upper: Array[Quaternion] = [Quaternion.IDENTITY,Quaternion.IDENTITY]
var last_sleeve: Array[Quaternion] = [Quaternion.IDENTITY,Quaternion.IDENTITY]
var grip_dt := 0.0
var cut_step := [0.0,0.0]
var cut_step_entry := [0.0,0.0]
var cut_shift: Array[Vector3] = [Vector3.ZERO,Vector3.ZERO]
var cut_shift_entry: Array[Vector3] = [Vector3.ZERO,Vector3.ZERO]
var cut_rear: Array[Vector3] = [Vector3.ZERO,Vector3.ZERO]
var cut_rear_entry: Array[Vector3] = [Vector3.ZERO,Vector3.ZERO]
var wire_entry: Array[Vector3] = [Vector3.ZERO,Vector3.ZERO]
var ground_height: Callable
var previous_impact_damage := 0.0
var impact_age := 1.0
var impact_force := Vector3.ZERO
var impact_turn := 0.0
var impact_strength := 0.0

func reset() -> void:
	subject = {}

func _sole_surface(point: Vector3) -> float:
	var support := float(subject.get("elevation",0.0))-float(subject.get("air_height",0.0))
	var ground_point := Vector2(point.x,point.z)
	var floor_height := float(ground_height.call(ground_point)) if ground_height.is_valid() else support
	# A bridge or awning can have a walkable street beneath it. Close to the
	# actor the simulated support identifies which of the two surfaces is in use.
	if absf(floor_height-support)>0.45 and Vector2(point.x,point.z).distance_to(subject.pos)<0.68:
		return support
	return floor_height

func _ground_ankle(point: Vector3, scale_y: float) -> float:
	var support := float(subject.get("elevation",0.0))-float(subject.get("air_height",0.0))
	return clampf(_sole_surface(point),support-0.16,support+0.10)+0.003+SOLE_TO_ANKLE*scale_y

func _rest(m: Dictionary, side: int, turn_ahead := 0.0, stopping := false) -> Vector3:
	var body: Node3D = m.body
	var flank := -1.0 if side==0 else 1.0
	var pace := 0.0 if stopping else effort
	var braced := maxf(actions[0] if equipped[0]=="Shield" else 0.0,actions[1] if equipped[1]=="Shield" else 0.0)
	var stagger := (0.13 if flank==support_side else -0.145)*(1.0+0.44*braced)*(1.0-pace)
	var rest_width := 0.122+0.034*braced
	if "Kogetsu" in equipped:
		var sword_foot := 1 if equipped[1]=="Kogetsu" else 0
		stagger = (-0.191 if side==sword_foot else 0.142)*(1.0-pace)
		rest_width = 0.176
	var ankle_width := lerpf(0.082,0.132,absf(travel_local.x))
	var offset := Vector3(flank*lerpf(rest_width,ankle_width,pace),0,stagger).rotated(Vector3.UP,body.rotation.y+turn_ahead)
	var p: Vector3 = m.root.global_position + offset*body.scale.y
	p.y = _ground_ankle(p,body.scale.y)
	return p

func _rest_yaw(side: int, heading: float) -> float:
	if "Kogetsu" not in equipped:
		return heading
	var outward := 1.0 if side==0 else -1.0
	var lead := 1 if equipped[1]=="Kogetsu" else 0
	return heading+outward*(0.085 if side==lead else 0.32)

func _reset(m: Dictionary, a: Dictionary, facing_yaw: float, position: Vector2) -> void:
	m.erase("paired_presented_at")
	pictured_cut_hit_at.fill(-INF)
	subject = a
	m.last = position
	velocity = Vector2.ZERO
	momentum = Vector2.ZERO
	lean = Vector2.ZERO
	last_lateral = 0.0
	lateral_age = 1.0
	pivot_leg = -1
	released_leg = -1
	pivot_phase_offset = 0.0
	support_drop = 0.0
	previous_impact_damage = float(a.get("impact_damage",0.0))
	impact_age = 1.0
	impact_force = Vector3.ZERO
	impact_turn = 0.0
	impact_strength = 0.0
	effort = 0.0
	alert = 0.0
	last_lift = float(m.lift)
	air_height = float(a.get("air_height",0.0))
	air_age = 0.0
	air_mix = 0.0
	sprint = 0.0
	land_age = 1.0
	phase = 0.0
	clock = float(a.id)*0.8
	stopped = 1.0
	start_time = 0.0
	settling = -1
	aim_twist = 0.0
	turn_speed = 0.0
	turn_clip = null
	turn_phase = 0.0
	support_side = Hands.resting_support(a.id)
	actions.fill(0.0)
	m.body.rotation = Vector3(0,facing_yaw,0)
	for i in 2:
		var role := Hands.role_at(i,a.get("main_on_left",false))
		equipped[i] = a[role]
	for i in 2:
		var role := Hands.role_at(i,a.get("main_on_left",false))
		var foot: Foot = feet[i]
		if not foot.shadow:
			foot.shadow = MeshInstance3D.new()
			foot.shadow.add_to_group("contact_shadows")
			var plane := PlaneMesh.new()
			plane.size = Vector2(0.25,0.39)
			foot.shadow.mesh = plane
			foot.shading = ShaderMaterial.new()
			foot.shading.shader = CONTACT_SHADE
			foot.shadow.material_override = foot.shading
			foot.shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			m.root.add_child(foot.shadow)
		foot.point = _rest(m,i)
		foot.takeoff = foot.point
		foot.yaw = _rest_yaw(i,facing_yaw)
		foot.pitch = 0.0
		foot.planted = true
		ages[i] = 1.0
		grip_ready[i] = false
		cut_stage[i] = 0
		block_contact[i] = Vector3.INF
		cut_step[i] = 0.0
		cut_shift[i] = Vector3.ZERO
		cut_rear[i] = Vector3.ZERO
		uses[i] = a.get(role+"_use",0)
		swap_blend[i] = 0.0
		action_clips[i] = null

func pose(m: Dictionary, a: Dictionary, dt: float) -> void:
	footfalls.clear()
	grip_dt = dt
	if a.get("main","")=="Kogetsu" or a.get("sub","")=="Kogetsu":
		for i in 2:
			last_grip[i] = m.wrists[i].global_basis.orthonormalized().get_rotation_quaternion()
			last_upper[i] = m.arms[i].global_basis.orthonormalized().get_rotation_quaternion()
			last_sleeve[i] = m.elbows[i].global_basis.orthonormalized().get_rotation_quaternion()
	var facing: Vector2 = a.facing
	var facing_yaw := atan2(-facing.x,-facing.y)
	var position := Vector2(m.root.position.x,m.root.position.z)
	var delta: Vector2 = position-m.last
	if not is_same(subject,a) or delta.length()>maxf(1.0,dt*20.0):
		_reset(m,a,facing_yaw,position)
		delta = Vector2.ZERO
	if dt<=0:
		return
	land_age += dt
	release_time += dt
	air_height = m.render_air
	var airborne := air_height>0.001
	if airborne and last_lift<=0.0:
		air_age = 0.0
		aerial_lead = 0 if feet[0].point.y>=feet[1].point.y else 1
		var takeoff := Vector3(delta.x,0,delta.y).normalized().rotated(Vector3.UP,-facing_yaw)
		if absf(takeoff.x)>0.70:
			aerial_lead = 1 if takeoff.x>0.0 else 0
		aerial_lead = a.get("flight_lead",aerial_lead)
		takeoff_speed = maxf(1.0,a.vertical_speed)
		air_direction = Vector2.ZERO
	if airborne:
		air_age += dt
		# Use the ballistic state for both a short hop and a two-storey ascent.
		# A second pad can reverse a descent before either foot has touched down.
		takeoff_speed = maxf(takeoff_speed,a.get("flight_start_speed",a.vertical_speed))
		flight_phase = clampf(0.5-0.5*float(a.vertical_speed)/takeoff_speed,0.0,1.0)
		landing_reach = smoothstep(0.03,0.50,-float(a.vertical_speed))*(1.0-smoothstep(0.11,1.25,air_height))
		var motion := Vector2(delta.x,delta.y)/dt
		if motion.length_squared()>0.10:
			air_direction = air_direction.lerp(motion.normalized(),1.0-exp(-dt*11.0))
	if last_lift>0.0 and not airborne:
		land_age = 0.0
		footfalls.append(0 if feet[0].point.y<=feet[1].point.y else 1)
		for i in 2:
			var landing_turn := angle_difference(m.body.rotation.y,facing_yaw) if "Kogetsu" in equipped else 0.0
			feet[i].point = _rest(m,i,landing_turn)
			if "Kogetsu" in equipped:
				feet[i].yaw = _rest_yaw(i,facing_yaw)
			feet[i].planted = true
			feet[i].pitch = 0.0
	last_lift = air_height
	air_mix = smoothstep(0.0,0.15,air_height)*smoothstep(0.0,0.12,air_age)
	_track_hands(m,a,dt)
	for i in 2:
		if equipped[i]=="Spider" and actions[i]>0.01:
			var point: Vector3 = a.get(Hands.role_at(i,a.get("main_on_left",false))+"_wire_target",Vector3(a.pos.x+facing.x,0,a.pos.y+facing.y))
			var to_pin: Vector2 = a.pos.direction_to(Vector2(point.x,point.z))
			if not to_pin.is_zero_approx():
				facing_yaw = lerp_angle(facing_yaw,atan2(-to_pin.x,-to_pin.y),0.70*float(actions[i]))
	var commitment: float = maxf(cut_hold[0],cut_hold[1])
	if commitment>0.0:
		var cuts := cut_direction[0]*float(cut_hold[0])+cut_direction[1]*float(cut_hold[1])
		# Opposing simultaneous cuts share a stable torso, but each blade keeps its own aim.
		var stance_yaw: float = m.body.rotation.y if cuts.length()<0.12 else atan2(-cuts.x,-cuts.y)
		facing_yaw = lerp_angle(facing_yaw,stance_yaw,commitment)
	impact_age += dt
	var damage := float(a.get("impact_damage",0.0))
	if damage>previous_impact_damage:
		var source: Vector2 = a.get("hit_from",a.pos+facing)
		var away := source.direction_to(a.pos)
		if away==Vector2.ZERO:
			away = -facing
		impact_force = Vector3(away.x,0,away.y)
		impact_strength = lerpf(0.74,1.16,clampf((damage-previous_impact_damage)/39.0,0.0,1.0))
		impact_turn = 0.0
		var received_cut: int = a.get("hit_cut_stage",-1)
		if received_cut>=0:
			# The diagonal and its reverse carry opposite shoulders. The final
			# downward cut compresses the stance with a smaller sideways turn.
			var sweep := 1.0 if a.hit_cut_left else -1.0
			if received_cut==1:
				sweep = -sweep
			if received_cut==2:
				sweep *= 0.23
				impact_force.y = -0.32
			impact_force += Vector3(-away.y,0,away.x)*sweep*0.40
			impact_turn = -sweep*0.25
		# The blade meets an agent before the torso travels away from it.
		impact_age = 0.0
	previous_impact_damage = damage
	clock += dt
	var departing := stopped>=0.15 and delta.length_squared()>=0.0000001 and not airborne
	stopped = stopped+dt if delta.length_squared()<0.0000001 else 0.0
	if stopped>0.15:
		start_time = 0.0
	elif stopped<0.055:
		start_time = minf(0.34,start_time+dt)
	velocity = velocity.lerp(delta/dt,1.0-exp(-dt*12.0))
	var speed := velocity.length()
	var run := smoothstep(0.15,2.75,speed)
	sprint = lerpf(sprint,float(a.get("dashing",false)),1.0-exp(-dt*16.0))
	effort = run
	alert = lerpf(alert,float(int(a.get("target",-1))>=0),1.0-exp(-dt*6.0))
	var dir := Vector3(velocity.x,0,velocity.y).normalized()
	var body: Node3D = m.body
	var travel_yaw := atan2(-dir.x,-dir.z)
	var travel_angle := angle_difference(facing_yaw,travel_yaw)
	# The hips open into a side step. The chest keeps the target in front.
	var side_run := absf(sin(travel_angle))*run
	travel_local = dir.rotated(Vector3.UP,-facing_yaw)
	step_clip = ATHLETE.get_animation("back" if travel_local.z>0.0 else "jog")
	side_clip = ATHLETE.get_animation("left" if travel_local.x<0 else "right")
	dash_clip = null
	if a.get("dashing",false) and a.has("dash_dir"):
		var heading := Vector3(a.dash_dir.x,0,a.dash_dir.y).rotated(Vector3.UP,-facing_yaw)
		if absf(heading.x)>absf(heading.z):
			dash_clip = ATHLETE.get_animation("dash_left" if heading.x<0.0 else "dash_right")
		else:
			dash_clip = ATHLETE.get_animation("dash_forward" if heading.z<0.0 else "dash_back")
	side_blend = absf(travel_local.x)/maxf(0.01,absf(travel_local.x)+absf(travel_local.z))
	forward_gait = smoothstep(0.53,0.93,-travel_local.z)
	retreat_gait = smoothstep(0.12,0.93,travel_local.z)
	var lateral := Vector3.RIGHT.rotated(Vector3.UP,facing_yaw)
	var displacement := Vector3(delta.x,0,delta.y)
	if departing and absf(travel_local.z)>0.75:
		# At rest either shoe may be in front. Push off the trailing shoe and
		# carry the body over the nearer support before the first running beat.
		var lead: float = displacement.dot(feet[0].point-feet[1].point)
		phase = 0.10 if lead>=0.0 else 0.60
	var across := displacement.normalized().dot(lateral)
	if absf(across)>0.76 and last_lift<=0.0:
		if lateral_age<0.23 and across*last_lateral<0:
			_begin_pivot(m,displacement,lateral,dt)
		last_lateral = signf(across)
		lateral_age = 0.0
	else:
		lateral_age += dt
	if last_lift>0.0:
		pivot_leg = -1
	# For a diagonal retreat, back over the oblique hip. Turning the belt
	# towards the leading knee instead makes the legs split along both axes.
	var opening := lerpf(0.79,-0.87,smoothstep(0.14,0.77,travel_local.z))
	var hip_offset := opening*sin(travel_angle)*run+0.09*cos(phase*TAU)*cos(travel_angle)*run
	var beat := cos(TAU*(phase+0.015))
	hip_offset = lerpf(hip_offset,-beat*lerpf(0.080,0.125,sprint),forward_gait*run)
	var flight_heading := Vector3(air_direction.x,0,air_direction.y).rotated(Vector3.UP,-facing_yaw)
	hip_offset = lerpf(hip_offset,-0.38*flight_heading.x,air_mix)
	var main_action := _body_action()
	var other_action := 1-main_action
	var sharing: bool = equipped[other_action]=="Kogetsu" and equipped[main_action]=="Kogetsu" and actions[other_action]>0.0 and actions[main_action]>0.0
	var other_share := Hands.cut_share(ages[other_action],ages[main_action]) if sharing else 0.0
	var cutting: bool = equipped[main_action]=="Kogetsu" and actions[main_action]>0.001
	if cutting:
		var progress := float(ages[main_action])/ACTION_TIME.Kogetsu
		var hips := _cut_curve(CUT_TURNS[cut_stage[main_action]],progress).y
		var side := 1.0 if main_action==1 else -1.0
		var hip_turn := hips*side
		if sharing:
			var progress_other := float(ages[other_action])/ACTION_TIME.Kogetsu
			hip_turn = lerpf(hip_turn,-side*_cut_curve(CUT_TURNS[cut_stage[other_action]],progress_other).y,other_share)
		hip_offset = lerpf(hip_offset,hip_turn,float(actions[main_action])*(1.0-0.54*run)*(1.0-air_mix))
	var turn_ahead := 0.0
	var hip_heading := facing_yaw+hip_offset
	if stopped>=0.09 and not airborne and commitment<0.01:
		# The eyes acquire a new bearing before a planted pelvis pushes through the turn.
		var remaining := angle_difference(body.rotation.y,hip_heading)
		var wanted := signf(remaining)*minf(7.5,sqrt(2.0*26.0*absf(remaining)))
		turn_speed = move_toward(turn_speed,wanted,26.0*dt)
		var previous_yaw := body.rotation.y
		if signf(turn_speed)==signf(remaining):
			body.rotation.y = rotate_toward(body.rotation.y,hip_heading,absf(turn_speed)*dt)
		var moved := angle_difference(previous_yaw,body.rotation.y)
		if absf(moved)>0.001:
			var capture := ATHLETE.get_animation("turn_left" if moved>0.0 else "turn_right")
			if turn_clip!=capture:
				turn_phase = 0.0
			turn_clip = capture
			turn_phase = fmod(turn_phase+absf(moved)/(PI*0.5),1.0)
		else:
			turn_clip = null
		turn_ahead = clampf(remaining,-0.75,0.75)*smoothstep(0.2,2.5,absf(turn_speed))
	else:
		turn_clip = null
		var previous_yaw := body.rotation.y
		body.rotation.y = rotate_toward(body.rotation.y,hip_heading,7.5*dt)
		turn_speed = angle_difference(previous_yaw,body.rotation.y)/dt
	# The base pace also applies to side and backward movement. Give those
	# steps time to transfer weight instead of doubling the cadence.
	var stride := lerpf(1.12,clampf(1.15+0.23*speed,1.3,2.91),run)
	stride = lerpf(stride,clampf(1.26+speed*0.31,1.32,3.52),forward_gait*run)
	# Contact time must fit the working length of the leg. A long side plant
	# leaves the foot behind the other hip before the next step can catch it.
	var support := lerpf(0.58,lerpf(0.30,0.38,side_run),run)
	var oblique_retreat := smoothstep(0.12,0.63,minf(absf(travel_local.x),travel_local.z))
	support = lerpf(support,0.25,oblique_retreat*run)
	support = lerpf(support,lerpf(0.255,0.225,sprint),forward_gait*run)
	if stopped<0.060 and delta!=Vector2.ZERO and not airborne:
		phase = fposmod(phase+delta.length()/stride,1.0)
		if m.render_gait>=0.0:
			phase = m.render_gait
	var shift := cos(TAU*(phase-support*0.5))
	var gait_time := fposmod(phase+0.025,1.0)
	var center := _gait_point(9,gait_time)
	var landing := sin(PI*clampf(land_age/0.22,0.0,1.0))
	if cutting:
		# The bent lead leg already absorbs part of the landing during a cut.
		landing *= 1.0-0.52*float(actions[main_action])
	var stance := Vector3(support_side*0.066*(1.0-run)-shift*0.043*run,
		-0.020+(-0.045+center.y*0.32)*run-side_run*0.015-landing*0.069-alert*(1.0-run)*0.031,0.006)
	var idle := ATHLETE.get_animation("idle")
	var idle_t := fposmod(clock*0.82,idle.length)
	var rest_weight := idle.position_track_interpolate(9,idle_t)
	stance.x += (1.0-run)*(rest_weight.x*0.84+0.010*sin(clock*1.14))
	stance.y += (1.0-run)*0.006*sin(clock*2.0)
	var ease_in := smoothstep(0.0,0.31,start_time)
	# Compress on the loaded foot, then rise through toe-off. Keeping this
	# pulse at twice the stride rate gives both feet a weight-bearing beat.
	var loading := 0.5+0.5*cos(TAU*2.0*(phase-support*0.50))
	var carriage := -0.050-0.046*loading-0.019*side_run
	stance.y = lerpf(stance.y,carriage-landing*0.081,run)
	stance.z -= 0.032*forward_gait*run
	stance.y -= sin(PI*ease_in)*0.037+0.032*sin(PI*smoothstep(0.0,0.14,start_time))*run
	# A dodge loads one skate-length stride. The shoulders can keep facing
	# the reticle while the pelvis drops and drives laterally or backwards.
	var dash_phase: float = a.get("dash_phase",0.0)
	var burst := sin(PI*clampf(dash_phase,0,1)) if a.get("dashing",false) else 0.0
	if dash_clip:
		var drive := dash_clip.position_track_interpolate(9,dash_clip.length*dash_phase)
		stance += drive.limit_length(0.12)*burst
	stance.y -= 0.145*burst
	stance.x += 0.082*travel_local.x*burst
	stance.z += 0.078*travel_local.z*burst
	if "Kogetsu" in equipped:
		var guard := (1.0-run)*(1.0-air_mix)*(1.0-maxf(actions[0],actions[1]))
		var blade_side := 1.0 if equipped[1]=="Kogetsu" else -1.0
		stance += Vector3(blade_side*0.016-support_side*0.041,-0.069,-0.048)*guard
	var pad_load := float(m.get("pad_load",0.0))
	stance += Vector3(0.034*support_side,-0.158,0.035)*pad_load
	stance.y -= 0.052*landing
	# Cant the pelvis around the belt, allowing the unweighted knee to soften.
	body.rotation.z = lerpf(support_side*0.044,-shift*lerpf(0.053,0.036,forward_gait),run)
	body.rotation.z = lerpf(body.rotation.z,-flight_heading.x*0.12*(1.0-landing_reach),air_mix)
	body.rotation.z -= 0.155*travel_local.x*burst
	var lost: Dictionary = a.get("lost_limbs",{})
	var left_missing := lost.has("left_leg")
	var right_missing := lost.has("right_leg")
	var walking_blades := preload("res://battle_frontend/scorpion_support.gd").walking_on_blades(a)
	if walking_blades:
		var replacements: Array = a.scorpion_supports.values()
		left_missing = "left_leg" not in replacements
		right_missing = "right_leg" not in replacements
	if left_missing!=right_missing:
		var support_sign := 1.0 if left_missing else -1.0
		var support_phase := fposmod(phase+0.5,1.0) if walking_blades and left_missing else phase
		var hop := sin(PI*clampf((support_phase-0.19)/0.66,0.0,1.0))
		stance.x += support_sign*0.057
		stance.y += lerpf(-0.052,0.075*hop-0.035,clampf(speed/1.4,0.0,1.0))
		body.rotation.z += support_sign*0.050
	elif left_missing and right_missing:
		stance.y -= 0.018
		stance.z += 0.035
	var hip := Vector3.UP*0.855
	stance += hip-hip.rotated(Vector3.BACK,body.rotation.z)
	if actions[main_action]>0.001:
		stance += action_center(a,main_action)
		if cutting and equipped[other_action]=="Shield":
			stance += action_center(a,other_action)*(1.0-float(actions[main_action]))
		if equipped[main_action]=="Spider":
			var age: float = ages[main_action]
			var side := -1.0 if main_action==0 else 1.0
			var draw := Vector3(-side*0.072,-0.046,0.076)*_wire_draw(age)
			var release := Vector3(side*0.078,-0.082,-0.099)*_wire_drive(age)
			stance += (draw+release)*(1.0-run*0.81)*(1.0-air_mix)
		if equipped[main_action]=="Kogetsu":
			var transfer := cut_shift[main_action]
			if main_action==0:
				transfer.x *= -1.0
			if sharing:
				var other_transfer := cut_shift[other_action]
				if other_action==0:
					other_transfer.x *= -1.0
				transfer = transfer.lerp(other_transfer,other_share)
			stance += transfer.rotated(Vector3.UP,facing_yaw-body.rotation.y)*Hands.cut_transfer_weight(run,air_mix)
	body.position = stance.rotated(Vector3.UP,body.rotation.y)
	var kick := _impact_weight(impact_age)*impact_strength
	body.position += impact_force*0.105*kick-Vector3.UP*0.072*maxf(0,kick)
	var pad_stride := not airborne and stopped<0.060 and preload("res://battle_frontend/limb_pose.gd").ground_pad_active(a,a.get("pose_clock",0.0))
	if airborne:
		settling = -1
		for i in 2:
			var landing_turn := angle_difference(body.rotation.y,facing_yaw) if cutting else 0.0
			feet[i].point = _rest(m,i,landing_turn)
			feet[i].planted = false
	elif a.get("dashing",false) and a.has("dash_dir"):
		settling = -1
		pivot_leg = -1
		_dash_feet(m,a,dash_phase)
	elif pad_stride:
		settling = -1
		pivot_leg = -1
		_pad_feet(m,a,facing_yaw)
	elif pivot_leg>=0:
		_pivot_step(m,dt)
	elif stopped >= 0.060:
		if not cutting or settling>=0:
			_settle(m,dt,turn_ahead)
	else:
		settling = -1
		for i in 2:
			_stride(m,i,dir,run,stride,support,dt)
	var drop := 0.0
	if last_lift<=0.0 and (stopped<0.060 or pivot_leg>=0 or cutting):
		# The IK chain must be able to reach every loaded shoe, including the
		# first contact from rest and the long trailing leg on a forward stride.
		for i in 2:
			var foot: Foot = feet[i]
			if not (left_missing if i==0 else right_missing) and foot.planted and (pivot_leg<0 or pivot_leg==i):
				var hip_position: Vector3 = m.legs[i].global_position
				var reach: float = (m.knees[i].position.length()+m.feet[i].position.length()-0.014)*body.scale.y
				var ankle := foot.point
				if not cutting:
					var contact := Vector3(0,-SOLE_TO_ANKLE,-0.112 if foot.pitch<0.0 else 0.064)*body.scale.y
					ankle += (contact-contact.rotated(Vector3.RIGHT,foot.pitch)).rotated(Vector3.UP,foot.yaw)
				var landing_point := Vector2(ankle.x,ankle.z)
				if cutting:
					var share := 1.0-other_share if i==main_action else other_share
					landing_point += cut_direction[i]*float(cut_step[i])*0.29*(1.0-run)*share
					var rear := cut_rear[1-i]
					landing_point += cut_direction[1-i]*rear.x*(1.0-run)*(1.0-share)
					ankle.y += rear.y*(1.0-run)*(1.0-share)
				var gap := Vector2(hip_position.x,hip_position.z)-landing_point
				var height := sqrt(maxf(0.0,reach*reach-gap.length_squared()))
				drop = maxf(drop,hip_position.y-ankle.y-height)
	support_drop = maxf(minf(drop,0.15),move_toward(support_drop,0.0,dt*1.55))
	body.position.y -= support_drop
	for i in 2:
		var foot: Foot = feet[i]
		var target := foot.point
		var shoe_pitch: float = foot.pitch
		var step_share := 1.0-other_share if i==main_action else other_share
		if cutting and step_share<1.0:
			var rear := cut_rear[1-i]
			var direction: Vector2 = cut_direction[1-i]
			target += (Vector3(direction.x,0,direction.y)*rear.x+Vector3.UP*rear.y)*(1.0-run)*(1.0-step_share)
			shoe_pitch += rear.z*(1.0-run)*(1.0-step_share)
		# The heel rises around the ball while the forefoot is loaded. Release
		# the toe bend as the shoe clears the ground on the recovery swing.
		var clearance := maxf(0.0,target.y-_ground_ankle(target,body.scale.y))/body.scale.y
		var forefoot_load := 0.0 if airborne else 1.0-smoothstep(0.012,0.084,clearance)
		foot.toe_roll = clampf(-shoe_pitch/0.70,0.0,1.0)*forefoot_load
		var pivot_z := lerpf(-0.15,-0.112,forefoot_load) if shoe_pitch<0.0 else 0.064
		var contact := Vector3(0,-SOLE_TO_ANKLE,pivot_z)*body.scale.y
		target += (contact-contact.rotated(Vector3.RIGHT,shoe_pitch)).rotated(Vector3.UP,foot.yaw)
		target.y += 0.005*run*smoothstep(0.035,0.20,absf(foot.pitch))
		if pad_stride:
			# The sampled ankle already includes heel and toe roll around the sole.
			target = foot.point
		elif side_blend>0.6 and pivot_leg<0:
			# During rapid side changes the old support point can finish far behind
			# the pelvis. Bring the trailing shoe through under its own hip.
			var offset: float = (target-m.root.global_position).dot(lateral)
			var carry := smoothstep(0.0,0.15,release_time) if i==released_leg else 1.0
			target -= lateral*(offset-clampf(offset,-0.366,0.366))*carry
		if cutting:
			if step_share>0.0:
				var direction: Vector2 = cut_direction[i]
				target += Vector3(direction.x,0,direction.y)*float(cut_step[i])*(1.0-run)*0.29*step_share
				var age: float = ages[i]
				var lift := sin(PI*smoothstep(0.02,0.16,age))*(1.0-minf(1.0,cut_step_entry[i]))*0.066
				target.y += (lift+sin(PI*smoothstep(0.56,0.72,age))*0.057)*(1.0-run)*step_share
			if step_share<1.0 and not airborne:
				var toe_turn: float = m.body.rotation.y+(0.38 if i==0 else -0.38)*float(cut_step[1-i])*(1.0-run)*(1.0-step_share)
				foot.yaw = lerp_angle(foot.yaw,toe_turn,1.0-exp(-dt*18.0))
		if airborne:
			# Reach toward the planted cut stance before touchdown, while the
			# airborne pose still supplies the bent legs at the top of the jump.
			var landing_ankle: Vector3 = target if cutting else foot.point
			target = (landing_ankle+Vector3.UP*air_height).lerp(body.to_global(_air_ankle(m,i)),air_mix)
			var rolled := lerpf(-0.56,-0.04,smoothstep(0.21,0.69,flight_phase)) if i==aerial_lead else \
				lerpf(-0.27,-0.92,smoothstep(0.12,0.52,flight_phase))
			foot.pitch = lerpf(rolled,-0.07,maxf(landing_reach,smoothstep(0.67,1.0,flight_phase)))*air_mix
			shoe_pitch = foot.pitch
			foot.yaw = lerp_angle(_rest_yaw(i,facing_yaw),body.rotation.y,air_mix) if cutting else body.rotation.y
		elif equipped[main_action]=="Spider" and actions[main_action]>0.001:
			var age: float = ages[main_action]
			var brace := smoothstep(0.04,0.17,age)*(1.0-smoothstep(0.28,0.45,age))*(1.0-run)
			if i==main_action:
				var flank := Vector3(0.12 if i==1 else -0.12,0,-0.21).rotated(Vector3.UP,facing_yaw)
				var lift := sin(PI*smoothstep(0.04,0.17,age))*0.067+sin(PI*smoothstep(0.28,0.45,age))*0.041
				target += flank*brace+Vector3.UP*lift*(1.0-run)
		_leg(m,i,target,shoe_pitch)
		update_foot_shadow(m.feet[i],foot,foot.yaw)
	var impulse := (velocity-momentum)/4.3
	momentum = momentum.lerp(velocity,1.0-exp(-dt*5.8))
	lean = lean.lerp(impulse.limit_length(1.0),1.0-exp(-dt*19.0))
	_upper(m,a,dt,facing_yaw,run)
	m.last = position

func update_foot_shadow(boot: Node3D,foot: Foot,yaw: float) -> void:
	if subject.get("swimming",false):
		foot.shadow.hide()
		return
	var sole := boot.to_global(Vector3(0,-SOLE_TO_ANKLE,-0.035))
	var surface := _sole_surface(sole)
	var height := maxf(0,sole.y-surface)
	foot.shadow.global_position = Vector3(sole.x,surface+0.008,sole.z)
	foot.shadow.rotation.y = yaw
	foot.shadow.visible = height<0.21
	if foot.shadow.visible:
		foot.shading.set_shader_parameter("contact",1.0-smoothstep(0.009,0.21,height))

func _gait_point(track: int, time: float) -> Vector3:
	var jog := step_clip.position_track_interpolate(track,step_clip.length*time)
	if sprint<0.001:
		return jog
	var fast := ATHLETE.get_animation("sprint")
	return jog.lerp(fast.position_track_interpolate(track,fast.length*time),sprint)

func _pad_feet(m: Dictionary,a: Dictionary,facing_yaw: float) -> void:
	# The pad can carry the hips faster than an ordinary jog's swing foot.
	# Sample the same dressed directional performance used by the hit volumes.
	var legs := preload("res://battle_frontend/limb_pose.gd").stride_legs(a,phase)
	for i in 2:
		var foot: Foot = feet[i]
		var ankle := legs[i*4+2]
		var offset := legs[i*4+3]-ankle
		var shoe: MeshInstance3D = m.kit.limbs[i].trainer
		var bind := shoe.transform*shoe.get_aabb().get_center()
		foot.yaw = facing_yaw+atan2(-offset.x,-offset.z)-atan2(-bind.x,-bind.z)
		foot.pitch = atan2(offset.y,Vector2(offset.x,offset.z).length())-atan2(bind.y,Vector2(bind.x,bind.z).length())
		var point: Vector3 = m.root.global_position+(ankle*m.body.scale.y).rotated(Vector3.UP,facing_yaw)
		var floor_ankle := _ground_ankle(point,m.body.scale.y)
		point.y = floor_ankle+(ankle.y-SOLE_TO_ANKLE-0.003)*m.body.scale.y
		var contact := Vector3(0,-SOLE_TO_ANKLE,-0.112 if foot.pitch<0.0 else 0.064)
		var clearance: float = (point.y-floor_ankle)/m.body.scale.y+(contact.rotated(Vector3.RIGHT,foot.pitch)-contact).y
		var loaded := clearance<0.025
		if loaded and not foot.planted:
			footfalls.append(i)
		elif not loaded and foot.planted:
			foot.takeoff = foot.point
		foot.planted = loaded
		foot.point = point

func _dash_feet(m: Dictionary,a: Dictionary,t: float) -> void:
	var drive := Vector3(a.dash_dir.x,0,a.dash_dir.y)
	var lateral := Vector3.RIGHT.rotated(Vector3.UP,m.body.rotation.y)
	var crosswise := drive.dot(lateral)
	var lead := (1 if crosswise>0.0 else 0) if absf(crosswise)>0.35 else int(a.dash_serial)%2
	for i in 2:
		var foot: Foot = feet[i]
		var reach := 0.0
		var lift := 0.0
		var pitch := 0.0
		if i==lead:
			var catch := smoothstep(0.04,0.52,t)
			reach = lerpf(-0.04,0.28,catch)-smoothstep(0.52,1.0,t)*0.22
			lift = 0.14*sin(PI*catch)
			pitch = 0.13*sin(PI*catch)
		else:
			var return_step := smoothstep(0.40,0.94,t)
			reach = lerpf(-0.11,-0.30,smoothstep(0.0,0.4,t))+return_step*0.26
			lift = 0.18*sin(PI*return_step)
			pitch = -0.31*sin(PI*return_step)
		var ankle := _rest(m,i)+drive*reach
		var captured := dash_clip.position_track_interpolate(16+i,dash_clip.length*t)
		var bind := dash_clip.position_track_interpolate(16+i,0.0)
		var travel := (captured-bind).rotated(Vector3.UP,m.body.rotation.y)
		var swing := clampf(lift/0.14,0.0,1.0)
		ankle += Vector3(travel.x,0,travel.z).limit_length(0.16)*swing
		lift = maxf(0.0,lift+clampf(travel.y,-0.06,0.11)*swing)
		ankle.y = _ground_ankle(ankle,m.body.scale.y)+lift
		var loaded := lift<0.022
		if loaded and not foot.planted:
			footfalls.append(i)
		foot.point = ankle
		foot.pitch = pitch
		foot.yaw = m.body.rotation.y
		foot.planted = loaded
		foot.takeoff = ankle

func _air_ankle(m: Dictionary, i: int) -> Vector3:
	var lead := i==aerial_lead
	var side := -1.0 if i==0 else 1.0
	var offset := Vector3(side*0.036,-0.73,0.055)
	# The last shoe off the pad starts long. Its heel catches up under the
	# body as the first knee opens; the feet gather under the hips on descent.
	var rising := Vector3(side*0.052,-0.40,-0.15) if lead else Vector3(side*0.05,-0.72,0.16)
	var crest := Vector3(side*0.060,-0.65,-0.10) if lead else Vector3(side*0.08,-0.39,0.21)
	var descent := Vector3(side*0.052,-0.745,-0.12) if lead else Vector3(side*0.065,-0.63,0.12)
	var gather := smoothstep(0.0,0.19,flight_phase)
	offset = offset.lerp(rising,gather).lerp(crest,smoothstep(0.16,0.53,flight_phase))
	offset = offset.lerp(descent,smoothstep(0.49,0.88,flight_phase))
	# Lateral travel moves the balancing leg to the outside without crossing
	# ankles. A backward vault brings the trailing ankle forward under the hip.
	var heading := Vector3(air_direction.x,0,air_direction.y).rotated(Vector3.UP,-m.body.rotation.y)
	var spread := gather*(1.0-landing_reach)
	offset.z += heading.z*(0.14 if lead else -0.12)*spread
	offset.x += heading.x*(0.15 if signf(heading.x)==side else 0.040)*spread
	var touchdown := Vector3(side*0.045,-0.755,-0.115 if lead else 0.09)
	var flight := ATHLETE.get_animation("air")
	var source_leg := i if aerial_lead==0 else 1-i
	var captured := flight.position_track_interpolate(16+source_leg,flight.length*flight_phase)
	if aerial_lead!=0:
		captured.x *= -1.0
	offset += (captured-offset).limit_length(0.12)*gather*0.56
	return m.legs[i].position+offset.lerp(touchdown,landing_reach)

func _begin_pivot(m: Dictionary, delta: Vector3, lateral: Vector3, dt: float) -> void:
	var left: Vector3 = m.feet[0].global_position-delta
	var right: Vector3 = m.feet[1].global_position-delta
	var speed := delta.length()/dt
	var drive := delta.normalized()
	var catch: Vector3 = m.root.global_position+drive*minf(0.24,speed*0.070)
	catch.y = _ground_ankle(catch,m.body.scale.y)
	pivot_leg = 0 if left.distance_squared_to(catch)<right.distance_squared_to(catch) else 1
	pivot_time = 0.0
	settling = -1
	var planted: Foot = feet[pivot_leg]
	planted.point = left if pivot_leg==0 else right
	# Release the brake before the body has moved beyond that leg's reach.
	# A foot already on the new side can bear weight for a little longer.
	var room: float = 0.32+(planted.point-m.root.global_position).dot(drive)
	pivot_duration = clampf(room/maxf(speed,1.0),0.106 if lateral_age>0.060 else 0.073,PIVOT_SECONDS)
	# A recovering foot catches the reversal on the ball first. Keep the
	# ankle over that contact as the heel settles, then release the other leg.
	var base: float = _ground_ankle(planted.point,m.body.scale.y)
	pivot_pitch = -clampf((planted.point.y-base)/0.105,0.0,0.62)
	var contact: Vector3 = Vector3(0,-SOLE_TO_ANKLE,-0.112)*m.body.scale.y
	var roll := (contact-contact.rotated(Vector3.RIGHT,pivot_pitch)).rotated(Vector3.UP,planted.yaw)
	planted.point -= Vector3(roll.x,0,roll.z)
	planted.point.y = base
	planted.pitch = pivot_pitch
	planted.planted = true
	var swing: Foot = feet[1-pivot_leg]
	swing.takeoff = right if pivot_leg==0 else left
	swing.planted = false
	var lane: Vector3 = (_rest(m,1-pivot_leg)-m.root.global_position).slide(drive)
	pivot_landing = m.root.global_position+lane+drive*(pivot_duration*speed+minf(0.27,0.07+0.048*speed))
	# The other boot must land in the new direction. It can pass the support
	# boot laterally while the hips are open, with one shoe in front of the other.
	var ahead := lateral.cross(Vector3.UP)
	var depth := (pivot_landing-planted.point).dot(ahead)
	if absf(depth)<0.14:
		pivot_landing += ahead*(0.14*signf(depth if absf(depth)>0.001 else 1.0)-depth)
	pivot_landing.y = _ground_ankle(pivot_landing,m.body.scale.y)

func _pivot_step(m: Dictionary, dt: float) -> void:
	var planted: Foot = feet[pivot_leg]
	var swing: Foot = feet[1-pivot_leg]
	pivot_time += dt
	var t := clampf(pivot_time/pivot_duration,0.0,1.0)
	planted.pitch = lerpf(pivot_pitch,pivot_pitch*0.72,smoothstep(0.22,1.0,t))
	var load := sin(PI*t)
	var pressure: Vector3 = planted.point-m.root.global_position
	pressure.y = 0.0
	m.body.position += pressure.limit_length(0.052)*load-Vector3.UP*load*0.028
	swing.point = swing.takeoff.lerp(pivot_landing,smoothstep(0.0,1.0,t))+Vector3.UP*load*0.060
	swing.yaw = rotate_toward(swing.yaw,m.body.rotation.y,dt*11.0)
	swing.pitch = lerpf(swing.pitch,0.0,1.0-exp(-dt*22.0))
	if t>=1.0:
		footfalls.append(1-pivot_leg)
		swing.planted = true
		planted.planted = false
		planted.takeoff = planted.point
		released_leg = pivot_leg
		release_time = 0.0
		var landing_phase := 0.0 if pivot_leg==1 else 0.5
		if subject.has("gait_phase"):
			# Keep the fresh footprint under load even if the shared arm cycle
			# is on the opposite beat. The feet rejoin it over the next stride.
			pivot_phase_offset = wrapf(landing_phase-phase,-0.88,0.12)
		else:
			phase = landing_phase
		pivot_leg = -1

func _stride(m: Dictionary, i: int, dir: Vector3, run: float, stride: float, support: float, dt: float) -> void:
	var foot: Foot = feet[i]
	var recovery_phase := pivot_phase_offset*maxf(0.0,1.0-release_time/0.46)
	var local_phase := fposmod(phase+recovery_phase+i*0.5,1.0)
	var rest := _rest(m,i)
	var travel := stride*support
	var lead := travel*lerpf(0.47,0.375,forward_gait*run)
	var forward := dir.dot(Vector3.FORWARD.rotated(Vector3.UP,foot.yaw))
	forward *= 1.0-side_blend*0.62
	if local_phase<support:
		var support_t := local_phase/support
		foot.pitch = (0.15*(1.0-smoothstep(0.0,0.33,support_t))-0.46*smoothstep(0.59,1.0,support_t))*forward*run
		if not foot.planted:
			var touchdown := rest + dir*(lead-local_phase*stride)
			touchdown.y = _ground_ankle(touchdown,m.body.scale.y)
			foot.point = foot.point.move_toward(touchdown,dt*10.5)
			foot.planted = foot.point.distance_to(touchdown)<0.055
			if foot.planted and last_lift<=0.0 and land_age>0.11:
				footfalls.append(i)
		foot.point.y = move_toward(foot.point.y,_ground_ankle(foot.point,m.body.scale.y),dt*3.2)
		return
	if foot.planted:
		foot.takeoff = foot.point
		foot.planted = false
	var t := (local_phase-support)/(1.0-support)
	var landing := rest + dir*lead
	landing.y = _ground_ankle(landing,m.body.scale.y)
	# In world space the shoe is still moving backwards relative to the hip
	# when it releases and again just before contact. Recover under the body
	# instead of reaching towards the next touchdown a full stride away.
	var reach := lead-travel+travel*smoothstep(0.13,0.82,t)
	reach -= minf(0.085,travel*0.12)*sin(PI*clampf(t/0.28,0.0,1.0))
	reach += minf(0.08,travel*0.13)*sin(PI*clampf((t-0.70)/0.30,0.0,1.0))
	var swing := rest+dir*reach
	var arc := sin(PI*t)
	var contact_time := fposmod(phase+0.025,1.0)
	var source: Animation = side_clip if side_blend>0.5 else step_clip
	var authored_lift := source.position_track_interpolate(10+i,contact_time*source.length).y
	var clearance := lerpf(0.125,0.172+0.093*sprint,forward_gait)+clampf(authored_lift,0.0,0.28)*0.13
	# The heel folds as the thigh leaves extension and is already descending
	# when the shin swings in front. A symmetric arc delays the fold.
	var recovery := sin(PI*pow(t,lerpf(0.91,0.66,forward_gait)))
	swing.y += recovery*recovery*lerpf(0.09,clearance,run)
	foot.pitch = lerpf(-0.46,0.15,smoothstep(0.15,0.88,t))*forward*run
	if forward_gait>0.0:
		var toe := _gait_point(14+i,contact_time)
		var boot_pitch := atan2(toe.y,-toe.z)+0.53
		foot.pitch = lerpf(foot.pitch,clampf(boot_pitch,-1.06,0.27),forward_gait*smoothstep(0.0,0.15,t)*(1.0-smoothstep(0.68,1.0,t)))
	elif retreat_gait>0.0 or side_blend>0.0:
		var leg := source.position_track_interpolate(16+i,contact_time*source.length)
		var swing_weight := arc*arc*run
		var lateral_path := Vector3(leg.x,0,leg.z).rotated(Vector3.UP,m.body.rotation.y)
		swing += lateral_path.slide(dir).limit_length(0.075)*swing_weight
		var toe := source.position_track_interpolate(14+i,contact_time*source.length)
		foot.pitch = lerpf(foot.pitch,clampf(atan2(toe.y,-toe.z)+0.53,-0.92,0.38),swing_weight*0.64)
	var side := -1.0 if i==0 else 1.0
	swing += Vector3(side*0.028*arc,0,0).rotated(Vector3.UP,m.body.rotation.y)
	if side_blend>0.55 and feet[1-i].planted:
		# The trailing skate must pass in front of the support boot on a side change.
		var flank := Vector3.RIGHT.rotated(Vector3.UP,m.body.rotation.y)
		var gap: float = side*(swing-feet[1-i].point).dot(flank)
		swing += flank*side*clampf(0.12-gap,0.0,0.095)*arc
	swing = foot.takeoff.lerp(swing,smoothstep(0.0,0.12,t))
	# A reversal can change the predicted landing midway through the swing.
	# A shuffle spends longer in support. The free ankle must cover the same
	# ground during a shorter swing to arrive before its weight transfers.
	# On departure the trailing foot peels off the ground before it can enter
	# the runner's high recovery. A planted stance has no incoming swing phase.
	var acquisition := smoothstep(0.0,0.30,start_time)
	swing.y = lerpf(landing.y,swing.y,acquisition)
	foot.pitch *= acquisition
	var swing_speed := lerpf(10.5,12.4,side_blend)
	var first_step_speed := lerpf(1.25,6.3,forward_gait)
	foot.point = foot.point.move_toward(swing,dt*lerpf(first_step_speed,swing_speed,acquisition))
	foot.yaw = rotate_toward(foot.yaw,m.body.rotation.y,dt*9.0)

func _settle(m: Dictionary, dt: float, turn_ahead: float) -> void:
	# Replant one boot at a time on stops and turns. The support foot stays put.
	for i in 2:
		var side := -1.0 if i==0 else 1.0
		var resting_pitch := 0.0 if side==support_side else -0.115
		feet[i].pitch = move_toward(feet[i].pitch,resting_pitch,dt*4.0)
	if settling<0:
		var biggest := 0.048
		for i in 2:
			var foot: Foot = feet[i]
			var rest := _rest(m,i,turn_ahead,true)
			var error := foot.point.distance_to(rest)+absf(angle_difference(foot.yaw,_rest_yaw(i,m.body.rotation.y)))*0.12
			if not foot.planted:
				error += 1.0
			if error>biggest:
				biggest = error
				settling = i
				settle_end = rest
		if settling<0:
			return
		settle_time = 0.0
		feet[settling].takeoff = feet[settling].point
	var stepping: Foot = feet[settling]
	var standing: Foot = feet[1-settling]
	if not standing.planted:
		# Braking can begin during the flight between two contacts. Put
		# weight on the nearer shoe while the other steps into the stance.
		var floor_y := _ground_ankle(standing.point,m.body.scale.y)
		standing.point.y = move_toward(standing.point.y,floor_y,dt*2.2)
		standing.planted = is_equal_approx(standing.point.y,floor_y)
	settle_time = minf(1.0,settle_time+dt*6.5)
	stepping.point = stepping.takeoff.lerp(settle_end,smoothstep(0.0,1.0,settle_time))
	var reposition := Vector2(stepping.takeoff.x-settle_end.x,stepping.takeoff.z-settle_end.z).length()
	var release := 1.0-smoothstep(0.035,0.18,stepping.takeoff.y-settle_end.y)
	stepping.point.y += clampf(0.24*reposition,0.015,0.075)*sin(PI*settle_time)*release
	stepping.yaw = rotate_toward(stepping.yaw,_rest_yaw(settling,m.body.rotation.y+turn_ahead),dt*10.0)
	var transfer := sin(PI*settle_time)*smoothstep(0.4,3.0,absf(turn_speed))
	var loaded: Vector3 = feet[1-settling].point-m.root.global_position
	m.body.position += Vector3(loaded.x,0,loaded.z).limit_length(0.048)*transfer-Vector3.UP*0.03*transfer
	if settle_time>=1.0:
		stepping.planted = true
		settling = -1

func _limb_basis(down: Vector3) -> Basis:
	var up := -down.normalized()
	var back := Vector3.RIGHT.cross(up).normalized()
	return Basis(up.cross(back),up,back)

func _leg(m: Dictionary, i: int, target: Vector3, shoe_pitch: float) -> void:
	var body: Node3D = m.body
	var thigh: Node3D = m.legs[i]
	var knee: Node3D = m.knees[i]
	var ankle: Node3D = m.feet[i]
	var goal := body.to_local(target)-thigh.position
	var length_a := knee.position.length()
	var length_b := ankle.position.length()
	var distance := clampf(goal.length(),absf(length_a-length_b)+0.001,length_a+length_b-0.001)
	var axis := goal.normalized()
	# In a planted sword stance the belt can turn independently of the shoe.
	# Bend the knee between their headings to keep the entire leg connected.
	var knee_heading := 0.0
	if "Kogetsu" in equipped and last_lift<=0.0:
		knee_heading = angle_difference(body.rotation.y,feet[i].yaw)*0.78*(1.0-effort)
	var pole := Vector3.FORWARD.rotated(Vector3.UP,knee_heading).slide(axis).normalized()
	var along := (distance*distance+length_a*length_a-length_b*length_b)/(2.0*distance)
	var joint := axis*along+pole*sqrt(maxf(0.0,length_a*length_a-along*along))
	var upper := _limb_basis(joint)*Basis(Quaternion(knee.position.normalized(),Vector3.DOWN))
	var shin := _limb_basis(axis*distance-joint)
	thigh.basis = upper
	knee.basis = upper.inverse()*shin
	ankle.basis = shin.inverse()*body.global_basis.orthonormalized().inverse()*Basis(Vector3.UP,feet[i].yaw)*Basis(Vector3.RIGHT,shoe_pitch)

func _track_hands(m: Dictionary, a: Dictionary, dt: float) -> void:
	for i in 2:
		var hand := Hands.role_at(i,a.get("main_on_left",false))
		var trigger: String = a[hand]
		cube_hold[i] = Hands.cube_hold(a,hand) if trigger in Catalog.SHOOTERS else 0.0
		if trigger!=equipped[i]:
			grip_ready[i] = false
			equipped[i] = trigger
			ages[i] = 1.0
			actions[i] = 0.0
			swap_blend[i] = 0.16
			cut_step[i] = 0.0
			cut_shift[i] = Vector3.ZERO
			cut_rear[i] = Vector3.ZERO
		var use_id: int = a.get(hand+"_use",0)
		var paired: bool = trigger=="Kogetsu" and a.has("paired_cut_at")
		if paired:
			ages[i] = 1.0
		elif use_id!=uses[i] and a.get(hand+"_trigger","")==trigger:
			if trigger=="Kogetsu":
				cut_stage[i] = a[hand+"_cut_stage"]
				block_contact[i] = Vector3.INF
				cut_entry[i] = -m.swords[i].global_basis.z.normalized()
				cut_hand_entry[i] = (m.wrists[i].global_position-m.arms[i].global_position)/m.body.scale.y
				cut_elbow_entry[i] = (m.elbows[i].global_position-m.arms[i].global_position)/m.body.scale.y
				cut_free_entry[i] = (m.wrists[1-i].global_position-m.arms[1-i].global_position)/m.body.scale.y
				cut_spine_entry[i] = m.chest.global_basis.orthonormalized().get_rotation_quaternion()
				cut_step_entry[i] = cut_step[i]
				cut_shift_entry[i] = cut_shift[i]
				cut_rear_entry[i] = cut_rear[i]
				var side := 1.0 if i==1 else -1.0
				cut_shift_entry[i] += Vector3(0.016-side*support_side*0.041,-0.069,-0.048)*(1.0-float(actions[i]))
			elif trigger=="Spider":
				var shoulder_to_wrist: Vector3 = m.wrists[i].global_position-m.arms[i].global_position
				wire_entry[i] = m.body.global_basis.inverse()*shoulder_to_wrist
				wire_entry[i].x *= -1.0 if i==0 else 1.0
			ages[i] = 0.0
			if trigger=="Kogetsu":
				# The interpolated model normally trails physics by one tick.
				# At 30 Hz the first observed swing can already be two ticks old.
				ages[i] = maxf(0.0,float(m.swing_ages.get(hand,0.0))-1.0/Engine.physics_ticks_per_second)
				cut_direction[i] = a.get(hand+"_cut_direction",a.facing)
				cut_pitch[i] = a.get(hand+"_cut_pitch",0.0)
		else:
			ages[i] += dt
		if trigger=="Kogetsu" and not paired and m.swing_fraction>=0.0 and m.swing_ages.has(hand):
			var physics_lag := (1.0-float(m.swing_fraction))/Engine.physics_ticks_per_second
			ages[i] = maxf(0.0,float(m.swing_ages[hand])-physics_lag)
			var scored: float = a.get(hand+"_cut_hit_at",-INF)
			if scored!=pictured_cut_hit_at[i] and scored==a.get(hand+"_cut_at",-INF):
				# The first picture after damage can already be in follow-through.
				# Show this hand's contact pose once, with the spark on its curved edge.
				ages[i] = 0.217
				pictured_cut_hit_at[i] = scored
		uses[i] = use_id
		var clip_name: String = SWORD_CLIPS[cut_stage[i]] if trigger=="Kogetsu" else ACTION_CLIP.get(trigger,"")
		action_clips[i] = PERFORMANCES.get_animation(clip_name) if not clip_name.is_empty() else null
		var progress := clampf(float(ages[i])/ACTION_TIME.get(trigger,1.0),0.0,1.0)
		cut_hold[i] = 1.0-smoothstep(0.56,0.96,progress) if trigger=="Kogetsu" else 0.0
		var target := 1.0-smoothstep(0.62,1.0,progress) if action_clips[i] else 0.0
		if trigger=="Kogetsu":
			target = 1.0-smoothstep(0.36,0.72,ages[i])
			var long_cut := smoothstep(1.78,2.02,float(a.get(hand+"_cut_range",0.0)))
			var advance := lerpf(cut_step_entry[i],1.0+0.67*long_cut,smoothstep(0.02,0.16,ages[i]))
			cut_step[i] = advance*(1.0-smoothstep(0.56,0.72,ages[i]))
			var shift := _cut_curve(CUT_SHIFTS[cut_stage[i]],progress)
			# The first step moves the hips between the boots. While cuts
			# link, keep that ground instead of lunging from rest three times.
			var entry := smoothstep(0.045,0.213,ages[i]) if cut_stage[i]==0 else 1.0
			shift.z -= 0.26*long_cut*entry
			cut_shift[i] = cut_shift_entry[i].lerp(shift,smoothstep(0.0,0.10,ages[i]))*target
			var rear := _cut_curve(CUT_REAR[cut_stage[i]],progress)
			# Gather the back foot once the front foot has accepted the step.
			# At extended reach a fixed back ankle forces the hips toward the ground.
			var gather := smoothstep(0.125,0.26,ages[i]) if cut_stage[i]==0 else 1.0
			rear.x += 0.29*long_cut*gather
			if cut_stage[i]==0:
				rear.y += 0.041*long_cut*sin(PI*gather)
			# Recover the back boot first, keeping the front foot loaded until it lands.
			var replant := smoothstep(0.405,0.565,ages[i])
			cut_rear[i] = cut_rear_entry[i].lerp(rear,smoothstep(0.0,0.075,ages[i]))*(1.0-replant)
			cut_rear[i].y += sin(PI*replant)*minf(0.083,rear.x*0.26)
		elif trigger=="Spider":
			target = 1.0-smoothstep(0.74,1.0,progress)
		actions[i] = lerpf(actions[i],target,1.0-exp(-dt*42.0))
		if trigger=="Kogetsu":
			actions[i] = target
		elif progress>=1.0:
			actions[i] = 0.0
		if action_clips[i]:
			var t := progress
			if trigger=="Kogetsu" and cut_stage[i]==0:
				var key := 1
				while key<CUT_TIME.size()-1 and CUT_TIME[key]<progress:
					key += 1
				t = remap(progress,CUT_TIME[key-1],CUT_TIME[key],OPENING_TAKE[key-1],OPENING_TAKE[key])
			elif trigger=="Kogetsu":
				# Align each take's forward blade reach with the scored impact.
				var contact: float = 0.217/ACTION_TIME.Kogetsu
				var peak: float = [0.39,0.40,0.44][cut_stage[i]]
				t = remap(t,0.0,contact,0.0,peak) if t<=contact else remap(t,contact,1.0,peak,1.0)
			elif trigger=="Asteroid":
				t = minf(1.0,0.15+progress*1.20)
			elif trigger=="Spider":
				t = minf(1.0,0.25+progress*0.93)
			elif trigger=="Shield":
				t = fposmod(clock*0.8,1.0)
			action_sample[i] = t*action_clips[i].length

func action_center(a: Dictionary, hand: int) -> Vector3:
	if actions[hand]<=0.001:
		return Vector3.ZERO
	var center := action_clips[hand].position_track_interpolate(9,action_sample[hand])
	if _mirrored(a,hand):
		center.x *= -1.0
	if equipped[hand]=="Kogetsu":
		# The weight transfer and working height already live in CUT_SHIFTS.
		# Retain the small asymmetry of the source performance at the belt.
		return Vector3(center.x,0.0,0.0).limit_length(0.034)*actions[hand]
	if equipped[hand]=="Shield":
		# Receive the impact through bent legs while the eyes stay on the incoming shot.
		center = center.lerp(Vector3((-1.0 if hand==0 else 1.0)*0.027,-0.076,0.012),0.63)
	return center.limit_length(0.16)*actions[hand]*0.52

func _mirrored(a: Dictionary, hand: int) -> bool:
	var shield: bool = a[Hands.role_at(hand,a.get("main_on_left",false))]=="Shield"
	return (hand==1) if shield else (hand==0)

func _shield_torso(track: int, hand: int, take: Quaternion) -> Quaternion:
	var side := -1.0 if hand==0 else 1.0
	if track==1:
		return Quaternion.from_euler(Vector3(-0.054,-side*0.16,side*0.034))
	if track==2:
		return Quaternion.from_euler(Vector3(-0.015,0,side*0.015))
	return take

func _body_action() -> int:
	if equipped[0]=="Kogetsu" and equipped[1]=="Kogetsu" and actions[0]>0.0 and actions[1]>0.0:
		return 0 if Hands.cut_load(ages[0])>Hands.cut_load(ages[1]) else 1
	var strongest := 1 if actions[1]>=actions[0] else 0
	var other := 1-strongest
	# A shield may be raised mid-cut. Its arm can brace independently while
	# the weight-bearing foot and shoulders finish the stroke.
	if equipped[strongest]!="Kogetsu" and equipped[other]=="Kogetsu" and actions[other]>0.001:
		return other
	return strongest

func _rotation(clip: Animation, track: int, t: float, mirror: bool) -> Quaternion:
	var channel := track
	if mirror and track>=3 and track<=8:
		channel += 1 if (track-3)%2==0 else -1
	var q := clip.rotation_track_interpolate(channel,t)
	return Quaternion(q.x,-q.y,-q.z,q.w) if mirror else q

func _cut_curve(keys: Array, t: float, times := CUT_TIME) -> Vector3:
	var i := 1
	while i<times.size()-1 and times[i]<t:
		i += 1
	var fraction := clampf(inverse_lerp(times[i-1],times[i],t),0.0,1.0)
	return keys[i-1].cubic_interpolate(keys[i],keys[maxi(0,i-2)],keys[mini(i+1,keys.size()-1)],fraction)

# The source turns its shoulders through more than 200 degrees. Transfer its
# arm shape into the smaller jacket turn before using the captured markers.
func _opening_arm_space(hand: int) -> Quaternion:
	var chest := action_clips[hand].rotation_track_interpolate(1,action_sample[hand])
	return Quaternion(Vector3.UP,-chest.get_euler().y*0.66)

func _high_reach(stage: int, t: float) -> float:
	if stage==1:
		return smoothstep(0.48,0.79,t)
	if stage==2:
		return 1.0-smoothstep(0.26,0.47,t)
	return 0.0

func _reach_arm(world: Array[Quaternion], i: int, aim: Quaternion, hand: Vector3, weight: float,
		hint := Vector3(0.86,-0.48,0.34)) -> void:
	# An attack can arrive before the first picture supplies a hand entry.
	if hand.is_zero_approx(): return
	var side := -1.0 if i==0 else 1.0
	hand.x *= side
	var axis := hand.normalized()
	var pole := (hint*Vector3(side,1,1)).slide(axis).normalized()
	var reach := clampf(hand.length(),0.04,0.490)
	var along := (reach*reach+0.251*0.251-0.242*0.242)/(2.0*reach)
	var elbow := axis*along+pole*sqrt(maxf(0.0,0.251*0.251-along*along))
	var upper := world[3+i]
	var lower := world[5+i]
	var wanted_upper := Quaternion(upper*Vector3.DOWN,aim*elbow.normalized())*upper
	var wanted_lower := Quaternion(lower*Vector3.DOWN,aim*(hand-elbow).normalized())*lower
	world[3+i] = upper.slerp(wanted_upper,weight)
	world[5+i] = lower.slerp(wanted_lower,weight)
	world[7+i] = world[7+i].slerp(wanted_lower,0.80*weight)

# Upper arm and sleeve share the elbow's hinge. The source's arm roll cannot
# be carried unchanged onto an IK elbow that bends in a different plane.
func _sleeve_frame(world: Array[Quaternion], i: int) -> void:
	var humerus := world[3+i]*Vector3.DOWN
	var forearm := world[5+i]*Vector3.DOWN
	var hinge := humerus.cross(forearm).normalized()
	if hinge.length_squared()>0.5:
		world[3+i] = Basis(hinge,-humerus,hinge.cross(-humerus)).get_rotation_quaternion()
		world[5+i] = Basis(hinge,-forearm,hinge.cross(-forearm)).get_rotation_quaternion()

# Carry a change of hilt direction through the two sleeve segments. Preserve
# the hand path where possible, allowing the elbow and then the wrist to move
# on fixed-length bones when the original pose would fold the glove sideways.
func _carry_grip(upper: Quaternion, lower: Quaternion, grip: Quaternion, limit: float, side: int, fitted_palm := false) -> Array[Quaternion]:
	var elbow := upper*Vector3.DOWN*0.251
	var forearm := lower*Vector3.DOWN
	var palm := grip*Vector3.DOWN
	var bend := forearm.angle_to(palm)
	if bend<=limit:
		return [upper,lower]
	var wrist := elbow+forearm*0.242
	var aligned := palm.slerp(forearm,limit/bend).normalized()
	var new_elbow := (wrist-aligned*0.242).normalized()
	if cut_stage[side]==0 and actions[side]>0.0 and not fitted_palm:
		# Rotate the arm with the palm through the accent. This retains its
		# elbow opening even as the rigid handle departs from the source axis.
		var transport := Quaternion(forearm,aligned)*elbow.normalized()
		var release := smoothstep(0.09,0.16,ages[side])*(1.0-smoothstep(0.28,0.37,ages[side]))
		new_elbow = new_elbow.slerp(transport,release)
	if cut_stage[side]==1:
		# In the return the forearm crosses below the face before it rises.
		# Keep that elbow path through the crossing and let the hilt follow.
		var crossing := smoothstep(0.07,0.17,ages[side])*(1.0-smoothstep(0.30,0.37,ages[side]))
		new_elbow = new_elbow.slerp(elbow.normalized(),crossing)
	return [(Quaternion(elbow.normalized(),new_elbow)*upper).normalized(),
		(Quaternion(forearm,aligned)*lower).normalized()]

# A nearly extended elbow gives little information about its axial roll.
# Keep the pictured joint positions while distributing a change of roll over
# the sleeve. A support hand releasing its Trigger uses the same arm chain.
func settle_sleeves(m: Dictionary) -> void:
	if "Kogetsu" not in equipped:
		return
	for i in 2:
		var arm: Node3D = m.arms[i]
		var elbow: Node3D = m.elbows[i]
		var wrist: Node3D = m.wrists[i]
		var hand_frame := wrist.global_basis
		var sleeve_frame := elbow.global_basis
		arm.global_basis = _arm_roll(last_upper[i],arm.global_basis,elbow.position.normalized())
		elbow.global_basis = _arm_roll(last_sleeve[i],sleeve_frame,wrist.position.normalized())
		wrist.global_basis = hand_frame

func _arm_roll(previous: Quaternion, desired: Basis, local_axis: Vector3) -> Basis:
	var target := desired.orthonormalized().get_rotation_quaternion()
	var axis := target*local_axis
	var transported := Quaternion(previous*local_axis,axis)*previous
	var twist := (transported*Vector3.RIGHT).signed_angle_to(target*Vector3.RIGHT,axis)
	var turn := clampf(twist,-grip_dt*13.0,grip_dt*13.0)
	return Basis((Quaternion(axis,turn)*transported).normalized()).scaled(desired.get_scale())

func contact_weight(side: int) -> float:
	var age: float = ages[side]
	if cut_stage[side]==0:
		return smoothstep(0.116,0.204,age)*(1.0-smoothstep(0.237,0.343,age))
	return smoothstep(0.078,0.199,age)*(1.0-smoothstep(0.237,0.343,age))

func _jacket_center(side: int, target: Dictionary, part := "torso") -> Vector3:
	if part=="head":
		return target.head.to_global(Vector3(0,0.12,0))
	var idx := 0 if part.begins_with("left") else 1
	if part.ends_with("arm"):
		return target.arms[idx].global_position.lerp(target.elbows[idx].global_position,0.67)
	if part.ends_with("leg"):
		return target.knees[idx].global_position
	# The three strokes cross different parts of the fitted jacket. Its posed
	# spine supplies a point inside the garment even as the rival moves or turns.
	var spine: String = ["Chest","Spine","Ribcage"][cut_stage[side]]
	var rig: Skeleton3D = target.kit.rig
	var center := rig.to_global(rig.get_bone_global_pose(target.kit.bones[spine]).origin)
	# Carry the cutting edge across the moving fabric. The middle of the
	# sweep still passes through the spine on the simulation's damage beat.
	var heading: Vector2 = cut_direction[side]
	var lateral := Vector3(-heading.y,0.0,heading.x)*(1.0 if side==1 else -1.0)
	var tangent: Vector3 = [-lateral-Vector3.UP*0.30,lateral+Vector3.UP*0.66,-lateral*0.32-Vector3.UP][cut_stage[side]]
	var beat := float(ages[side])-0.224
	var exit := maxf(absf(beat)-0.030,0.0)
	var travel := clampf(beat*7.6+signf(beat)*exit*exit*75.0,-1.2,1.2)
	return center+tangent.normalized()*travel

func meet_scenery(m: Dictionary,side: int,point: Vector3) -> void:
	const Props = preload("res://battle_frontend/trigger_props.gd")
	var pose: Transform3D = m.opener_contact_pose if m.opener_side==side else m.swords[side].global_transform
	var edge := Props.closest_edge_point(pose,point)
	var moving: Dictionary = subject.get("moving_cut",{})
	if m.opener_side==side and moving.get("bank","")==Hands.role_at(side,m.main_on_left) and moving.has("witness"):
		edge = pose*Vector3(moving.witness)
	m.opener.footwork.offset_pelvis(m,(point-edge)*contact_weight(side))
	m.kit.animate(m)

func meet_jacket(m: Dictionary, side: int, target: Dictionary, part := "torso") -> void:
	var weight := contact_weight(side)
	if weight<=0.0:
		return
	if m.get("opener_side",-1)==side:
		const Props = preload("res://battle_frontend/trigger_props.gd")
		var role := Hands.role_at(side,m.main_on_left)
		var started: float = subject[role+"_cut_at"]
		var scored: Dictionary = m.get("opener_score_fit",{})
		var advance := Vector3.ZERO
		if scored.get("at",-INF)==started and scored.side==side and is_same(scored.actor,subject):
			advance = scored.advance
		else:
			var contact_pose: Transform3D = m.opener_contact_pose
			var desired := Vector3.INF
			var moving: Dictionary = subject.get("moving_cut",{})
			var carried: bool = moving.get("started",-INF)==started and moving.get("bank","")==role and moving.has("witness")
			if part!="torso":
				desired = _jacket_center(side,target,part)
			elif carried or target.kit.cut_edge_contact(target.uniform,contact_pose*Props.cutting_edge)==null:
				var rig: Skeleton3D = target.kit.rig
				desired = rig.to_global(rig.get_bone_global_pose(target.kit.bones.Chest).origin)
			if desired.is_finite():
				# A near-perpendicular cut can put two distant points on the seam
				# equally close. Use the physics-selected point throughout impact.
				var edge: Vector3 = contact_pose*moving.witness if carried else Props.closest_edge_point(contact_pose,desired)
				advance = desired-edge
			# The opponent recoils after scoring. Carry the established reach
			# into the follow-through instead of chasing the moving jacket.
			if float(subject.pose_clock)-started>=0.217:
				m.opener_score_fit = {"actor":subject,"at":started,"side":side,"advance":advance}
		if advance.length_squared()>0.00000001:
			m.opener.footwork.offset_pelvis(m,advance*weight)
			m.kit.animate(m)
		return
	var inside := _jacket_center(side,target,part)
	var sword: Node3D = m.swords[side]
	var wrist: Node3D = m.wrists[side]
	# Carry the rigid sword with the wrist. Aim the cutting part through
	# the clothing, easing back into the authored follow-through after contact.
	var tip := sword.to_global(Vector3(0,0.045,-0.982))
	var direction := wrist.global_position.direction_to(inside)
	var correction := Quaternion(wrist.global_position.direction_to(tip),direction)
	wrist.global_basis = Basis(Quaternion.IDENTITY.slerp(correction,weight))*wrist.global_basis
	_settle_contact_grip(m,side)
	m.kit.animate(m)

# Re-seating a legacy stroke in the fitted glove changes how far its tip
# sits from the wrist. Close the remaining gap with the shoulder only.
func finish_jacket_contact(m: Dictionary, side: int, target: Dictionary, part: String) -> void:
	if part!="torso" or m.get("opener_side",-1)==side or contact_weight(side)<0.95:
		return
	var sword: Node3D = m.swords[side]
	var heel := sword.to_global(Vector3(0,0,-0.112))
	var tip := sword.to_global(Vector3(0,0.045,-0.982))
	if target.kit.cut_contact(target.uniform,heel,tip)!=null:
		return
	var center := _jacket_center(side,target)
	var nearest := Geometry3D.get_closest_point_to_segment(center,heel,tip)
	var surface: Variant = target.kit.cut_contact(target.uniform,center,nearest)
	if surface!=null:
		m.arms[side].global_position += (surface-nearest+nearest.direction_to(center)*0.003).limit_length(0.08)
		m.kit.animate(m)

func _settle_contact_grip(m: Dictionary, side: int) -> void:
	# The return starts while the opener still owns part of the pose.
	# A contact with almost zero weight must not reset the whole wrist.
	var weight := 1.0
	if cut_stage[side]==1 and m.has("opener") and not m.opener.link_pose.is_empty():
		weight = smoothstep(0.095,0.155,ages[side])
	if weight>=1.0:
		relax_grip(m,side)
	elif weight>0.0:
		var arm: Array[Node3D] = [m.arms[side],m.elbows[side],m.wrists[side]]
		var before: Array[Quaternion] = [arm[0].quaternion,arm[1].quaternion,arm[2].quaternion]
		relax_grip(m,side)
		for i in arm.size():
			arm[i].quaternion = before[i].slerp(arm[i].quaternion,weight)

# Transport the previous displayed fist through its change of direction.
# Guard, contact and the hit-volume fit can all evaluate this frame, so each
# solve must use the same previous sample rather than adding a second roll.
func _grip_frame(side: int, axis: Vector3, forearm: Vector3) -> Basis:
	var age: float = ages[side]
	var sign_hand := 1.0 if side==1 else -1.0
	var heading: Vector2 = cut_direction[side]
	var bearing := Basis(Vector3.UP,atan2(-heading.x,-heading.y))*Basis(Vector3.RIGHT,cut_pitch[side])
	var projected := forearm.slide(axis)
	var sweep: Vector3 = [Vector3(-sign_hand,-0.30,0),Vector3(sign_hand,0.66,0),Vector3(-sign_hand*0.32,-1,0)][cut_stage[side]]
	var normal := bearing*Vector3.FORWARD.cross(sweep).normalized()
	var roll_into_cut := smoothstep(0.005,0.12,age)*(1.0-smoothstep(0.237,0.342,age))
	var cant := Quaternion(Vector3.RIGHT,HILT_CANT)
	var start := last_grip[side]*cant.inverse()
	var frame := (Quaternion(start*Vector3.FORWARD,axis)*start).normalized()
	var old_knuckles := frame*Vector3.DOWN
	var neutral := old_knuckles if projected.length_squared()<0.001 else projected.normalized()
	var turn := old_knuckles.signed_angle_to(neutral,axis)
	if roll_into_cut>0.0:
		var edge := normal.cross(axis)
		if edge.length_squared()>0.01:
			var wrist_line := edge.normalized().rotated(axis,sign_hand*PI*0.5)
			var roll_limit := 0.36 if cut_stage[side]==0 else 0.84
			var available := clampf(neutral.signed_angle_to(wrist_line,axis),-roll_limit,roll_limit)
			turn = old_knuckles.signed_angle_to(neutral.rotated(axis,available*roll_into_cut),axis)
	var limit := 16.5*grip_dt if grip_ready[side] else PI
	return Basis((Quaternion(axis,clampf(wrapf(turn,-PI,PI),-limit,limit))*frame*cant).normalized())

func relax_grip(m: Dictionary, side: int, fitted_palm := false) -> void:
	var wrist: Node3D = m.wrists[side]
	var axis: Vector3 = -m.swords[side].global_basis.z.normalized()
	var forearm: Vector3 = m.elbows[side].global_position.direction_to(wrist.global_position)
	var frame := _grip_frame(side,axis,forearm)
	# Fitting the sleeve to a moving target or a sampled running stride can
	# change the elbow after the authored solve. Let both sleeve joints take
	# up that difference while the fingers stay wrapped around the same prop.
	var upper: Node3D = m.arms[side]
	var elbow: Node3D = m.elbows[side]
	var scale_y := Vector3.ONE*float(m.body.scale.y)
	if forearm.angle_to(-frame.y)>0.50:
		var carry := _carry_grip(upper.global_basis.orthonormalized().get_rotation_quaternion(),
			elbow.global_basis.orthonormalized().get_rotation_quaternion(),frame.get_rotation_quaternion(),0.50,side,fitted_palm)
		upper.global_basis = Basis(carry[0]).scaled(scale_y)
		elbow.global_basis = Basis(carry[1]).scaled(scale_y)
	wrist.global_basis = frame.scaled(scale_y)

func _guard_stop(origin: Vector3, reach: float, side: int, guard: Dictionary) -> Vector3:
	var normal: Vector3 = guard.normal
	var across := Vector3.UP.cross(normal)
	var sign_side := 1.0 if side==1 else -1.0
	var offset := origin-Vector3(guard.center)
	var depth := clampf(offset.dot(normal),-reach,reach)
	var radius := sqrt(maxf(0.0,reach*reach-depth*depth))
	# With a planted grip the tip describes a circle in the Shield plane.
	# Catch the outside edge, then let the cut slip along the face. The
	# sword does not pull the wrist around the block.
	var stage: int = cut_stage[side]
	var lateral := -sign_side
	var height: float = [0.40,-0.28,0.54][stage]
	var tangent := (across*lateral+Vector3.UP*height).normalized()
	var u := offset.dot(across)
	var v := offset.y
	var low_x: float = (-guard.radius+0.006-u)/maxf(radius,0.001)
	var high_x: float = (guard.radius-0.006-u)/maxf(radius,0.001)
	var low_y := (-0.60-v)/maxf(radius,0.001)
	var high_y := (0.60-v)/maxf(radius,0.001)
	var y := clampf(tangent.y,clampf(low_y,-1,1),clampf(high_y,-1,1))
	var x := clampf(lateral*sqrt(maxf(0.0,1.0-y*y)),clampf(low_x,-1,1),clampf(high_x,-1,1))
	y = signf(height)*sqrt(maxf(0.0,1.0-x*x))
	if y<low_y or y>high_y:
		y = -y
	return -normal*depth+(across*x+Vector3.UP*y)*radius

func meet_guard(m: Dictionary, side: int, guard: Dictionary) -> void:
	var age: float = ages[side]
	if m.get("opener_side",-1)==side:
		if m.opener_guard_point.is_finite():
			return
		# At the outer reach of a guard the plane can lie just beyond the
		# recorded sweep. Carry the same whole-body extension through impact
		# instead of redirecting the fist to the far rim.
		const Props = preload("res://battle_frontend/trigger_props.gd")
		var desired: Vector3 = guard.point-Vector3(guard.normal)*0.001
		var pose: Transform3D = m.opener_contact_pose
		# An outstretched blade can point through the guard. Its leading
		# edge must stop first, even when the heel is nearer the aim point.
		var leading := pose*Props.cutting_edge[0]
		for vertex: Vector3 in Props.cutting_edge:
			var point := pose*vertex
			if (point-leading).dot(guard.normal)<0.0:
				leading = point
		var carry := smoothstep(0.10,0.205,age)*(1.0-smoothstep(0.238,0.36,age))
		m.opener.footwork.offset_pelvis(m,(desired-leading)*carry,true)
		m.kit.animate(m)
		m.opener_guard_point = Props.edge_panel(m.swords[side].global_transform,guard)
		return
	# A stopped blade takes longer to recover from the panel than an
	# unimpeded blade takes to clear a jacket.
	var weight := smoothstep(0.078,0.199,age)*(1.0-smoothstep(0.236,0.37,age))
	if cut_stage[side]==0:
		weight = smoothstep(0.116,0.204,age)*(1.0-smoothstep(0.236,0.37,age))
	if weight<=0.0:
		return
	var wrist: Node3D = m.wrists[side]
	var sword: Node3D = m.swords[side]
	var tip := sword.to_global(Vector3(0,0.045,-0.982))
	var reach := wrist.global_position.distance_to(tip)
	var stop := _guard_stop(wrist.global_position,reach,side,guard)
	# After impact the sword rebounds from the point it actually reached.
	# Re-solving against the far edge during recovery can jump between
	# the two intersections of the blade's arc with the Shield.
	if age>=0.19 and age<=0.238:
		block_contact[side] = wrist.global_position+stop
	elif age>0.238 and block_contact[side].is_finite():
		stop = block_contact[side]-wrist.global_position
	var correction := Quaternion(wrist.global_position.direction_to(tip),stop.normalized())
	wrist.global_basis = Basis(Quaternion.IDENTITY.slerp(correction,weight))*wrist.global_basis
	_settle_contact_grip(m,side)
	# The curved kissaki is offset from the roll axis. At full contact
	# place that actual tip on the panel after orienting the fist.
	if weight>0.99:
		tip = sword.to_global(Vector3(0,0.045,-0.982))
		if age<=0.238:
			stop = _guard_stop(wrist.global_position,wrist.global_position.distance_to(tip),side,guard)
			block_contact[side] = wrist.global_position+stop
		elif block_contact[side].is_finite():
			stop = block_contact[side]-wrist.global_position
		wrist.global_basis = Basis(Quaternion(wrist.global_position.direction_to(tip),stop.normalized()))*wrist.global_basis
	m.kit.animate(m)

func _impact_weight(age: float) -> float:
	var recoil := smoothstep(0.0,0.048,age)*(1.0-smoothstep(0.078,0.28,age))
	var settle := smoothstep(0.21,0.30,age)*(1.0-smoothstep(0.30,0.39,age))
	return recoil-0.12*settle

func _wire_draw(age: float) -> float:
	return smoothstep(0.0,0.070,age)*(1.0-smoothstep(0.074,0.17,age))

func _wire_drive(age: float) -> float:
	return smoothstep(0.074,0.17,age)*(1.0-smoothstep(0.285,0.45,age))

func _upper(m: Dictionary, a: Dictionary, dt: float, facing_yaw: float, run: float) -> void:
	var ready := ATHLETE.get_animation("idle")
	var guard_clip := ATHLETE.get_animation("guard")
	var airborne := ATHLETE.get_animation("air")
	var land := ATHLETE.get_animation("land")
	var breath := sin(clock*2.2)
	var ready_time := fposmod(clock*0.75,ready.length)
	var gait_t := fposmod(phase+0.025,1.0)
	var pitch := clampf(a.get("aim_pitch",0.0),-0.75,0.75)
	var yaw := angle_difference(m.body.rotation.y,facing_yaw)
	aim_twist = lerp_angle(aim_twist,clampf(yaw,-1.1,1.1),1.0-exp(-dt*23.0))
	var aim := Quaternion(Vector3.UP,aim_twist)
	var local_lean := Vector3(lean.x,0,lean.y).rotated(Vector3.UP,-facing_yaw)
	var torso_lean := Vector3(-0.020+local_lean.z*0.14-alert*(1.0-run)*0.075,
		0,-local_lean.x*0.22-travel_local.x*run*0.075)
	# A pad's horizontal impulse expires in flight. Ground braking would throw
	# the shoulders back over a support foot that is still several metres up.
	torso_lean *= 1.0-air_mix
	var dominant := _body_action()
	var world: Array[Quaternion] = []
	var force := impact_force.rotated(Vector3.UP,-facing_yaw)
	var recoil := _impact_weight(impact_age)*impact_strength
	var head_recoil := _impact_weight(impact_age-0.017)*impact_strength
	var hand_recoil := maxf(0,_impact_weight(impact_age-0.012))*impact_strength
	# The purchased lateral take supplies the upper-body flinch on these hits.
	if a.has("body_reaction") and float(a.get("pose_clock",0.0))-float(a.body_reaction.at)<0.5:
		recoil = 0.0
		head_recoil = 0.0
		hand_recoil = 0.0
	var rifle_hand := 0 if equipped[0] in Catalog.SNIPERS else (1 if equipped[1] in Catalog.SNIPERS else -1)
	var rifle_ready: Animation = ATHLETE.get_animation("rifle_ready") if rifle_hand>=0 else null
	var sight_hold := 0.
	if rifle_hand>=0 and equipped[rifle_hand] in ["Egret","Ibis"] and a.get(Hands.role_at(rifle_hand,a.get("main_on_left",false))+"_held_gun","")=="":
		sight_hold = (1.0-smoothstep(.08,.64,run))*(1.-air_mix)*(1.-hand_recoil)
		if dash_clip: sight_hold = 0.
		var firing_breath := exp(-float(ages[rifle_hand])*15.)
		torso_lean.x += (-.12+firing_breath*(.17 if equipped[rifle_hand]=="Ibis" else .07))*sight_hold
	for k in 9:
		var i := (k-3)%2 if k>=3 else dominant
		var turn := ready.rotation_track_interpolate(k,ready_time)
		if k>=3:
			var side := -1.0 if i==0 else 1.0
			if equipped[i]=="Kogetsu":
				var on_guard := _rotation(guard_clip,k,fposmod(clock*0.8,guard_clip.length),i==0)
				turn = turn.slerp(on_guard,0.66)
			else:
				var hanging := Quaternion.from_euler(Vector3(-0.10 if k<5 else 0.29+0.85*alert,0,side*0.07))
				turn = turn.slerp(hanging,0.40)
		var step := step_clip.rotation_track_interpolate(k,gait_t*step_clip.length)
		if sprint>0.001:
			var fast := ATHLETE.get_animation("sprint")
			step = step.slerp(fast.rotation_track_interpolate(k,gait_t*fast.length),sprint)
		var flank := side_clip.rotation_track_interpolate(k,gait_t*side_clip.length)
		var backward := maxf(0,travel_local.z)
		var stride := step.slerp(flank,side_blend*0.75)
		var q := turn.slerp(stride,run*(1.0-backward*(0.28 if k>=3 else 0.64)))
		if turn_clip:
			var turning := turn_clip.rotation_track_interpolate(k,turn_clip.length*turn_phase)
			var turn_weight := smoothstep(0.2,3.8,absf(turn_speed))*(1.0-run)
			q = q.slerp(turning,turn_weight*0.68)
		if rifle_ready and (k<3 or i==rifle_hand or actions[i]<0.05):
			var hold := _rotation(rifle_ready,k,fposmod(clock,rifle_ready.length),rifle_hand==0)
			q = q.slerp(hold,0.90-run*0.57)
		if dash_clip:
			var dash_t: float = clampf(a.dash_phase,0.0,1.0)
			var drive := dash_clip.rotation_track_interpolate(k,dash_clip.length*dash_t)
			q = q.slerp(drive,smoothstep(0.0,0.16,dash_t)*(1.0-smoothstep(0.79,1.0,dash_t)))
		if air_mix>0.0:
			q = q.slerp(_rotation(airborne,k,airborne.length*flight_phase,aerial_lead==1),air_mix)
		elif land_age<0.24:
			q = q.slerp(land.rotation_track_interpolate(k,land.length*land_age/0.24),
				0.55*sin(PI*land_age/0.24))
		var playing := i
		var weight: float = actions[playing] if equipped[playing]!="Grasshopper" else float(m.pad_load)*0.75
		# Recover into the stance already held by the opposite arm. Waiting
		# for the cut to end switches the chest and both shoulders in one tick.
		var guard_weight := 0.0
		if k<3 and equipped[i]=="Kogetsu" and equipped[1-i]=="Shield" and actions[1-i]>0.001:
			var shield_take := _rotation(action_clips[1-i],k,action_sample[1-i],_mirrored(a,1-i))
			guard_weight = actions[1-i]*(1.0-weight)
			q = q.slerp(_shield_torso(k,1-i,shield_take),guard_weight)
		if k<3 and equipped[playing] in Catalog.SHOOTERS:
			weight *= 0.72
		var balance := 0.015 if equipped[1-i] in Catalog.SHOOTERS else 0.18
		if equipped[1-i]=="Shield":
			balance = 0.64
		if k>=3 and equipped[1-i]!="Grasshopper" and actions[1-i]*balance>weight:
			playing = 1-i
			weight = actions[playing]*balance
		if weight>0.001:
			var strike := _rotation(action_clips[playing],k,action_sample[playing],_mirrored(a,playing))
			if equipped[playing]=="Kogetsu" and k<=2:
				var slash := ATHLETE.get_animation(SWORD_BODIES[cut_stage[playing]])
				var t := clampf(float(ages[playing])/ACTION_TIME.Kogetsu,0.0,1.0)
				if cut_stage[playing]==0:
					t = float(action_sample[playing])/action_clips[playing].length
				var attack := _rotation(slash,k,slash.length*t,_mirrored(a,playing))
				var rotation := attack.get_euler()
				rotation.x = clampf(rotation.x,-0.34,0.22)
				rotation.y = clampf(rotation.y,-0.85,0.85)
				strike = strike.slerp(Quaternion.from_euler(rotation),0.75)
			elif equipped[playing]=="Shield":
				var side := -1.0 if playing==0 else 1.0
				if k<3:
					strike = _shield_torso(k,playing,strike)
				elif k>=3 and playing==i:
					# Tuck the elbow under the casting wrist and present the palm at sternum height.
					var brace := Vector3(0.81,-side*0.08,side*0.21)
					if k>=5:
						brace = Vector3(2.08,side*0.26,-side*0.09)
					if k>=7:
						brace = Vector3(2.82,side*0.42,-side*0.38)
					strike = Quaternion.from_euler(brace).slerp(strike,0.15)
				elif k>=3:
					var reserve := Vector3(0.19,side*0.10,-side*0.19)
					if k>=5:
						reserve = Vector3(1.97,-side*0.28,side*0.17)
					strike = Quaternion.from_euler(reserve)
			elif k>=3 and playing==i and equipped[i] in Catalog.SHOOTERS:
				var extension := smoothstep(0.012,0.072,float(ages[i]))
				var aim_pitch := (1.30 if k<5 else 1.59)+pitch
				var target := Quaternion.from_euler(Vector3(aim_pitch,0,(-0.08 if i==0 else 0.08)))
				var alignment := 0.65 if equipped[i]=="Asteroid" else 0.36
				strike = strike.slerp(target,alignment*extension)
			q = q.slerp(strike,weight)
		weight = maxf(weight,guard_weight)
		if k==1:
			var spine := q.get_euler()
			spine.y *= 0.82
			# The source runner has a heavier thorax and a longer neck. Keep the
			# head above these shorter legs while preserving shoulder counter-rotation.
			spine.x = lerpf(spine.x,clampf(spine.x,-0.19-0.10*sprint,0.10),run*(1.0-weight))
			spine.x = lerpf(spine.x,clampf(spine.x,-0.060,0.075),(1.0-run)*(1.0-weight))
			spine.z *= 1.0-0.38*run*(1.0-weight)
			var gait_weight := forward_gait*run*(1.0-weight)*(1.0-air_mix)
			var source_spine := step.get_euler()
			spine.y = lerpf(spine.y,source_spine.y*lerpf(0.64,0.35,sprint),gait_weight)
			spine.z = lerpf(spine.z,source_spine.z*0.44,gait_weight)
			spine.x = lerpf(spine.x,source_spine.x*lerpf(0.41,0.57,sprint),gait_weight)
			var rest_shift := sin(clock*0.88)*0.60+sin(clock*1.37+0.8)*0.40
			spine.y += (0.14*support_side+0.031*rest_shift)*(1.0-run)*(1.0-weight)
			spine.z += 0.023*rest_shift*(1.0-run)*(1.0-weight)
			if "Kogetsu" in equipped:
				var blade_side := 1.0 if equipped[1]=="Kogetsu" else -1.0
				var guard := (1.0-run)*(1.0-air_mix)*(1.0-maxf(actions[0],actions[1]))
				spine = spine.lerp(Vector3(-0.19,-blade_side*0.36,blade_side*0.043+rest_shift*0.02),guard*0.90)
			if equipped[dominant] in Catalog.SHOOTERS:
				spine.y *= 1.0-0.60*actions[dominant]
			if equipped[dominant]=="Kogetsu" and actions[dominant]>0.0:
				var t := float(ages[dominant])/ACTION_TIME.Kogetsu
				var stage: int = cut_stage[dominant]
				var cut_turn := _cut_curve(CUT_TURNS[stage],t)
				var sign_hand := 1 if dominant==1 else -1
				# Chest and feet share the pelvis, but the eyes and wrist retain
				# the committed bearing as the belt unwinds beneath them.
				var slash_torso := Vector3(cut_turn.x,cut_turn.z*sign_hand,cut_shift[dominant].x*sign_hand*1.5)
				# The source take has very wide torso turns. Keep its lean and
				# shoulder inclination but share the yaw with the actual belt.
				var captured := q.get_euler()
				slash_torso.x += clampf(captured.x-slash_torso.x,-0.12,0.12)*0.55
				slash_torso.y = clampf(slash_torso.y+aim_twist,-0.57,0.57)-aim_twist
				slash_torso.z = lerpf(slash_torso.z,clampf(captured.z,-0.22,0.22),0.40)
				if stage==0:
					var take := action_clips[dominant].rotation_track_interpolate(1,action_sample[dominant]).get_euler()
					var take_torso := Vector3(take.x*0.52-0.14,clampf(take.y*0.36,-0.72,0.76)*sign_hand-aim_twist,take.z*sign_hand*0.68)
					slash_torso = slash_torso.lerp(take_torso,0.80*(1.0-smoothstep(0.78,1.0,t)))
				# The rising silhouette stretches above the sword shoulder while
				# the torso leans away. Carry that tilt into the following pose.
				var rise := _high_reach(stage,t)
				slash_torso.z += sign_hand*0.47*rise
				slash_torso.x -= 0.10*rise
				if t<0.21:
					var local_entry: Quaternion = m.body.global_basis.orthonormalized().get_rotation_quaternion().inverse()*cut_spine_entry[dominant]
					var entry := (aim.inverse()*local_entry).get_euler()-torso_lean
					slash_torso = entry.lerp(slash_torso,smoothstep(0.0,0.21,t))
				spine = spine.lerp(slash_torso,actions[dominant])
			if equipped[dominant]=="Spider" and actions[dominant]>0.0:
				var side := -1.0 if dominant==0 else 1.0
				var age: float = ages[dominant]
				spine += Vector3(-0.12,-side*0.33,side*0.060)*_wire_draw(age)
				spine += Vector3(-0.20,side*0.36,-side*0.075)*_wire_drive(age)
			if air_mix>0:
				var stretch := smoothstep(0.19,0.83,flight_phase)
				# The push extends the chest. The sternum then folds toward the
				# gathered knees and opens again to spot the landing.
				var fold := smoothstep(0.14,0.44,flight_phase)*(1.0-smoothstep(0.54,0.83,flight_phase))
				spine.x = lerpf(spine.x,-0.14-0.26*fold+0.08*stretch-0.11*landing_reach,air_mix*(1.0-weight))
				spine.y = lerpf(spine.y,(0.13 if aerial_lead==0 else -0.13)*(1.0-stretch*0.8),air_mix)
				spine.z = lerpf(spine.z,0.03 if aerial_lead==0 else -0.03,air_mix*(1.0-weight))
			spine.x -= float(m.get("pad_load",0.0))*0.37
			spine.x -= sin(PI*clampf(land_age/0.24,0,1))*0.14
			q = Quaternion.from_euler(torso_lean+spine)
			var brace := Vector3(force.z*0.53,force.x*0.16+force.z*0.11,-force.x*0.54)
			brace.y += impact_turn
			q = Quaternion.from_euler(brace*recoil)*q
		elif k==2:
			var look := q.get_euler()
			look.y *= 0.28
			look.x = look.x*lerpf(0.52,0.19,run) + pitch*0.75 + breath*0.012
			look.z *= 0.50
			if sight_hold>0.:
				look.z -= (.18 if rifle_hand==1 else -.18)*sight_hold
				look.x -= .055*sight_hold
			q = Quaternion.from_euler(look)
			q = Quaternion.from_euler(Vector3(force.z*0.45,force.x*0.38,-force.x*0.51)*head_recoil)*q
		elif k>=3 and hand_recoil>0.001:
			# The struck shoulder folds in. The other hand flares for balance.
			var side := -1.0 if i==0 else 1.0
			var near := 0.5-0.46*force.x*side
			var flinch := Vector3(0.22+0.52*near+0.27*maxf(0.0,force.z),side*0.06,side*(0.27+0.40*(1.0-near)))
			if k>=5:
				flinch = Vector3(1.42+0.78*near+0.27*maxf(0.0,force.z),side*(0.12+0.31*near),-side*0.33)
			if k>=7:
				flinch.x += 0.14
			flinch.y += side*0.53*maxf(0.0,force.z)
			var authored := PERFORMANCES.get_animation("hit")
			var catch := authored.rotation_track_interpolate(k,clampf(impact_age/0.39,0.0,1.0)*authored.length)
			var wanted := Quaternion.from_euler(flinch).slerp(catch,0.28)
			q = q.slerp(wanted,minf(1.0,hand_recoil*(1.0-0.54*float(actions[i]))))
		var track_aim := aim
		if k!=2:
			track_aim = Quaternion.IDENTITY.slerp(aim,1.0-side_blend*run*0.42*(1.0-weight))
		world.append(track_aim*q)
	if equipped[0]=="Kogetsu" and equipped[1]=="Kogetsu" and actions[0]>0.0 and actions[1]>0.0:
		var turns: Array[Quaternion] = []
		for i in 2:
			var t := float(ages[i])/ACTION_TIME.Kogetsu
			var turn := _cut_curve(CUT_TURNS[cut_stage[i]],t)
			var hand := 1.0 if i==1 else -1.0
			var spine := Vector3(turn.x,clampf(turn.z*hand+aim_twist,-0.57,0.57),hand*cut_shift[i].x)
			turns.append(Quaternion.from_euler(spine+torso_lean))
		world[1] = turns[0].slerp(turns[1],Hands.cut_share(ages[1],ages[0]))
	if "Kogetsu" in equipped:
		var prior: Quaternion = m.chest.quaternion
		var change := prior.angle_to(world[1])
		world[1] = prior.slerp(world[1],minf(1.0,10.0*dt/maxf(0.0001,change)))
	m.chest.quaternion = world[1]
	m.chest.position = BELT-m.chest.basis*BELT+Vector3.UP*(0.007*breath*(1.0-run))
	m.head.quaternion = world[1].inverse()*world[2]
	for i in 2:
		var other := 1-i
		var shooter: bool = equipped[i] in Catalog.SHOOTERS
		if (equipped[i] in ["Shield","Spider","Grasshopper",""] or shooter) and equipped[other]!="Kogetsu":
			var resting := (1.0-run)*(1.0-float(actions[i]))*(1.0-float(actions[other]))*(1.0-hand_recoil)*(1.0-air_mix)
			if shooter: resting *= 1.0-float(cube_hold[i])
			if resting>0.001:
				var relaxed := Vector3(0.025,-0.425,-0.102-0.018*breath)
				_reach_arm(world,i,aim,relaxed,resting*0.74,Vector3(0.31,-0.52,0.82))
		var driving := (forward_gait+0.65*retreat_gait)*run*(1.0-air_mix)*(1.0-float(actions[i]))
		driving *= 1.0-0.88*maxf(float(actions[other]),hand_recoil)
		if driving>0.001 and equipped[i]!="Kogetsu" and equipped[i] not in Catalog.SNIPERS:
			# The Armed take holds an imaginary weapon off to one side. Mirror
			# its free arm half a cycle later for the other shoulder. Keep the
			# elbow drive, but let both hands pass close to the field jacket.
			var swing_t := fposmod(gait_t+0.5*i,1.0)*step_clip.length
			var other_t := fposmod(gait_t+0.5*(1-i),1.0)*step_clip.length
			var elbow := step_clip.rotation_track_interpolate(3,swing_t)*Vector3.DOWN
			var opposite := step_clip.rotation_track_interpolate(3,other_t)*Vector3.DOWN
			var hand := elbow*0.251+step_clip.rotation_track_interpolate(5,swing_t)*Vector3.DOWN*0.242
			var returning := opposite*0.251+step_clip.rotation_track_interpolate(5,other_t)*Vector3.DOWN*0.242
			var trailing := clampf(0.5+(hand.z-returning.z)*lerpf(1.38,2.0,retreat_gait),0.0,1.0)
			# Fold the elbow as the hand approaches the lower chest. On the
			# return the elbow leads and the wrist passes close to the hip.
			hand = Vector3(0.018,-0.205,-0.275).lerp(Vector3(0.065,-0.378,0.19),trailing)
			hand.y -= 0.035*sin(PI*trailing)
			var pole := Vector3(0.22,elbow.y,elbow.z+0.48)
			_reach_arm(world,i,aim,hand,driving*(1.0-sprint),pole)
			var free_wrist := world[5+i]*Quaternion(Vector3.RIGHT,-0.12)
			world[7+i] = world[7+i].slerp(free_wrist,driving*(1.0-sprint)*0.84)
		var lateral_guard := side_blend*run*(1.0-air_mix)*(1.0-maxf(float(actions[i]),float(actions[other])))
		if lateral_guard>0.001:
			# In a shuffle the near hand covers the new direction and the far
			# elbow carries behind the ribs. The next support foot changes their
			# height and depth without holding both arms out through the stride.
			var side := -1.0 if i==0 else 1.0
			var near := 0.5+0.5*travel_local.x*side
			var beat := sin((phase+0.07)*TAU)*side
			var hand := Vector3(0.068,-0.31,0.015).lerp(Vector3(0.083,-0.22,-0.245),near)
			hand += Vector3(0.009,-0.037,0.059)*beat
			if shooter:
				hand.z -= 0.065*float(cube_hold[i])
			var elbow := Vector3(0.25,-0.70,0.67)
			_reach_arm(world,i,aim,hand,lateral_guard*(1.0-hand_recoil)*0.94,elbow)
		var using_hand: float = 0.0 if equipped[i]=="Grasshopper" else actions[i]
		if shooter and air_mix<0.8:
			# The hovering cube is a separate prop. Start with an open palm to
			# its inside, then let the forearm and hand sweep forward together.
			var age: float = ages[i]
			var casting := float(actions[i])*smoothstep(0.0,0.075,age)
			var extend := smoothstep(0.015,0.12,age)
			var hand := Vector3(0.135,-0.215,-0.145).lerp(Vector3(0.065,-0.10,-0.464),extend)
			hand.x += 0.090*sin(PI*extend)
			var caster_aim := aim*Quaternion(Vector3.RIGHT,pitch)
			var carrying := float(cube_hold[i])*(1.0-0.62*run)*(1.0-hand_recoil)*(1.0-float(actions[i]))
			if equipped[other] not in Catalog.SHOOTERS:
				carrying *= 1.0-float(actions[other])
			_reach_arm(world,i,aim,Vector3(0.12,-0.245,-0.17),carrying*0.86,Vector3(0.40,-0.85,0.27))
			_reach_arm(world,i,caster_aim,hand,casting,Vector3(0.40,-0.68,0.55))
			var palm := caster_aim*Quaternion.from_euler(Vector3(1.33,-0.10,(-0.70 if i==0 else 0.70)))
			world[7+i] = world[7+i].slerp(palm,clampf(0.78*carrying+casting,0.0,1.0))
		if air_mix>0.01 and using_hand<0.70:
			# An asymmetric runner's bound keeps the forward knee under the
			# opposite hand and lets the trailing arm counter the launch.
			var hand := Vector3(0.07,-0.020,-0.36) if i!=aerial_lead else Vector3(0.11,-0.32,0.17)
			var crest := Vector3(0.085,-0.24,-0.20) if i!=aerial_lead else Vector3(0.105,-0.115,-0.245)
			var recover := Vector3(0.20,-0.34,-0.03) if i!=aerial_lead else Vector3(0.23,-0.25,-0.135)
			hand = hand.lerp(crest,smoothstep(0.17,0.52,flight_phase))
			hand = hand.lerp(recover,smoothstep(0.48,0.86,flight_phase))
			hand = hand.lerp(Vector3(0.16,-0.29,-0.17),landing_reach*0.68)
			var elbow := Vector3(0.20,-0.96,0.20) if i!=aerial_lead else Vector3(0.28,-0.34,0.88)
			_reach_arm(world,i,aim,hand,air_mix*(1.0-using_hand)*0.85,elbow)
		if m.get("pad_load",0.0)>0.001 and using_hand<0.70:
			var backswing := Vector3(0.095,-0.22,0.29) if i==1 else Vector3(0.09,-0.32,0.20)
			_reach_arm(world,i,aim,backswing,float(m.pad_load)*(1.0-using_hand)*0.75,Vector3(0.11,-0.35,0.91))
		if equipped[i]=="Spider" and actions[i]>0.001:
			var start: Vector3 = m.arms[i].global_position
			var target: Vector3 = a.get(Hands.role_at(i,a.get("main_on_left",false))+"_wire_target",start+m.body.global_basis*Vector3.FORWARD)
			var local: Vector3 = m.body.global_basis.orthonormalized().inverse()*start.direction_to(target)
			var age: float = ages[i]
			var draw := _wire_draw(age)
			var reach := _wire_drive(age)
			var side := -1.0 if i==0 else 1.0
			# Chamber at the ribs, drive from the shoulder, then release the elbow.
			var hand := wire_entry[i].lerp(Vector3(0.086,-0.13,0.12),smoothstep(0,0.086,age))
			hand = hand.lerp(Vector3(0.035,-0.35,-0.11),smoothstep(0.29,0.45,age))
			var captured := action_clips[i].position_track_interpolate(14,action_sample[i])
			hand += (captured-hand).limit_length(0.20)*smoothstep(0.0,0.08,age)*0.68
			hand = hand.lerp(Vector3(local.x*side,local.y,local.z)*0.486,reach)
			_reach_arm(world,i,Quaternion.IDENTITY,hand,actions[i],Vector3(0.52,-0.45,0.78))
			world[7+i] = world[7+i].slerp(Quaternion(world[7+i]*Vector3.DOWN,local)*world[7+i],actions[i]*reach)
			if equipped[other]!="Kogetsu" and actions[other]<0.05:
				var counter := Vector3(0.12,-0.27,0.0).lerp(Vector3(-0.074,-0.105,-0.35),draw)
				counter = counter.lerp(Vector3(0.235,-0.23,0.24),reach)
				_reach_arm(world,other,aim,counter,maxf(draw,reach)*0.82,Vector3(0.29,-0.44,0.85))
		if equipped[i]=="Kogetsu" and equipped[other]!="Kogetsu":
			var t := clampf(float(ages[i])/ACTION_TIME.Kogetsu,0.0,1.0)
			var ready_weight := (1.0-run)*0.91 if equipped[other] not in Catalog.SHOOTERS else 0.0
			var reach_weight := maxf(ready_weight,actions[i])
			reach_weight *= (1.0-float(actions[other]))*(1.0-0.67*clampf(hand_recoil,0.0,1.0))
			reach_weight *= 1.0-smoothstep(0.0,0.16,float(swap_blend[i]))
			if reach_weight>0.001:
				var counter := _cut_curve(FREE_HAND[cut_stage[i]],t)
				if cut_stage[i]==0 and actions[i]>0.0:
					var upper := action_clips[i].rotation_track_interpolate(3,action_sample[i])*Vector3.DOWN
					var forearm := action_clips[i].rotation_track_interpolate(5,action_sample[i])*Vector3.DOWN
					var capture := _opening_arm_space(i)*(upper*0.251+forearm*0.242)
					capture.x *= -1.0
					counter = counter.lerp(capture,0.62*(1.0-smoothstep(0.75,1.0,t)))
					# As the jacket turns away, let the free glove pass the ribs
					# before it settles beside the hip.
					counter.x -= 0.082*smoothstep(0.52,0.66,t)*(1.0-smoothstep(0.80,0.95,t))
				if t<0.24:
					var start: Vector3 = aim.inverse()*(m.body.global_basis.orthonormalized().inverse()*cut_free_entry[i])
					start.x *= -1.0 if other==0 else 1.0
					counter = start.lerp(counter,smoothstep(0.0,0.24,t))
				var anchor := Vector3(0.035,-0.355,-0.105)
				_reach_arm(world,other,aim,anchor.lerp(counter,actions[i]),reach_weight,Vector3(0.16,-0.88,0.49))
				world[7+other] = world[5+other]*Quaternion(Vector3.RIGHT,-0.12)
	for i in 2:
		var side := -1.0 if i==0 else 1.0
		var rise := ready.position_track_interpolate(12+i,ready_time).lerp(
			step_clip.position_track_interpolate(12+i,gait_t*step_clip.length),run)
		m.arms[i].position = Vector3(side*0.169,1.368,0)+rise.limit_length(0.034)*0.70
		m.arms[i].position.y += side*cos(TAU*(phase-0.065))*lerpf(0.006,0.013,sprint)*forward_gait*run*(1.0-air_mix)
		m.arms[i].position.z -= float(actions[i])*0.015
		var blade_aim := aim
		var under_guard := 0.0
		if equipped[i]=="Kogetsu":
			var beat := cos(TAU*(phase+0.5*i))
			var carrying := Vector3(-0.034,-0.265,-0.26)
			var travelling := Vector3(0.055,-0.34+0.032*beat,-0.12+0.07*beat)
			carrying = carrying.lerp(travelling,run*(1.0-0.48*side_blend))
			_reach_arm(world,i,aim,carrying,(1.0-float(actions[i]))*(1.0-air_mix*0.42),
				Vector3(0.32,-0.87,0.55))
			if equipped[1-i]=="Shield":
				var t := float(ages[i])/ACTION_TIME.Kogetsu
				if cut_stage[i]==0:
					under_guard = smoothstep(0.58,0.80,t)*actions[1-i]
				elif cut_stage[i]==1:
					under_guard = (1.0-smoothstep(0.28,0.47,t))*actions[1-i]
		if cut_hold[i]>0.0:
			var bearing := atan2(-cut_direction[i].x,-cut_direction[i].y)
			var locked := Quaternion(Vector3.UP,angle_difference(m.body.rotation.y,bearing))*Quaternion(Vector3.RIGHT,cut_pitch[i])
			blade_aim = aim.slerp(locked,cut_hold[i])
		if equipped[i]=="Kogetsu" and actions[i]>0.0:
			var t := float(ages[i])/ACTION_TIME.Kogetsu
			var hand := _cut_curve(CUT_HANDS[cut_stage[i]],t)
			var captured := action_clips[i].position_track_interpolate(14,action_sample[i])
			# Preserve the hand's contact height and the space beside a live
			# second-hand Shield. Retain more of the take on the follow-through.
			var high := _high_reach(cut_stage[i],t)
			var freedom := (1.0-0.82*contact_weight(i))*(1.0-0.72*under_guard)*(1.0-0.81*high)
			var elbow_plane := Vector3(0.29,-0.90,0.40)
			if cut_stage[i]==0:
				var arm_space := _opening_arm_space(i)
				var sample_time: float = action_sample[i]
				var upper := arm_space*(action_clips[i].rotation_track_interpolate(4,sample_time)*Vector3.DOWN)
				var forearm := arm_space*(action_clips[i].rotation_track_interpolate(6,sample_time)*Vector3.DOWN)
				# Reconstruct the wrist from the interpolated rotations. Blending
				# endpoint positions between keys takes a shortcut through the elbow.
				captured = upper*0.251+forearm*0.242
				# Keep the wide travelling hilt and opening elbow together. Fit the
				# reach into the gameplay contact, then carry on into the low link.
				var source_mix := 0.78*(1.0-smoothstep(0.72,1.0,t))*(1.0-contact_weight(i)*0.62)
				hand = hand.lerp(captured,source_mix*(1.0-under_guard))
				var source_pole := upper.slide(captured.normalized())
				elbow_plane = elbow_plane.lerp(source_pole.normalized(),source_mix*smoothstep(0.08,0.30,source_pole.length()))
			else:
				hand += (captured-hand).limit_length(0.065)*freedom
			hand += Vector3(-0.065,-0.11,-0.02)*under_guard
			if t<0.24:
				var start: Vector3 = blade_aim.inverse()*(m.body.global_basis.orthonormalized().inverse()*cut_hand_entry[i])
				start.x *= side
				hand = start.lerp(hand,smoothstep(0.0,0.24,t))
			# Carry the hilt around the outside of the jacket and temple when
			# chambering a high cut. The return is wound below the off-hand guard.
			if cut_stage[i]==2:
				var chamber := smoothstep(0.018,0.060,ages[i])*(1.0-smoothstep(0.127,0.182,ages[i]))
				hand.x += 0.095*chamber
			if cut_stage[i]==1:
				elbow_plane = Vector3(0.34,-0.54,0.78)
			elif cut_stage[i]==2:
				elbow_plane = Vector3(0.53,-0.73,0.46)
			elbow_plane = elbow_plane.lerp(Vector3(0.74,-0.64,0.43),high)
			var lifted := smoothstep(-0.15,0.22,hand.y)
			var forward := smoothstep(0.14,0.43,-hand.z)
			m.arms[i].position += Vector3(side*0.009*lifted,0.043*lifted,-0.041*forward)*float(actions[i])
			_reach_arm(world,i,blade_aim,hand,actions[i],elbow_plane)
		var blade: bool = equipped[i]=="Kogetsu"
		m.swords[i].visible = blade
		if blade:
			# Keep the hilt in the gripping fingers. The wrist and forearm carry
			# the blade through guard, swing and recovery as one object.
			var guard := Vector3(-side*0.16,0.51,-0.85).normalized()
			guard = guard.lerp(Vector3(side*0.55,0.08,-0.83),run*0.68).normalized()
			var t := float(ages[i])/ACTION_TIME.Kogetsu
			var direction := _cut_curve(CUT_EDGES[cut_stage[i]],t).normalized()
			# Let the second cut start below the other forearm and panel.
			direction = direction.slerp(Vector3(-0.79,-0.61,0.02).normalized(),under_guard*0.85)
			direction.x *= side
			var axis := blade_aim*direction
			var entry_end := 0.15 if cut_stage[i]==0 else 0.24
			if t<entry_end:
				var start: Vector3 = m.body.global_basis.orthonormalized().inverse()*cut_entry[i]
				axis = start.slerp(axis,smoothstep(0.0,entry_end,t))
			axis = (aim*guard).slerp(axis,float(actions[i]))
			var root_frame: Basis = m.body.global_basis.orthonormalized()
			var forearm := root_frame*(world[5+i]*Vector3.DOWN)
			var grip := _grip_frame(i,root_frame*axis,forearm)
			world[7+i] = (root_frame.inverse()*grip).get_rotation_quaternion()
			var grip_flex := 0.30
			if cut_stage[i]==0:
				grip_flex += 0.23*smoothstep(0.11,0.17,ages[i])*(1.0-smoothstep(0.30,0.36,ages[i]))
			var carry := _carry_grip(world[3+i],world[5+i],world[7+i],grip_flex,i)
			world[3+i] = carry[0]
			world[5+i] = carry[1]
			# The grip crosses the palm diagonally from the index to the little finger.
			m.swords[i].quaternion = Quaternion(Vector3.RIGHT,-HILT_CANT)*Quaternion(Vector3.FORWARD,-side*PI*0.5)
		var rifle_side: int = i if equipped[i] in Catalog.SNIPERS else rifle_hand
		var scope_aim := aim*Quaternion(Vector3.RIGHT,pitch)
		if rifle_side>=0:
			if equipped[0] in Catalog.SNIPERS and equipped[1] in Catalog.SNIPERS:
				var bank := Hands.role_at(i,a.get("main_on_left",false))
				var marked_axis := preload("res://battle_frontend/twin_sniper.gd").aim_axis(a,bank)
				if not marked_axis.is_zero_approx():
					var body_frame: Basis = m.body.global_basis.orthonormalized()
					var direction_basis := Basis(Vector3.UP,atan2(-marked_axis.x,-marked_axis.z))*Basis(Vector3.RIGHT,asin(clampf(marked_axis.y,-1.0,1.0)))
					scope_aim=(body_frame.inverse()*direction_basis).get_rotation_quaternion()
			var recoil_time := float(ages[rifle_side])
			var kick := exp(-recoil_time*18.0)*(0.056 if equipped[rifle_side]=="Ibis" else 0.026)
			var rifle_weight := (1.0-hand_recoil*0.67)*(1.0-air_mix*0.35)
			var elbow_plane := scope_aim.inverse()*(world[3+i]*Vector3.DOWN)
			elbow_plane.x *= side
			if i==rifle_side:
				# As the torso drops into the dash, keep the butt in the
				# shoulder pocket beside the cheek, including during recoil.
				var pocket := 0.046*sin(PI*float(a.dash_phase)) if dash_clip else 0.0
				_reach_arm(world,i,scope_aim,Vector3(-0.022+pocket,-0.058,-0.204+kick),rifle_weight,Vector3(0.74,-0.71,0.41).lerp(elbow_plane,0.54))
			elif actions[i]<0.05 and equipped[i]!="Kogetsu":
				_reach_arm(world,i,scope_aim,Vector3(-0.184,-0.127,-0.401+kick),rifle_weight*(1.0-float(cube_hold[i])),Vector3(0.48,-0.76,0.54).lerp(elbow_plane,0.54))
		if blade or equipped[1-i]=="Kogetsu":
			_sleeve_frame(world,i)
		var shoulder := world[1].inverse()*world[3+i]
		var elbow := world[3+i].inverse()*world[5+i]
		var wrist := world[5+i].inverse()*world[7+i]
		var blend := 1.0
		if swap_blend[i]>0.0:
			blend = 1.0-exp(-dt*24.0)
			swap_blend[i] -= dt
		# These rigid pivots inherit character scale from the body. Quaternion
		# setters retain tiny local stretches left by world-space contact IK,
		# which otherwise compound over successive cuts.
		m.arms[i].basis = Basis(m.arms[i].quaternion.slerp(shoulder,blend).normalized())
		m.elbows[i].basis = Basis(m.elbows[i].quaternion.slerp(elbow,blend).normalized())
		m.wrists[i].basis = Basis(m.wrists[i].quaternion.slerp(wrist,blend).normalized())
		if blade:
			if blend<1.0:
				# Interpolate the pictured weapon once. Interpolating the local
				# wrist through two moving parent joints applies their turns twice.
				var root_frame: Quaternion = m.body.global_basis.orthonormalized().get_rotation_quaternion()
				var carried := last_grip[i].slerp(root_frame*world[7+i],blend)
				m.wrists[i].global_basis = Basis(carried.normalized()).scaled(Vector3.ONE*m.body.scale.y)
			grip_ready[i] = true
		var rifle: MeshInstance3D = m.rifles[i]
		rifle.visible = equipped[i] in Catalog.SNIPERS
		if rifle.visible:
			var gun: String = a.get(Hands.role_at(i,a.get("main_on_left",false))+"_held_gun","")
			rifle.mesh = preload("res://battle_frontend/gunner_props.gd").mesh_for(gun) if gun!="" else preload("res://battle_frontend/sniper_field_gear.gd").rifle(equipped[i])
			rifle.global_basis = m.body.global_basis*Basis(scope_aim)
			rifle.global_position = m.wrists[i].to_global(Vector3(0,-0.045,0))
		m.cubes[i].visible = cube_hold[i]>0.0 and not m.get("field_cubes",false)
		if m.cubes[i].visible:
			var cube: MeshInstance3D = m.cubes[i]
			var pieces := preload("res://battle_frontend/shooter_allocation.gd").pieces(a,Hands.role_at(i,a.get("main_on_left",false)))
			var mesh := preload("res://battle_frontend/trigger_props.gd").shooter_cube(pieces)
			if cube.mesh!=mesh:
				cube.mesh = mesh
				cube.material_override.set_shader_parameter("layers",1.0 if pieces==1 else (2.0 if pieces==8 else 3.0))
			var edge := Catalog.cube_edge(a,equipped[i])
			cube.position = Catalog.cube_offset(a,i,m.body.scale.y,edge)-Vector3.UP*preload("res://battle_frontend/trion_body.gd").crouch_drop(a)
			cube.rotation = Vector3(0.22+0.06*breath,side*clock*0.40,side*0.29)
			cube.scale = Vector3.ONE*edge
			cube.material_override.set_shader_parameter("division",actions[i])

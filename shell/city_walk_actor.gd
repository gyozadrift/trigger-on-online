# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Node3D

const Jacket := preload("res://shell/jacket_emblem.gd")
const WeaponLight := preload("res://shell/weapon_light.gd")

var wardrobe
var actor := {}
var rig := {}
var pictured := Vector3.ZERO
var mode := "ground"
var support_y := 0.0
var voice: AudioStreamPlayer3D
var steps: Array = []
var snow_steps: Array = []
var snowy := false          # The field lies under snow (frozen sound.gd `snow_ground`).
var under_sky := Callable()
var cue := Callable()       # The field's sounds at a place (sound.gd::play_at).
var heard := ""             # The way of moving last heard: "" before the first pose of a sighting.
var falling := 0.0          # The speed of the fall now ending.
var stroke_at := 0.0
var rolled := 0.0
var emblem: Texture2D        # Its squad's drawn emblem, or null for the default mark.
var bus_for := Callable()  # Which bus a sound at a point plays through.
var stepped := -INF        # When it was last heard to step, and until when it is not
var quiet_until := -INF    # (hearing.gd: a step heard before it came into view).
# On the river, from the field: the water's own shader and its level, for a swimmer's
# wake (frozen arena_view.gd `wakes`), and the current at a point, which a swimmer's
# stroke is told from.
var river_shader: Shader
var river_level := 0.0
var drift_for := Callable()
var wake: MeshInstance3D
# How long after a Thruster push ends it can still be drawn: its last tick reaches this seat
# in a view up to 2 ticks later, another fighter's rig blends 0.05 s to each view
# (city_walk.gd), and the rest is room for a view that comes late.
const PUSH_DRAWN_LATE := 0.15
var variation := RandomNumberGenerator.new()
var departure # Frozen bailout.gd while the trion body leaves the field.
var stoop := 0.0 # The crouch the worker knows of, without that kneeling.
var kneel := 0.0 # How far it is down while its Mole Claw is on its way (city_arms.gd: actor.rooted).
const KNEEL := 0.62
# Another fighter's rig: where it was drawn when its latest pose arrived, and when.
var origin := Vector3.ZERO
var arrival := 0.0
var origin_facing := Vector2.UP
var pose_blend := 1.0
# Kept loaded after the warm-up: unloading the script would free its shaders
# and their compiled programs with it.
static var departure_script: GDScript
# Frozen bailout.gd makes the core's material anew for each departure, and its GPU
# program lives only while some material of that kind does: the warm-up's is kept.
static var core_finish: Material
var warm_core: MeshInstance3D

func bind(seat: int, squad: int, member: int, look: Dictionary, feet: Vector3, facing: Vector2) -> void:
	wardrobe = load("res://battle_frontend/agent_model.gd").new()
	preload("res://shell/uniform_fit.gd").prepare(load("res://battle_frontend/field_kit.gd"))
	actor = _subject(seat,squad,member,look.duplicate(true),feet,facing)
	pictured = feet
	support_y = feet.y
	voice = AudioStreamPlayer3D.new()
	voice.unit_size = 3.6
	voice.panning_strength = 1.5
	voice.max_db = -2.0
	voice.bus = &"Effects"
	add_child(voice)
	for side in ["left","right"]:
		var base := "res://battle_frontend/art/audio/step_"+str(side)
		steps.append([load(base+".wav"),load(base+"_b.wav")])
		var snow := "res://battle_frontend/art/audio/snow_step_"+str(side)
		snow_steps.append([load(snow+".wav"),load(snow+"_b.wav")])
	rig = wardrobe.create(self,actor,false)
	Jacket.prepare(rig.kit)
	WeaponLight.prepare()
	rig.merge({"render_air":0.0,"render_gait":-1.0,"swing_fraction":-1.0,"swing_ages":{},"pad_load":0.0,"field_cubes":true},true)
	rig.root.position = feet

# Its squad's emblem, or null for the default: at once with the body, and again when the bytes arrive
# (city_walk.gd). The one place a texture is handed to a body.
func wear(texture: Texture2D) -> void:
	emblem = texture
	Jacket.wear(rig.kit,texture)

# The fighter as frozen battle.gd:337 starts it, with the fields the rig reads. `member`
# is its place in its squad (battle.gd:330), the number on its jersey (field_kit.gd:77).
# A person's look has a face, and frozen draws a Branch recruit at the design height
# (battle.gd:359, trion_body.gd:119-122). A generated fighter's look has none
# (battle.gd:375-376): frozen gives it a face by its place (cast_head.gd:173) and a
# height by its place (trion_body.gd:122). The height is drawn only: the worker's
# volumes and this game's reticle (city_walk_controls.gd::_body_distance) keep the
# design height for every fighter.
func _subject(seat: int, squad: int, member: int, look: Dictionary, feet: Vector3, facing: Vector2) -> Dictionary:
	var subject := {"id":seat,"member":member,"team":squad,"appearance":look,"pos":Vector2(feet.x,feet.z),"facing":facing,"main":"","sub":"","alive":true,"elevation":feet.y,"air_height":0.0,"vertical_speed":0.0,"travel_velocity":Vector2.ZERO,"aim_pitch":0.0,"pose_clock":0.0,"lost_limbs":{},"stats":{}}
	if look.has("face"): subject.branch_id = "field"
	return subject

# In view, for the first time or again: the same body for a new subject. Frozen keeps a
# model while its fighter looks the same (arena_view.gd:425-431) and hands it a new
# actor Dictionary only between matches; its rig then starts its stance, head and blade
# work afresh (agent_motion.gd:306, cast_head.gd:136, kogetsu_footwork.gd:24,
# kogetsu_opener.gd:256). Doing so at each sighting is this game's own, so that nothing
# of an earlier sighting is shown (tools/test_field_rigs.gd). The body still holds its
# last pose until present() poses it for the new subject, and shows it: it is hidden
# here, whatever its caller left it, so that pose is never drawn at the new place.
func appear(feet: Vector3, facing: Vector2) -> void:
	hide()
	restore()
	actor = _subject(int(actor.id),int(actor.team),int(actor.member),actor.appearance,feet,facing)
	pictured = feet
	origin = feet
	support_y = feet.y
	mode = "ground"
	heard = ""
	rolled = 0.0
	kneel = -1.0 # Down already where its first pose finds it on a claw.
	rig.swing_ages.clear()
	rig.root.position = feet

# Frozen arena_view.gd::_update_agent for an agent that is no longer alive.
func depart(voluntary: bool) -> void:
	if not actor.alive: return
	actor.alive = false
	actor.voluntary_exit = voluntary
	if departure_script == null: departure_script = load("res://battle_frontend/bailout.gd")
	departure = departure_script.new()
	departure.start(rig,actor)

# Show for one frame, behind the transfer panel, every part this body only wears in use: the
# Scorpion and Raygust blades, the Bagworm's cloak and hood, the seals of lost limbs. Returns
# the parts shown. The next pose decides which of them stay (agent_model.gd).
func reveal_parts() -> Array[Node3D]:
	var shown: Array[Node3D] = []
	for part: Node3D in rig.root.find_children("*","Node3D",true,false):
		if not part.visible:
			part.show()
			shown.append(part)
	return shown

# Draw the departure once behind the transfer panel: its dissolve, core and
# wake programs are then ready when a fighter really leaves.
func warm_departure(seen_at: Vector3) -> void:
	depart(false)
	# Just past the launch (0.14 s dissolve + 0.10 s): the wake starts at the chest
	# and runs out into the camera's view, so it is really drawn.
	departure.advance(0.27)
	# The core is at the chest, which the camera may not see: its mesh and material
	# are drawn where it does.
	core_finish = departure.core.material_override
	warm_core = MeshInstance3D.new()
	warm_core.mesh = departure.core.mesh
	warm_core.material_override = core_finish
	warm_core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rig.root.add_child(warm_core)
	warm_core.global_position = seen_at

# A replay shows the fighter again from the start.
func restore() -> void:
	if warm_core:
		warm_core.queue_free()
		warm_core = null
	if departure:
		departure.restore()
		departure = null
	if not actor.alive: rig.motion.reset()
	actor.alive = true
	actor.erase("voluntary_exit")
	rig.root.visible = true

func body_drop() -> float:
	return load("res://battle_frontend/trion_body.gd").posture_drop(actor)

# How far its chest is below a standing one's: motion.rs::muzzle_drop, by which the worker places its blades.
func muzzle_drop() -> float:
	return 0.64 if body_drop()>0.0 else stoop*(0.80-0.26*smoothstep(0.12,1.10,actor.travel_velocity.length()))

# Visible joints in world space, normalized to the competition height.
func contact_joints() -> PackedVector3Array:
	var points := PackedVector3Array()
	for i in 2:
		points.append_array([rig.legs[i].global_position,rig.knees[i].global_position,rig.feet[i].global_position,rig.feet[i].to_global(Vector3(0,-0.05,-0.072))])
	points.append(rig.head.to_global(Vector3.UP*0.115))
	points.append(rig.body.to_global((Vector3.UP*1.158).lerp(rig.chest.transform*(Vector3.UP*1.158),0.72)))
	points.append(rig.body.to_global(Vector3(0,0.91,0.006)))
	for i in 2:
		points.append_array([rig.arms[i].global_position,rig.elbows[i].global_position,rig.wrists[i].global_position,rig.wrists[i].to_global(Vector3(0,-0.055,-0.016))])
	var height: float = rig.body.scale.y
	for i in points.size():
		points[i] = pictured+(points[i]-pictured)/height
	return points

# A predicted swimmer's requested travel includes drift, before cover.
func present(feet: Vector3, facing: Vector2, state: String, pitch: float, crouch: float, dt: float, sample: Array, age: float, predicted := false) -> void:
	# A rig kept between sightings must be posed again before it is shown.
	show()
	# A Grasshopper pad carries the fighter (worker mode "pad"): in the air it is a
	# bound, as frozen's pad take-off is; on the road it is a level push.
	var padded := state=="pad"
	if padded: state = "air" if int(sample[3])>0 or int(sample[2])!=0 else "ground"
	if not actor.alive:
		if wake: wake.hide()
		if departure:
			# Bailout collects the visible meshes for the dissolve, even when the
			# player's camera will hide the body again before drawing this frame.
			rig.body.show()
			rig.root.visible = departure.advance(dt)
			if not rig.root.visible:
				departure.restore()
				departure = null
		return
	mode = state
	stoop = crouch
	var down := float(actor.get("rooted",false) and state=="ground")
	kneel = down if kneel<0.0 else move_toward(kneel,down,dt/0.12)
	crouch = maxf(crouch,KNEEL*smoothstep(0.0,1.0,kneel))
	# Trigger cut and cube times share this monotonic presentation clock.
	actor.pose_clock = Time.get_ticks_usec()/1000000.0
	# Frozen battle.gd::move_actor keeps one stride clock from the distance
	# covered (limb_pose.gd::stride); arena_view.gd hands it to the rig, so the
	# legs start each walk on the same foot and keep frozen's stride length.
	# As in frozen's tick, the step is counted before this frame's flight and
	# facing are known: a jump still takes its first stride on the ground.
	# The distance is from the last drawn position; the caller has already
	# moved actor.pos for the camera.
	# Frozen pushes a Thruster boost after move_actor (combat.gd:1691-1692), outside the
	# stride (battle.gd:1822-1825). The drawn distance carries the push; the worker's
	# travel velocity (motion.rs::motion_sample) is the fighter's own, without it.
	var pushed: bool = actor.pose_clock<float(actor.get("boost_until",-INF))+PUSH_DRAWN_LATE
	if dt>0.0 and not actor.get("swimming",false):
		actor.crouch_amount = crouch
		var step := Vector2(feet.x-pictured.x,feet.z-pictured.z)
		var span := dt
		if state in ["air","climb"] and actor.air_height<=0.0:
			# The take-off: frozen counts that whole tick as a stride on the ground,
			# and picks the flight's lead leg from the pose it leaves.
			step = Vector2(sample[0],sample[1])/60000.0
			span = 1.0/60.0
		elif pushed:
			step = Vector2(sample[0],sample[1])/1000.0*dt
		load("res://battle_frontend/limb_pose.gd").stride(actor,step,span)
	actor.pos = Vector2(feet.x,feet.z)
	actor.elevation = feet.y
	actor.facing = facing
	actor.aim_pitch = pitch
	actor.travel_velocity = Vector2(sample[0],sample[1])/1000.0
	actor.vertical_speed = sample[2]/1000.0
	# Before `swimming` is set for this pose: _swim reads whether the fighter was in the water.
	if state in ["swim","dive"]: _swim(feet,facing,state == "dive",dt,predicted)
	actor.swimming = state in ["swim","dive"]
	actor.grounded = state=="ground"
	_sound_of_moving(feet,state,dt)
	var lower := body_drop()
	actor.crouch_amount = 0.0 if lower>0 else crouch
	_show_wake(state == "swim")
	actor.dashing = state == "dash"
	actor.dash_serial = int(sample[8])
	if actor.dashing:
		actor.dash_dir = Vector2(sample[5],sample[6]).normalized()
		actor.dash_phase = minf(1.0,sample[4]/1000.0+age/.27)
	# Through a window the feet are off the ground without a flight (frozen window_vault.gd).
	actor.air_height = maxf(0,sample[3]/1000.0 + actor.vertical_speed*age-9.25*age*age) if state in ["air","climb"] else (sample[3]/1000.0 if state == "vault" else 0.0)
	# Frozen battle.gd::jump and _advance_air: the take-off that limb_pose.gd
	# draws the flight from (lead leg, jump or wall bound, its launch speed).
	if actor.air_height>0.0 and state != "vault":
		if not actor.has("flight_lead"):
			var legs: PackedVector3Array = load("res://battle_frontend/limb_pose.gd").legs(actor)
			var lateral: float = actor.travel_velocity.normalized().dot(Vector2(-facing.y,facing.x))
			actor.flight_lead = int(lateral>0.0) if absf(lateral)>0.70 else (0 if legs[2].y>=legs[6].y else 1)
			# A jump left the ground at this speed; a fall starts from frozen's floor of 1.
			actor.flight_start_speed = sqrt(actor.vertical_speed**2+37.0*actor.air_height) if actor.vertical_speed>0.0 else 1.0
			actor.flight_take = "jump"
		actor.flight_start_speed = maxf(actor.flight_start_speed,actor.vertical_speed)
		if state=="climb" or padded: actor.flight_take = "bound"
	else:
		actor.erase("flight_lead")
		actor.erase("flight_start_speed")
		actor.erase("flight_take")
	rig.render_gait = float(actor.get("gait_phase",-1.0))
	support_y = feet.y-actor.air_height
	rig.render_air = actor.air_height
	pictured = feet
	rig.root.position = feet+Vector3.UP*(.003-lower)
	# A fighter that has not walked yet has no stride clock, and the rig keeps its own from
	# the drawn distance (agent_motion.gd:490-493). Frozen draws the push a little each tick,
	# the feet trail it and none lands. This seat's own push is drawn a view (3 ticks) at a
	# time, and a foot catches up in the pause: not one of frozen's steps, so it is not heard.
	# A landing from the air still is (agent_motion.gd:334, before last_lift is renewed).
	var push_steps: bool = pushed and rig.render_gait<0.0 and float(rig.motion.last_lift)<=0.0
	wardrobe.animate(rig,actor,dt)
	for cube: Node3D in rig.cubes: cube.hide()
	rig.hit = maxf(0.0,0.23-float(rig.motion.impact_age))
	rig.head.act(actor,dt,rig.hit)
	for side: int in rig.motion.footfalls:
		# Frozen main.gd::_on_boot_contact: no boots on a roll, and a blade's own tap on a supported leg.
		if _rolling() or push_steps or actor.pose_clock<quiet_until: break
		stepped = actor.pose_clock
		if cue.is_valid() and ("left_leg" if side==0 else "right_leg") in actor.get("scorpion_supports",{}).values():
			cue.call("scorpion_step",feet)
			continue
		voice.global_position = feet
		if bus_for.is_valid(): voice.bus = bus_for.call(feet)
		voice.stream = (snow_steps if snowy and under_sky.call(feet) else steps)[side][variation.randi_range(0,1)]
		voice.max_distance = lerpf(20.0 if actor.dashing else 16.0,8.0,crouch)
		voice.pitch_scale = 0.94+0.015*(int(actor.id)%6)+variation.randf_range(-0.055,0.055)
		voice.volume_db = (-2.0 if actor.dashing else -5.0)-6.0*crouch+variation.randf_range(-1.3,0.3)
		voice.play()

func _rolling() -> bool:
	return load("res://battle_frontend/scorpion_support.gd").rolling(actor)

# What frozen battle.gd raises as a fighter lands, enters, strokes through and leaves the
# water, and rolls on two blades. Nothing for how it was found at first sight.
func _sound_of_moving(feet: Vector3, state: String, dt: float) -> void:
	var now := "water" if state in ["swim","dive"] else ("air" if state in ["air","climb"] else "ground")
	if dt<=0.0 or not cue.is_valid():
		heard = now
		return
	if now=="air": falling = minf(falling,float(actor.vertical_speed)) if heard=="air" else float(actor.vertical_speed)
	var surface := Vector3(feet.x,river_level,feet.z)
	if heard!="" and now!=heard:
		if now=="water":
			cue.call("water_enter",surface)
			stroke_at = float(actor.pose_clock)
		elif heard=="water": cue.call("water_exit",feet)
		elif now=="ground" and heard=="air" and falling<-3.0: cue.call("land",feet)
	heard = now
	if now=="water" and actor.get("swim_moving",false) and float(actor.pose_clock)>=stroke_at:
		cue.call("swim_stroke",feet+Vector3.UP*1.16)
		stroke_at = float(actor.pose_clock)+0.5
	if now=="ground" and _rolling():
		var travel := Vector2(feet.x-pictured.x,feet.z-pictured.z)
		if travel.length()>0.001:
			var turn: float = TAU*0.46*load("res://battle_frontend/trion_body.gd").height_scale(actor)
			actor.scorpion_rolled = true
			actor.scorpion_roll_direction = travel.normalized()
			actor.scorpion_roll_distance = rolled+travel.length()
			if rolled==0.0 or floori(rolled/turn)!=floori(actor.scorpion_roll_distance/turn): cue.call("scorpion_roll",feet+Vector3.UP*0.1)
			rolled = actor.scorpion_roll_distance

# Frozen arena_view.gd::sync (546-550): each living fighter's hands are seated on their
# Triggers after the blades have met their jackets, not while it is posed. The view calls
# this once a frame for each rig it posed (city_walk.gd::_blade_contacts): the seating
# carries each blade on from where it last left it.
func seat() -> void:
	if not actor.alive: return
	if not rig.paired_cut: rig.opener.seat_equipped(rig)
	# The field pack exposes Genyo's mesh deformation. Apply it only
	# after the rig has put the sword in its final world orientation.
	for h in 2:
		var role := "main" if (h==0)==actor.get("main_on_left",false) else "sub"
		var sword: Node3D = rig.swords[h]
		var steel: MeshInstance3D = sword.get_node("KogetsuSteel")
		var side := int(actor.get(role+"_genyo_side",0))
		var bend := Vector3.ZERO
		if side!=0 and actor.get(role)=="Kogetsu":
			var age := float(actor.pose_clock)-float(actor[role+"_cut_at"])
			var heading: Vector2 = actor.get(role+"_cut_direction",actor.facing)
			var inverse := sword.global_basis.inverse()
			var axis := inverse*Vector3(-heading.y,0,heading.x)
			axis.z = 0.0
			if axis.length_squared()<0.000001:
				axis = inverse*Vector3(heading.x,0,heading.y)
				axis.z = 0.0
			# The worker uses the baked Skill 9 rig on both hands.
			var weight := smoothstep(0.075,0.155,age)*(1.0-smoothstep(0.32,0.48,age))
			bend = axis.normalized()*deg_to_rad(135.0)*side*weight
		if side!=0 or steel.has_meta("genyo_edge"):
			load("res://battle_frontend/genyo.gd").set_bend(steel,bend)

# Frozen battle.gd::_enter_water (1443-1458) and ::_swim (1503-1542): what the swimming rig
# (field_performance.gd::swim_frame) and the wake read. Frozen tells them from the
# swimmer's keys. This seat is sent where the fighter is and how it travels, the current
# included (the worker's motion.rs:507), so here a stroke is travel that the current does
# not account for, and the climb is read from the heights drawn.
func _swim(feet: Vector3, facing: Vector2, under: bool, dt: float, predicted: bool) -> void:
	var travel: Vector2 = actor.travel_velocity
	var stroke: Vector2 = travel-(drift_for.call(feet) if drift_for.is_valid() else Vector2.ZERO)
	# Another fighter's travel is what cover left of it: one a storm's current holds
	# against a pier travels nowhere and is not stroking upstream, so its stroke needs net
	# travel as well. One that strokes into cover, or holds its place against the current,
	# is therefore drawn treading. The least stroke is 2.05 m/s; a calm current is 0.22 at most.
	var moving := stroke.length() > 0.5 and (predicted or travel.length() > 0.3)
	if not moving: stroke = Vector2.ZERO
	var course := stroke if moving else facing
	if not actor.get("swimming",false):
		actor.river_level = river_level
		actor.swim_at = actor.pose_clock
		actor.swim_blend = 0.0
		actor.swim_dive_stroke = 0.0
		actor.swim_pitch = deg_to_rad(11.0)
		actor.swim_heading = facing
		actor.swim_vertical_speed = 0.0
		if not actor.has("swimming"):
			# First seen already in the water (a subject's first pose): it swam before this
			# sighting, so it is drawn as it swims, not rising into the pose over 0.22 s from
			# a tread on its facing as one that enters the water is (frozen field_performance.gd:235).
			actor.swim_at -= 0.22
			actor.swim_blend = float(moving)
			actor.swim_heading = course
	actor.swim_moving = moving
	actor.swim_heading = Vector2.from_angle(rotate_toward(Vector2(actor.swim_heading).angle(),course.angle(),dt*5.0))
	actor.swim_blend = move_toward(float(actor.swim_blend),float(moving),dt*3.4)
	var climb := (feet.y-pictured.y)/dt if dt > 0.0 else 0.0
	actor.swim_vertical_speed = lerpf(float(actor.swim_vertical_speed),climb,1.0-exp(-9.0*dt))
	# Frozen's head-first stroke: rising, under the surface, or diving. A dive is asked for
	# with a key this seat is not sent: a descent that starts below the depth a swimmer
	# floats at (frozen SURFACE_SWIM_DEPTH; by the wire's millimetre) is one.
	var propelling := absf(climb) > 0.12 and (climb > 0.0 or under or pictured.y < river_level-1.10-0.001)
	actor.swim_dive_stroke = move_toward(float(actor.swim_dive_stroke),float(propelling),2.15*dt)
	var dive := deg_to_rad(11.0)
	if propelling: dive = clampf(atan2(float(actor.swim_vertical_speed),maxf(0.35,stroke.length())),-1.18,1.15)
	actor.swim_pitch = move_toward(float(actor.swim_pitch),dive,3.80*dt)

# Frozen arena_view.gd::sync (469-490): foam on the surface over a living swimmer that is
# not under it, drawn with the river's own shader so that its first draw builds no program
# (river_surface.gdshader:51). Its material is its own, with that shader: the river's is
# drawn before everything else on the water (riverbank_a.gd:576). This node is never
# moved, so the patch's place is the world's; a rig hidden out of view hides its wake
# with it, as frozen hides a wake with its model and does not free it (514-516).
func _show_wake(shown: bool) -> void:
	if not shown or river_shader == null:
		if wake: wake.hide()
		return
	if wake == null:
		wake = MeshInstance3D.new()
		var surface := PlaneMesh.new()
		surface.size = Vector2(2.3,3.0)
		wake.mesh = surface
		wake.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var foam := ShaderMaterial.new()
		foam.shader = river_shader
		foam.set_shader_parameter("wake_patch",true)
		wake.material_override = foam
		add_child(wake)
	var heading: Vector2 = actor.swim_heading
	wake.position = Vector3(actor.pos.x,float(actor.river_level)+0.016,actor.pos.y)
	wake.rotation.y = atan2(-heading.x,-heading.y)
	wake.material_override.set_shader_parameter("phase",float(actor.pose_clock)-float(actor.swim_at))
	wake.material_override.set_shader_parameter("stroke",float(actor.swim_blend))
	wake.show()

# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Camera3D

const Armory = preload("res://battle_frontend/rank_armory.gd")
const FieldSurface = preload("res://battle_frontend/field_surface.gd")
const Support := preload("res://battle_frontend/scorpion_support.gd")
const TrionBody = preload("res://battle_frontend/trion_body.gd")
const ARM := 3.15
const SHOULDER := 0.67
const SENSITIVITY := 0.0027
const Hands = preload("res://battle_frontend/trigger_hands.gd")
const Optics = preload("res://battle_frontend/sniper_optics.gd")
const FIELD_FOV := Optics.FIELD_FOV
const RAY_LENGTH := 55.0
const MIN_PITCH := -1.00
const MAX_PITCH := 1.02

var world
var yaw := 0.0
var pitch := -0.125
var arm_length := ARM
var followed_id := -1
var shoulder_side := 1.0
var has_picture := false
var scoped := false
var scope_arm := -1
var scope_rifle := ""
var scope_marks: Dictionary[int,Vector3] = {}
var scope_zoom := 6
var hand_zooms: Array[Dictionary] = Optics.read(null)
var sight_motion := 0.0
var sight_offset := Vector2.ZERO
var picture_eye := Transform3D.IDENTITY
var picture_feet := Vector3.ZERO
var trip_drop := 0.0
var crouch_drop := 0.0
var support_framing := 0.0
var pad_framing := 0.0
var pad_crowding := 0.0

func reset(actor: Dictionary) -> void:
	set_scope(false)
	scope_arm = -1
	# Practice can hand the camera to a teammate between bailout and respawn.
	# Each actor keeps its own working copy until the match ends.
	if not actor.has("match_scope_zooms"):
		actor.match_scope_zooms = Optics.read(actor.get("scope_defaults"))
	hand_zooms = actor.match_scope_zooms
	var facing: Vector2 = actor.facing
	yaw = atan2(facing.x, -facing.y)
	pitch = -0.125
	followed_id = actor.id
	arm_length = ARM
	pad_crowding = 0.0
	make_current()
	follow(actor, 0.0)

func look(relative: Vector2) -> Vector2:
	var turn := relative*SENSITIVITY
	if scoped:
		turn /= scope_zoom
	yaw = wrapf(yaw+turn.x,-PI,PI)
	pitch = clampf(pitch-turn.y,MIN_PITCH,MAX_PITCH)
	return turn

func set_scope(active: bool) -> void:
	scoped = active
	if world:
		# The rangefinder can see across the field even when the rifle falls short.
		far = maxf(560.0,world.walk_bounds.size.length()+100.0) if active else 560.0
	if not active:
		scope_marks.clear()
		sight_motion = 0.0
		sight_offset = Vector2.ZERO
	fov = Optics.scoped_fov(scope_zoom) if scoped else FIELD_FOV

func forward() -> Vector2:
	return Vector2(sin(yaw), -cos(yaw))

func movement(input: Vector2) -> Vector2:
	var ahead := forward()
	var right := Vector2(-ahead.y, ahead.x)
	return (right * input.x - ahead * input.y).limit_length()

func follow(actor: Dictionary, dt: float, simulation := false) -> void:
	var p: Vector2 = actor.pos
	if scoped:
		var load_factor := Armory.rifle_sight_load(actor)
		var skill := TrionBody.Parameters.factor(actor,"skill",1.35)
		var travel := Vector2(actor.get("travel_velocity",Vector2.ZERO)).length()
		var motion := clampf(maxf(travel,absf(actor.get("vertical_speed",0.0)))/5.0,0.0,1.6)
		sight_motion = move_toward(sight_motion,motion,dt*4.0*skill)
		var phase: float = actor.get("pose_clock",0.0)
		sight_offset = Vector2(sin(phase*6.2),0.65*sin(phase*9.1))*deg_to_rad(0.38)*load_factor*sight_motion/skill
	var age:=float(actor.get("pose_clock",0.0))-float(actor.get("trip_at",-INF))
	trip_drop=0.52*smoothstep(0.07,0.53,age)*(1.0-smoothstep(0.88,1.33,age)) if age<1.34 else 0.0
	crouch_drop=TrionBody.crouch_drop(actor)
	var framing := 0.0
	if Support.rolling(actor):
		framing = 0.40
	elif Support.walking_on_blades(actor) and not scoped:
		# Keep the points of the planted blades above the bottom equipment panel.
		framing = 0.52*(1.0-float(actor.get("crouch_amount",0.0)))
	framing *= TrionBody.height_scale(actor)
	support_framing = framing if dt<=0.0 else move_toward(support_framing,framing,dt*3.0)
	var pad_age := float(actor.get("pose_clock",0.0))-float(actor.get("pad_action_at",-INF))
	pad_framing = 1.0-smoothstep(1.35,1.65,pad_age) if pad_age>=0.0 else 0.0
	_place_eye(Vector3(p.x,float(actor.get("elevation",0.0))-TrionBody.posture_drop(actor)-trip_drop-crouch_drop-support_framing,p.y),yaw+sight_offset.x,pitch+sight_offset.y,dt,true)
	if not simulation:
		has_picture = false

func present(feet: Vector3, remaining_turn: Vector2) -> void:
	feet.y-=trip_drop+crouch_drop+support_framing
	# Only the fixed-tick keyboard/edge turn is interpolated. Mouse look is immediate.
	_place_eye(feet,yaw-remaining_turn.x+sight_offset.x,clampf(pitch-remaining_turn.y,MIN_PITCH,MAX_PITCH)+sight_offset.y,0.0,false)
	picture_feet = feet
	picture_eye = global_transform
	has_picture = true

func input_look(actor: Dictionary, relative: Vector2) -> void:
	var turn := look(relative)
	if not has_picture:
		follow(actor,0.001)
		return
	var front := -picture_eye.basis.z
	var shown_yaw := atan2(front.x,-front.z)+turn.x
	var shown_pitch := clampf(asin(front.y)-turn.y,MIN_PITCH,MAX_PITCH)
	_place_eye(picture_feet,shown_yaw,shown_pitch,0.0,false)
	picture_eye = global_transform

func _place_eye(feet: Vector3, view_yaw: float, view_pitch: float, dt: float, update_arm: bool) -> void:
	var flat := Vector2(sin(view_yaw),-cos(view_yaw))
	var dir := Vector3(flat.x * cos(view_pitch), sin(view_pitch), flat.y * cos(view_pitch))
	var right := Vector3(-flat.y, 0, flat.x)
	var neck := feet + Vector3.UP*Optics.SHOULDER_PIVOT_HEIGHT
	if scoped:
		# Align the optical sight over the rifle. An obstructed muzzle still
		# intercepts the shot independently of this eye position.
		# Both rifles share one sightline. Changing the selected optic must
		# keep the same pixel on the target when switching between hands.
		var optical := Optics.scoped_eye(feet,flat,shoulder_side)
		var cover: Dictionary = world.cover_hit(neck,optical,0.08)
		if not cover.is_empty():
			optical = neck.move_toward(cover.position,maxf(0.0,neck.distance_to(cover.position)-0.05))
		look_at_from_position(optical,optical+dir,Vector3.UP)
		return
	var boom := right * SHOULDER * shoulder_side - dir * ARM + Vector3.UP * 0.19
	var desired := neck + boom
	var floor_y := 0.0
	if world.stage_name=="Riverbank A":
		floor_y=FieldSurface.bed_height(desired.x,desired.z)
	desired.y = maxf(desired.y, floor_y+0.23)
	var length := neck.distance_to(desired)
	var obstacle: Dictionary = world.cover_hit(neck, desired, 0.22)
	if not obstacle.is_empty():
		length = maxf(0, neck.distance_to(obstacle.position) - 0.045)
	# When a wall shortens the boom during a pad jump, frame the belt so
	# both boots remain visible while the player aims the next redirect.
	if update_arm:
		var needed := pad_framing*lerpf(1.0,0.19,smoothstep(1.55,3.05,length))
		pad_crowding = needed if dt<=0.0 else maxf(needed,lerpf(pad_crowding,needed,1.0-exp(-5.0*dt)))
	var field_angle := lerpf(FIELD_FOV,86.0,pad_crowding)
	if not is_equal_approx(fov,field_angle):
		fov = field_angle
	if pad_crowding>0.001:
		neck.y -= 0.88*pad_crowding
		desired = neck+boom
		desired.y = maxf(desired.y,floor_y+0.23)
		obstacle = world.cover_hit(neck,desired,0.22)
		length = neck.distance_to(desired) if obstacle.is_empty() else maxf(0.0,neck.distance_to(obstacle.position)-0.045)
	if update_arm:
		if length <= arm_length or dt <= 0:
			arm_length = length
		else:
			arm_length = lerpf(arm_length, length, 1.0 - exp(-11.0 * dt))
	var eye := neck + neck.direction_to(desired) * minf(length,arm_length)
	look_at_from_position(eye, eye + dir, Vector3.UP)


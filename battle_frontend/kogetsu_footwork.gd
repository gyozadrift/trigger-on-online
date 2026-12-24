# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const Hands = preload("res://battle_frontend/trigger_hands.gd")

var actor: Dictionary
var sword_side := -1
var plant: Array[Transform3D] = [Transform3D.IDENTITY,Transform3D.IDENTITY]
var knees: Array[Vector3] = [Vector3.ZERO,Vector3.ZERO]
var facing := Vector3.FORWARD

func offset_pelvis(m: Dictionary,delta: Vector3,hold_stride := false) -> void:
	if delta.length_squared()<0.00000001:
		return
	var boots: Array[Transform3D] = [m.feet[0].global_transform,m.feet[1].global_transform]
	m.body.global_position += delta
	if not hold_stride and (sword_side<0 or m.opener_side<0):
		return
	for leg in 2:
		m.motion._leg(m,leg,boots[leg].origin,0.0)
		m.feet[leg].global_basis = boots[leg].basis
		m.motion.update_foot_shadow(m.feet[leg],m.motion.feet[leg],m.feet[leg].global_rotation.y)

func apply(m: Dictionary,a: Dictionary) -> void:
	if not is_same(actor,a):
		actor = a
		sword_side = -1
	var moving: float = maxf(m.motion.effort,m.motion.air_mix)
	var lost: Dictionary = a.get("lost_limbs",{})
	if m.opener_side>=0:
		sword_side = -1
		for leg in 2:
			m.motion.update_foot_shadow(m.feet[leg],m.motion.feet[leg],m.feet[leg].global_rotation.y)
		if moving>0.04 or m.motion.air_height>0.001 or lost.has("left_leg") or lost.has("right_leg"):
			return
		sword_side = m.opener_side
		for leg in 2:
			plant[leg] = m.feet[leg].global_transform
			knees[leg] = m.knees[leg].global_position
		facing = Vector3(a.facing.x,0,a.facing.y)
		return
	if sword_side<0:
		return
	var role := Hands.role_at(sword_side,a.get("main_on_left",false))
	var stage: int = a.get(role+"_cut_stage",-1)
	var age: float = m.motion.ages[sword_side]
	if a[role]!="Kogetsu" or stage not in [1,2] or age>=0.83 or moving>=0.65 or lost.has("left_leg") or lost.has("right_leg"):
		sword_side = -1
		return
	var travel := smoothstep(0.025,0.25,age) if stage==1 else 1.0
	var weight := (1.0-smoothstep(0.03,0.65,moving))
	var goals: Array[Vector3] = []
	var rotations: Array[Basis] = []
	var drop := 0.0
	for leg in 2:
		var boot: Node3D = m.feet[leg]
		var lead := leg!=sword_side
		var release := smoothstep(0.56 if lead else 0.42,0.83 if lead else 0.65,age)
		var point := plant[leg].origin
		var basis := plant[leg].basis
		if not lead:
			# The trailing leg draws in during the return. The front sole
			# stays under load while this shoe lifts and comes down again.
			point += facing*0.19*travel
			var flat := Basis(Vector3.UP,basis.orthonormalized().get_euler().y)
			basis = basis.orthonormalized().slerp(flat,travel)
			point.y = lerpf(plant[leg].origin.y,m.motion._ground_ankle(point,m.body.scale.y),travel)+sin(PI*travel)*0.095
		var base := boot.global_transform
		var mix := weight*(1.0-release)
		var goal := base.origin.lerp(point,mix)
		goal.y += sin(PI*release)*0.085*weight
		goals.append(goal)
		rotations.append(base.basis.orthonormalized().slerp(basis.orthonormalized(),mix).scaled(Vector3.ONE*m.body.scale.y))
		var span: Vector3 = m.legs[leg].global_position-goal
		var length: float = (m.knees[leg].position.length()+boot.position.length()-0.008)*m.body.scale.y
		drop = maxf(drop,span.y-sqrt(maxf(0.0,length*length-span.x*span.x-span.z*span.z)))
	if drop>0.0:
		# Lower the hips into the step while the jacket and weapon carry
		# their existing upper-body performance through the hit.
		var chest: Vector3 = m.chest.global_position
		m.body.global_position.y -= minf(drop,0.12)*weight
		m.chest.global_position = chest
	for leg in 2:
		m.motion._leg(m,leg,goals[leg],0.0)
		if stage==1 and age<0.14:
			# Begin the solver on the take's knee plane. Turning around the
			# hip-to-ankle axis preserves the sole and both bone lengths.
			var thigh: Node3D = m.legs[leg]
			var axis := thigh.global_position.direction_to(goals[leg])
			var pole: Vector3 = (m.knees[leg].global_position-thigh.global_position).slide(axis)
			var start := (knees[leg]-thigh.global_position).slide(axis)
			if pole.length_squared()>0.000001 and start.length_squared()>0.000001:
				var turn := pole.signed_angle_to(start,axis)*(1.0-smoothstep(0.0,0.14,age))
				thigh.global_basis = Basis(axis,turn)*thigh.global_basis
		m.feet[leg].global_basis = rotations[leg]
		m.motion.update_foot_shadow(m.feet[leg],m.motion.feet[leg],m.feet[leg].global_rotation.y)

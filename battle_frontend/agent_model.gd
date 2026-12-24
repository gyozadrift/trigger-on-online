# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const CastHead := preload("res://battle_frontend/cast_head.gd")
const FieldKit := preload("res://battle_frontend/field_kit.gd")
const PROPS := preload("res://battle_frontend/trigger_props.gd")
const Gear := preload("res://battle_frontend/sniper_field_gear.gd")
const Gunner := preload("res://battle_frontend/gunner.gd")
const GunnerProps := preload("res://battle_frontend/gunner_props.gd")
const DualGuns := preload("res://battle_frontend/dual_gun_pose.gd")
const GLOVE := preload("res://battle_frontend/art/cast/glove.gltf")
const GLOVE_PAINT := preload("res://battle_frontend/art/cast/skin_42d85fafad.png")
const GLOVE_SHADER := preload("res://battle_frontend/glove.gdshader")
const MOTION := preload("res://battle_frontend/agent_motion.gd")
const Opener := preload("res://battle_frontend/kogetsu_opener.gd")
const Reactions := preload("res://battle_frontend/combat_reactions.gd")
const Dual := preload("res://battle_frontend/kogetsu_dual.gd")
const Senku := preload("res://battle_frontend/senku_motion.gd")
const Wounds := preload("res://battle_frontend/trion_wound_art.gd")
const Scorpion := preload("res://battle_frontend/scorpion.gd")
func _pivot(parent: Node3D, p: Vector3) -> Node3D:
	var joint := Node3D.new()
	parent.add_child(joint)
	joint.position = p
	return joint

func _glove(wrist: Node3D, side: float, id: int,look: Dictionary) -> MeshInstance3D:
	var hand: Node3D = GLOVE.instantiate()
	wrist.add_child(hand)
	# This mesh uses the source model's left wrist. Mirror its anatomy for the right.
	hand.scale.x = -side
	hand.position = Vector3(side*0.013,0.003,0)
	var mesh: MeshInstance3D = hand if hand is MeshInstance3D else hand.find_children("*","MeshInstance3D",true,false)[0]
	var dye := ShaderMaterial.new()
	dye.shader = GLOVE_SHADER
	dye.set_shader_parameter("skin_paint",GLOVE_PAINT)
	dye.set_shader_parameter("complexion",CastHead.complexion(id,look))
	dye.set_shader_parameter("glove_part",4 if side<0 else 8)
	dye.set_shader_parameter("full_glove",look.get("border_uniform",false))
	mesh.material_override = dye
	return mesh

static func dressed_appearance(actor: Dictionary) -> Dictionary:
	return actor.get("appearance",actor.get("field_uniform",{}))

func create(parent: Node3D, actor: Dictionary, portrait := false) -> Dictionary:
	var id: int = actor.id
	var team: int = actor.team
	var root := _pivot(parent,Vector3.ZERO)
	var body := _pivot(root,Vector3.ZERO)
	body.scale = Vector3.ONE * Wounds.Body.height_scale(actor)
	var chest := _pivot(body,Vector3.ZERO)
	var look := dressed_appearance(actor)
	var head := CastHead.create(chest,id,look)
	var member: int = actor.get("member",id%2)
	var model := {"root":root,"body":body,"chest":chest,"head":head,"last":actor.pos,"appearance":look,
		"team":team,"member":member,
		"lift":0.0,"hit":0.0,"motion":MOTION.new(),"reactions":Reactions.new(),"field_performance":preload("res://battle_frontend/field_performance.gd").new(),"wound_art":Wounds.new(),
		"legs":[],"knees":[],"feet":[],"kit":FieldKit.new(),"arms":[],"elbows":[],"wrists":[],
		"gloves":[],"swords":[],"scabbards":[],"sheathed_hilts":[],"cubes":[],"rifles":[],"slung_guns":[],"slung_rifles":{},"raygusts":[],"scorpions":[],"body_scorpions":[],"support_blades":[],"roll_blades":[]}
	for side: float in [-1.0,1.0]:
		var thigh := _pivot(body,Vector3(side*0.093,0.855,0.010))
		var knee := _pivot(thigh,Vector3(0,-0.415,-0.013))
		var foot := _pivot(knee,Vector3(0,-0.34,0))
		model.legs.append(thigh)
		model.knees.append(knee)
		model.feet.append(foot)
		var arm := _pivot(chest,Vector3(side*0.169,1.368,0))
		var elbow := _pivot(arm,Opener.ELBOW_OFFSET)
		var wrist := _pivot(elbow,Opener.WRIST_OFFSET)
		model.gloves.append(_glove(wrist,side,id,look))
		model.arms.append(arm)
		model.elbows.append(elbow)
		model.wrists.append(wrist)
		if portrait: continue
		var equipment := PROPS.equip(root,wrist)
		model.cubes.append(equipment.cube)
		model.swords.append(equipment.sword)
		model.raygusts.append(PROPS.raygust(equipment.sword))
		model.scorpions.append(Scorpion.make(equipment.sword))
		model.body_scorpions.append(Scorpion.make(arm))
		var support_blade := Scorpion.make(thigh)
		support_blade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		model.support_blades.append(support_blade)
		var fins := Scorpion.make(body)
		fins.mesh = Scorpion.roll_mesh
		model.roll_blades.append(fins)
		var scabbard := PROPS.stowed_blade(body,side)
		model.scabbards.append(scabbard)
		model.sheathed_hilts.append(scabbard.get_node("Hilt"))
		var rifle := MeshInstance3D.new()
		rifle.hide()
		wrist.add_child(rifle)
		model.rifles.append(rifle)
		var stowed := MeshInstance3D.new()
		stowed.hide()
		chest.add_child(stowed)
		model.slung_guns.append(stowed)
	model.kit.fit(model,team,id,member,look)
	if look.get("operator_uniform",false):
		preload("res://battle_frontend/casual_wardrobe.gd").dress_operator(model,look.body)
	if portrait: return model
	var mantle := MeshInstance3D.new()
	mantle.mesh = Gear.cloak()
	var cloth := ShaderMaterial.new()
	cloth.shader = preload("res://battle_frontend/bagworm_cloth.gdshader")
	mantle.material_override = cloth
	mantle.extra_cull_margin = 0.45
	mantle.hide()
	chest.add_child(mantle)
	model.mantle = mantle
	var hood := MeshInstance3D.new()
	hood.name = "BagwormHood"
	hood.mesh = Gear.hood()
	hood.hide()
	head.add_child(hood)
	model.hood = hood
	cloth.set_shader_parameter("build",model.uniform.get_blend_shape_value(4))
	model.wound_art.fit(model)
	model.opener = Opener.new()
	model.opener.bind(model)
	return model

static func _scorpion_shape(blade: MeshInstance3D) -> Dictionary:
	var branches: Array[Transform3D] = []
	for branch: MeshInstance3D in blade.get_children():
		if branch.visible: branches.append(branch.transform)
	return {"base":blade.transform,"branches":branches}

static func _restore_scorpion_shape(blade: MeshInstance3D, shape: Dictionary) -> void:
	blade.visible = not shape.is_empty()
	if not blade.visible: return
	blade.transform = shape.base
	var branches: Array = shape.branches
	for i in maxi(branches.size(),blade.get_child_count()):
		var branch: MeshInstance3D = Scorpion.make(blade) if i==blade.get_child_count() else blade.get_child(i)
		branch.visible = i<branches.size()
		if branch.visible: branch.transform = branches[i]

static func capture_contact_pose(m: Dictionary) -> Dictionary:
	var toes: Array[float] = []
	var grips: Array[Vector2] = []
	var hand_blades := {}
	var shoulder_blades := {}
	var support_blades := {}
	var bend := {}
	for side in 2:
		toes.append(m.motion.feet[side].toe_roll)
		var glove: MeshInstance3D = m.gloves[side]
		grips.append(Vector2(glove.get_blend_shape_value(0),glove.get_blend_shape_value(1)))
		var hand: MeshInstance3D = m.scorpions[side]
		if hand.visible: hand_blades[side] = _scorpion_shape(hand)
		var shoulder: MeshInstance3D = m.body_scorpions[side]
		if shoulder.visible: shoulder_blades[side] = _scorpion_shape(shoulder)
		var support: MeshInstance3D = m.support_blades[side]
		if support.visible: support_blades[side] = support.transform
		var steel: MeshInstance3D = m.swords[side].get_node("KogetsuSteel")
		if steel.has_meta("genyo_bend"): bend[side] = steel.get_meta("genyo_bend")
	return {"root":m.root.global_position,"joints":m.opener.snapshot(),"toes":toes,"grips":grips,"hand_blades":hand_blades,"shoulder_blades":shoulder_blades,"support_blades":support_blades,"genyo":bend}

static func apply_contact_pose(m: Dictionary, pose: Dictionary) -> void:
	m.root.global_position = pose.root
	for i in m.opener.joints.size():
		m.opener.joints[i].transform = pose.joints[i]
	for side in 2:
		m.motion.feet[side].toe_roll = pose.toes[side]
		var glove: MeshInstance3D = m.gloves[side]
		glove.set_blend_shape_value(0,pose.grips[side].x)
		glove.set_blend_shape_value(1,pose.grips[side].y)
		_restore_scorpion_shape(m.scorpions[side],pose.hand_blades.get(side,{}))
		_restore_scorpion_shape(m.body_scorpions[side],pose.shoulder_blades.get(side,{}))
		var support: MeshInstance3D = m.support_blades[side]
		support.visible = pose.support_blades.has(side)
		if support.visible: support.transform = pose.support_blades[side]
		var steel: MeshInstance3D = m.swords[side].get_node("KogetsuSteel")
		preload("res://battle_frontend/genyo.gd").set_bend(steel,pose.get("genyo",{}).get(side,Vector3.ZERO))
	m.kit.animate(m)

func animate(model: Dictionary, actor: Dictionary, dt: float) -> void:
	var ids := [actor.main,actor.sub]
	var main_gun := Gunner.active_form(actor,"main")
	var sub_gun := Gunner.active_form(actor,"sub")
	var both_guns := main_gun!="" and sub_gun!=""
	var field_actor := actor
	for role: String in ["main","sub"]:
		var chip: String = field_actor[role]
		if chip not in MOTION.Catalog.SNIPERS or Wounds.Body.rifle_grip_hint(field_actor,role,chip).is_empty(): continue
		if is_same(actor,field_actor): actor = field_actor.duplicate()
		# Use the same back sling and underlying pose as a holstered rifle.
		actor[role+"_rifle"] = chip
		actor[role] = ""
	DualGuns.begin_transition(model,both_guns)
	if "Raygust" in ids or "Scorpion" in ids or main_gun!="" or sub_gun!="":
		if not model.has("ray_pose"): model.ray_pose = {}
		actor = Wounds.Body.Pose.fit_equipment(actor,model.ray_pose,main_gun,sub_gun)
	model.field_performance.restore(model)
	model.reactions.restore()
	model.opener.restore()
	model.motion.pose(model,actor,dt)
	var brace := Gear.support_side(model,actor,field_actor)
	var brace_projection: bool = brace>=0 and not actor.get("swimming",false) and Gear.projected_offhand(actor,1-brace)
	if brace>=0 and not brace_projection: Gear.brace(model,brace)
	if not actor.get("baking_pose",false) and not both_guns:
		Wounds.Body.Pose.fit_arms(model,actor,brace)
	model.motion.settle_sleeves(model)
	var ready_hand := ""
	for index in 2:
		var bank := "main" if index==0 else "sub"
		if ids[index]=="Raygust" and actor[bank]=="Kogetsu":
			ready_hand = bank
			break
	if ready_hand!="" or model.opener.ray_ready_weight>0.0:
		model.opener.raygust_ready(model,actor,ready_hand,dt)
	model.paired_cut = false
	model.senku_hands = 0
	# A newly observed fighter may already be in Senku when the physics rig
	# first sees them. Both hands need a defined contact state on that frame.
	model.opener_side = -1
	model.opener_guard_point = Vector3.INF
	if not actor.get("baking_base_pose",false):
		model.paired_cut = Dual.active(actor)
		var extended := Senku.bank(actor)
		if both_guns:
			DualGuns.apply(model,actor)
		elif model.paired_cut:
			Dual.apply(model,actor)
		elif extended!="":
			model.senku_hands = 1<<MOTION.Hands.index_for(extended,actor.get("main_on_left",false))
			Senku.apply(model,actor,extended)
		else:
			model.opener.apply(model,actor)
			model.opener.footwork.apply(model,actor)
	model.reactions.apply(model,actor,brace)
	var water_arms: Dictionary = model.field_performance.apply(model,actor,dt)
	DualGuns.blend_transition(model,dt)
	if not water_arms.is_empty(): DualGuns.aim_water_guns(model,water_arms)
	if brace_projection:
		# The Shield/casting gesture and wound-fit pass moved the arm after the
		# rifle pose. Seat the final dressed glove before skinning the sleeves.
		Gear.brace(model,brace)
	model.kit.animate(model)
	model.wound_art.update(model,actor)
	Scorpion.update_supports(model,actor)
	var hand: String = actor.get("bagworm_hand","")
	var tagged: bool = actor.alive and (actor.get("main")=="Bagworm Tag" or actor.get("sub")=="Bagworm Tag")
	if tagged and not model.has("bagworm_tag"):
		var tag := MeshInstance3D.new()
		tag.name = "BagwormTag"
		tag.mesh = Gear.bagworm_tag()
		model.chest.add_child(tag)
		tag.position = Vector3(0.006,1.295,-0.151)
		model.bagworm_tag = tag
	var was_cloaked: bool = model.mantle.visible
	model.mantle.visible = actor.alive and not hand.is_empty() and actor.get(hand)=="Bagworm"
	if model.kit.captain_badge:
		model.kit.captain_badge.visible = not model.mantle.visible
	if model.has("bagworm_tag"): model.bagworm_tag.visible = tagged and not model.mantle.visible
	if model.hood.visible!=model.mantle.visible:
		model.hood.visible=model.mantle.visible
		model.head.set_hooded(model.hood.visible)
	for i in 2:
		var glove: MeshInstance3D = model.gloves[i]
		var hand_role := MOTION.Hands.role_at(i,actor.get("main_on_left",false))
		var ray: bool = ids[int(hand_role=="sub")]=="Raygust"
		var scorpion: bool = ids[int(hand_role=="sub")]=="Scorpion"
		var ray_prop: Node3D = model.raygusts[i]
		var light_blade: MeshInstance3D = model.scorpions[i]
		var body_blade: MeshInstance3D = model.body_scorpions[i]
		var from_body: bool = scorpion and actor.get("lost_limbs",{}).has(Wounds.Body.LIMBS[i])
		var joined: bool = scorpion and actor.has("mantis_cast")
		var supporting: bool = actor.get("scorpion_supports",{}).has(hand_role)
		if ray_prop.visible!=ray or light_blade.visible!=scorpion:
			for part: Node3D in model.swords[i].get_children():
				if part==ray_prop: part.visible = ray
				elif part==light_blade: part.visible = scorpion
				else: part.visible = not (scorpion or ray)
		if scorpion:
			light_blade.scale = Scorpion.form_scale(actor,hand_role)
			if float(actor.get("pose_clock",0.0))<float(actor.get(hand_role+"_blade_broken_until",-INF)):
				model.swords[i].hide()
		if ray:
			ray_prop.get_node("Edge").visible = not actor.get(hand_role+"_ray_guard",false)
			model.swords[i].show()
		var kogetsu: bool = ids[int(hand_role=="sub")]=="Kogetsu"
		var sheathed := not kogetsu
		if actor.get("swimming",false):
			var cut_age: float=actor.get("pose_clock",0.0)-actor.get(hand_role+"_cut_at",-INF)
			var drawn: bool=model.paired_cut or (cut_age<0.63 and ids[int(hand_role=="sub")] in MOTION.Catalog.BLADES) or Senku.active(actor,hand_role)
			if ray and actor.get(hand_role+"_ray_guard",false): drawn=actor.get("pose_clock",0.0)-actor.get(hand_role+"_guard_seen",-INF)<0.15
			model.swords[i].visible=drawn and actor.get(hand_role+"_blade_broken_until",-INF)<=actor.get("pose_clock",0.0)
			if model.rifles[i].visible: model.rifles[i].transform=DualGuns.socket(i)
			if kogetsu: sheathed = not drawn and not actor.get("lost_limbs",{}).has(Wounds.Body.LIMBS[i])
		model.scabbards[i].visible = kogetsu or actor.get(hand_role+"_drew_blade",false)
		model.sheathed_hilts[i].visible = sheathed and actor.get(hand_role+"_blade_broken_until",-INF)<=actor.get("pose_clock",0.0)
		if from_body and not joined and not supporting:
			Scorpion.project_from_shoulder(body_blade,actor,hand_role)
		else:
			body_blade.hide()
		if scorpion and not joined and not supporting:
			var active_blade := body_blade if from_body else light_blade
			var form: int = actor.get(hand_role+"_scorpion_cut_form",Scorpion.Form.STRAIGHT)
			if form!=Scorpion.Form.STRAIGHT or active_blade.get_child_count()>0:
				Scorpion.update_branches(active_blade,form,i,Scorpion.extension_weight(actor,hand_role))
		if joined or from_body or supporting: model.swords[i].hide()
		var grip := 0.0
		if model.swords[i].visible or model.rifles[i].visible:
			grip = 1.0
		elif i==brace:
			grip = 0.70
		var stowed: MeshInstance3D = model.slung_guns[i]
		var carried: String = actor.get(hand_role+"_rifle","")
		var slung: bool = carried!="" and carried!=actor[hand_role] and not model.mantle.visible
		if slung or model.slung_rifles.has(i):
			var rifle: MeshInstance3D = model.slung_rifles.get(i)
			if rifle==null:
				rifle = MeshInstance3D.new()
				model.chest.add_child(rifle)
				var flank := -1.0 if i==0 else 1.0
				var muzzle := Vector3(flank*0.41,0.91,0).normalized()
				# Lay the broad side against the back, resting the barrel outside the neck.
				rifle.transform = Transform3D(Basis(Vector3.BACK,(-muzzle).cross(Vector3.BACK),-muzzle),Vector3(-flank*0.08,0.97,0.24))
				model.slung_rifles[i] = rifle
			rifle.visible = slung
			if slung: rifle.mesh = Gear.rifle(carried)
		var stored: String = actor.get(hand_role+"_gun_formed","")
		stowed.visible = stored!="" and stored==actor.get(hand_role+"_gun","") and actor.get(hand_role+"_held_gun","")=="" and not model.mantle.visible
		if stowed.visible and stowed.mesh!=GunnerProps.mesh_for(stored):
			stowed.mesh = GunnerProps.mesh_for(stored)
			var flank := -1.0 if i==0 else 1.0
			if stored=="Handgun":
				stowed.position = Vector3(flank*0.175,0.90,0.035)
				stowed.rotation = Vector3(deg_to_rad(-78.0),0,flank*0.08)
			else:
				stowed.position = Vector3(flank*0.15,1.16,0.225)
				stowed.rotation = Vector3(deg_to_rad(-77.0),0,flank*0.19)
		var runner: float = model.motion.effort*(1.0-model.motion.actions[i]) if grip==0.0 else 0.0
		if grip==0.0 and model.swords[1-i].visible:
			# The free fingers carry a loose curl through a cut and open again
			# when this hand presents a Shield or casts its own trigger.
			runner = maxf(runner,0.77*float(model.motion.actions[1-i])*(1.0-float(model.motion.actions[i])))
		var ease := 1.0-exp(-20.0*dt)
		glove.set_blend_shape_value(0,lerpf(glove.get_blend_shape_value(0),grip,ease))
		glove.set_blend_shape_value(1,lerpf(glove.get_blend_shape_value(1),runner,ease))
	if model.mantle.visible:
		Gear.drape(model,actor,dt,was_cloaked)

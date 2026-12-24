# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const DISSOLVE = preload("res://battle_frontend/trion_departure.gdshader")
const INK := [Color("63c4fa"),Color("ff977b"),Color("ffda7c"),Color("c4a5ff")]
const Recoil := preload("res://battle_frontend/art/bailout_recoil.res")
const SignalTake := preload("res://battle_frontend/art/bailout_signal.res")
const PerformancePose := preload("res://battle_frontend/field_performance.gd")
const DURATION := 1.02
const CAMERA_HOLD := 0.89
var joints: Array[Node3D] = []
var start_pose: Array[Transform3D] = []
var model: Dictionary
var take: Animation
var heading: Basis
var height: float
var dissolve_at: float
var launched := false
var core: MeshInstance3D
var origin_ring: MeshInstance3D
var wake: ShaderMaterial
var cloak: ShaderMaterial
var pose_settled := false
var age := 0.0
var overrides: Array[Dictionary] = []
var finishes: Array[ShaderMaterial] = []
var trail: MeshInstance3D
var ground_shadows: Array[MeshInstance3D] = []
var charges: Array[MeshInstance3D] = []

func start(m: Dictionary, actor: Dictionary) -> void:
	model = m.duplicate()
	model.erase("departure")
	var root: Node3D = m.root
	var direction: Vector2 = actor.facing
	heading = Basis(Vector3.UP,atan2(-direction.x,-direction.y))
	height = m.body.scale.y
	take = SignalTake if actor.get("voluntary_exit",false) else Recoil
	dissolve_at = 0.30 if take==SignalTake else 0.14
	joints.assign([m.body,m.chest,m.head])
	for group: String in PerformancePose.GROUPS:
		joints.append_array(m[group])
	for joint in joints:
		start_pose.append(joint.transform)
	# The live cloak uses its own displaced silhouette through the dissolve.
	cloak = m.mantle.material_override as ShaderMaterial
	_make_flight(root)
	for cube in m.cubes:
		if cube.visible:
			charges.append(cube)
			cube.hide()

func _ignite() -> void:
	launched = true
	var root: Node3D = model.root
	var team: int = model.team
	var solid := _finish(root.global_position.y,team)
	for part: MeshInstance3D in root.find_children("*","MeshInstance3D",true,false):
		if not part.is_visible_in_tree() or part==core or part==trail or (part==model.mantle and cloak):
			continue
		if part.is_in_group("shooter_cubes"):
			charges.append(part)
			part.hide()
			continue
		if part.is_in_group("contact_shadows"):
			ground_shadows.append(part)
			part.hide()
			continue
		# Preserve the alpha silhouettes of the painted eye and hair cards.
		if part.get_surface_override_material_count() > 0 and part.get_surface_override_material(0) is ShaderMaterial and part.material_override == null:
			for index in part.mesh.get_surface_count():
				var painted = part.get_surface_override_material(index)
				if painted is ShaderMaterial and painted.shader == preload("res://battle_frontend/cast_face.gdshader"):
					var finish := _finish(root.global_position.y,team)
					finish.set_shader_parameter("cutout",painted.get_shader_parameter("illustration"))
					finish.set_shader_parameter("hooded_hair",painted.get_shader_parameter("hooded") and painted.get_shader_parameter("hair"))
					if painted.get_shader_parameter("hair") and (painted.get_shader_parameter("headwear") or painted.get_shader_parameter("comms")):
						for field: String in ["headwear","comms","band_ring","hair_offset","hair_scale"]:
							finish.set_shader_parameter(field,painted.get_shader_parameter(field))
					overrides.append({"part":part,"surface":index,"material":painted})
					part.set_surface_override_material(index,finish)
					continue
				if painted is ShaderMaterial and painted.shader==preload("res://battle_frontend/field_kit.gdshader") and root.get_meta("lost_limbs",Vector4.ZERO)!=Vector4.ZERO:
					var finish := _finish(root.global_position.y,team)
					finish.set_shader_parameter("kit_piece",painted.get_shader_parameter("piece"))
					finish.set_shader_parameter("lost_limbs",root.get_meta("lost_limbs"))
					overrides.append({"part":part,"surface":index,"material":painted})
					part.set_surface_override_material(index,finish)
					continue
				overrides.append({"part":part,"surface":index,"material":painted})
				part.set_surface_override_material(index,solid)
		else:
			overrides.append({"part":part,"surface":-1,"material":part.material_override})
			part.material_override = solid
func _flight_point(t: float) -> Vector3:
	# The core rises from the chest, then banks out over the neighborhood.
	return Vector3(0,1.22+18.0*t-4.0*t*t,0)+Vector3(-0.61,0,-0.79)*(1.3*t+22.0*t*t)

func _make_flight(root: Node3D) -> void:
	var ribbon := SurfaceTool.new()
	ribbon.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sides := 8
	for j in 24:
		for i in sides:
			for corner: Vector2i in [Vector2i(0,0),Vector2i(1,1),Vector2i(0,1),Vector2i(0,0),Vector2i(1,0),Vector2i(1,1)]:
				var t := (j+corner.y)/24.0
				var angle := TAU*(i+corner.x)/sides
				var along := (_flight_point(t+0.001)-_flight_point(t)).normalized()
				var across := along.cross(Vector3.FORWARD).normalized()
				var normal := across*cos(angle)+along.cross(across)*sin(angle)
				ribbon.set_uv(Vector2(0,t))
				ribbon.set_normal(normal)
				ribbon.add_vertex(_flight_point(t)+normal*(0.043+0.10*t))
	wake = ShaderMaterial.new()
	wake.shader = preload("res://battle_frontend/bailout_wake.gdshader")
	trail = MeshInstance3D.new()
	trail.mesh = ribbon.commit()
	trail.material_override = wake
	trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(trail)
	trail.hide()
	core = MeshInstance3D.new()
	var globe := SphereMesh.new()
	globe.radius = 0.11
	globe.height = 0.22
	globe.radial_segments = 12
	globe.rings = 6
	core.mesh = globe
	var light := StandardMaterial3D.new()
	light.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	light.albedo_color = Color("fff9cf")
	core.material_override = light
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(core)
	core.hide()
	var camera := root.get_viewport().get_camera_3d()
	if camera and camera.projection==Camera3D.PROJECTION_ORTHOGONAL:
		origin_ring = MeshInstance3D.new()
		var ring := TorusMesh.new()
		ring.inner_radius = 0.85
		ring.outer_radius = 1.0
		ring.rings = 32
		ring.ring_segments = 6
		origin_ring.mesh = ring
		var halo := StandardMaterial3D.new()
		halo.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		halo.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		halo.no_depth_test = true
		halo.albedo_color = Color("ffe18a")
		origin_ring.material_override = halo
		origin_ring.position.y = 0.1
		origin_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(origin_ring)
		origin_ring.hide()

func _finish(ground: float, team: int) -> ShaderMaterial:
	var finish := ShaderMaterial.new()
	finish.shader = DISSOLVE
	finish.set_shader_parameter("ground",ground)
	finish.set_shader_parameter("team_color",INK[team])
	finishes.append(finish)
	return finish

func advance(dt: float) -> bool:
	age = minf(age+dt,DURATION)
	if not pose_settled:
		var t := minf(age,0.51 if take==SignalTake else 0.31)
		var target := PerformancePose.sample(take,t,heading,height)
		var weight := smoothstep(0.0,0.16,age)
		for i in joints.size():
			joints[i].transform = start_pose[i].interpolate_with(target[i],weight)
		for i in 2:
			model.motion.feet[i].toe_roll = lerpf(model.motion.feet[i].toe_roll,take.blend_shape_track_interpolate(22+i,t),weight)
		model.kit.animate(model)
		if model.mantle.visible:
			preload("res://battle_frontend/sniper_field_gear.gd").drape(model,{},dt,true)
		pose_settled = age>=dissolve_at+0.29
	if age>=dissolve_at:
		if not launched: _ignite()
		var phase := clampf((age-dissolve_at)/0.31,0,1)
		for finish in finishes: finish.set_shader_parameter("progress",phase)
		if cloak: cloak.set_shader_parameter("departure",phase)
		var flight := clampf((age-dissolve_at-0.10)/(DURATION-dissolve_at-0.10),0,1)
		trail.visible = flight>0.0
		core.visible = flight>0.0
		core.position = _flight_point(flight)
		core.scale = Vector3.ONE*(1.0+2.0*flight)
		wake.set_shader_parameter("front",flight)
		if origin_ring:
			origin_ring.show()
			origin_ring.scale = Vector3.ONE*lerpf(1.0,5.0,smoothstep(0.0,0.8,flight))
			origin_ring.material_override.albedo_color.a = 1.0-smoothstep(0.55,0.96,flight)
	return age < DURATION

func restore() -> void:
	for i in joints.size():
		joints[i].transform = start_pose[i]
	if cloak: cloak.set_shader_parameter("departure",-1.0)
	for cube in charges:
		cube.show()
	for shadow in ground_shadows:
		shadow.show()
	for save in overrides:
		if save.surface == -1:
			save.part.material_override = save.material
		else:
			save.part.set_surface_override_material(save.surface,save.material)
	trail.free()
	core.free()
	if origin_ring: origin_ring.free()
	model = {}

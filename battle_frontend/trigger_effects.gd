# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Node3D

const Sheet := preload("res://battle_frontend/trion_sheet.gdshader")
const Shield := preload("res://battle_frontend/trion_shield.gdshader")
const FixedShield := preload("res://battle_frontend/fixed_shield.gdshader")
const FixedShape := preload("res://battle_frontend/fixed_shield_shape.gd")
const SphereShield := preload("res://battle_frontend/sphere_shield.gdshader")
const PanelSurface := preload("res://battle_frontend/escudo_surface.gdshader")
const RayGuard := preload("res://battle_frontend/raygust_guard.gdshader")
const LeadSurface := preload("res://battle_frontend/lead_weight.gdshader")
const Props := preload("res://battle_frontend/trigger_props.gd")
class Combat:
	const BLADE_CONTACT_TIME := 0.217
	const ASTEROID_TRAIL := 1.55
	const BLADE_SWEEP_START := BLADE_CONTACT_TIME-0.09
	const BODY_RADIUS := 0.48
	const Catalog = preload("res://battle_frontend/trigger_catalog.gd")
	const EscudoPanel = preload("res://battle_frontend/escudo_panel.gd")
	const HOUND_TRAIL := 2.0
	const RIFLE_TRAIL := {"ibis":16.0,"egret":6.0,"lightning":8.0}
	const SPIDER_ATTACH_SECONDS := 0.215
	const Scorpion = preload("res://battle_frontend/scorpion.gd")
	const VIPER_TRAIL := 3.70
	static func emitted_point(point: Vector3, origin: Vector3, socket: Vector3, length: float) -> Vector3:
		return point+(socket-origin)*(1.0-clampf(point.distance_to(origin)/length,0.0,1.0))

const Hands := preload("res://battle_frontend/trigger_hands.gd")
const TEAM := [Color("#62ebcc"),Color("#ff8d88"),Color("#f6d16c"),Color("#c0a1ff")]
const ASTEROID := 0
const VIPER := 1
const WIRE := 2
const FLASH := 3
const SLASH := 4
const PAD := 5
const RIPPLE := 6
const CHIP := 7
const NOSE := 8
const PIN := 9
const WAKE := 10
const STEEL_EDGE := 11
const HOUND := 12
const IBIS_FLASH := 17
const PAD_TIP := 18

var quad := QuadMesh.new()
var guard := QuadMesh.new()
var shell := SphereMesh.new()
var fixed_shell := FixedShape.shell_mesh()
var slab := BoxMesh.new()
var escudo_shell := Combat.EscudoPanel.shell_mesh()
var lead_lump := CylinderMesh.new()
var pad_tip := CylinderMesh.new()
var senku_sweeps := {}
var swings := {}
static var trail_root := Props.closest_edge_point(Transform3D.IDENTITY,Vector3.FORWARD*0.48)
var blade_marks := {}
var mantis_blades := {}
var launch_sockets := {}
var formations := {}
var cube_surface := ShaderMaterial.new()
var lead_cube_surface := ShaderMaterial.new()
var nodes: Array[MeshInstance3D] = []
var used := 0
var viewer: Camera3D

func _ready() -> void:
	cube_surface.shader = Props.CUBE_SHADER
	cube_surface.next_pass = Props.cube_glow
	lead_cube_surface.shader = Props.CUBE_SHADER
	lead_cube_surface.set_shader_parameter("lead",true)
	shell.radial_segments = 32
	shell.rings = 16
	lead_lump.radial_segments = 6
	lead_lump.rings = 0
	lead_lump.height = 1.0
	lead_lump.top_radius = 0.41
	lead_lump.bottom_radius = 0.50
	pad_tip.radial_segments = 4
	pad_tip.rings = 0
	pad_tip.top_radius = 0.0
	pad_tip.bottom_radius = 0.11
	pad_tip.height = 0.20
	guard.subdivide_width = 12
	guard.subdivide_depth = 6

func _batch(mesh: Mesh, shader: Shader, placement: Transform3D, order: int) -> ShaderMaterial:
	var node: MeshInstance3D
	if used==nodes.size():
		node = MeshInstance3D.new()
		node.material_override = ShaderMaterial.new()
		add_child(node)
		nodes.append(node)
	else:
		node = nodes[used]
	used += 1
	if node.mesh!=mesh:
		node.mesh = mesh
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if mesh==slab else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.transform = placement
	node.visible = true
	var mat := node.material_override as ShaderMaterial
	if mat.shader!=shader:
		mat.shader = shader
		mat.next_pass = Props.cube_glow if shader==Props.CUBE_SHADER else null
	mat.render_priority = order
	return mat

func _sheet(shape: int, placement: Transform3D, tint: Color, phase := 0.0, seed := 0.0, ends := Vector2(0,1)) -> void:
	var mat := _batch(quad,Sheet,placement,2 if shape in [CHIP,FLASH] else 1)
	mat.set_shader_parameter("shape",shape)
	mat.set_shader_parameter("tint",tint)
	mat.set_shader_parameter("progress",phase)
	mat.set_shader_parameter("seed",seed)
	mat.set_shader_parameter("ends",ends)

func _facing(point: Vector3) -> Basis:
	if viewer.projection==Camera3D.PROJECTION_ORTHOGONAL:
		return viewer.global_basis
	var toward := point.direction_to(viewer.global_position)
	if toward.length_squared()<0.001:
		return viewer.global_basis
	var right := viewer.global_basis.y.cross(toward).normalized()
	if right.length_squared()<0.001:
		right = viewer.global_basis.x
	return Basis(right,toward.cross(right),toward)

func _sprite(shape: int, point: Vector3, size_m: Vector2, tint: Color, phase := 0.0, angle := 0.0) -> void:
	var basis := _facing(point) * Basis(Vector3.BACK,angle)
	_sheet(shape,Transform3D(basis*Basis.from_scale(Vector3(size_m.x,size_m.y,1.0)),point),tint,phase,angle)

func _stroke(a: Vector3, b: Vector3, width: float, mode: int, tint: Color, ends := Vector2(0,1), phase := 0.0) -> void:
	var delta := b-a
	var length := delta.length()
	if length<0.001:
		return
	var center := (a+b)*0.5
	var axis := delta/length
	var toward := viewer.global_basis.z if viewer.projection==Camera3D.PROJECTION_ORTHOGONAL else center.direction_to(viewer.global_position)
	var up := toward.cross(axis).normalized()
	if up.length_squared()<0.001:
		up = viewer.global_basis.y.slide(axis).normalized()
	if up.length_squared()<0.001:
		up = viewer.global_basis.x.slide(axis).normalized()
	var basis := Basis(axis*length,up*width,axis.cross(up))
	_sheet(mode,Transform3D(basis,center),tint,phase,0.0,ends)

# Each pair is the inner and outer lip of the same swept blade. The long
# trailing horn starts beside the wielder and the belly reaches the scored tip.
func _senku_ribbon(base: Vector3, edges: PackedVector3Array) -> ArrayMesh:
	const INTERVALS := 96
	var vertices := PackedVector3Array()
	var uvs := PackedVector2Array()
	var radii := PackedFloat32Array()
	for edge in edges:
		radii.append(base.distance_to(edge))
	var forward := base.direction_to(edges[2])
	var side := (base.direction_to(edges[-1])-base.direction_to(edges[0])).slide(forward).normalized()
	var up := forward.cross(side).normalized()
	if up.y<0.0: up = -up
	# A sheared ellipse gives both lips one cutting plane. Its near horn
	# begins beside the steel and the outer belly touches the central hit ray.
	# The backhand descends shallowly through contact. When the camera is
	# almost in that plane, show the open side with a steeper descending bank.
	var to_camera := viewer.global_basis.z if viewer.projection==Camera3D.PROJECTION_ORTHOGONAL else viewer.global_position-base
	var view_across := to_camera.slide(forward).normalized()
	var bank := deg_to_rad(10.0)
	var normal := side*sin(bank)+up*cos(bank)
	if absf(view_across.dot(normal))<0.5:
		var steep := deg_to_rad(65.0)
		if absf(view_across.dot(side*sin(steep)+up*cos(steep)))>absf(view_across.dot(normal)):
			bank = steep
	var diagonal := side*cos(bank)-up*sin(bank)
	var throw_length := radii[2]
	var first := _senku_outline(-137.0,forward,diagonal)*throw_length
	var last := _senku_outline(59.0,forward,diagonal)*throw_length
	var half_angle := forward.angle_to(base.direction_to(edges[-1]))
	for i in range(INTERVALS+1):
		var u := float(i)/INTERVALS
		var t := 2.0*u-1.0
		var outer := _senku_outline(98.0*t-39.0*t*t,forward,diagonal)*throw_length
		var inner := outer.lerp(first.lerp(last,u),0.34)
		vertices.append(_senku_clip(inner,radii,side,forward,half_angle))
		vertices.append(_senku_clip(outer,radii,side,forward,half_angle))
		uvs.append(Vector2(u,0.0))
		uvs.append(Vector2(u,1.0))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLE_STRIP,arrays)
	return mesh

func _senku_outline(degrees: float, forward: Vector3, diagonal: Vector3) -> Vector3:
	var theta := deg_to_rad(degrees)
	var back := 1.0-cos(theta)
	return forward*(1.0-0.52*back)+diagonal*(0.19*sin(theta)+0.077*back)

func _senku_clip(point: Vector3, radii: PackedFloat32Array, side: Vector3, forward: Vector3, half_angle: float) -> Vector3:
	var angle := atan2(point.dot(side),point.dot(forward))
	var sample_at := 2.0+2.0*clampf(angle/maxf(half_angle,0.0001),-1.0,1.0)
	var index := mini(floori(sample_at),radii.size()-2)
	var clearance := _senku_clearance(radii,index,sample_at-index)
	var length := point.length()
	# Ease the lip onto nearby cover without overshooting it. At the scored
	# bearing and across open ground the original blade edge stays exact.
	var blend := minf(1.25, minf(absf(sample_at-2.0), maxf(0.0, radii[2]-clearance)))
	var overlap := maxf(0.0,blend-absf(length-clearance))
	if overlap>0.0:
		return point.limit_length(maxf(0.0,minf(length,clearance)-overlap*overlap/(4.0*blend)))
	return point.limit_length(clearance)

# Monotone cubic interpolation keeps the light inside the sampled cover distances
# without creasing the ribbon where an obstructed bearing meets a clear one.
func _senku_clearance(radii: PackedFloat32Array, k: int, f: float) -> float:
	var delta := radii[k+1]-radii[k]
	var before := radii[k]-radii[k-1] if k>0 else 0.0
	var after := radii[k+2]-radii[k+1] if k+2<radii.size() else 0.0
	var slope_a := 2.0*before*delta/(before+delta) if before*delta>0.0 else 0.0
	var slope_b := 2.0*after*delta/(after+delta) if after*delta>0.0 else 0.0
	return lerpf(radii[k],radii[k+1],f*f*(3.0-2.0*f))+f*(1.0-f)*((1.0-f)*slope_a-f*slope_b)

func _draw_formations(active: Dictionary, planted: Array) -> void:
	var banks := active
	if not planted.is_empty():
		banks = active.duplicate()
		for i in planted.size():
			banks[i] = planted[i]
	for key in formations.keys():
		if not banks.has(key):
			formations[key].hide()
			formations[key].queue_free()
			formations.erase(key)
	for key in banks:
		var bank: Dictionary = banks[key]
		if not formations.has(key):
			var node := MultiMeshInstance3D.new()
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			node.multimesh = MultiMesh.new()
			node.multimesh.transform_format = MultiMesh.TRANSFORM_3D
			node.multimesh.mesh = Props.cube_mesh
			add_child(node)
			formations[key] = node
		formations[key].material_override = lead_cube_surface if bank.weighted else cube_surface
		var batch: MultiMesh = formations[key].multimesh
		if batch.instance_count!=bank.pieces.size():
			batch.instance_count = bank.pieces.size()
		var basis: Basis = bank.basis
		var visible_count := 0
		if bank.get("fusion_hidden",false):
			batch.visible_instance_count = 0
			continue
		for piece: Dictionary in bank.pieces:
			if piece.spent: continue
			var pose := Transform3D(basis.scaled(Vector3.ONE*float(piece.edge)),piece.pos)
			batch.set_instance_transform(visible_count,pose)
			visible_count += 1
		batch.visible_instance_count = visible_count

func draw_effects(events: Array, models: Dictionary, banks: Dictionary = {}, planted: Array = []) -> void:
	viewer = get_viewport().get_camera_3d()
	_draw_formations(banks,planted)
	used = 0
	for swing: Dictionary in swings.values():
		swing.active = false
	for mark: Dictionary in blade_marks.values():
		mark.visible = false
	for blade: MeshInstance3D in mantis_blades.values():
		blade.hide()
	if viewer:
		for event: Dictionary in events:
			_draw_event(event,models)
	for key in swings.keys():
		if not swings[key].active:
			swings.erase(key)
	for key in blade_marks.keys():
		if not blade_marks[key].visible:
			blade_marks.erase(key)
	for i in range(used,nodes.size()):
		nodes[i].visible = false

func _draw_event(f: Dictionary, models: Dictionary) -> void:
	var a := Vector3(f.a.x,f.ay,f.a.y)
	var b := Vector3(f.b.x,f.by,f.b.y)
	var tint: Color = TEAM[clampi(f.team,0,TEAM.size()-1)]
	match f.kind:
		"mantis":
			var points: PackedVector3Array = f.points
			if points.size()<2: return
			if not mantis_blades.has(f.owner):
				var blade := MeshInstance3D.new()
				blade.mesh = ImmediateMesh.new()
				blade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				add_child(blade)
				mantis_blades[f.owner] = blade
			var blade: MeshInstance3D = mantis_blades[f.owner]
			Combat.Scorpion.draw_mantis(blade.mesh,points)
			blade.show()
		"cloak_fold":
			var sweep: float = smoothstep(0.0,1.0,f.t)
			var line := a+Vector3.UP*lerpf(0.44,-0.70,sweep)
			_sprite(RIPPLE,line,Vector2(1.02,0.24),Color("a6eae0"),0.55+0.42*sweep)
		"linked_meteor":
			var pose := Basis.from_euler(Combat.Catalog.LINKED_CUBE_ANGLES).scaled(Vector3.ONE*float(f.edge))
			_meteor_cube(Transform3D(pose,a),1.0,f.get("weighted",false))
			_sprite(RIPPLE,a,Vector2.ONE*(0.42+0.06*sin(f.age*4.2)),Color("aaa2b8") if f.get("weighted",false) else Color("f3bb77"),0.48)
		"asteroid","viper","hound","meteor","egret","lightning","ibis","lead":
			_projectile(f,tint,models)
		"viper_wake":
			var trail: PackedVector3Array=f.trail
			var u:=1.0
			for i in range(1,trail.size()):
				var v:=maxf(0.0,u-trail[i-1].distance_to(trail[i])/9.0)
				_stroke(trail[i],trail[i-1],0.11,VIPER,tint.lerp(Color("#a6e8ff"),0.42),Vector2(v,u),f.t)
				u=v
		"lead_weight":
			var mass: float = f.get("mass",1.0)
			var lump := Basis(Vector3.UP,0.48).scaled(Vector3(0.39,0.48,0.35)*pow(mass,1.0/3.0))
			_batch(lead_lump,LeadSurface,Transform3D(lump,a),0)
			if mass>2.0:
				for i in 6:
					var ray := Vector3.RIGHT.rotated(Vector3.UP,i*TAU/6.0)
					ray.y = 0.65 if i%2==0 else -0.35
					var spoke := Basis(Quaternion(Vector3.UP,ray.normalized()))*lump.scaled(Vector3(0.66,1.1,0.66))
					_batch(lead_lump,LeadSurface,Transform3D(spoke,a+spoke.y*0.42),0)
		"lead_film":
			var normal: Vector3 = f.normal
			var diameter: float = 2.0*f.radius
			var plane := Basis(Quaternion(Vector3.BACK,normal))*Basis.from_scale(Vector3(diameter,diameter,1.0))
			_batch(quad,preload("res://battle_frontend/lead_film_patch.gdshader"),Transform3D(plane,a+normal*0.009),0)
		"thruster":
			if models.has(f.owner):
				var fighter: Dictionary = models[f.owner]
				var side := Hands.index_for(f.hand,fighter.main_on_left)
				var socket: Node3D = fighter.swords[side]
				var port := socket.to_global(Vector3(0,0,0.14))
				var rear := b.direction_to(a)
				var envelope := sin(PI*clampf(f.t,0.0,1.0))
				var tail := port+rear*(0.20+1.15*envelope)
				_stroke(port,tail,0.14*envelope,WAKE,Color("77fad9"),Vector2(0,1),f.t)
				_stroke(port,port.lerp(tail,0.62),0.075*envelope,STEEL_EDGE,Color("eefff1"))
		"meteor_blast":
			var swell := 1.0-pow(1.0-f.t,2.8)
			if f.get("weighted",false):
				var front := _facing(a)
				_sprite(RIPPLE,a,Vector2.ONE*f.radius*2.3,Color("a2a5b8"),f.t)
				for i in 11:
					var theta := float(i)*2.40
					var ray := front.x*cos(theta)+front.y*sin(theta)
					var point: Vector3 = a+ray*f.radius*swell*(0.50+0.11*float(i%4))-Vector3.UP*f.t*f.t*0.22
					_sprite(CHIP,point,Vector2(0.10,0.22)*minf(1.5,f.radius)*(1.0-f.t),Color("777b91"),f.t,theta)
				return
			var plume: Vector3 = a+Vector3.UP*f.radius*swell*0.17
			var size_m: float = f.radius*lerpf(0.38,1.67,swell)
			_sprite(13,plume,Vector2.ONE*size_m,tint,f.t,0.47)
			_sprite(RIPPLE,a,Vector2.ONE*f.radius*2.3,Color("ffd3a2"),f.t)
			var front := _facing(plume)
			for lobe in 4:
				var angle := float(lobe)*2.32+0.61
				var cloud_offset := front.x*cos(angle)+front.y*(0.30+0.69*sin(angle))
				var cloud: Vector3 = plume+cloud_offset*f.radius*swell*0.32+front.z*(0.011+lobe*0.015)
				var extent := size_m*(0.55-0.05*lobe)
				_sprite(13,cloud,Vector2.ONE*extent,tint,clampf(f.t+0.055*lobe,0,1),angle)
			if f.t<0.37:
				_sprite(FLASH,plume+front.z*0.17,Vector2.ONE*size_m*0.75,Color("ffd295"),f.t/0.37,0.44)
			for i in 6:
				var theta := float(i)*2.40+0.3
				var outward := front.x*cos(theta)+front.y*sin(theta)
				var drift: Vector3 = outward*f.radius*(0.3+swell*(0.60+0.07*float(i%3)))
				_sprite(CHIP,plume+drift,Vector2(0.14,0.36)*(1.0-f.t),tint,f.t,-theta)
		"senku":
			var key := Vector2i(f.owner,int(f.hand=="sub"))
			var edges: PackedVector3Array = f.edges
			var sweep: Dictionary = senku_sweeps.get(key,{})
			if sweep.is_empty() or sweep.born!=f.born or sweep.base!=a or sweep.edges!=edges or sweep.camera!=viewer.get_instance_id():
				sweep = {"born":f.born,"base":a,"edges":edges,"camera":viewer.get_instance_id(),"mesh":_senku_ribbon(a,edges)}
				senku_sweeps[key] = sweep
			var glow := _batch(sweep.mesh,Sheet,Transform3D(Basis.IDENTITY,a),1)
			glow.set_shader_parameter("shape",15)
			glow.set_shader_parameter("progress",f.t)
		"escudo":
			var pose: Transform3D = f.world
			var growth := smoothstep(0.0,0.16,f.age)
			pose.origin -= pose.basis.y*Combat.EscudoPanel.SIZE.y*0.5*(1.0-growth)
			pose.basis = pose.basis.scaled_local(Combat.EscudoPanel.SIZE*Vector3(1,maxf(growth,0.015),1))
			var mat := _batch(escudo_shell,PanelSurface,pose,0)
			mat.set_shader_parameter("tint",tint)
			mat.set_shader_parameter("age",f.age)
		"escudo_drop":
			var foot := Vector3(f.a.x,0.05,f.a.y)
			var across: Vector3 = f.world.basis.x
			for side: float in [-1,1]:
				var seam: Vector3 = foot+across*side*(1.14+0.18*f.t)
				_stroke(seam,seam+Vector3.UP*(1.8*(1.0-f.t)),0.065,WAKE,tint,Vector2(0,1),f.t)
		"discharge":
			if f.has("rifle"):
				_rifle_flash(f,models)
			elif f.has("world_origin"):
				_sprite(FLASH,f.world_origin,Vector2.ONE*lerpf(0.32,0.45,f.t)*sqrt(float(f.get("piece_scale",1.0))),Color("dbffe4"),f.t,0.36)
			elif models.has(f.owner):
				var arm := Hands.index_for(f.hand,models[f.owner].main_on_left)
				var socket: Node3D = models[f.owner].cubes[arm]
				var gun: String = f.get("gun","")
				if socket.visible and gun=="":
					var extent := lerpf(0.52,0.69,f.t)
					_sprite(FLASH,socket.global_position,Vector2.ONE*extent,Color("dbffe4"),f.t,0.36)
				elif models[f.owner].rifles[arm].visible:
					var barrel: MeshInstance3D = models[f.owner].rifles[arm]
					if barrel.mesh.get_meta("gun_form","")==gun:
						_sprite(FLASH,_barrel_tip(barrel),Vector2.ONE*lerpf(0.27,0.43,f.t),tint,f.t,0.2)
		"shield":
			var fixed: bool = f.get("fixed",false)
			if fixed or f.get("sphere",false):
				var size: Vector3 = FixedShape.world_scale(f.radius,f.get("fixed_scale",1.0)) if fixed else Vector3.ONE*f.radius*2.0
				var enclosure := _batch(fixed_shell if fixed else shell,FixedShield if fixed else SphereShield,Transform3D(Basis.from_scale(size),a),-1)
				enclosure.set_shader_parameter("tint",tint)
				enclosure.set_shader_parameter("charge",f.charge)
				enclosure.set_shader_parameter("age",f.age)
				return
			var normal := a.direction_to(b)
			var side := Vector3(normal.z,0,-normal.x)
			var surface := Basis(side*f.radius*2.0,Vector3.UP*1.28,normal)
			if f.get("raygust",false):
				var face := _batch(Props.guard_mesh(),RayGuard,Transform3D(surface,a),0)
				face.set_shader_parameter("integrity",f.charge)
				return
			var mat := _batch(guard,Shield,Transform3D(surface,a),-1)
			mat.set_shader_parameter("tint",tint)
			mat.set_shader_parameter("age",f.age)
			mat.set_shader_parameter("remaining",f.remaining)
			mat.set_shader_parameter("charge",f.charge)
			mat.set_shader_parameter("radius",f.radius)
		"kogetsu":
			if models.has(f.owner):
				_blade_sweep(f,models[f.owner],tint)
		"shared_pad":
			var frame: Transform3D = f.frame
			_sheet(PAD,frame,tint,0.22)
			# Keep the two lips legible when the camera sees the pad nearly edge-on.
			for rim: float in [-0.42,0.42]:
				_stroke(frame*Vector3(-0.32,rim,0),frame*Vector3(0.32,rim,0),0.048,WIRE,tint)
			# Project the indicator out of the launch face. An in-plane arrow
			# disappears on edge and cannot distinguish the two faces of a pad.
			var axis := frame.basis.z
			_stroke(frame.origin+axis*0.025,frame.origin+axis*0.24,0.040,WIRE,tint)
			var marker := Transform3D(Basis(frame.basis.x,axis,-frame.basis.y),frame.origin+axis*0.33)
			var tip := _batch(pad_tip,Sheet,marker,2)
			tip.set_shader_parameter("shape",PAD_TIP)
			tip.set_shader_parameter("tint",tint)
		"grasshopper":
			_launch(f,a,b,tint)
		"web_cast":
			if models.has(f.owner):
				var arm := Hands.index_for(f.hand,models[f.owner].main_on_left)
				var wrist: Node3D = models[f.owner].wrists[arm]
				var hand := wrist.to_global(Vector3(0,-0.085,0))
				_cast_filament(hand,b,arm==1,f.t,tint)
		"spider":
			if f.age<Combat.SPIDER_ATTACH_SECONDS:
				_pin(a,tint,f.age)
				return
			var width := clampf(viewer.global_position.distance_to((a+b)*0.5)*0.007,0.042,0.095)
			var linked := b.lerp(a,smoothstep(0.0,0.105,f.age-Combat.SPIDER_ATTACH_SECONDS))
			_stroke(b,linked,width,WIRE,tint,Vector2(0,1),f.age)
			var inward := a.direction_to(b)*0.13
			_pin(a+inward,tint,f.age)
			_pin(b-inward,tint,f.age)
		"anchor":
			if f.age>=Combat.SPIDER_ATTACH_SECONDS:
				_pin(a,tint,f.age)
		"wire_catch":
			var contact:=a+Vector3.UP*0.065
			var accent:=Color("fff0a6")
			var outward:=_facing(contact)
			_sprite(FLASH,contact,Vector2.ONE*0.56*(1.0-f.t),accent,f.t,0.18)
			for side: float in [-1,1]:
				var tip: Vector3=contact+(outward.x*side+Vector3.UP*0.78)*(0.10+0.32*f.t)
				_stroke(tip-(outward.x*side+Vector3.UP*0.78)*0.14,tip,0.043*(1.0-f.t),STEEL_EDGE,accent)
		"impact":
			if f.has("victim") and models.has(f.victim):
				a = _body_contact(models[f.victim],f.body_offset)
			if f.has("blade_hand") and models.has(f.attacker):
				_blade_impact(f,models[f.attacker],models.get(f.get("victim",-1),{}),a,tint)
			else:
				_impact(f,a,tint)

func _cast_filament(hand: Vector3, pin: Vector3, right_hand: bool, phase: float, tint: Color) -> void:
	# Slack leaves the glove in a shallow bow, pulls taut at attachment,
	# then peels away from the glove toward the fixed anchor.
	var arrival := Combat.SPIDER_ATTACH_SECONDS/0.46
	var front := smoothstep(0.30,arrival,phase)
	var tail := smoothstep(0.56,0.86,phase)
	if front<=tail:
		return
	var length := hand.distance_to(pin)
	var outside := hand.direction_to(pin).cross(Vector3.UP)
	var bow := (outside*(1.0 if right_hand else -1.0)+Vector3.UP*0.40)*minf(0.30,length*0.09)
	bow *= 1.0-smoothstep(0.34,arrival,phase)
	var width := clampf(viewer.global_position.distance_to(hand.lerp(pin,0.5))*0.011,0.056,0.12)
	var previous := hand.lerp(pin,tail)+bow*sin(tail*PI)
	var start := tail
	for i in range(1,7):
		var u := lerpf(tail,front,i/6.0)
		var end := hand.lerp(pin,u)+bow*sin(u*PI)
		_stroke(previous,end,width,WIRE,tint,Vector2(start,u),phase)
		start = u
		previous = end
	if phase<arrival:
		_sprite(NOSE,previous,Vector2.ONE*0.12,tint)
	else:
		var pulse := inverse_lerp(arrival,0.96,phase)
		_sprite(RIPPLE,pin,Vector2.ONE*(0.29+0.22*pulse),tint,pulse)

func _blade_impact(event: Dictionary, attacker: Dictionary, target: Dictionary, contact: Vector3, tint: Color) -> void:
	var side := Hands.index_for(event.blade_hand,attacker.main_on_left)
	var key := Vector3i(event.attacker,side,event.get("victim",-1))
	if not blade_marks.has(key) or blade_marks[key].born!=event.born:
		var sword: Node3D = attacker.swords[side]
		var fitted_opener: bool = attacker.get("opener_side",-1)==side
		var paired: bool = attacker.get("paired_cut",false)
		var direction := sword.global_basis.x.normalized()
		if fitted_opener or paired:
			direction = -sword.global_basis.y.normalized()
		var sweep: Array = swings.get(Vector2i(event.attacker,side),{}).get("samples",[])
		if sweep.size()>=2:
			var travel: Vector3 = sweep[-1].tip-sweep[-2].tip
			if travel.length_squared()>0.0001:
				direction = travel.normalized()
		var joint: Node3D
		if event.contact=="guard":
			if event.has("contact_plane"):
				var pictured := Props.edge_panel(sword.global_transform,event.contact_plane)
				if pictured.is_finite(): contact=pictured
			elif not paired:
				contact = sword.to_global(Vector3(0,0.045,-0.982))
			if fitted_opener and attacker.opener_guard_point.is_finite():
				contact = attacker.opener_guard_point
		elif paired and not target.is_empty():
			var part: String = event.body_part
			var hit_side := 0 if part.begins_with("left") else 1
			if part=="head": joint = target.head
			elif part.ends_with("arm"): joint = target.elbows[hit_side]
			elif part.ends_with("leg"): joint = target.knees[hit_side]
			else: joint = target.chest
			var probe := Vector3(event.a.x,event.ay,event.a.y)
			var edge := sword.global_transform*Props.cutting_edge
			var best := INF
			for material: String in ["Jersey","Trousers","Skin"]:
				var crossing: Variant = target.kit.cut_edge_contact(target.uniform,edge,material)
				if crossing!=null and probe.distance_squared_to(crossing)<best:
					best = probe.distance_squared_to(crossing)
					contact = crossing
			if best==INF:
				contact = Props.closest_edge_point(sword.global_transform,probe)
		elif not target.is_empty() and event.get("body_part","torso")!="torso":
			var part: String = event.body_part
			var limb_side := 0 if part.begins_with("left") else 1
			if part=="head":
				joint = target.head
			elif part.ends_with("arm"):
				joint = target.elbows[limb_side]
			else:
				joint = target.knees[limb_side]
			var location := joint.global_position
			if part=="head":
				location = joint.to_global(Vector3(0,0.12,0))
			var blade := Props.closest_edge_point(sword.global_transform,location)
			if attacker.raygusts[side].visible:
				blade = Geometry3D.get_closest_point_to_segment(location,sword.to_global(Vector3(0,0,-0.11)),sword.to_global(Vector3(0,0.045,-0.982)))
			if blade.distance_squared_to(location)>0.03:
				return
			contact = blade
		elif not target.is_empty():
			joint = target.chest
			var crossing: Variant = target.kit.cut_edge_contact(target.uniform,sword.global_transform*Props.cutting_edge)
			if crossing==null:
				return
			contact = crossing
		blade_marks[key] = {"joint":joint,"point":joint.to_local(contact) if joint else contact,
			"direction":direction,"born":event.born}
	var mark: Dictionary = blade_marks[key]
	mark.visible = true
	var point: Vector3 = mark.joint.to_global(mark.point) if mark.joint else mark.point
	var plane := _facing(point)
	# Lift the contact off the surface just enough for the blade and target
	# to stop clipping its bright center when seen from the player's shoulder.
	point += plane.z*0.038
	var angle := atan2(mark.direction.dot(plane.y),mark.direction.dot(plane.x))
	var phase: float = event.t
	if event.contact=="guard":
		_sprite(RIPPLE,point,Vector2.ONE*(0.40+phase*0.56),tint,phase,angle)
	else:
		tint = tint.lerp(Color("#fff2bc"),0.72)
	if phase<0.72:
		_sprite(FLASH,point,Vector2(0.67,0.25)*(1.0-0.28*phase),tint,phase/0.72,angle)
		if phase<0.40:
			_sprite(CHIP,point,Vector2(0.54,0.042)*(1.0-phase),Color("#fff5d4"),phase/0.40,angle)
	# Two short splinters carry the cut through contact. Their directions are
	# frozen on impact, even while the sword prepares the return.
	for i in 2:
		var spread := angle+(-0.41 if i==0 else 0.26)
		var axis := plane.x*cos(spread)+plane.y*sin(spread)
		var reach := (0.08+phase*(0.35 if i==0 else 0.23))
		var size_m := Vector2(0.158,0.035) if i==0 else Vector2(0.101,0.026)
		_sprite(CHIP,point+axis*reach,size_m*(1.0-0.53*phase),tint,phase,spread)

# The forgiving hit cylinder is wider than the agent. Draw the contact on the
# painted surface and keep it there as the struck joint recoils.
func _body_contact(model: Dictionary, offset: Vector3) -> Vector3:
	var level := offset.y/float(model.body.scale.y)
	var outward := Vector3(offset.x,0,offset.z).limit_length(Combat.BODY_RADIUS) / Combat.BODY_RADIUS
	if level >= 1.46:
		return model.head.to_global(Vector3(0,clampf(level-1.47,0.015,0.24),0)+outward*0.092)
	if level >= 0.81:
		return model.chest.to_global(Vector3(0,level,0)+outward*Vector3(0.165,0,0.116))
	var i := 1 if offset.x>=0.0 else 0
	var hip: Vector3 = model.legs[i].global_position
	var knee: Vector3 = model.knees[i].global_position
	var ankle: Vector3 = model.feet[i].global_position
	var limb := hip.lerp(knee,clampf((0.855-level)/0.415,0.0,1.0)) if level>=0.44 else knee.lerp(ankle,clampf((0.44-level)/0.34,0.0,1.0))
	return limb + model.body.global_basis * (outward*0.062)

func _barrel_tip(barrel: MeshInstance3D) -> Vector3:
	if barrel.mesh.has_meta("emitter"):
		return barrel.to_global(barrel.mesh.get_meta("emitter"))
	return barrel.to_global(Vector3(0,0.09,barrel.mesh.get_aabb().position.z))

func _pixel_span(point: Vector3) -> float:
	var height := maxf(1.0,viewer.get_viewport().get_visible_rect().size.y)
	if viewer.projection==Camera3D.PROJECTION_ORTHOGONAL: return viewer.size/height
	return 2.0*maxf(0.0,-viewer.to_local(point).z)*tan(deg_to_rad(viewer.fov*0.5))/height

func _rifle_flash(f: Dictionary,models: Dictionary) -> void:
	var launch: Dictionary = f.launch
	if not launch.has("flash_tip"):
		var muzzle := PackedVector3Array([launch.origin])
		launch.flash_tip = _launch_trail(muzzle,launch,models,Combat.RIFLE_TRAIL[f.rifle],0.0 if launch.has("water_gun_at") else -1.0)[0]
	var tip: Vector3 = launch.flash_tip
	# Recoil moves the visible prop while the departing trace stays at its
	# emission point. Keep only the short-lived glow at the moving opening.
	if models.has(launch.owner):
		var model: Dictionary = models[launch.owner]
		var arm := Hands.index_for(launch.hand,model.main_on_left)
		var prop: MeshInstance3D = model.rifles[arm]
		if prop.visible and prop.mesh.resource_name.to_lower()==f.rifle:
			var opening := _barrel_tip(prop)
			if opening.distance_to(tip)<.11: tip = opening
	var scale_m := _pixel_span(tip)
	match f.rifle:
		"ibis":
			var size_m := clampf(35.0*scale_m,1.12,5.8)
			_sprite(IBIS_FLASH,tip,Vector2(1.30,0.86)*size_m,Color("ffa452"),f.t,0.13)
			_sprite(RIPPLE,tip,Vector2.ONE*size_m*0.82,Color("ffe3aa"),f.t)
		"lightning":
			_sprite(FLASH,tip,Vector2(1.35,0.60)*clampf(14.0*scale_m,0.42,2.9),Color("abe6ff"),f.t,0.28)
		"egret":
			_sprite(FLASH,tip,Vector2.ONE*clampf(16.0*scale_m,0.58,3.2),Color("e1f1cc"),f.t,0.36)

func _launch_trail(trail: PackedVector3Array, launch: Dictionary, models: Dictionary, length: float, water_flight: float) -> PackedVector3Array:
	if launch.get("world_origin",false):
		return trail
	var origin: Vector3 = launch.origin
	var wet_gun := water_flight>=0.0
	if ((not wet_gun or not launch.has("pictured_tip")) and trail[-1].distance_squared_to(origin)>=length*length):
		return trail
	var key := Vector2i(launch.owner,int(launch.hand=="sub"))
	var cached: Dictionary = launch_sockets.get(key,{})
	var tip: Vector3
	if wet_gun and launch.has("pictured_tip"):
		tip = launch.pictured_tip
	elif is_same(cached.get("launch"),launch):
		tip = cached.tip
	else:
		if launch.has("cube_origin"):
			tip = launch.cube_origin
		else:
			if not models.has(launch.owner):
				return trail
			var model: Dictionary = models[launch.owner]
			var arm := Hands.index_for(launch.hand,model.main_on_left)
			var socket: MeshInstance3D = model.cubes[arm] if launch.cube else model.rifles[arm]
			if not socket.visible:
				return trail
			if not launch.cube and socket.mesh.get_meta("gun_form","")!=launch.get("gun",""):
				return trail
			tip = socket.global_position if launch.cube else _barrel_tip(socket)
		# A round that has left its emitter no longer follows the agent.
		if wet_gun: launch.pictured_tip = tip
		else: launch_sockets[key] = {"launch":launch,"tip":tip}
	if wet_gun:
		# Translate the whole trail together so a straight shot stays straight
		# and a programmed turn keeps its angle. Once clear of the muzzle,
		# ease a hand-width of offset out over sixteen hand-widths of flight.
		var offset := tip-origin
		var fade_distance := maxf(3.0,16.0*offset.length())
		var tail_distance := maxf(0.0,water_flight-length)
		if tail_distance>=fade_distance: return trail
		offset *= 1.0-smoothstep(0.0,fade_distance,tail_distance)
		var shifted := trail.duplicate()
		for i in shifted.size(): shifted[i]+=offset
		return shifted
	var pictured := trail.duplicate()
	for i in pictured.size():
		pictured[i] = Combat.emitted_point(trail[i],origin,tip,length)
	return pictured

func _meteor_cube(pose: Transform3D, division: float, weighted: bool) -> void:
	var material := _batch(Props.cube_mesh,Props.CUBE_SHADER,pose,1)
	material.set_shader_parameter("division",division)
	material.set_shader_parameter("lead",weighted)
	material.next_pass = null if weighted else Props.cube_glow

func _projectile(f: Dictionary, tint: Color, models: Dictionary) -> void:
	var trail: PackedVector3Array = f.trail
	var viper: bool = f.kind=="viper"
	var length := Combat.VIPER_TRAIL if viper else Combat.ASTEROID_TRAIL
	var hound: bool = f.kind=="hound"
	var rifle: bool = f.kind in ["egret","lightning","ibis","lead"]
	if rifle:
		tint = Color("ffcc86") if f.kind=="ibis" else (Color("b7ecff") if f.kind=="lightning" else Color("e1f1cc"))
		length = Combat.RIFLE_TRAIL.get(f.kind,4.4)
	if hound:
		tint = tint.lerp(Color("#f8b64d"),0.68)
		length = Combat.HOUND_TRAIL
	if f.kind=="lead" or f.get("weighted",false): tint = Color("a99cb9")
	if f.has("launch"):
		trail = _launch_trail(trail,f.launch,models,length,f.get("water_flight",-1.0))
	var head := trail[0]
	if viper:
		tint = tint.lerp(Color("#8dddff"),0.33)
	var width := 0.175 if hound else (0.185 if viper else 0.24)
	if rifle:
		width = 0.19 if f.kind=="ibis" else 0.095
	if f.kind=="meteor":
		if not f.get("weighted",false): tint = tint.lerp(Color("ffa25a"),0.61)
		width = 0.37
	var piece_scale := sqrt(float(f.get("piece_scale",1.0)))
	width *= piece_scale
	# At district scale the luminous core occupies only part of the trail quad.
	var pixel := 0.0
	if viewer.projection==Camera3D.PROJECTION_ORTHOGONAL:
		pixel = viewer.size/viewer.get_viewport().get_visible_rect().size.y
		width = maxf(width,6.0*pixel*piece_scale)
	elif Combat.RIFLE_TRAIL.has(f.kind):
		pixel = minf(0.30,_pixel_span(head))
		width = maxf(width,(8.0 if f.kind=="ibis" else 3.8)*pixel)
	var shape := HOUND if hound else (VIPER if viper else ASTEROID)
	var u := 1.0
	for i in range(1,trail.size()):
		var prev := maxf(0,u-trail[i-1].distance_to(trail[i])/length)
		_stroke(trail[i],trail[i-1],width,shape,tint,Vector2(prev,u))
		u = prev
	# A ray pointed along the view projects to a dot. Keep its lit core visible.
	var dir := Vector3(f.b.x-f.a.x,f.by-f.ay,f.b.y-f.a.y).normalized()
	var nose_on := absf(dir.dot(head.direction_to(viewer.global_position)))
	var size_m := lerpf(0.105,0.19,pow(nose_on,2.5))
	if f.get("gimlet",false):
		var core_width := maxf(0.23,4.0*pixel)*piece_scale
		_stroke(head-dir*0.70*piece_scale,head,core_width,CHIP,tint)
	if f.kind=="meteor" and f.get("launch",{}).get("gun","")=="Grenade Gun":
		var diameter := maxf(f.cube_edge,7.0*pixel)
		_sprite(NOSE,head,Vector2.ONE*diameter*1.18,tint)
		_sprite(RIPPLE,head,Vector2.ONE*diameter*1.42,Color("c8c5d0") if f.get("weighted",false) else Color("#fff3cb"),0.41)
	elif f.kind=="meteor":
		var edge: float = f.cube_edge
		var pose := Basis.from_euler(Vector3(0.24,0.57,-0.19)).scaled(Vector3.ONE*edge)
		_meteor_cube(Transform3D(pose,head),0.0,f.get("weighted",false))
	else:
		_sprite(NOSE,head,Vector2.ONE*maxf(size_m,5.0*pixel)*piece_scale,tint)
	if hound and f.locked:
		_sprite(RIPPLE,head,Vector2.ONE*0.38*piece_scale,tint,0.42)

func _blade_sweep(f: Dictionary, model: Dictionary, tint: Color) -> void:
	var hand := Hands.index_for(f.hand,model.main_on_left)
	var sword: Node3D = model.swords[hand]
	if not sword.is_visible_in_tree():
		return
	var key := Vector2i(f.owner,hand)
	if not swings.has(key) or swings[key].born!=f.born:
		swings[key] = {"born":f.born,"samples":[],"mesh":ImmediateMesh.new()}
	var sweep: Dictionary = swings[key]
	sweep.active = true
	var samples: Array = sweep.samples
	var now: float = (f.until-f.born)*f.t
	# Keep the preparation readable as a solid blade. Sampling its backswing
	# into the ribbon produces an extra apparent attack before contact.
	if now<float(f.get("trail_delay",Combat.BLADE_SWEEP_START)):
		return
	var tip := sword.to_global(Props.cutting_edge[-1])
	if samples.is_empty() or now-samples.back().time >= 1.0/120.0:
		# Sample the actual cutting edge in world space after the arm has been posed.
		samples.append({"time":now,"inner":sword.to_global(trail_root),
			"tip":tip})
	while samples.size()>2 and now-samples[0].time>0.08:
		samples.pop_front()
	if samples.size()<2 or samples[0].tip.distance_squared_to(samples.back().tip)<0.0016:
		return
	var ribbon: ImmediateMesh = sweep.mesh
	ribbon.clear_surfaces()
	ribbon.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	# Interpolate the captured blade bases/tips so a 30 Hz diagonal slash stays curved.
	var steps := (samples.size()-1)*3
	for j in range(steps+1):
		var u := float(j)/float(steps)
		var i := mini(floori(j/3.0),samples.size()-2)
		var blend := j/3.0-i
		var before: Dictionary = samples[maxi(0,i-1)]
		var first: Dictionary = samples[i]
		var next: Dictionary = samples[i+1]
		var beyond: Dictionary = samples[mini(samples.size()-1,i+2)]
		ribbon.surface_set_uv(Vector2(u,0))
		ribbon.surface_add_vertex(first.inner.cubic_interpolate(next.inner,before.inner,beyond.inner,blend))
		ribbon.surface_set_uv(Vector2(u,1))
		ribbon.surface_add_vertex(first.tip.cubic_interpolate(next.tip,before.tip,beyond.tip,blend))
	ribbon.surface_end()
	var mat := _batch(ribbon,Sheet,Transform3D.IDENTITY,1)
	mat.set_shader_parameter("shape",SLASH)
	mat.set_shader_parameter("progress",f.t)
	mat.set_shader_parameter("tint",tint)

func _pin(point: Vector3, tint: Color, age: float) -> void:
	var size_m := 0.14+0.035*exp(-age*7.0)
	_sprite(PIN,point,Vector2.ONE*(size_m*1.55),tint)
	if age<0.33:
		_sprite(RIPPLE,point,Vector2.ONE*0.40,tint,age/0.33)

func _launch(f: Dictionary,a: Vector3,b: Vector3,tint: Color) -> void:
	var steered := f.has("impulse_direction")
	var dir: Vector3 = f.get("impulse_direction",Vector3(f.direction.x,0,f.direction.y))
	var right: Vector3
	var lift_dir: Vector3
	var normal: Vector3
	var wake_up := Vector3.UP
	if steered:
		# Keep the pad perpendicular to the impulse, even when it points straight up or down.
		var reference := Vector3.BACK if absf(dir.y)>0.9999 else Vector3.UP
		right = dir.cross(reference).normalized()
		lift_dir = dir.cross(right)
		normal = dir
		wake_up = Vector3.UP.slide(dir)
	else:
		right = dir.cross(Vector3.UP)
		lift_dir = (dir*0.87-Vector3.UP*0.49).normalized()
		normal = right.cross(lift_dir)
	var phase: float = f.t
	if f.has("pad_frame"):
		var frame: Transform3D = f.pad_frame
		var expand := lerpf(1.0,1.40,phase)
		_sheet(PAD,frame.scaled_local(Vector3(expand,expand,1.0)),TEAM[f.pad_team],phase)
	else:
		var expand := lerpf(1.06,1.40,phase)
		var basis := Basis(right*expand,lift_dir*(0.86*expand),normal)
		_sheet(PAD,Transform3D(basis,a+Vector3.UP*0.21),tint,phase)
	var distance := a.distance_to(b)
	if steered and is_zero_approx(distance): return
	for i in 3:
		var flank := (i-1.0)*0.22
		var end: Vector3 = b-dir*(0.17+i*0.095)+right*flank+wake_up*(0.12+f.lift*(0.35+i*0.048))
		var reach := minf(distance,0.60+f.lift*1.45-i*0.21)
		var tail := end-dir*reach
		if not steered: tail -= Vector3.UP*minf(end.y-a.y,reach*0.25)
		var mid := tail.lerp(end,0.51)-wake_up*0.09
		_stroke(tail,mid,0.085,WAKE,tint,Vector2(0.0,0.51))
		_stroke(mid,end,0.085,WAKE,tint,Vector2(0.51,1.0))

func _impact(f: Dictionary, point: Vector3, tint: Color) -> void:
	var phase: float = f.t
	var direction: Vector3 = f.direction
	var struck: String = f.contact
	var seed := fmod(absf(Vector3(f.a.x,f.ay,f.a.y).dot(Vector3(5.17,3.53,2.31))),TAU)
	var offset := point-direction*0.035
	var radius := 0.85
	if struck=="body" or struck=="bailout":
		radius = 1.02
		tint = tint.lerp(Color("#fff2af"),0.62)
	elif f.get("guard_broken",false):
		var plane := _facing(offset)
		for i in 6:
			var angle := TAU*i/6.0+seed
			var drift := plane.x*cos(angle)+plane.y*sin(angle)
			var shard := offset+drift*(0.14+phase*0.75)-Vector3.UP*(phase*phase*0.34)
			_sprite(CHIP,shard,Vector2(0.29,0.14)*(1.0-phase*0.50),Color("#ffcc98"),phase,angle+phase)
		_sprite(RIPPLE,offset,Vector2.ONE*(0.65+phase*1.0),Color("#ffdeb0"),phase,seed)
	elif struck=="guard":
		_sprite(RIPPLE,offset,Vector2.ONE*(0.89+phase*0.48),tint,phase,seed)
	_sprite(FLASH,offset,Vector2.ONE*radius,tint,phase,seed)
	var basis := _facing(offset)
	for i in 6:
		var angle := i*2.40+seed
		var shot := basis.x*cos(angle)+basis.y*sin(angle)
		var pace := 0.36+0.23*sin(i*9.52+seed)
		var distance := 0.12+phase*pace
		var position := offset+shot*distance-direction*(0.07+phase*0.13)
		position.y -= phase*phase*0.12
		var size_m := (1.0-phase*0.58)*(0.115+0.032*cos(i+seed))
		_sprite(CHIP,position,Vector2(size_m*1.80,size_m*0.58),tint,phase,angle)

# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends MultiMeshInstance3D

const River := preload("res://battle_frontend/riverbank_a.gd")
const GRAVITY := 16.0
var moving: Array[Dictionary] = []
var used := 0
var clock := 0.0
var water_level := River.WATER_Y
var foam := MultiMesh.new()

func _init() -> void:
	name="Falling bridge panels"
	var panel_count:=River.DECK_COLUMNS*(River.DECK_LANES.size()-1)
	multimesh=MultiMesh.new()
	multimesh.transform_format=MultiMesh.TRANSFORM_3D
	multimesh.use_colors=true
	multimesh.mesh=_broken_slab()
	multimesh.instance_count=panel_count
	multimesh.visible_instance_count=0
	var concrete:=StandardMaterial3D.new()
	concrete.vertex_color_use_as_albedo=true
	concrete.roughness=0.98
	material_override=concrete

	var rim:=TorusMesh.new()
	rim.rings=12
	rim.ring_segments=4
	rim.inner_radius=0.76
	rim.outer_radius=1.0
	foam.transform_format=MultiMesh.TRANSFORM_3D
	foam.use_colors=true
	foam.mesh=rim
	foam.instance_count=panel_count
	foam.visible_instance_count=0
	var water:=StandardMaterial3D.new()
	water.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	water.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
	water.vertex_color_use_as_albedo=true
	var rings:=MultiMeshInstance3D.new()
	rings.multimesh=foam
	rings.material_override=water
	rings.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(rings)
	set_process(false)

func release(body: AABB,rest: AABB,impact: Vector3) -> void:
	var source:=body.get_center()
	var dest:=rest.get_center()
	var drop:=maxf(0.05,source.y-dest.y)
	var seed_:=posmod(hash(body),101)
	var delay:=clampf(source.distance_to(impact)*0.006,0,0.19)
	var tilt:=Vector3(0.06+seed_%7*0.049,0.07+seed_%5*0.042,0.10+seed_%9*0.043)
	if seed_%2==0: tilt.x=-tilt.x
	if seed_%3==0: tilt.z=-tilt.z
	var road:=absf(source.z-River.BRIDGE_Z)<3.44
	var shade:=Color("626f70") if road else Color("a5afa9")
	multimesh.set_instance_color(used,shade.darkened(float(seed_%19)*0.012))
	multimesh.set_instance_transform(used,Transform3D(Basis.from_scale(body.size),source))
	var water_in:=sqrt(2.0*maxf(0,source.y-water_level)/GRAVITY)
	var to_water:=drop if dest.y>=water_level else source.y-water_level
	var duration:=sqrt(2.0*to_water/GRAVITY)
	# The first part of the fall is through air. Water slows the remaining descent.
	var sink_speed:=maxf(1.0,GRAVITY*duration*0.62)
	var duration_total:=duration+(drop-to_water)/sink_speed
	moving.append({"id":used,"start":source,"end":dest,"size":body.size,"rubble":rest.size,"drop":drop,
		"air":duration,"air_drop":to_water,"speed":sink_speed,"length":duration_total,"born":clock+delay,"tilt":tilt,
		"foam":dest.y<water_level-0.4 and seed_%4==0,"splash":water_in,"water":water_level})
	used+=1
	multimesh.visible_instance_count=used
	set_process(true)

func _process(dt: float) -> void:
	clock+=dt
	var rings:=0
	for i in range(moving.size()-1,-1,-1):
		var p:=moving[i]
		var age:=maxf(0.0,clock-float(p.born))
		var down: float=0.5*GRAVITY*age*age if age<p.air else p.air_drop+(age-p.air)*p.speed
		var u:=clampf(down/float(p.drop),0,1)
		var loc: Vector3=p.start.lerp(p.end,u)
		var turn:=Basis.from_euler(Vector3(p.tilt)*sin(PI*u))
		var size_: Vector3=p.size.lerp(p.rubble,smoothstep(0.68,1.0,u))
		multimesh.set_instance_transform(p.id,Transform3D(turn.scaled_local(size_),loc))
		var wave:=clampf((age-float(p.splash))/0.75,0,1)
		if p.foam and wave>0 and wave<1:
			var radius:=0.62+wave*1.62
			foam.set_instance_transform(rings,Transform3D(Basis.from_scale(Vector3(radius,0.15*(1-wave),radius*0.82)),Vector3(loc.x,p.water+0.04,loc.z)))
			foam.set_instance_color(rings,Color(0.78,0.89,0.86,0.5*(1-wave)))
			rings+=1
		if age>=p.length and (not p.foam or wave>=1): moving.remove_at(i)
	foam.visible_instance_count=rings
	if moving.is_empty(): set_process(false)

func _broken_slab() -> ArrayMesh:
	var ring: Array[Vector2]=[Vector2(-0.50,-0.33),Vector2(-0.37,-0.50),Vector2(0.32,-0.49),Vector2(0.50,-0.41),
		Vector2(0.47,-0.06),Vector2(0.40,0.04),Vector2(0.49,0.29),Vector2(0.36,0.49),Vector2(-0.36,0.50),Vector2(-0.50,0.39)]
	var tool:=SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in ring.size():
		var v:=ring[i]
		var w:=ring[(i+1)%ring.size()]
		var a:=Vector3(v.x,0.48,v.y)
		var b:=Vector3(w.x,0.48,w.y)
		var c:=Vector3(a.x*0.96,-0.50,a.z*0.97)
		var d:=Vector3(b.x*0.96,-0.50,b.z*0.97)
		_face(tool,Vector3.UP*0.48,a,b,Vector3.UP,Color("acb2af"))
		_face(tool,Vector3.DOWN*0.50,d,c,Vector3.DOWN,Color("797e7d"))
		var n:=Vector3(w.y-v.y,0,v.x-w.x).normalized()
		var cliff:=Color("b8bab3").darkened(float(i%4)*0.07)
		_face(tool,a,c,b,n,cliff)
		_face(tool,b,c,d,n,cliff)
	return tool.commit()

func _face(tool: SurfaceTool,a: Vector3,b: Vector3,c: Vector3,n: Vector3,tint: Color) -> void:
	tool.set_normal(n)
	tool.set_color(tint)
	for vertex: Vector3 in ([a,b,c] if (b-a).cross(c-a).dot(n)<0.0 else [a,c,b]):
		tool.add_vertex(vertex)

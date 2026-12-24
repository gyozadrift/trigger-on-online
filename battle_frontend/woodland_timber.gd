# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

# A single instanced shell carries the root flare into the bole. Above
# ankle height the buttresses narrow to the trunk used by field collision.
const TRUNK_RINGS := [Vector3(-0.017,0.54,1.43),Vector3(0.018,0.56,1.01),
		Vector3(0.085,0.54,0.47),Vector3(0.21,0.51,0.17),Vector3(0.38,0.50,0.07),
		Vector3(0.66,0.44,0.035),Vector3(1.0,0.34,0.01)]

static func trunk() -> ArrayMesh:
	return _ring_mesh(TRUNK_RINGS)

static func split_trunk(height: float) -> Array[ArrayMesh]:
	var lower := []
	var upper := []
	var cut: Vector3 = TRUNK_RINGS[0]
	for i in TRUNK_RINGS.size():
		var ring: Vector3 = TRUNK_RINGS[i]
		if ring.x < height:
			lower.append(ring)
		elif ring.x > height:
			upper.append(ring)
		if i > 0:
			var last: Vector3 = TRUNK_RINGS[i-1]
			if height >= last.x and height <= ring.x:
				cut = last.lerp(ring, inverse_lerp(last.x,ring.x,height))
	lower.append(cut)
	upper.push_front(cut)
	return [_ring_mesh(lower,1),_ring_mesh(upper,-1)]

static func log_shell() -> ArrayMesh:
	return _ring_mesh([Vector3(0,0.51,0.07),Vector3(0.18,0.48,0.04),
		Vector3(0.65,0.43,0.02),Vector3(1.0,0.38,0.02)])

static func _vertex(ring:Vector3,u:float) -> Vector3:
	var angle:=u*TAU
	var flute:=pow(maxf(0.0,cos(5*angle+0.53*sin(3*angle))),3)
	var radius:float=ring.y*(1.0+0.055*sin(3*angle))+ring.z*flute
	var bend:=Vector2(0.11,-0.054)*ring.x*ring.x
	return Vector3(radius*cos(angle)+bend.x,ring.x,radius*sin(angle)+bend.y)

static func _ring_mesh(rings:Array,cap:=0) -> ArrayMesh:
	var surface:=SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for row in range(rings.size()-1):
		for side in 30:
			for offset:Vector2i in [Vector2i(0,0),Vector2i(1,0),Vector2i(1,1),
					Vector2i(0,0),Vector2i(1,1),Vector2i(0,1)]:
				var ring:Vector3=rings[row+offset.y]
				var u:=float(side+offset.x)/30
				surface.set_uv(Vector2(u,ring.x))
				surface.add_vertex(_vertex(ring,u))
	if cap != 0:
		var ring: Vector3 = rings[-1 if cap>0 else 0]
		surface.set_smooth_group(-1)
		for side in 30:
			var a := _vertex(ring,float(side)/30)
			var b := _vertex(ring,float(side+1)/30)
			for p:Vector3 in [Vector3(0,ring.x,0),a if cap>0 else b,b if cap>0 else a]:
				surface.set_uv(Vector2(p.x,p.z))
				surface.add_vertex(p)
	surface.generate_normals()
	surface.index()
	return surface.commit()

static func root_plate() -> ArrayMesh:
	# The thick soil stays near the collar. Broken roots give the perimeter
	# its uneven outline, including holes through which the ground is visible.
	var st:=SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rim:=PackedVector3Array()
	for i in 17:
		var a:=float(i)*TAU/17
		var r:=0.37+0.085*sin(3*a-0.72)+0.06*cos(7*a)
		rim.append(Vector3(-0.08+0.14*sin(4*a),r*sin(a),r*cos(a)))
	for i in rim.size():
		var a:=rim[i]
		var b:=rim[(i+1)%rim.size()]
		for point:Vector3 in [Vector3(-0.29,0,0),a,b,Vector3(0.31,0,0),b,a]:
			st.add_vertex(point)
	st.generate_normals()
	return st.commit()

static func grass() -> ArrayMesh:
	var surface:=SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 21:
		var a:=float(i)*2.40
		var out:=Vector3(cos(a),0,sin(a))
		var base:=out*(0.07+0.04*(i%4))
		var blade:=Vector3.UP.cross(out)*(0.008+0.004*(i%3))
		var height:=0.17+0.065*(i%5)
		var bend:=base+out*(0.06+0.03*(i%3))+Vector3.UP*height*0.79
		var tip:=bend+out*(0.11+0.036*(i%4))+Vector3.UP*height*0.19
		for p:Vector3 in [base-blade,base+blade,bend+blade*0.60,base-blade,bend+blade*0.60,bend-blade*0.60,bend+blade*0.60,tip]:
			surface.set_normal((Vector3.UP+out*0.34).normalized())
			surface.add_vertex(p)
	return surface.commit()

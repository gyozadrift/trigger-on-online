# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

static var eyewear_meshes := {}
static var headset_meshes := {}

const UNDER_RIM := 6
# The original rectangular glasses keep their original fitted mesh (style 1).
const FRAMES := {
	2: {"color":"8e3948","width":.031,"height":.020,"exponent":.82,"wire":.0021},
	3: {"color":"788188","width":.033,"height":.014,"exponent":.73,"wire":.0017},
	4: {"color":"403e38","width":.043,"height":.023,"exponent":.55,"wire":.0039},
	5: {"color":"559b9b","width":.035,"height":.018,"exponent":.58,"wire":.0026},
	UNDER_RIM: {"color":"384551","width":.035,"height":.018,"exponent":.65,"wire":.0022},
}

static func _tool() -> SurfaceTool:
	var surface := SurfaceTool.new()
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.roughness = .78
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_material(material)
	return surface

static func eyewear(style: int,ear_root: Vector3) -> ArrayMesh:
	var key := [style,ear_root]
	if eyewear_meshes.has(key): return eyewear_meshes[key]
	var surface := _tool()
	var shape: Dictionary = FRAMES[style]
	var pigment := Color(shape.color)
	var goggles := style==4
	var width: float = shape.width
	var height: float = shape.height
	var exponent: float = shape.exponent
	var thickness: float = shape.wire
	for side: float in [-1.,1.]:
		var rim := PackedVector3Array()
		for i in 32:
			var angle := TAU*i/32.
			var u := signf(cos(angle))*pow(absf(cos(angle)),exponent)
			var v := signf(sin(angle))*pow(absf(sin(angle)),exponent)
			var x := (.048+width*u)
			# Wrap toward the temples so the outer corners stay seated in profile.
			var z := -.100+.023*pow(x/.084,2.)
			if goggles: z -= .009
			rim.append(Vector3(side*x,.107+height*v+.003*u,z))
		_wire(surface,rim,thickness,pigment,style)
		for i in rim.size():
			var next: Vector3 = rim[(i+1)%rim.size()]
			if goggles:
				var center := Vector3(side*.048,.107,-.106)
				_triangle(surface,center,rim[i],next,Color("526575"))
		var hinge: Vector3 = rim[0]*Vector3(side,1,1)
		add_temple(surface,hinge,ear_root,side,.0042 if goggles else thickness,pigment)
		var nose: Vector3 = rim[16 if style==UNDER_RIM else 14]
		_tube(surface,nose,Vector3(0,.118 if goggles else .115,-.110 if goggles else -.101),thickness,pigment)
		if goggles:
			# Two short glints follow the glass, leaving the dark lens readable at a distance.
			_tube(surface,Vector3(side*.055,.100,-.104),Vector3(side*.066,.117,-.102),.0013,Color("879da9"))
	var mesh := surface.commit()
	eyewear_meshes[key] = mesh
	return mesh

static func add_temple(surface: SurfaceTool,hinge: Vector3,ear_root: Vector3,side: float,radius: float,color: Color) -> void:
	# The wire rests on top of the ear root, then turns down in the groove
	# between the outer ear and the skull. One continuous tube shares each bend.
	var seat := ear_root+Vector3.UP*radius*.85
	var lead := hinge.lerp(seat,.40)
	lead.x = lerpf(hinge.x,seat.x,.74)
	var path := PackedVector3Array([hinge,lead,seat,
		seat+Vector3(-.0004,-.0002,.0045),seat+Vector3(-.002,-.003,.009),
		seat+Vector3(-.0045,-.009,.0135),seat+Vector3(-.008,-.017,.018),
		seat+Vector3(-.011,-.025,.022)])
	var previous := PackedVector3Array()
	for i in path.size():
		var mirror := Vector3(side,1,1)
		var axis := (path[mini(i+1,path.size()-1)]-path[maxi(i-1,0)])*mirror
		var u := axis.cross(Vector3.UP).normalized()
		var v := axis.cross(u).normalized()
		var ring := PackedVector3Array()
		for j in 8:
			ring.append(u*cos(TAU*j/8.)+v*sin(TAU*j/8.))
		if i>0:
			var start := path[i-1]*mirror
			var end := path[i]*mirror
			for j in 8:
				var next := (j+1)%8
				for vertex in [[start,previous[j]],[end,ring[j]],[end,ring[next]],
						[start,previous[j]],[end,ring[next]],[start,previous[next]]]:
					surface.set_color(color)
					surface.set_normal(vertex[1])
					surface.add_vertex(vertex[0]+vertex[1]*radius)
				if i==path.size()-1:
					_triangle(surface,end,end+ring[next]*radius,end+ring[j]*radius,color)
		previous = ring

static func _wire(surface: SurfaceTool,rim: PackedVector3Array,radius: float,color: Color,style: int) -> void:
	var rings := []
	for i in rim.size():
		var axis := rim[posmod(i-1,rim.size())].direction_to(rim[(i+1)%rim.size()])
		var u := axis.cross(Vector3.BACK).normalized()
		var v := axis.cross(u)
		var normals := PackedVector3Array()
		for spoke in 8:
			normals.append(u*cos(TAU*spoke/8.)+v*sin(TAU*spoke/8.))
		rings.append(normals)
	# On the under-rim frame, the bridge and temple meet the ends of an open U.
	for i in range(rim.size()/2 if style==UNDER_RIM else 0,rim.size()):
		for spoke in 8:
			for corner: Vector2i in [Vector2i(0,0),Vector2i(1,0),Vector2i(1,1),Vector2i(0,0),Vector2i(1,1),Vector2i(0,1)]:
				var j := (i+corner.x)%rim.size()
				var normal: Vector3 = rings[j][(spoke+corner.y)%8]
				var gauge := radius*.50 if style==3 and j>16 else radius
				surface.set_color(color)
				surface.set_normal(normal)
				surface.add_vertex(rim[j]+normal*gauge)

static func headphones(ring: Vector3,mount: int,hat: int) -> ArrayMesh:
	var cap_fit := 2 if hat==3 else hat
	var key := [ring,mount,cap_fit if mount==2 else int(mount==1 and hat==5)]
	if headset_meshes.has(key): return headset_meshes[key]
	var surface := _tool()
	var housing := Color(.99,.99,.99)
	var cushion := Color("39383c00")
	var speaker := housing.darkened(.19)
	if mount==3:
		ring = Vector3(.082,.098,-.043)
	# Rear-band, crown-band and collar mountings use different paths between the cups.
	for i in 32:
		var a := PI*i/32.
		var b := PI*(i+1)/32.
		var p := _band(ring,mount,a,hat)
		var q := _band(ring,mount,b,hat)
		var inner_p := p-(Vector3(cos(a),sin(a),0) if mount==2 else Vector3(cos(a),0,sin(a)))*.006
		var inner_q := q-(Vector3(cos(b),sin(b),0) if mount==2 else Vector3(cos(b),0,sin(b)))*.006
		var edge := Vector3.BACK*.013 if mount==2 else Vector3.UP*.010
		_quad(surface,p-edge,q-edge,p+edge,q+edge,housing)
		_quad(surface,p+edge,q+edge,inner_p+edge,inner_q+edge,housing.lightened(.06))
		_quad(surface,p-edge,q-edge,inner_p-edge,inner_q-edge,cushion)
	var outline := PackedVector2Array([Vector2(-.024,.038),Vector2(.020,.035),Vector2(.033,.018),
		Vector2(.031,-.022),Vector2(.019,-.037),Vector2(-.016,-.039),Vector2(-.032,-.020),Vector2(-.035,.008)])
	if mount!=1:
		outline.clear()
		for step in 24:
			var angle := TAU*step/24.
			outline.append(Vector2(.027*cos(angle),.043*signf(sin(angle))*pow(absf(sin(angle)),.78)))
	for side: float in [-1.,1.]:
		var center := Vector3(side*ring.x,-.046 if mount==3 else .099,ring.z-.002)
		if hat==5 and mount!=3: center.x += side*.008
		var cup_rotation := Basis(Vector3.UP,side*.49) if mount==3 else Basis.IDENTITY
		for i in outline.size():
			var a := cup_rotation*Vector3(0,outline[i].y,outline[i].x)
			var b := cup_rotation*Vector3(0,outline[(i+1)%outline.size()].y,outline[(i+1)%outline.size()].x)
			var outer := cup_rotation*Vector3(side,0,0)
			_quad(surface,center+a*.83-outer*.006,center+b*.83-outer*.006,
				center+a+outer*.008,center+b+outer*.008,cushion)
			_quad(surface,center+a+outer*.008,center+b+outer*.008,
				center+a*.94+outer*.020,center+b*.94+outer*.020,housing.darkened(.13))
			_quad(surface,center+a*.94+outer*.020,center+b*.94+outer*.020,
				center+a*.70+outer*.024,center+b*.70+outer*.024,housing)
			_triangle(surface,center+outer*.026,center+a*.70+outer*.024,center+b*.70+outer*.024,speaker)
		# Small forward lug below the cup visible on the official side view.
		if mount==1:
			_triangle(surface,center+Vector3(side*.013,-.019,-.025),center+Vector3(side*.009,-.033,-.043),
				center+Vector3(side*.013,-.034,-.012),housing.darkened(.14))
	var mesh := surface.commit()
	headset_meshes[key] = mesh
	return mesh

static func _band(ring: Vector3,mount: int,angle: float,hat: int) -> Vector3:
	if mount==2:
		if hat:
			# A cap has vertical sides below its dome. A single ellipse cuts
			# through its upper side panels even if it clears the top button.
			var lat := minf(angle,PI-angle)
			if hat>=4:
				var side := signf(cos(angle))
				var arc := side*PI/2.
				var seat := preload("res://battle_frontend/agent_headwear.gd").soft_surface(ring,hat,arc,0.)
				var clearance := Vector3(side*.006,.003,0)
				if lat<.45:
					var start := Vector3(side*(ring.x+(.014 if hat==5 else .009)),.104,ring.z+.007)
					return start.lerp(seat+clearance,lat/.45)
				var h := (lat-.45)/(PI/2.-.45)
				clearance = Vector3(side*cos(h*PI/2.)*.006,.006*sin(h*PI/2.),0.)
				return preload("res://battle_frontend/agent_headwear.gd").soft_surface(ring,hat,arc,h)+clearance
			if lat<.45:
				return Vector3(signf(cos(angle))*(ring.x+.008),lerpf(.104,.181,lat/.45),ring.z+.014)
			var dome := (lat-.45)/(PI/2.-.45)*PI/2.
			return Vector3(signf(cos(angle))*(ring.x+.008)*cos(dome),.181+(.085 if hat==1 else .104)*sin(dome),ring.z+.014)
		return Vector3((ring.x+.009)*cos(angle),.104+.160*sin(angle),ring.z+.014)
	if mount==3:
		return Vector3(ring.x*cos(angle),-.037+.046*sin(angle),ring.z+ring.y*sin(angle))
	return Vector3(ring.x*cos(angle)*(1.10 if hat==5 else 1.04),.108+.009*sin(angle),ring.z+ring.y*sin(angle)*1.02)

static func _tube(surface: SurfaceTool,start: Vector3,end: Vector3,radius: float,color: Color) -> void:
	var axis := start.direction_to(end)
	var normal := axis.cross(Vector3.UP)
	if normal.length_squared()<.00001: normal = axis.cross(Vector3.RIGHT)
	var u := normal.normalized()
	var v := axis.cross(u)
	for i in 8:
		var a := u*cos(TAU*i/8.)+v*sin(TAU*i/8.)
		var b := u*cos(TAU*(i+1)/8.)+v*sin(TAU*(i+1)/8.)
		for k in [[start,a],[end,a],[end,b],[start,a],[end,b],[start,b]]:
			surface.set_color(color)
			surface.set_normal(k[1])
			surface.add_vertex(k[0]+k[1]*radius)

static func _quad(surface: SurfaceTool,a: Vector3,b: Vector3,c: Vector3,d: Vector3,color: Color) -> void:
	_triangle(surface,a,b,c,color)
	_triangle(surface,b,d,c,color)

static func _triangle(surface: SurfaceTool,a: Vector3,b: Vector3,c: Vector3,color: Color) -> void:
	var normal := (c-a).cross(b-a).normalized()
	for point: Vector3 in [a,b,c]:
		surface.set_color(color)
		surface.set_normal(normal)
		surface.add_vertex(point)

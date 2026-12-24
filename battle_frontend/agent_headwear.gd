# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

# Measured at the brow on the two cranium profiles shared by the six cast heads.
# X radius, front-to-back radius and fore/aft center, in the head socket's space.
const SHORT_RING := Vector3(.102,.118,.017)
const LONG_RING := Vector3(.108,.123,.032)
const SIDES := 48
static var finished := {}
static var dyes := {}

static func material_for(dye: Color) -> ShaderMaterial:
	if not dyes.has(dye):
		var material := ShaderMaterial.new()
		material.shader = preload("res://battle_frontend/squad_headwear.gdshader")
		material.set_shader_parameter("squad",dye)
		dyes[dye] = material
	return dyes[dye]

static func mesh_for(style: int, ring: Vector3) -> ArrayMesh:
	var key := Vector2i(style,int(ring==LONG_RING))
	if finished.has(key): return finished[key]
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cloth := StandardMaterial3D.new()
	cloth.vertex_color_use_as_albedo = true
	cloth.vertex_color_is_srgb = true
	cloth.cull_mode = BaseMaterial3D.CULL_DISABLED
	cloth.roughness = .96
	tool.set_material(cloth)
	if style>=4:
		_soft_cap(tool,ring,style)
		finished[key] = tool.commit()
		return finished[key]
	var visor := style==1
	var fabric := Color(.98,.98,.98)
	var trim := Color("e3e3d700") if visor else Color("b9bfc600")
	for i in SIDES:
		var a := TAU*i/SIDES
		var b := TAU*(i+1)/SIDES
		var lift_a := 0. if visor else _rear_opening(a)
		var lift_b := 0. if visor else _rear_opening(b)
		# The welt rolls back into the hair along both rims.
		_strip(tool,_edge(ring,a,.975,lift_a-.003),_edge(ring,b,.975,lift_b-.003),
			_edge(ring,a,1.,lift_a),_edge(ring,b,1.,lift_b),fabric.darkened(.2))
		_strip(tool,_edge(ring,a,1.,lift_a),_edge(ring,b,1.,lift_b),
			_edge(ring,a,1.006,lift_a+.019),_edge(ring,b,1.006,lift_b+.019),fabric)
		_strip(tool,_edge(ring,a,1.006,lift_a+.019),_edge(ring,b,1.006,lift_b+.019),
			_edge(ring,a,1.,lift_a+.022),_edge(ring,b,1.,lift_b+.022),trim if visor else fabric)
		if visor:
			_strip(tool,_edge(ring,a,1.,.022),_edge(ring,b,1.,.022),
				_edge(ring,a,.969,.023),_edge(ring,b,.969,.023),fabric)
		else:
			var panel := fabric.lightened(.045) if (i/8)%2==0 else fabric
			if absf((a+b)*.5-PI)<.59:
				var strap := fabric.darkened(.14) if i!=26 else Color("b3a58f00")
				_strip(tool,_edge(ring,a,1.012,.001),_edge(ring,b,1.012,.001),
					_edge(ring,a,1.015,.010),_edge(ring,b,1.015,.010),strap)
			for j in 8:
				_crown_strip(tool,ring,a,b,j/8.,(j+1)/8.,panel)
			var button := Vector3(0,.278,ring.z)
			var da := Vector3(sin(a),0,-cos(a))*.007
			var db := Vector3(sin(b),0,-cos(b))*.007
			_strip(tool,button+da,button+db,button+da*.65+Vector3.UP*.003,button+db*.65+Vector3.UP*.003,panel)
			_strip(tool,button+da*.65+Vector3.UP*.003,button+db*.65+Vector3.UP*.003,
				button+Vector3.UP*.004,button+Vector3.UP*.004,panel)
			if i%8==0:
				# Topstitch each of the six gores, following the curved crown.
				for j in 7:
					var start := j/8.
					var end := (j+1)/8.
					_crown_strip(tool,ring,a-.008,a+.008,start,end,trim,1.007)
	var underside := fabric.darkened(.28)
	for i in 32:
		var a := lerpf(-1.19,1.19,i/32.)
		var b := lerpf(-1.19,1.19,(i+1)/32.)
		for j in 4:
			var t := j/4.
			var u := (j+1)/4.
			_strip(tool,_bill(ring,b,t),_bill(ring,a,t),_bill(ring,b,u),_bill(ring,a,u),fabric)
			_strip(tool,_bill(ring,b,u,-.004),_bill(ring,a,u,-.004),
				_bill(ring,b,t,-.004),_bill(ring,a,t,-.004),underside)
		_strip(tool,_bill(ring,b,1.),_bill(ring,a,1.),_bill(ring,b,1.,-.004),_bill(ring,a,1.,-.004),trim)
	var mesh := tool.commit()
	finished[key] = mesh
	return mesh

static func soft_surface(ring: Vector3,style: int,angle: float,t: float) -> Vector3:
	var lat := t*PI/2.
	var back := (1.-cos(angle))*.5
	var y0 := .157+.017*cos(angle)
	var radius := cos(lat)
	var top := .282
	var drift := Vector3.ZERO
	if style==4:
		# The gathered crown balloons out over the small, close brow band.
		var folds := 1.+.018*cos(8.*angle+.3)*sin(PI*t)
		radius *= (1.04+.24*sin(PI*minf(1.,t*1.65)))*folds
		y0 += .008-.023*back
		top = .286
		drift = Vector3(-.006,0,.015)*t
	elif style==5:
		radius *= 1.035+.04*sin(PI*t)
		top = .289
	else:
		y0 -= .012+.021*back
		# Loose knit doubles back into two soft folds above the nape.
		var crease := smoothstep(.15,.94,back)*sin(PI*t)*sin(PI*t*3.5+sin(angle))
		radius *= 1.055+.12*sin(PI*t)+.085*crease
		top = .301
		drift = Vector3(.008,0,.047)*smoothstep(.12,1.,t)
	return Vector3(ring.x*sin(angle)*radius,lerpf(y0,top,sin(lat)),ring.z-ring.y*cos(angle)*radius)+drift

static func _soft_cap(tool: SurfaceTool,ring: Vector3,style: int) -> void:
	var cloth := Color(.97,.97,.97)
	for i in SIDES:
		var a := TAU*i/SIDES
		var b := TAU*(i+1)/SIDES
		for j in 12:
			for corner: Vector2i in [Vector2i(0,0),Vector2i(1,0),Vector2i(0,1),Vector2i(1,0),Vector2i(1,1),Vector2i(0,1)]:
				var arc := a if corner.x==0 else b
				var t := (j+corner.y)/12.
				var p := soft_surface(ring,style,arc,t)
				var tangent := soft_surface(ring,style,arc+.01,minf(t,.99))-soft_surface(ring,style,arc-.01,minf(t,.99))
				var rise := soft_surface(ring,style,arc,minf(t+.01,1.))-soft_surface(ring,style,arc,maxf(t-.01,0.))
				tool.set_color(cloth)
				tool.set_normal(rise.cross(tangent).normalized())
				tool.add_vertex(p)
		var lo_a := soft_surface(ring,style,a,0)
		var lo_b := soft_surface(ring,style,b,0)
		var up_a := soft_surface(ring,style,a,.096 if style==6 else .031)
		var up_b := soft_surface(ring,style,b,.096 if style==6 else .031)
		var na := Vector3(sin(a),0,-cos(a))*.002
		var nb := Vector3(sin(b),0,-cos(b))*.002
		var cuff := cloth.darkened(.095 if style==6 and i%2==0 else .075)
		_strip(tool,lo_a+na,lo_b+nb,up_a+na,up_b+nb,cuff)
		_strip(tool,lo_a-na,lo_b-nb,lo_a+na,lo_b+nb,cloth.darkened(.20))
		_strip(tool,up_a+na,up_b+nb,up_a,up_b,cloth.darkened(.11))
	if style==6:
		# A small woven patch on the turned cuff reads between the knit and a bare scalp.
		var center := soft_surface(ring,style,.67,.17)
		var n := Vector3(sin(.67),.12,-cos(.67)).normalized()
		var u := Vector3(cos(.67),0,sin(.67))
		for i in 24:
			var a := TAU*i/24.
			var b := TAU*(i+1)/24.
			var p := u*cos(a)+Vector3.UP*sin(a)
			var q := u*cos(b)+Vector3.UP*sin(b)
			var outer := center+n*.004
			_strip(tool,outer+p*.015,outer+q*.015,outer+p*.011,outer+q*.011,Color("89664400"))
			_strip(tool,outer+p*.011,outer+q*.011,outer,outer,Color("cfad7d00"))
		return
	var brim := cloth.darkened(.035)
	for i in 32:
		var a := lerpf(-1.16,1.16,i/32.)
		var b := lerpf(-1.16,1.16,(i+1)/32.)
		var p := soft_surface(ring,style,a,0)
		var q := soft_surface(ring,style,b,0)
		var tip_a := maxf(0.,1.-pow(a/1.16,2.0))
		var tip_b := maxf(0.,1.-pow(b/1.16,2.0))
		var next_p := p+Vector3(.017*sin(a),-.014-.022*sin(a)*sin(a),-.050 if style==4 else -.053)*tip_a
		var next_q := q+Vector3(.017*sin(b),-.014-.022*sin(b)*sin(b),-.050 if style==4 else -.053)*tip_b
		var thickness := Vector3.UP*.003
		_strip(tool,p,q,next_p,next_q,brim)
		_strip(tool,q-thickness,p-thickness,next_q-thickness,next_p-thickness,brim.darkened(.24))
		_strip(tool,next_p,next_q,next_p-thickness,next_q-thickness,brim.darkened(.18))
	if style==5:
		for side: float in [-1.,1.]: _earflap(tool,ring,side,cloth)

static func _earflap_point(ring: Vector3,side: float,t: float,h: float) -> Vector3:
	var at := side*(PI*.53+t*.51)
	var upper := soft_surface(ring,5,at,.016)
	var down := .066+.041*sqrt(maxf(0.,1.-t*t))
	# Bow over the ear, returning to the original sewn edge at both ends.
	var clearance := .007 if ring==SHORT_RING else .002
	var bow := clearance*(1.-.35*t*t)*sin(PI*h)
	return upper+Vector3(side*(.004*h+bow),-down*h,-.007*t*h)

static func _earflap(tool: SurfaceTool,ring: Vector3,side: float,pigment: Color) -> void:
	var thickness := Vector3(side*.003,0,0)
	for i in 16:
		var a := (i-8)/8.
		var b := (i+1-8)/8.
		for row in 4:
			var lo := row*.25
			var hi := (row+1)*.25
			var corners := [Vector2(a,lo),Vector2(b,lo),Vector2(a,hi),Vector2(b,lo),Vector2(b,hi),Vector2(a,hi)]
			if side>0.: corners.reverse()
			for uv: Vector2 in corners:
				var along := _earflap_point(ring,side,minf(uv.x+.001,1.),uv.y)-_earflap_point(ring,side,maxf(uv.x-.001,-1.),uv.y)
				var down := _earflap_point(ring,side,uv.x,uv.y+.001)-_earflap_point(ring,side,uv.x,uv.y-.001)
				tool.set_color(pigment)
				tool.set_normal(along.cross(down).normalized()*side)
				tool.add_vertex(_earflap_point(ring,side,uv.x,uv.y))
			var p := _earflap_point(ring,side,a,lo)
			var q := _earflap_point(ring,side,b,lo)
			var r := _earflap_point(ring,side,a,hi)
			var s := _earflap_point(ring,side,b,hi)
			_strip(tool,q-thickness,p-thickness,s-thickness,r-thickness,pigment.darkened(.18))
			if i==0: _strip(tool,p,r,p-thickness,r-thickness,pigment.darkened(.14))
			if i==15: _strip(tool,s,q,s-thickness,q-thickness,pigment.darkened(.14))
			if row==3:
				_strip(tool,r,s,r-thickness,s-thickness,pigment.darkened(.16))
		if i==7:
			var lace := _earflap_point(ring,side,b,1.)-Vector3.UP*.001
			_strip(tool,lace-Vector3.BACK*.006,lace+Vector3.BACK*.006,lace+Vector3(0,-.006,-.003),lace+Vector3(0,-.006,.003),pigment.darkened(.26))
			_strip(tool,lace+Vector3(0,-.006,-.003),lace+Vector3(0,-.006,.003),lace+Vector3(0,-.019,-.005),lace+Vector3(0,-.019,-.001),pigment.darkened(.18))

static func _edge(ring: Vector3,a: float,scale_factor: float,rise: float) -> Vector3:
	return Vector3(sin(a)*ring.x*scale_factor,.153+.013*cos(a)+rise,ring.z-cos(a)*ring.y*scale_factor)

static func _crown(ring: Vector3,a: float,t: float,scale_factor := 1.0) -> Vector3:
	var cap := _edge(ring,a,cos(t*PI/2.)*scale_factor,.022)
	var height := sin(t*PI/2.)
	cap.y += (.103-.013*cos(a))*height+(scale_factor-1.)*.03+_rear_opening(a)*(1.-height)
	return cap

static func _rear_opening(a: float) -> float:
	return .031*sqrt(maxf(0.,1.-pow((a-PI)/.524,2.)))

static func _crown_strip(tool: SurfaceTool,ring: Vector3,a: float,b: float,start: float,end: float,tone: Color,scale_factor := 1.0) -> void:
	for corner: Vector2 in [Vector2(a,start),Vector2(b,start),Vector2(a,end),Vector2(b,start),Vector2(b,end),Vector2(a,end)]:
		var angle := corner.x
		var latitude := corner.y*PI/2.
		# Continuous cloth normals across the wedge and ring boundaries. The
		# colored stitching supplies the only lines between the six sewn panels.
		var normal := Vector3(sin(angle)*cos(latitude)/ring.x,
			sin(latitude)/(.103-.013*cos(angle)),-cos(angle)*cos(latitude)/ring.y).normalized()
		tool.set_color(tone)
		tool.set_normal(normal)
		tool.add_vertex(_crown(ring,angle,corner.y,scale_factor))

static func _bill(ring: Vector3,a: float,t: float,drop := 0.) -> Vector3:
	var tip := maxf(0.,1.-pow(absf(a/1.19),2.0))
	var p := _edge(ring,a,.99,0)
	p.x += .031*sin(a)*tip*t
	p.z -= .075*tip*t
	p.y += (.003-.013*t*tip-.012*pow(absf(sin(a)),1.7))*t+drop
	return p

static func _strip(tool: SurfaceTool,a: Vector3,b: Vector3,c: Vector3,d: Vector3,tone: Color) -> void:
	# Godot's front faces wind clockwise.
	var normal := (c-a).cross(b-a).normalized()
	if normal.is_zero_approx(): normal = (d-b).cross(a-b).normalized()
	for p: Vector3 in [a,b,c,b,d,c]:
		tool.set_color(tone)
		tool.set_normal(normal)
		tool.add_vertex(p)

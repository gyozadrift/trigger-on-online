# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted
## Online field props. One indexed, vertex-painted surface per cached form.
## The anchors are the existing rig's presentation sockets for effects.
const PORT := {
	"Egret":Vector3(0,.0925,-.925), "Lightning":Vector3(0,.0925,-.685), "Ibis":Vector3(0,.091,-1.003),
	"Handgun":Vector3(0,.09,-.222), "Assault Rifle":Vector3(0,.09,-.488), "Shotgun":Vector3(.038,.09,-.467),
	"Gatling Cannon":Vector3(0,.155,-.614), "Grenade Gun":Vector3(0,.09,-.423)
}
const INK := Color("1c242c")
const GRAPHITE := Color("303b44")
const SLATE := Color("475760")
const RIM := Color("72818a")
const GLASS := Color("284e5b")
const LIGHT := Color("90ebde")
const PEARL := Color("c6d5d9")
static var meshes := {}
var surface := SurfaceTool.new()

static func mesh_for(form: String) -> ArrayMesh:
	if not meshes.has(form):
		var model = new()
		meshes[form] = model._build(form)
	return meshes[form]

func _build(form: String) -> ArrayMesh:
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	match form:
		"Egret": _egret()
		"Lightning": _lightning()
		"Ibis": _ibis()
		"Handgun": _handgun()
		"Assault Rifle": _assault()
		"Shotgun": _shotgun()
		"Gatling Cannon": _gatling()
		"Grenade Gun": _grenade()
	surface.index()
	var finish := StandardMaterial3D.new()
	finish.vertex_color_use_as_albedo = true
	finish.vertex_color_is_srgb = true
	finish.roughness = .72
	finish.metallic = .09
	finish.cull_mode = BaseMaterial3D.CULL_DISABLED
	surface.set_material(finish)
	var mesh := surface.commit()
	mesh.resource_name = form
	mesh.set_meta("emitter",PORT[form])
	if form not in ["Egret","Lightning","Ibis"]: mesh.set_meta("gun_form",form)
	return mesh

# Draw in an integer profile grid, with forward along local -Z.
func _face(a: Vector3, b: Vector3, c: Vector3, tint: Color) -> void:
	var normal := (b-a).cross(c-a).normalized()
	surface.set_color(tint)
	surface.set_normal(normal)
	surface.add_vertex(a*.001)
	surface.add_vertex(c*.001)
	surface.add_vertex(b*.001)

func _quad(a: Vector3,b: Vector3,c: Vector3,d: Vector3,tint: Color) -> void:
	_face(a,b,c,tint)
	_face(a,c,d,tint)

func _plate(points: Array, half: float, tint: Color, offset := 0.0) -> void:
	var path := PackedVector2Array()
	for i in range(0,points.size(),2): path.append(Vector2(points[i],points[i+1]))
	if Geometry2D.is_polygon_clockwise(path): path.reverse()
	var indices := Geometry2D.triangulate_polygon(path)
	var front := PackedVector3Array()
	var back := PackedVector3Array()
	for p in path:
		front.append(Vector3(offset+half,p.y,-p.x))
		back.append(Vector3(offset-half,p.y,-p.x))
	for i in range(0,indices.size(),3):
		var a := indices[i]
		var b := indices[i+1]
		var c := indices[i+2]
		_face(front[a],front[b],front[c],tint)
		_face(back[a],back[c],back[b],tint)
	for i in path.size():
		var j := (i+1)%path.size()
		_quad(front[i],back[i],back[j],front[j],tint.darkened(.10))

func _band(start: float,end: float,lo: float,hi: float,half: float,tint: Color) -> void:
	_plate([start,lo,end,lo,end,hi,start,hi],half,tint)

# Cross sections give the long painted shells their bevels in oblique views.
func _shell(sections: Array, tint: Color, bevel := .22) -> void:
	var prior := PackedVector3Array()
	for s: Array in sections:
		var z := -float(s[0])
		var lo := float(s[1])
		var hi := float(s[2])
		var w := float(s[3])
		var k := w*(1.0-bevel)
		var h := minf((hi-lo)*.36,w*bevel)
		var ring := PackedVector3Array([Vector3(k,lo,z),Vector3(w,lo+h,z),Vector3(w,hi-h,z),Vector3(k,hi,z),
			Vector3(-k,hi,z),Vector3(-w,hi-h,z),Vector3(-w,lo+h,z),Vector3(-k,lo,z)])
		if prior.is_empty():
			for i in range(1,7): _face(ring[0],ring[i],ring[i+1],tint)
		else:
			for i in 8:
				var j := (i+1)%8
				var shade := tint.lightened(.085) if i in [2,4] else (tint.darkened(.17) if i in [0,6,7] else tint)
				_quad(prior[i],ring[i],ring[j],prior[j],shade)
		prior = ring
	for i in range(1,7): _face(prior[0],prior[i+1],prior[i],tint)

func _round(start: float,end: float,y: float,ra: float,rb: float,tint: Color,x := 0.0) -> void:
	var a := Vector3(x,y,-start)
	var b := Vector3(x,y,-end)
	for i in 12:
		var u := Vector3(cos(i*TAU/12),sin(i*TAU/12),0)
		var v := Vector3(cos((i+1)*TAU/12),sin((i+1)*TAU/12),0)
		_quad(a+u*ra,b+u*rb,b+v*rb,a+v*ra,tint)
		_face(a,a+u*ra,a+v*ra,tint)
		_face(b,b+v*rb,b+u*rb,tint)

func _optic(start: float,y: float,scale: float) -> void:
	for offset in [52,126]:
		var z: float = start+offset*scale
		_band(z-7,z+7,y-48*scale,y,9*scale,INK)
		_round(z-7,z+7,y,18*scale,18*scale,INK)
	_round(start,start+181*scale,y,13*scale,13*scale,GRAPHITE)
	_round(start-8*scale,start+28*scale,y,19*scale,17*scale,INK)
	_round(start+149*scale,start+180*scale,y,14*scale,24*scale,SLATE)
	_round(start+180*scale,start+210*scale,y,24*scale,24*scale,GRAPHITE)
	_round(start+210*scale,start+212*scale,y,21*scale,21*scale,INK)
	_round(start+212*scale,start+213*scale,y,17*scale,17*scale,GLASS)
	_band(start+82*scale,start+105*scale,y+10*scale,y+24*scale,11*scale,GRAPHITE)

func _loop(y: float) -> void:
	_plate([12,y-42,51,y-42,65,y-32,71,y,64,y,58,y-28,49,y-36,12,y-36],9,INK)

func _egret() -> void:
	var lacquer := Color("384440")
	_shell([[-271,-27,102,22],[-255,-24,110,31],[-151,18,96,29],[-81,44,92,23],
		[-43,34,107,21],[-6,33,112,24],[140,39,113,28],[464,47,92,24],[503,57,90,20],[511,71,88,15]],lacquer,.45)
	_shell([[-277,-24,98,20],[-268,-30,105,25],[-261,-27,106,26]],INK)
	_plate([-102,42,-44,61,20,63,14,26,-24,17,-54,18],20,lacquer)
	_loop(39)
	_round(97,925,92.5,16,12,SLATE)
	_round(5,244,95,21,19,GRAPHITE)
	_band(-15,215,111,120,17,INK)
	_band(11,191,116,122,19,RIM)
	_optic(-12,150,1.0)
	_plate([871,100,915,102,915,123,899,127,889,123],6,GRAPHITE)
	_round(897,915,128,11,11,INK)
	_round(915,916,128,7,7,GLASS)
	_round(920,925,92.5,12.6,12.6,INK)

func _lightning() -> void:
	var white := Color("d0dce1")
	_shell([[-274,37,137,19],[-257,35,139,23],[-111,71,136,22],[-43,76,134,19],
		[-7,72,159,28],[137,53,134,30],[186,62,132,26]],white)
	_plate([-17,77,9,77,-14,24,-34,24],18,INK)
	_plate([1,50,26,50,52,78,41,78,22,56,1,56],10,GRAPHITE)
	_plate([43,79,72,20,270,38,285,63,200,102],24,white)
	_round(106,514,92.5,20,15,GRAPHITE)
	_round(193,318,92.5,20,20,INK)
	for i in [160,282,298,358,493]: _round(i,i+6,92.5,20,20,SLATE)
	_shell([[131,101,134,28],[233,107,128,29],[629,100,115,15],[677,101,111,8],[685,105,109,4]],white)
	_shell([[186,32,79,28],[250,43,77,26],[629,70,85,15],[677,74,84,8],[685,77,80,4]],white)
	_plate([83,78,160,78,160,103,83,103],30.5,SLATE)
	_band(87,156,81,100,31.3,PEARL)
	# The small off-axis panel should remain readable from the shoulder view.
	_plate([117,92,135,92,135,107,117,107],20,GRAPHITE,-46)
	var center := Vector3(-76,111,-123)
	var across := Vector3(38,0,-12)
	var up := Vector3(0,26,0)
	for tone in [INK,GLASS,Color("86bfc6")]:
		_quad(center-across-up,center+across-up,center+across+up,center-across+up,tone)
		center += Vector3(.25,0,.8)
		across *= .85
		up *= .83

func _ibis() -> void:
	var carbon := Color("414744")
	_shell([[-319,48,126,39],[-302,45,128,40],[259,45,128,46],[291,51,123,39]],carbon,.62)
	_band(-325,-289,-44,124,39,INK)
	_band(-201,-182,-41,67,31,GRAPHITE)
	_band(-290,-192,-29,-6,20,SLATE)
	_band(-144,185,126,133,21,INK)
	for i in 22: _band(-142+i*14,-135+i*14,132,137,22,GRAPHITE)
	_optic(-188,181,1.18)
	_plate([-28,-34,-16,52,14,52,4,-30],22,GRAPHITE)
	_loop(45)
	_plate([61,47,158,47,117,-53,56,-37],33,INK)
	_plate([79,4,129,4,106,-55,69,-46],35,SLATE)
	_round(283,985,91,21,17,carbon)
	_round(853,901,91,23,24,INK)
	_round(901,963,91,31,31,GRAPHITE)
	_round(963,973,91,35,35,INK)
	_round(973,1003,91,30,30,carbon)
	for side: float in [-1,1]:
		var a := Vector3(28*side,50,-260)
		var b := Vector3(117*side,-126,-320)
		var x := Vector3(6,0,0)
		var z := Vector3(0,0,7)
		for d in [[x,z],[z,-x],[-x,-z],[-z,x]]:
			_quad(a+d[0]+d[1],b+d[0]+d[1],b+d[0]-d[1],a+d[0]-d[1],SLATE)
		_plate([302,-128,341,-128,331,-118,312,-118],13,INK,b.x)
		_plate([267,35,276,35,286,-2,277,-2],9,GRAPHITE,side*47)

func _glove() -> void:
	_plate([-54,-77,-23,57,20,52,9,-85,-37,-90],23,INK)
	_plate([-46,-66,-22,12,-2,9,-14,-71],24,GRAPHITE)
	for i in 4:
		var y := -59+i*14
		var x := -41+i*4
		_plate([x,y,x+26,y+3,x+27,y+7,x+2,y+4],24.5,SLATE)
	_loop(24)

func _tail(length: float,paint: Color) -> void:
	_shell([[-length,-14,134,32],[11-length,0,135,33],[59-length,42,130,28],[-39,59,109,25]],paint,.38)
	_band(-length-6,-length,-14,134,31,INK)
	_plate([12-length,121,64-length,118,85-length,103,29-length,103],32,GRAPHITE)

func _badge(at: float,y: float,w: float) -> void:
	_plate([at,y,at+43,y,at+51,y+12,at+8,y+12],w,INK)
	_plate([at+6,y+3,at+37,y+3,at+42,y+9,at+11,y+9],w+1,LIGHT)

func _handgun() -> void:
	_glove()
	_shell([[-69,51,103,18],[-52,43,116,28],[89,39,117,27],[199,57,117,24],[214,64,106,20]],PEARL,.43)
	_plate([-46,24,-58,58,155,56,128,32,72,24],25,GRAPHITE)
	_band(-48,188,81,90,28.3,SLATE)
	_badge(-36,79,29)
	for i in 4: _band(134+i*12,140+i*12,69,80,27,GRAPHITE)
	_round(211,221,90,18,17,INK)
	_round(220,222,90,8,8,GLASS)

func _assault() -> void:
	_glove()
	_tail(245,SLATE)
	_shell([[-71,41,117,29],[-48,27,137,39],[111,24,137,38],[171,46,130,35],[359,54,124,32]],Color("51615f"),.36)
	_plate([106,37,178,40,188,-34,212,-100,159,-116,127,-53],28,INK)
	_plate([119,18,164,21,176,-42,191,-90,166,-95,142,-48],29,SLATE)
	_band(-53,302,133,140,17,INK)
	_band(-6,99,135,148,13,GRAPHITE)
	_badge(-34,78,41)
	_plate([172,70,202,117,357,116,349,72],36,GRAPHITE)
	for i in 6:
		var x := 198+i*23
		_plate([x,82,x+10,82,x+19,107,x+9,107],37,INK)
	_round(347,460,90,20,18,SLATE)
	_round(432,449,90,24,24,RIM)
	_round(452,488,90,23,23,INK)

func _shotgun() -> void:
	_glove()
	_tail(212,Color("874d40"))
	_shell([[-66,32,122,29],[-24,24,138,48],[139,27,134,55],[201,38,128,53]],GRAPHITE)
	_plate([-7,119,127,119,182,99,154,61,10,73],53,Color("8c5345"))
	_badge(9,83,54)
	for side: float in [-1,1]:
		_round(163,453,90,30,25,SLATE,side*38)
		_round(431,467,90,30,30,INK,side*38)
	_shell([[183,29,70,49],[208,11,78,59],[353,14,76,54],[370,37,73,48]],INK)
	for i in 7: _band(220+i*18,229+i*18,23,65,60,GRAPHITE)

func _gatling() -> void:
	_glove()
	_tail(212,GRAPHITE)
	_shell([[-134,44,155,58],[-110,24,182,85],[9,24,179,87],[91,22,176,72]],SLATE,.45)
	_round(86,187,90,108,111,GRAPHITE)
	_round(132,166,90,117,117,RIM)
	for i in 6:
		var y := 90+65*cos(i*TAU/6)
		var x := 65*sin(i*TAU/6)
		_round(187,592,y,23,23,SLATE,x)
		_round(560,613,y,26,26,GRAPHITE,x)
		_round(609,614,y,16,16,INK,x)
	for z in [212,473,530]:
		_round(z,z+28,90,100,100,INK)
		_round(z+4,z+11,90,101,101,RIM)
	_badge(-72,88,89)

func _grenade() -> void:
	_glove()
	_tail(201,Color("505846"))
	_shell([[-93,39,123,34],[-56,24,147,48],[108,24,145,52],[265,49,136,59]],SLATE)
	_round(82,232,44,111,111,INK)
	for i in 6:
		var a := (i+.5)*TAU/6
		_round(99,217,44+83*cos(a),32,32,Color("65705b"),83*sin(a))
	_round(222,242,44,113,113,GRAPHITE)
	_round(237,405,90,69,59,Color("535e4d"))
	_round(352,371,90,69,69,SLATE)
	_round(395,423,90,67,67,INK)
	_band(-63,191,144,164,25,GRAPHITE)
	_badge(-37,79,51)

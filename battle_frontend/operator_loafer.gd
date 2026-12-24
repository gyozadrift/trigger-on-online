# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

# t runs from the back of the heel counter to the toe. Cross-sections share
# the same last so the upper, saddle, apron and outsole meet in every view.
const STATIONS := 48
const FLOOR := -.092
const LEATHER := Color("28272b")
const SADDLE := Color("312e30")
const PIPING := Color("3c393b")
const RUBBER := Color("23212a")
const WELT := Color("353039")
const LINING := Color("211f26")
var tool := SurfaceTool.new()
var pump: bool
var inner_side: float

func fit(trainer: MeshInstance3D, feminine: bool) -> void:
	pump = feminine
	inner_side = 1. if trainer.name=="TrainerL" else -1.
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in STATIONS:
		var a := float(i)/STATIONS
		var b := float(i+1)/STATIONS
		_sole_slice(a,b)
		for side: float in [-1.,1.]:
			_upper_slice(a,b,side)
	if pump:
		_pump_heel()
	else:
		_saddle()
		_apron()
	tool.generate_normals()
	tool.index()
	var shoe := MeshInstance3D.new()
	shoe.name = "OperatorPump" if pump else "OperatorLoafer"
	shoe.mesh = tool.commit()
	if pump:
		var patent := ShaderMaterial.new()
		patent.shader = preload("res://battle_frontend/operator_patent_leather.gdshader")
		patent.set_shader_parameter("roughness",.21)
		shoe.material_override = patent
	else:
		var polish := StandardMaterial3D.new()
		polish.vertex_color_use_as_albedo = true
		polish.vertex_color_is_srgb = true
		polish.roughness = .34
		polish.cull_mode = BaseMaterial3D.CULL_DISABLED
		shoe.material_override = polish
	trainer.layers = 0
	trainer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	trainer.add_child(shoe)

func _z(t: float) -> float:
	return lerpf(.057 if pump else .063,-.201 if pump else -.216,t)

func _width(t: float) -> float:
	var heel := .034 if pump else .040
	var ball := .043 if pump else .048
	var w := lerpf(heel,heel*(.78 if pump else .87),smoothstep(.15,.34,t))
	w = lerpf(w,ball,smoothstep(.34,.65,t))
	if pump and t>.58:
		# Gradual taper to the point with a rounded end, including the outsole.
		var tip := (t-.58)/.42
		return w*(1.-pow(tip,1.38))
	w *= 1.-.29*smoothstep(.68,.98,t)
	var end := minf(t/.145,(1.-t)/.125)
	return w*sqrt(maxf(0.,1.-pow(1.-minf(end,1.),2.)))

func _spring(t: float) -> float:
	if pump: return .013*smoothstep(.70,1.,t)
	return .005*smoothstep(.80,1.,t)

func _sole_top(t: float) -> float:
	if pump:
		var seat := .090+.007*(1.-smoothstep(0.,.12,t))
		return FLOOR+lerpf(seat,.004,smoothstep(.07,.62,t))+_spring(t)
	return FLOOR+lerpf(.029,.009,smoothstep(.31,.59,t))+_spring(t)

func _lower(t: float, x: float, y: float) -> Vector3:
	var medial := inner_side*.006*smoothstep(.50,.93,t) if pump else 0.
	return Vector3(x*_width(t)+medial,y,_z(t))

func _sole_slice(a: float,b: float) -> void:
	var ha := _sole_top(a)
	var hb := _sole_top(b)
	var sole_thickness := .004 if pump else .009
	var bottom_a := ha-sole_thickness
	var bottom_b := hb-sole_thickness
	var left_a := _lower(a,-1.035,bottom_a)
	var right_a := _lower(a,1.035,bottom_a)
	var left_b := _lower(b,-1.035,bottom_b)
	var right_b := _lower(b,1.035,bottom_b)
	_quad(left_a,right_a,right_b,left_b,RUBBER,Vector3.DOWN)
	# Keep separate heel and forefoot contact patches. The inside edge of
	# the heel is a block face, leaving daylight under the waist of the shoe.
	var heel_end := 12./STATIONS
	if not pump and a<heel_end:
		var heel_la := _lower(a,-1.014,FLOOR)
		var heel_ra := _lower(a,1.014,FLOOR)
		var heel_lb := _lower(b,-1.014,FLOOR)
		var heel_rb := _lower(b,1.014,FLOOR)
		_quad(heel_la,heel_ra,heel_rb,heel_lb,RUBBER,Vector3.DOWN)
		_quad(heel_la,heel_lb,left_b,left_a,RUBBER,Vector3.LEFT)
		_quad(heel_ra,right_a,right_b,heel_rb,RUBBER,Vector3.RIGHT)
		if is_equal_approx(b,heel_end): _quad(heel_lb,heel_rb,right_b,left_b,RUBBER,Vector3.FORWARD)
	for side: float in [-1.,1.]:
		var d := Vector3.RIGHT*side
		var base_a := _lower(a,side*1.035,bottom_a)
		var base_b := _lower(b,side*1.035,bottom_b)
		var welt_a := _lower(a,side*1.04,ha-.0022)
		var welt_b := _lower(b,side*1.04,hb-.0022)
		_quad(base_a,base_b,welt_b,welt_a,RUBBER,d)
		_quad(welt_a,welt_b,_lower(b,side,hb),_lower(a,side,ha),WELT,d+Vector3.UP)

func _opening(t: float) -> float:
	# A lower U-shaped throat leaves more of the top of the tights visible.
	var rear := .045 if pump else .062
	var front := .685 if pump else .32
	if t<=rear or t>=front: return 0.
	var unit := (t-rear)/(front-rear)*2.-1.
	return (.95 if pump else .83)*sqrt(maxf(0.,1.-unit*unit))

func pump_stocking_edge(angle: float) -> Vector3:
	var t := lerpf(.045,.685,(1.+cos(angle))*.5)
	return _upper(t,signf(sin(angle))*_opening(t))

func _upper(t: float,x: float) -> Vector3:
	var crown := lerpf(.073,.053,smoothstep(.32,.65,t))
	crown = lerpf(crown,.033,smoothstep(.65,.93,t))
	var rim := lerpf(.044,.018,smoothstep(.26,.83,t))
	if pump:
		# A continuous topline runs from the counter around the opening.
		# Construct that edge directly, then roll both quarters down from it.
		var quarter := clampf((t-.052)/.633,0.,1.)*smoothstep(.052,.118,t)
		var height := .042+.105*pow(1.-quarter,1.32)-.020*(1.-smoothstep(0.,.072,t))
		if t>.685: height = lerpf(.042,.024,(t-.685)/.315)
		var opening := _opening(t)
		var across := clampf((absf(x)-opening)/(1.-opening),0.,1.)
		var roll := .009+.008*smoothstep(.40,.64,t)
		roll *= smoothstep(0.,.09,t)*(1.-smoothstep(.82,1.,t))
		var p := _lower(t,x*.985,FLOOR+height-roll*pow(across,2.0))
		p.z -= .014*(1.-smoothstep(0.,.24,t))
		return p
	var arch := pow(maxf(0.,1.-pow(absf(x),2.0 if pump else 2.85)),.62)
	# All vertices of an end station meet at the crown of the counter or
	# toe. Retaining a full cross-arch at zero width makes a vertical spike.
	var cap := smoothstep(0.,.05,t)*(1.-smoothstep(.87,1.,t))
	var y := FLOOR+lerpf(rim,crown,arch*cap)+_spring(t)
	var p := _lower(t,x*.985,y)
	return p

func _upper_slice(a: float,b: float,side: float) -> void:
	var outer_a := _upper(a,side)
	var outer_b := _upper(b,side)
	var direction := Vector3.RIGHT*side
	var bottom_a := _lower(a,side,_sole_top(a))
	var bottom_b := _lower(b,side,_sole_top(b))
	var middle_a := bottom_a.lerp(outer_a,.56)
	var middle_b := bottom_b.lerp(outer_b,.56)
	var bow := .045 if pump else .025
	middle_a.x *= 1.+bow
	middle_b.x *= 1.+bow
	if pump:
		middle_a.z += .0035*(1.-smoothstep(0.,.13,a))
		middle_b.z += .0035*(1.-smoothstep(0.,.13,b))
	_quad(bottom_a,bottom_b,middle_b,middle_a,LEATHER,direction)
	_quad(middle_a,middle_b,outer_b,outer_a,LEATHER,direction)
	var edge_a := _opening(a)
	var edge_b := _opening(b)
	for i in 8:
		var u := i/8.
		var v := (i+1)/8.
		_quad(_upper(a,side*lerpf(edge_a,1.,u)),_upper(b,side*lerpf(edge_b,1.,u)),
			_upper(b,side*lerpf(edge_b,1.,v)),_upper(a,side*lerpf(edge_a,1.,v)),LEATHER,Vector3.UP)
	if edge_a>0. or edge_b>0.:
		var p := _upper(a,side*edge_a)
		var q := _upper(b,side*edge_b)
		var below := Vector3.DOWN*.014
		_quad(p,p+below,q+below,q,LINING,-direction)
		_quad(p+below,q+below,Vector3(0,q.y-.016,q.z),Vector3(0,p.y-.016,p.z),LINING,Vector3.UP)
		var binding := Vector3.UP*.0016
		_quad(p+binding,q+binding,_upper(b,side*minf(1.,edge_b+.040))+binding*.18,
			_upper(a,side*minf(1.,edge_a+.040))+binding*.18,SADDLE,Vector3.UP)

func _saddle() -> void:
	# Two lips in a single piece of leather form the opening for the penny.
	for i in 20:
		var x := -.98+i*.098
		var xx := x+.098
		var sections: Array[Vector3] = []
		for u: float in [x,xx]:
			var center := .507-.038*u*u
			var half_depth := .057
			var slit := .005*(1.-smoothstep(.36,.54,absf(u)))
			for t: float in [center-half_depth,center-slit,center+slit,center+half_depth]:
				var lift := .0011*(1.-smoothstep(.65,.98,absf(u)))
				sections.append(_upper(t,u)+Vector3.UP*(.00035+lift))
		_quad(sections[0],sections[4],sections[5],sections[1],SADDLE,Vector3.UP)
		_quad(sections[2],sections[6],sections[7],sections[3],SADDLE,Vector3.UP)
		for end: int in [0,3]:
			var p := sections[end]
			var q := sections[end+4]
			var d := Vector3.DOWN*.0032
			_quad(p,q,q+d,p+d,LINING,Vector3.BACK if end==0 else Vector3.FORWARD)

func _apron() -> void:
	# A single horseshoe-shaped raised seam frames the smooth toe panel.
	var uv: Array[Vector2] = []
	for i in 13:
		uv.append(Vector2(lerpf(.47,.78,i/12.),-.72))
	for i in range(1,25):
		var theta := PI*i/24.
		uv.append(Vector2(.78+.111*sin(theta),-.72*cos(theta)))
	for i in range(1,13):
		uv.append(Vector2(lerpf(.78,.47,i/12.),.72))
	for i in range(uv.size()-1):
		var p := _upper(uv[i].x,uv[i].y)+Vector3.UP*.0008
		var q := _upper(uv[i+1].x,uv[i+1].y)+Vector3.UP*.0008
		var across := (q-p).cross(Vector3.UP).normalized()*.00155
		var ridge := Vector3.UP*.0015
		_quad(p-across,q-across,q+ridge,p+ridge,PIPING,Vector3.UP)
		_quad(p+ridge,q+ridge,q+across,p+across,PIPING,Vector3.UP)

func _pump_heel() -> void:
	# The triangular cross-section flares into the heel seat; the small tip
	# sits under the ankle. The forward end of the arch remains unsupported.
	var heights := [0.,.004,.054,.068,.077,.084,.088]
	var widths := [.0054,.0054,.0047,.0057,.008,.014,.020]
	var lengths := [.0059,.0059,.0048,.006,.011,.016,.020]
	var centers := [.085,.085,.094,.100,.105,.107,.108]
	var previous := PackedVector3Array()
	for i in heights.size():
		var ring := PackedVector3Array()
		var y := FLOOR+float(heights[i])
		var z := _z(centers[i])
		var w: float = widths[i]
		var d: float = lengths[i]
		for corner: Vector2 in [Vector2(-.81,.81),Vector2(.81,.81),Vector2(1.,.60),Vector2(.16,-1.),Vector2(-.16,-1.),Vector2(-1.,.60)]:
			var p := Vector3(w*corner.x,y,z+d*corner.y)
			if i==heights.size()-1:
				p.y = _sole_top(inverse_lerp(_z(0.),_z(1.),p.z))-.002
			ring.append(p)
		for j in ring.size():
			var next := (j+1)%ring.size()
			if i==0:
				_triangle(Vector3(0.,y,z),ring[j],ring[next],RUBBER,Vector3.DOWN)
			else:
				var out := (ring[j]+ring[next])*.5-Vector3(0.,y,z)
				_quad(previous[j],previous[next],ring[next],ring[j],RUBBER if i==1 else LEATHER,out)
		previous = ring

func _quad(a: Vector3,b: Vector3,c: Vector3,d: Vector3,tint: Color,facing: Vector3) -> void:
	_triangle(a,b,c,tint,facing)
	_triangle(a,c,d,tint,facing)

func _triangle(a: Vector3,b: Vector3,c: Vector3,tint: Color,facing: Vector3) -> void:
	var normal := (b-a).cross(c-a)
	if normal.length_squared()<1e-20: return
	tool.set_color(tint)
	if pump: tool.set_uv(Vector2(1. if tint==LEATHER or tint==SADDLE else 0.,0.))
	tool.add_vertex(a)
	if normal.dot(facing)>0.:
		tool.add_vertex(c)
		tool.add_vertex(b)
	else:
		tool.add_vertex(b)
		tool.add_vertex(c)

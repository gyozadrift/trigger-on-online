# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

# The last is measured in the bind space of a single foot. Heel, ball and toe
# widths are independent so a loafer, court shoe and boot have different toes.
const LASTS := [
	[0.047,0.052,0.036,0.077,0.043,0.016,0.199], # court
	[0.044,0.051,0.033,0.065,0.038,0.014,0.193], # canvas
	[0.035,0.046,0.032,0.049,0.033,0.012,0.183], # Mary Jane
	[0.048,0.055,0.041,0.103,0.050,0.025,0.205], # lug boot
	[0.043,0.055,0.028,0.082,0.042,0.025,0.209], # runner
	[0.039,0.050,0.028,0.063,0.033,0.012,0.203], # penny loafer
]
const COURT := 0
const CANVAS := 1
const MARY_JANE := 2
const BOOT := 3
const RUNNER := 4
const LOAFER := 5
const OPERATOR_LOAFER := 6
const OPERATOR_PUMP := 7
const FLOOR_Y := -0.092
var tool := SurfaceTool.new()
var last: Array
var form: int
var top: Color
var sole: Color
var lining: Color

func fit(trainer: MeshInstance3D,kind: int,palette: Array,tall_boot: bool) -> void:
	if kind in [OPERATOR_LOAFER,OPERATOR_PUMP]:
		var dress_shoe := preload("res://battle_frontend/operator_loafer.gd").new()
		dress_shoe.fit(trainer,kind==OPERATOR_PUMP)
		return
	form = kind
	last = LASTS[form]
	top = Color(palette[4])
	var pale := Color(palette[1]).lerp(Color("d9d0ba"),0.55)
	sole = top.darkened(0.64) if form in [BOOT,LOAFER,MARY_JANE] else pale
	lining = top.darkened(0.52)
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for ring in 18:
		var a := float(ring)/18
		var b := float(ring+1)/18
		for segment in 16:
			var x := -1.0+segment/8.0
			var xx := x+0.125
			var pigment := top
			if form==CANVAS and a>0.76: pigment = pale
			if form==RUNNER and (a<0.23 or a>0.81): pigment = top.darkened(0.20)
			if a<0.40 and absf(x)<(0.48 if form in [BOOT,COURT,RUNNER] else 0.76): pigment = lining
			_quad(_upper(a,x),_upper(b,x),_upper(b,xx),_upper(a,xx),pigment)
		for side in [-1.0,1.0]:
			var outer_a := _upper(a,side)
			var outer_b := _upper(b,side)
			var floor_a := Vector3(outer_a.x*1.035,FLOOR_Y+_toe(a),outer_a.z)
			var floor_b := Vector3(outer_b.x*1.035,FLOOR_Y+_toe(b),outer_b.z)
			var welt_a := floor_a.lerp(outer_a,0.68)
			var welt_b := floor_b.lerp(outer_b,0.68)
			welt_a.x *= 1.035
			welt_b.x *= 1.035
			_quad(floor_a,floor_b,welt_b,welt_a,sole)
			var welt := top.lightened(0.23) if form in [BOOT,LOAFER,MARY_JANE] else sole.darkened(0.22)
			_quad(welt_a,welt_b,outer_b,outer_a,welt)
	if form in [LOAFER,MARY_JANE]:
		var t := 0.42 if form==MARY_JANE else 0.57
		_strap(t,0.065 if form==MARY_JANE else 0.12,top.lightened(0.26))
		if form==LOAFER: _seam(0.601,-0.27,0.602,0.27,0.020,lining)
		for side in [-1.0,1.0]:
			_seam(0.58,side*0.70,0.86,side*0.50,0.006,top.lightened(0.21))
	else:
		var lace := pale if form!=BOOT else top.lightened(0.40)
		for rung in (5 if form==BOOT else 4):
			var t := 0.35+0.064*rung
			_seam(t,-0.42,t+0.035,0.42,0.012,lace)
			_seam(t,0.42,t+0.035,-0.42,0.012,lace)
		for side in [-1.0,1.0]:
			_seam(0.18,side*0.85,0.48,side*0.53,0.020,top.lightened(0.14))
			if form==RUNNER: _seam(0.32,side*0.91,0.68,side*0.66,0.034,Color(palette[3]))
			if form in [CANVAS,COURT]:
				_seam(0.68,side*0.83,0.79,0.0,0.011,top.darkened(0.21))
	tool.generate_normals()
	var shape := MeshInstance3D.new()
	shape.name = "CasualFootwear"
	shape.mesh = tool.commit()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.roughness = 0.68 if form in [BOOT,MARY_JANE,LOAFER] else 0.88
	shape.material_override = mat
	trainer.layers = 0
	trainer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	trainer.add_child(shape)
	if form==BOOT:
		# Leather above the ankle follows the shin while the welt rolls with
		# the foot. The two pieces overlap behind the laced vamp.
		var foot: Node3D = trainer.get_parent()
		var shaft := MeshInstance3D.new()
		shaft.name = "BootShaft"
		tool = SurfaceTool.new()
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		_shaft(top,.196 if tall_boot else .078)
		tool.generate_normals()
		shaft.mesh = tool.commit()
		shaft.material_override = mat
		foot.get_parent().add_child(shaft)
		shaft.transform = foot.transform*trainer.transform

func _upper(t: float,x: float) -> Vector3:
	var width := lerpf(last[0],last[1],smoothstep(0.0,0.56,t))
	width = lerpf(width,last[2],smoothstep(0.63,0.90,t))
	var taper := sqrt(maxf(0.002,1.0-pow(1.0-minf(t,1.0-t)/0.13,2.0))) if t<0.13 or t>0.87 else 1.0
	var height := lerpf(last[3],last[4],smoothstep(0.31,0.74,t))
	var arch := sqrt(maxf(0.0,1.0-pow(absf(x),2.0)))
	var y := FLOOR_Y+float(last[5])+height*arch*taper+_toe(t)
	return Vector3(x*width*taper,y,lerpf(0.056,-last[6],t))

func _toe(t: float) -> float:
	return 0.013*smoothstep(0.76,1.0,t)

func _strap(t: float,depth: float,tint: Color) -> void:
	for i in 12:
		var x := -0.94+i*1.88/12
		var xx := x+1.88/12
		_quad(_upper(t,x)+Vector3.UP*0.003,_upper(t+depth,x)+Vector3.UP*0.003,
			_upper(t+depth,xx)+Vector3.UP*0.003,_upper(t,xx)+Vector3.UP*0.003,tint)

func _seam(t0: float,x0: float,t1: float,x1: float,width: float,tint: Color) -> void:
	for i in 6:
		var a := float(i)/6
		var b := float(i+1)/6
		var ta := lerpf(t0,t1,a)
		var tb := lerpf(t0,t1,b)
		var xa := lerpf(x0,x1,a)
		var xb := lerpf(x0,x1,b)
		var lift := Vector3.UP*0.003
		_quad(_upper(ta,xa)+lift,_upper(ta+width,xa)+lift,_upper(tb+width,xb)+lift,_upper(tb,xb)+lift,tint)

func _shaft(tint: Color,height: float) -> void:
	for i in 20:
		var a := TAU*i/20
		var b := TAU*(i+1)/20
		var p := Vector3(0.043*sin(a),-0.03,0.003+0.048*cos(a))
		var q := Vector3(0.043*sin(b),-0.03,0.003+0.048*cos(b))
		var up := Vector3.UP*height
		var high_p := Vector3(p.x*1.12,p.y+height,p.z*1.13)
		var high_q := Vector3(q.x*1.12,q.y+height,q.z*1.13)
		_quad(p,q,high_q,high_p,tint)
		_quad(high_p,high_q,high_q+up*0.046,high_p+up*0.046,tint.lightened(0.15))
	for i in (5 if height>0.15 else 3):
		var f := (i+0.7)/(5.5 if height>0.15 else 3.5)
		var y := -0.027+height*f
		var z := -0.046-f*0.006
		_quad(Vector3(-0.016,y,z),Vector3(0.016,y+0.007,z),Vector3(0.016,y+0.010,z),Vector3(-0.016,y+0.003,z),tint.lightened(0.34))

func _quad(a: Vector3,b: Vector3,c: Vector3,d: Vector3,tint: Color) -> void:
	# Orient top faces consistently. Double-sided strips also close the welt.
	var normal := (b-a).cross(c-a)
	var points := [a,b,c,a,c,d] if normal.y<=0.0 else [c,b,a,d,c,a]
	for p: Vector3 in points:
		tool.set_color(tint)
		tool.add_vertex(p)

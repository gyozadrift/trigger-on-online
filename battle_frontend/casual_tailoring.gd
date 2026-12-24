# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

# Attach pocket flaps, shirt points and overlapping lapels to the actual fitted
# chest. Their binding follows the cloth even when a portrait twists the spine.
var positions: PackedVector3Array
var colors: PackedColorArray
var bones: PackedInt32Array
var weights: PackedFloat32Array
var faces: PackedInt32Array
var tailor := SurfaceTool.new()
var added := false
var follow_cloth := false

func attach(garment: MeshInstance3D,surface: int,style: String,palette: Array) -> void:
	_read_surface(garment.mesh.surface_get_arrays(surface))
	follow_cloth = style=="operator_blazer"
	tailor.begin(Mesh.PRIMITIVE_TRIANGLES)
	var outer := Color(palette[0])
	var inner := Color(palette[1])
	var accent := Color(palette[3])
	var dark := Color(palette[4]).darkened(0.22)
	for side: float in [-1.0,1.0]:
		match style:
			"operator_blazer":
				# Each crosswise strip follows the chest. Shared edges along
				# the roll keep the notch and facing together as the torso turns.
				var lapel := [Vector3(1.408,.053,.064),Vector3(1.390,.049,.080),
					Vector3(1.371,.044,.091),Vector3(1.367,.043,.075),
					Vector3(1.362,.041,.087),Vector3(1.332,.033,.073),
					Vector3(1.292,.020,.051),Vector3(1.249,.009,.024),Vector3(1.217,.001,.005)]
				for i in lapel.size()-1:
					var a: Vector3 = lapel[i]
					var b: Vector3 = lapel[i+1]
					_panel(side,[Vector2(a.y,a.x),Vector2(a.z,a.x),Vector2(b.z,b.x),Vector2(b.y,b.x)],
						outer.lightened(.043),.0036)
			"operator":
				_panel(side,[Vector2(.062,1.393),Vector2(.076,1.381),
					Vector2(.068,1.345),Vector2(.012,1.246),Vector2(.041,1.318)],
					outer.lightened(.032),.003)
				_panel(side,[Vector2(.014,1.409),Vector2(.053,1.398),
					Vector2(.039,1.356),Vector2(.018,1.384)],inner.darkened(.16),.004)
			"lapels","biker","wrap":
				var reach := 0.112 if style=="biker" else 0.093
				var hem := 1.20 if style=="biker" else 1.15
				_panel(side,[Vector2(0.040,1.410),Vector2(reach,1.374),Vector2(0.077,1.347),
					Vector2(0.094,1.342),Vector2(0.031,hem),Vector2(0.045,1.310)],outer.lightened(0.10),0.005)
				if style!="biker": _flap(side,1.042,outer.darkened(0.20))
				if style=="biker":
					_panel(side,[Vector2(0.047,1.292),Vector2(0.10,1.314),Vector2(0.10,1.307),Vector2(0.047,1.284)],accent,0.007)
				if style=="wrap":
					_panel(side,[Vector2(0,1.059),Vector2(0.138,1.042),Vector2(0.140,1.006),Vector2(0,1.018)],outer.darkened(0.26),0.009)
			"shirt","rugby","chore","camp","bow":
				var facing := inner if style in ["shirt","rugby","bow"] else outer
				_panel(side,[Vector2(0.024,1.416),Vector2(0.080,1.394),Vector2(0.067,1.339),
					Vector2(0.035,1.373)],facing.darkened(0.055),0.006)
				if style=="bow":
					_panel(side,[Vector2(0.005,1.352),Vector2(0.054,1.367),Vector2(0.046,1.33),Vector2(0.004,1.34)],dark,0.011)
				if style=="chore" or (style=="camp" and side>0.0):
					_panel(side,[Vector2(0.057,1.263),Vector2(0.111,1.263),Vector2(0.109,1.196),
						Vector2(0.082,1.183),Vector2(0.056,1.198)],outer.darkened(0.055),0.003)
					_flap(side,1.260,outer.lightened(0.08))
			"shawl","duffle","cardigan":
				_panel(side,[Vector2(0.063,1.025),Vector2(0.134,1.040),Vector2(0.129,0.965),Vector2(0.072,0.954)],outer.darkened(0.12),0.006)
				_flap(side,1.032,outer.darkened(0.17))
				if style=="shawl":
					_panel(side,[Vector2(0.049,1.419),Vector2(0.098,1.390),Vector2(0.074,1.253),
						Vector2(0.067,1.084),Vector2(0.050,1.091),Vector2(0.052,1.264)],outer.lightened(0.09),0.005)
				if style=="duffle":
					for h: float in [1.292,1.194,1.096]:
						_panel(side,[Vector2(0.018,h+0.004),Vector2(0.060,h+0.010),Vector2(0.068,h-0.008),Vector2(0.018,h-0.003)],dark,0.008)
						if side>0: _panel(side,[Vector2(-0.014,h+0.003),Vector2(0.022,h+0.011),Vector2(0.025,h+0.001),Vector2(-0.012,h-0.008)],accent,0.015)
			"utility":
				_panel(side,[Vector2(0.053,1.015),Vector2(0.130,1.072),Vector2(0.133,1.057),Vector2(0.059,1.002)],outer.lightened(0.12),0.004)
			"sailor":
				_panel(side,[Vector2(0.030,1.414),Vector2(0.112,1.403),Vector2(0.112,1.355),
					Vector2(0.010,1.225),Vector2(0.020,1.302)],inner,0.008)
				_panel(side,[Vector2(0.006,1.248),Vector2(0.051,1.262),Vector2(0.038,1.228),Vector2(0.005,1.235)],dark,0.012)
			"track","runner","varsity","tunic":
				_panel(side,[Vector2(0.073,1.011),Vector2(0.123,1.060),Vector2(0.126,1.048),Vector2(0.078,0.999)],outer.darkened(0.35),0.005)
	if style=="operator_blazer":
		var blouse := garment.get_parent().get_node("Underlayer") as MeshInstance3D
		_read_surface(blouse.mesh.surface_get_arrays(0))
		for side: float in [-1.,1.]:
			_panel(side,[Vector2(.009,1.411),Vector2(.040,1.431),
				Vector2(.053,1.410),Vector2(.041,1.368),Vector2(.015,1.392)],
				inner.darkened(.30).lerp(Color("8999a9"),.22),.0028)
			_panel(side,[Vector2(.009,1.413),Vector2(.040,1.431),
				Vector2(.052,1.411),Vector2(.040,1.372),Vector2(.015,1.397)],
				inner.darkened(.13).lerp(Color("c2cbd3"),.10),.0036)
		_panel(1.,[Vector2(-.014,1.408),Vector2(.013,1.408),Vector2(.012,1.397),
			Vector2(.006,1.387),Vector2(-.006,1.387),Vector2(-.013,1.398)],outer.darkened(.28),.003)
	if style in ["tunic","camp","runner"]:
		_satchel(dark,accent,style=="runner")
	if not added: return
	var piece := MeshInstance3D.new()
	piece.name = "Tailoring"
	piece.mesh = tailor.commit()
	piece.skin = garment.skin
	piece.skeleton = garment.skeleton
	piece.custom_aabb = garment.custom_aabb
	var cloth := ShaderMaterial.new()
	cloth.shader = preload("res://battle_frontend/casual_cloth.gdshader")
	cloth.set_shader_parameter("piece",5)
	cloth.set_shader_parameter("outer",inner.darkened(0.06) if style=="shirt" else outer.lightened(0.055))
	piece.material_override = cloth
	garment.get_parent().add_child(piece)

func _read_surface(source: Array) -> void:
	positions = source[Mesh.ARRAY_VERTEX]
	colors = source[Mesh.ARRAY_COLOR]
	bones = source[Mesh.ARRAY_BONES]
	weights = source[Mesh.ARRAY_WEIGHTS]
	faces = source[Mesh.ARRAY_INDEX]

func _satchel(leather: Color,buckle: Color,sport: bool) -> void:
	# Trace a sewn strap over the curved chest in short segments; a flat
	# strip from shoulder to hip would cut straight through the shirt.
	var start := Vector2(0.102,1.391)
	var end := Vector2(-0.093,1.12 if sport else 1.02)
	for k in 9:
		var a := start.lerp(end,k/9.0)
		var b := start.lerp(end,(k+1)/9.0)
		var width := Vector2(0.010,0.004)
		_panel(1.0,[a-width,b-width,b+width,a+width],leather,0.018)
	var left := end.x-0.047
	var right := end.x+0.090
	var hi := end.y+0.046
	var lo := end.y-0.037 if sport else end.y-0.060
	_panel(1.0,[Vector2(left,hi-0.013),Vector2(left+0.016,hi),Vector2(right,hi+0.015),
		Vector2(right+0.006,lo+0.017),Vector2(right-0.010,lo),Vector2(left,lo-0.005)],leather,0.031)
	_panel(1.0,[Vector2(left+0.006,hi-0.010),Vector2(right-0.006,hi+0.005),Vector2(right-0.008,hi-0.018),
		Vector2(left+0.012,hi-0.032)],leather.lightened(0.16),0.041)
	_panel(1.0,[Vector2(right-0.030,hi-0.016),Vector2(right-0.016,hi-0.014),Vector2(right-0.015,hi-0.028),
		Vector2(right-0.029,hi-0.030)],buckle,0.045)

func _flap(side: float,height: float,tint: Color) -> void:
	_panel(side,[Vector2(0.058,height),Vector2(0.121,height+0.003),Vector2(0.119,height-0.012),
		Vector2(0.085,height-0.023),Vector2(0.057,height-0.014)],tint,0.004)

func _panel(side: float,pattern: Array,tint: Color,offset: float) -> void:
	var samples := []
	var center := Vector2.ZERO
	for point: Vector2 in pattern:
		var xy := Vector2(point.x*side,point.y)
		center += xy
		samples.append(_front_sample(xy))
	var peak := _front_sample(center/samples.size())
	if samples.has({}) or peak.is_empty(): return
	for v in pattern.size():
		var first: Dictionary = samples[v]
		var second: Dictionary = samples[(v+1)%samples.size()]
		var a: Vector3 = first.point-peak.point
		var b: Vector3 = second.point-peak.point
		if a.cross(b).z<0:
			first = samples[(v+1)%samples.size()]
			second = samples[v]
		_vertex(peak,tint.lightened(0.015),offset+0.002)
		_vertex(first,tint,offset)
		_vertex(second,tint,offset)
	added = true

func _vertex(hit: Dictionary,tint: Color,offset: float) -> void:
	var nearest: int = hit.vertex
	var start := nearest*4
	if follow_cloth:
		var blend := {}
		for corner in 3:
			var index: int = hit.triangle[corner]*4
			for j in 4:
				if weights[index+j]<=0.: continue
				var bone := bones[index+j]
				blend[bone] = float(blend.get(bone,0.))+weights[index+j]*float(hit.barycentric[corner])
		var ids := blend.keys()
		ids.sort_custom(func(a,b): return blend[a]>blend[b])
		var joints := PackedInt32Array([0,0,0,0])
		var amounts := PackedFloat32Array([0.,0.,0.,0.])
		var sum := 0.
		for j in mini(4,ids.size()):
			joints[j] = ids[j]
			amounts[j] = blend[ids[j]]
			sum += amounts[j]
		for j in 4: amounts[j] /= sum
		tailor.set_bones(joints)
		tailor.set_weights(amounts)
	else:
		tailor.set_bones(bones.slice(start,start+4))
		tailor.set_weights(weights.slice(start,start+4))
	tailor.set_normal(hit.normal)
	tailor.set_color(tint)
	tailor.add_vertex(hit.point+Vector3.FORWARD*offset)

func _front_sample(point: Vector2) -> Dictionary:
	var best := INF
	var result := {}
	for i in range(0,faces.size(),3):
		var a := faces[i]
		var b := faces[i+1]
		var c := faces[i+2]
		if colors[a].g+colors[b].g+colors[c].g>0.95: continue
		var p := positions[a]
		var q := positions[b]
		var r := positions[c]
		if minf(p.z,minf(q.z,r.z))>-0.025: continue
		var from_p := point-Vector2(p.x,p.y)
		var axis_q := Vector2(q.x-p.x,q.y-p.y)
		var axis_r := Vector2(r.x-p.x,r.y-p.y)
		var area := axis_q.cross(axis_r)
		if absf(area)<0.000001: continue
		var wq := from_p.cross(axis_r)/area
		var wr := axis_q.cross(from_p)/area
		var wp := 1.0-wq-wr
		if minf(wp,minf(wq,wr))<0.0: continue
		var z := wp*p.z+wq*q.z+wr*r.z
		if z<best:
			best = z
			var normal := (q-p).cross(r-p).normalized()
			if normal.z>0: normal = -normal
			result = {"point":Vector3(point.x,point.y,z),"normal":normal,"vertex":a if wp>=wq and wp>=wr else (b if wq>=wr else c)}
			if follow_cloth:
				result.triangle = Vector3i(a,b,c)
				result.barycentric = Vector3(wp,wq,wr)
	return result

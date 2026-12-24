# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Control
enum Band { NO_READING = -1, NORMAL, RED }
var japanese := false
var scope_bands := Vector2i(-1,-1)
var scope_names := PackedStringArray(["",""])
var scope_zooms := Vector2i.ZERO
var scope_distances := Vector2i(-1,-1)
var scope_mark_screen := PackedVector2Array([Vector2.INF,Vector2.INF])
var scope_turn_needed := [false,false]
var scope_unaided := [false,false]
var scope_arm := 0
var scope_rings: Array[PackedVector2Array] = [PackedVector2Array(),PackedVector2Array()]
var unaided_rings: Array[PackedVector2Array] = [PackedVector2Array(),PackedVector2Array()]
var aim_screen := Vector2.INF
# The power seen through the scope (city_walk.gd: the camera's).
var power := 0
# Frozen reticle.gd `obstructed` and `locked`, through the scope as at the hip.
var obstructed := false:
	set(value):
		if obstructed==value: return
		obstructed = value
		queue_redraw()
var locked := false:
	set(value):
		if locked==value: return
		locked = value
		queue_redraw()

# Frozen reticle.gd:217, 224, 310-318, 325-326 and 346-348: the crosshair both the hip view
# (city_field_hud.gd) and the scope draw. Amber with a slash while the muzzle's line is
# blocked; the Hound lock's four arcs. Each stroke: ["line", from, to, color, width],
# ["arc", center, radius, from, to, color, width] or ["dot", center, radius, color].
static func crosshair_strokes(center: Vector2, unit: float, blocked: bool, lock: bool) -> Array:
	var border := Color("#172431")
	var ink := Color("#ffcf73") if blocked else Color("#f1faf2")
	var strokes := []
	if lock:
		for i in 4:
			strokes.append(["arc",center,14.0*unit,i*PI*0.5+0.20,i*PI*0.5+1.37,border,3.5*unit])
			strokes.append(["arc",center,14.0*unit,i*PI*0.5+0.20,i*PI*0.5+1.37,Color("#ffda83"),1.8*unit])
	for i in 4:
		var axis := Vector2.RIGHT.rotated(i*PI*0.5)*unit
		strokes.append(["line",center+axis*5.0,center+axis*10.0,border,3.2*unit])
		strokes.append(["line",center+axis*5.0,center+axis*10.0,ink,1.6*unit])
	strokes.append(["dot",center,1.6*unit,border])
	strokes.append(["dot",center,0.85*unit,ink])
	if blocked:
		strokes.append(["line",center+Vector2(-4,4)*unit,center+Vector2(4,-4)*unit,border,4.0*unit])
		strokes.append(["line",center+Vector2(-4,4)*unit,center+Vector2(4,-4)*unit,ink,2.0*unit])
	return strokes

# Frozen reticle.gd:319-324: a hit's four marks.
static func hit_strokes(center: Vector2, unit: float) -> Array:
	var strokes := []
	for i in 4:
		var diagonal := Vector2.RIGHT.rotated(PI*(0.25+i*0.5))*unit
		strokes.append(["line",center+diagonal*8.0,center+diagonal*15.0,Color("#172431"),4.0*unit])
		strokes.append(["line",center+diagonal*8.0,center+diagonal*15.0,Color("#a6ffce"),2.4*unit])
	return strokes

# Frozen reticle.gd:225-236: at the hip each rifle's unaided spread as four brackets of its
# projected ring, amber while that rifle's own line is blocked; of a pair, the left rifle
# owns the left brackets. `to_local` takes the rings' viewport pixels onto the canvas.
static func bracket_strokes(rings: Array, blocked: Array, to_local: Transform2D, unit: float) -> Array:
	var strokes := []
	var paired: bool = not rings[0].is_empty() and not rings[1].is_empty()
	for arm in 2:
		var ring: PackedVector2Array = rings[arm]
		if ring.is_empty(): continue
		var ink := Color("#ffcf73") if blocked[arm] else Color("#f1faf2")
		for start in [5,21,37,53]:
			if paired and (start in [21,37])!=(arm==0): continue
			var arc: PackedVector2Array = to_local*ring.slice(start,start+7)
			strokes.append(["polyline",arc,Color("#172431"),2.8*unit])
			strokes.append(["polyline",arc,ink,1.2*unit])
	return strokes

# Frozen reticle.gd:216 draws the crosshair at its control's centre, which ui.gd:1857 and
# 161-164 put at the window's centre (640,360 at 1280x720), so its 2 px arms and its dot
# fill whole pixels. The sight this seat sends projects there only within its rounding
# (city_walk.gd::_sample_sight): at the hip within 1 px, the most with a mark close to the
# chest, where the camera's offset from the chest adds parallax; through a scope some
# pixels at high power. Keep the offset in whole pixels, cut toward the centre: the
# crosshair stands on frozen's pixels while the sight is within 1 px of the centre, and
# otherwise stays within 1 px of the sight. Through a scope at 6x and above the crosshair is
# frozen's, at the centre, whatever the sight's rounding.
static func on_grid(centre: Vector2, sight: Vector2) -> Vector2:
	var offset := sight-centre
	return centre+offset.sign()*offset.abs().floor()

static func draw_strokes(canvas: CanvasItem, strokes: Array) -> void:
	for stroke: Array in strokes:
		match stroke[0]:
			"line": canvas.draw_line(stroke[1],stroke[2],stroke[3],stroke[4],true)
			"polyline": canvas.draw_polyline(stroke[1],stroke[2],stroke[3],true)
			"arc": canvas.draw_arc(stroke[1],stroke[2],stroke[3],stroke[4],9,stroke[5],stroke[6],true)
			"dot": canvas.draw_circle(stroke[1],stroke[2],stroke[3])

static func project_disk(camera: Camera3D, to_local: Transform2D, muzzle: Vector3, point: Vector3, radius: float) -> PackedVector2Array:
	var axis := muzzle.direction_to(point)
	var right := axis.cross(Vector3.UP).normalized()
	if right.is_zero_approx(): right = Vector3.RIGHT
	var up := right.cross(axis)
	var ring := PackedVector2Array()
	ring.resize(65)
	for i in ring.size():
		var angle := TAU*i/64.0
		var edge := point+(right*cos(angle)+up*sin(angle))*radius
		ring[i] = to_local*camera.unproject_position(edge)
	return ring

func apply_scope_slice(camera: Camera3D, arm: int, profile: Dictionary, muzzle: Vector3, point: Vector3, unaided_slope := 0.0) -> void:
	var distance := muzzle.distance_to(point)
	scope_distances[arm] = roundi(distance)
	scope_bands[arm] = Band.RED if distance>float(profile.reach) else Band.NORMAL
	scope_rings[arm].clear()
	if scope_bands[arm]==Band.NORMAL and not scope_turn_needed[arm]:
		var radius := preload("res://client/fitting_readout.gd").rifle_spread_radius(profile,distance)+unaided_slope*distance
		if radius>0:
			scope_rings[arm] = project_disk(camera,get_global_transform_with_canvas().affine_inverse(),muzzle,point,radius)
	queue_redraw()

func _draw() -> void:
	var center := size*0.5
	var border := Color("#172431")
	# Frozen reticle.gd:224 and 264: the scale's marks turn amber with the crosshair.
	var ink := Color("#ffcf73") if obstructed else Color("#f1faf2")
	var ring_radius := minf(size.x*0.38,size.y*0.44)
	var rim := Color(0.026,0.054,0.079,0.86)
	var outer := size.length()*0.51
	var active_rifle := scope_names[maxi(scope_arm,0)]
	if active_rifle=="Lightning":
		var display := Rect2(center-Vector2(ring_radius*1.43,ring_radius),Vector2(ring_radius*2.86,ring_radius*2))
		draw_rect(display,Color(0.12,0.22,0.24,0.68),false,1.0)
		for sign_x: int in [-1,1]:
			for sign_y: int in [-1,1]:
				var corner := center+display.size*0.5*Vector2(sign_x,sign_y)
				draw_polyline(PackedVector2Array([corner-Vector2(sign_x*25,0),corner,corner-Vector2(0,sign_y*15)]),Color("#d5f8e8"),2.0,true)
	else:
		for i in 56:
			var first := Vector2.from_angle(TAU*i/56.0)
			var next := Vector2.from_angle(TAU*(i+1)/56.0)
			var lens := PackedVector2Array([center+first*ring_radius,center+next*ring_radius,
				center+next*outer,center+first*outer])
			draw_polygon(lens,PackedColorArray([Color(0.026,0.054,0.079,0.22),Color(0.026,0.054,0.079,0.22),rim,rim]))
	for i in 4:
		var guide := Vector2.RIGHT.rotated(i*PI*0.5)
		var perpendicular := guide.orthogonal()
		if active_rifle!="Lightning":
			draw_arc(center,ring_radius,i*PI*0.5+0.14,i*PI*0.5+1.43,36,Color(0.07,0.12,0.14,0.75),3.2 if active_rifle=="Ibis" else 1.7,true)
		draw_line(center+guide*17,center+guide*72,Color(0.07,0.12,0.14,0.82),1.3,true)
		for step in [30.0,46.0,62.0]:
			var mark := center+guide*float(step)
			draw_line(mark-perpendicular*2.8,mark+perpendicular*2.8,ink,1.3,true)
	var dual := not scope_names[0].is_empty() and not scope_names[1].is_empty()
	var white := Color("#f1faf2")
	for arm in [1-maxi(0,scope_arm),maxi(0,scope_arm)]:
		if scope_names[arm].is_empty(): continue
		var active: bool = arm==scope_arm
		var ring: PackedVector2Array = scope_rings[arm]
		if not ring.is_empty():
			if active:
				draw_polyline(ring,border,3.4,true)
				draw_polyline(ring,white,1.5,true)
			else:
				for i in range(0,64,8):
					var dash := ring.slice(i,i+5)
					draw_polyline(dash,border,3.4,true)
					draw_polyline(dash,white,1.5,true)
		var location := center+Vector2((-87 if arm==0 else 87) if dual else 0,87)
		var method := "%d×"%scope_zooms[arm] if active else tr("Unaided")
		var caption := "%s  %s"%[(preload("res://client/fitting_text.gd").text(scope_names[arm]) if japanese else scope_names[arm]),method]
		var marked: bool = scope_mark_screen[arm].is_finite() or scope_turn_needed[arm]
		if dual:
			caption = ("L  " if arm==0 else "R  ")+caption
			if active: caption = "▸ "+caption
		if marked:
			caption += " ◆"
			var spot := scope_mark_screen[arm]
			if spot.is_finite():
				var p := spot.clamp(Vector2(24,24),size-Vector2(24,24))
				var tint := Color("#a8efe0")
				for side: int in [-1,1]:
					var line := PackedVector2Array([p+Vector2(side*8,-3),p+Vector2(side*5,0),p+Vector2(side*8,3)])
					draw_polyline(line,border,3.0,true)
					draw_polyline(line,tint,1.2,true)
				_scope_label(p+Vector2(-12 if arm==0 else 12,-6),"L" if arm==0 else "R",tint)
		_scope_label(location,caption,white)
		if scope_distances[arm]>=0:
			var tint := Color("#ff777b") if scope_bands[arm]==Band.RED else white
			var sample := "%d m"%scope_distances[arm]
			if scope_turn_needed[arm]: sample += " · "+tr("Face mark")
			elif active and scope_unaided[arm]: sample += " · "+tr("Unaided")
			if dual and not ring.is_empty(): sample = ("━ " if active else "┄ ")+sample
			_scope_label(location+Vector2(0,21),sample,tint)
	draw_strokes(self,crosshair_strokes(crosshair_at(),1.0,obstructed,locked))

func crosshair_at() -> Vector2:
	if not aim_screen.is_finite() or power>=6: return size*0.5
	return on_grid(size*0.5,get_global_transform_with_canvas().affine_inverse()*aim_screen)

func _scope_label(center: Vector2,text: String,color: Color) -> void:
	var start := center-Vector2(85,0)
	draw_string_outline(get_theme_default_font(),start,text,HORIZONTAL_ALIGNMENT_CENTER,170,16,3,Color("#12212a"))
	draw_string(get_theme_default_font(),start,text,HORIZONTAL_ALIGNMENT_CENTER,170,16,color)

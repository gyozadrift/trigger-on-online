# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const CUBE_SHADER := preload("res://battle_frontend/trion_cube.gdshader")
const SHEATH_MOUTH := 0.118
# Distance from the glove, blade width and spine height. The convex cutting
# seam and the flatter spine meet at a swept, one-sided point.
const BLADE_STATIONS := [
	Vector3(0.112,0.042,0.018), Vector3(0.25,0.040,0.014),
	Vector3(0.40,0.038,0.009), Vector3(0.52,0.036,0.008),
	Vector3(0.64,0.034,0.011), Vector3(0.75,0.032,0.017),
	Vector3(0.84,0.030,0.023), Vector3(0.918,0.028,0.030),
	Vector3(0.944,0.023,0.034), Vector3(0.966,0.015,0.039),
	Vector3(0.980,0.006,0.044), Vector3(0.985,0.0005,0.045)]
const STEEL_FACES := [Color("e4bc6c"), Color("fff2bb"), Color("fffef7")]
const TIP_FACES := [Color("f7d78b"), Color("fff8d5"), Color("ffffff")]
static var kogetsu_blade: ArrayMesh
static var kogetsu_grip: ArrayMesh
static var kogetsu_scabbard: ArrayMesh
static var kogetsu_belt_clip := BoxMesh.new()
const BladeLight := preload("res://battle_frontend/kogetsu_light.gd")
static var cutting_edge := PackedVector3Array()
const RAYGUST_OUTLINE: Array[Vector3] = [
	Vector3(0,0.062,0.263),Vector3(0,-0.045,0.204),Vector3(0,-0.125,0.095),
	Vector3(0,-0.158,-0.075),Vector3(0,-0.150,-0.267),Vector3(0,-0.120,-0.405),
	Vector3(0,-0.093,-0.635),Vector3(0,-0.049,-0.850),Vector3(0,0.023,-0.997),
	Vector3(0,0.078,-0.908),Vector3(0,0.130,-0.708),Vector3(0,0.166,-0.500),
	Vector3(0,0.179,-0.307),Vector3(0,0.147,-0.170),Vector3(0,0.103,-0.059),
	Vector3(0,0.090,0.090)]
const RAYGUST_RIDGE := Vector3(0.030,0.006,-0.235)
static var raygust_edge := PackedVector3Array(RAYGUST_OUTLINE.slice(1,9))
static var cube_mesh := BoxMesh.new()
static var divided_meshes := {}
static var cube_glow := ShaderMaterial.new()

static func _static_init() -> void:
	cube_glow.shader = preload("res://battle_frontend/trion_cube_glow.gdshader")
	for station: Vector3 in BLADE_STATIONS:
		cutting_edge.append(_blade_section(station,1.0)[3])

static func shooter_cube(count_: int) -> Mesh:
	if count_==1: return cube_mesh
	if not divided_meshes.has(count_):
		var n := 2 if count_==8 else 3
		var mesh := SurfaceTool.new()
		mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
		var basis := Basis.IDENTITY.scaled(Vector3.ONE*(0.86/n))
		for x in n:
			for y in n:
				for z in n:
					var center := (Vector3(x,y,z)+Vector3.ONE*0.5)/n-Vector3.ONE*0.5
					mesh.append_from(cube_mesh,0,Transform3D(basis,center))
		divided_meshes[count_] = mesh.commit()
	return divided_meshes[count_]

static func edge_panel(sword_world: Transform3D, guard: Dictionary) -> Vector3:
	var center: Vector3 = guard.center
	var normal: Vector3 = guard.normal
	var lateral := Vector3.UP.cross(normal)
	var previous := sword_world*cutting_edge[0]-center
	for i in range(1,cutting_edge.size()):
		var current := sword_world*cutting_edge[i]-center
		var start := previous.dot(normal)
		var end := current.dot(normal)
		if start*end<=0.0:
			var point := previous.lerp(current,start/(start-end)) if start!=end else previous
			if absf(point.dot(lateral))<=float(guard.radius) and absf(point.y)<=0.62:
				return center+point
		previous = current
	return Vector3.INF

# A stride can carry a raised blade inside the panel before the first
# native pose. Find the part that must withdraw to its front surface.
static func deepest_panel_point(sword_world: Transform3D, guard: Dictionary) -> Vector3:
	var across: Vector3 = Vector3.UP.cross(guard.normal)
	var edge := sword_world*cutting_edge
	var lowest := 0.0
	var point := Vector3.INF
	for i in range(1,edge.size()):
		var start: Vector3 = edge[i-1]-guard.center
		var step := edge[i]-edge[i-1]
		var low := 0.0
		var high := 1.0
		for axis: Vector3 in [across,Vector3.UP]:
			var extent: float = guard.radius if axis==across else 0.62
			var origin := start.dot(axis)
			var delta := step.dot(axis)
			if absf(delta)<0.000001:
				if absf(origin)>extent: high = -1.0
			else:
				var a := (-extent-origin)/delta
				var b := (extent-origin)/delta
				low = maxf(low,minf(a,b))
				high = minf(high,maxf(a,b))
		if high<low: continue
		var extreme := edge[i-1]+step*(low if step.dot(guard.normal)>=0.0 else high)
		var depth: float = (extreme-guard.center).dot(guard.normal)
		if depth<lowest:
			lowest = depth
			point = extreme
	return point

static func closest_edge_point(sword_world: Transform3D, point: Vector3) -> Vector3:
	var edge := sword_world*cutting_edge
	var closest := edge[0]
	for i in range(1,edge.size()):
		var sample := Geometry3D.get_closest_point_to_segment(point,edge[i-1],edge[i])
		if sample.distance_squared_to(point)<closest.distance_squared_to(point):
			closest = sample
	return closest

static func equip(agent: Node3D, hand: Node3D) -> Dictionary:
	var cube := MeshInstance3D.new()
	agent.add_child(cube)
	cube.add_to_group("shooter_cubes")
	cube.mesh = cube_mesh
	var surface := ShaderMaterial.new()
	surface.shader = CUBE_SHADER
	surface.next_pass = cube_glow
	cube.material_override = surface
	cube.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var sword := Node3D.new()
	hand.add_child(sword)
	sword.position = Vector3(0,-0.054,-0.009)
	_build_kogetsu(sword)
	return {"cube":cube,"sword":sword}

static var raygust_center: ArrayMesh
static var raygust_field: ArrayMesh

static func raygust(sword: Node3D) -> Node3D:
	if raygust_center==null:
		raygust_center = _raygust_center()
		raygust_field = _raygust_field()
	var emitter := Node3D.new()
	sword.add_child(emitter)
	# Guard mode hides only the light field. The pierced solid stays in the hand.
	var center := MeshInstance3D.new()
	center.name = "Emitter"
	center.mesh = raygust_center
	emitter.add_child(center)
	var edge := MeshInstance3D.new()
	edge.name = "Edge"
	edge.mesh = raygust_field
	edge.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	emitter.add_child(edge)
	emitter.hide()
	return emitter

static func _raygust_center() -> ArrayMesh:
	# Two mirrored halves split around an actual through-hole. Sections describe
	# distance along the axis, outside radius, inside radius and half thickness.
	var rows: Array[Vector4] = [
		Vector4(-.116,0,0,0), Vector4(-.115,.014,0,.010), Vector4(-.112,.017,0,.013),
		Vector4(-.104,.017,0,.013), Vector4(-.094,.014,0,.012), Vector4(.055,.014,0,.012),
		Vector4(.058,.014,0,.012), Vector4(.076,.014,0,.012), Vector4(.086,.016,0,.012),
		Vector4(.092,.021,0,.012), Vector4(.100,.029,0,.012), Vector4(.105,.033,0,.012)]
	for i in 17:
		var a := PI*i/16.0
		var offset := -.018*cos(a)
		var aperture := .018*sin(a) if i>0 and i<16 else 0.0
		rows.append(Vector4(.128+offset,sqrt(.040*.040-offset*offset),aperture,.012))
	rows.append_array([Vector4(.151,.033,0,.012), Vector4(.156,.029,0,.012),
		Vector4(.165,.021,0,.012), Vector4(.174,.018,0,.012), Vector4(.265,.013,0,.010),
		Vector4(.282,.010,0,.008), Vector4(.295,.004,0,.004), Vector4(.298,0,0,0)])
	var solid := SurfaceTool.new()
	solid.begin(Mesh.PRIMITIVE_TRIANGLES)
	var mat := _material("ffffff")
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	solid.set_material(mat)
	var pearl := [Color("fffef5"),Color("e3dec9"),Color("8c7853"),Color("514738")]
	var dark := [Color("242231"),Color("181a26"),Color("393949"),Color("131320")]
	for side: float in [-1,1]:
		for half: float in [-1,1]:
			var previous := PackedVector3Array()
			for row in rows:
				var x := row.w*side
				var y := row.y*half
				var h := row.z*half
				var section := PackedVector3Array([Vector3(x,h,-row.x),Vector3(x,y*.77,-row.x),
					Vector3(x*.86,y*.93,-row.x),Vector3(x*.55,y,-row.x),Vector3(0,y,-row.x)])
				if previous.size():
					var tones := dark if row.x<=.055 else pearl
					for band in 4:
						solid.set_color(tones[band])
						var a := previous[band]
						var b := previous[band+1]
						var c := section[band]
						var d := section[band+1]
						if a!=b:
							for v: Vector3 in [a,b,c]: solid.add_vertex(v)
						if c!=d:
							for v: Vector3 in [b,d,c]: solid.add_vertex(v)
					if side>0 and (row.z>0 or previous[0].y!=0):
						var a := previous[0]
						var b := section[0]
						var c := Vector3(-a.x,a.y,a.z)
						var d := Vector3(-b.x,b.y,b.z)
						solid.set_color(Color("655947"))
						for v: Vector3 in [a,c,b,c,d,b]: solid.add_vertex(v)
				previous = section
		# A narrow warm inlay follows the open center.
		for i in 32:
			var a := TAU*i/32
			var b := TAU*(i+1)/32
			solid.set_color(Color("be9750"))
			for p: Vector2 in [Vector2(a,.018),Vector2(a,.021),Vector2(b,.021),
					Vector2(a,.018),Vector2(b,.021),Vector2(b,.018)]:
				solid.add_vertex(Vector3(.0122*side,sin(p.x)*p.y,-.128+cos(p.x)*p.y))
	solid.generate_normals()
	return solid.commit()

static func _raygust_field() -> ArrayMesh:
	# Station, lower contour, upper contour and half width. The two lobes
	# join below the glove. Preserve each point of the worker's lower edge.
	var rows: Array[Vector4] = [
		Vector4(-.263,.062,.062,0), Vector4(-.258,.029,.067,.008),
		Vector4(-.24,-.010,.072,.017), Vector4(-.204,-.045,.075,.022),
		Vector4(-.158,-.082,.075,.031), Vector4(-.129,-.102,.075,.039),
		Vector4(-.107,-.119,-.032,.042), Vector4(-.095,-.125,-.047,.043),
		Vector4(-.077,-.137,-.055,.043), Vector4(.058,-.157,-.055,.045),
		Vector4(.075,-.158,-.047,.045), Vector4(.093,-.160,-.028,.046),
		Vector4(.113,-.161,.075,.050), Vector4(.168,-.163,.075,.051),
		Vector4(.223,-.161,.075,.049), Vector4(.267,-.150,.075,.044),
		Vector4(.304,-.132,.075,.040), Vector4(.343,-.124,.075,.035),
		Vector4(.405,-.120,.075,.031), Vector4(.635,-.093,.075,.026),
		Vector4(.790,-.068,.074,.022), Vector4(.850,-.049,.072,.019),
		Vector4(.908,-.029,.065,.014), Vector4(.968,.001,.045,.008),
		Vector4(.997,.023,.023,0)]
	var blade := SurfaceTool.new()
	blade.begin(Mesh.PRIMITIVE_TRIANGLES)
	var glow := ShaderMaterial.new()
	glow.shader = preload("res://battle_frontend/raygust_blade.gdshader")
	blade.set_material(glow)
	for side: float in [-1,1]:
		var previous := PackedVector3Array()
		for row in rows:
			var bevel := minf(.009,(row.z-row.y)*.18)
			var section := PackedVector3Array([Vector3(0,row.y,-row.x),
				Vector3(side*row.w*.60,row.y+bevel,-row.x),
				Vector3(side*row.w,lerpf(row.y,row.z,.45),-row.x),
				Vector3(side*row.w*.60,row.z-bevel,-row.x),Vector3(0,row.z,-row.x)])
			if previous.size():
				for band in 4:
					var a := previous[band]
					var b := previous[band+1]
					var c := section[band]
					var d := section[band+1]
					var triangles: Array[Vector3] = []
					if a!=b: triangles.append_array([a,b,c])
					if c!=d: triangles.append_array([b,d,c])
					if side<0: triangles.reverse()
					for p in triangles:
						blade.set_uv(Vector2(1 if p.x==0 else 0,p.y))
						blade.add_vertex(p)
			previous = section
		# The existing block extends above the bright plate. Fade a shallow
		# band of light out to its perimeter without closing the hand opening.
		for i in range(8,RAYGUST_OUTLINE.size()):
			var a := RAYGUST_OUTLINE[i]
			var b := RAYGUST_OUTLINE[(i+1)%RAYGUST_OUTLINE.size()]
			var c := Vector3(.008*side,minf(.074,a.y*.9),a.z)
			var d := Vector3(.008*side,minf(.074,b.y*.9),b.z)
			for p: Vector3 in ([a,c,b,b,c,d] if side>0 else [a,b,c,b,d,c]):
				blade.set_uv(Vector2(2 if p.x==0 else 3,p.y))
				blade.add_vertex(p)
	blade.generate_normals()
	return blade.commit()

# The active panel is a separate worker event. Keep its hand upright after
# the short cast animation, then let the normal pose resume on the next frame.
static func seat_raygust(model: Dictionary, side: int, center: Vector3, normal: Vector3) -> void:
	var prop: Node3D = model.raygusts[side]
	if not prop.is_visible_in_tree() or prop.get_node("Edge").visible: return
	var staff: Node3D = model.swords[side]
	var glove: MeshInstance3D = model.gloves[side]
	var scale_y: float = model.body.scale.y
	var across := Vector3.UP.cross(normal)
	var palm := center-Vector3.UP*.056-normal*(.095*scale_y)
	var socket: Transform3D = model.opener.socket(side==0)
	# Roll the wrist around the vertical grip. The center's broad face stays
	# parallel to the panel while the knuckles follow the forearm.
	var flank := across if side==0 else -across
	var shaft := Basis(normal,-across,Vector3.DOWN)
	var forward := (normal-flank*.68).normalized()
	var hand := Basis(forward.cross(Vector3.UP),-forward,Vector3.DOWN)*socket.basis.inverse()
	var wrist_pose := hand.scaled(Vector3.ONE*scale_y)
	var target := palm-wrist_pose*socket.origin
	_raygust_arm(model,side,target,wrist_pose,flank)
	if not model.opener.reseated.has(staff): model.opener.reseated[staff] = staff.transform
	staff.global_basis = shaft.scaled(Vector3.ONE*scale_y)
	staff.position = socket.origin
	glove.set_blend_shape_value(0,1.0)
	glove.set_blend_shape_value(1,0.0)
	# The borrowed Shield animation sends the empty hand forward as well.
	# Pull it clear without changing an independent action in the other hand.
	var other := 1-side
	if not model.swords[other].visible and not model.rifles[other].visible and model.motion.actions[other]<.001:
		var free: Node3D = model.wrists[other]
		var depth := (free.global_position-center).dot(normal)
		if depth>-.185:
			_raygust_arm(model,other,free.global_position-normal*(depth+.185),free.global_basis,-flank)
	model.kit.animate(model)

static func _raygust_arm(model: Dictionary, side: int, target: Vector3, hand: Basis, flank: Vector3) -> void:
	var upper: Node3D = model.arms[side]
	var elbow: Node3D = model.elbows[side]
	var wrist: Node3D = model.wrists[side]
	# opener.restore() removes these display-only adjustments before the
	# next authored pose. Preserve any earlier grip correction in that stack.
	for joint: Node3D in [upper,elbow,wrist]:
		if not model.opener.reseated.has(joint): model.opener.reseated[joint] = joint.transform
	var origin := upper.global_position
	var axis := origin.direction_to(target)
	var a := origin.distance_to(elbow.global_position)
	var b := elbow.global_position.distance_to(wrist.global_position)
	var d := clampf(origin.distance_to(target),absf(a-b)+.001,a+b-.001)
	var along := (a*a+d*d-b*b)/(2*d)
	var pole := (Vector3.DOWN+flank*.58).slide(axis).normalized()
	var bend := axis*along+pole*sqrt(maxf(0,a*a-along*along))
	upper.global_basis = Basis(Quaternion(origin.direction_to(elbow.global_position),bend.normalized()))*upper.global_basis
	var next := (axis*d-bend).normalized()
	elbow.global_basis = Basis(Quaternion(elbow.global_position.direction_to(wrist.global_position),next))*elbow.global_basis
	wrist.global_basis = hand

static var raygust_plate: ArrayMesh

static func guard_mesh() -> ArrayMesh:
	if raygust_plate!=null: return raygust_plate
	# One bowed surface with turned edges. UV spans the actual plate, so
	# there is no faint second disk outside the silhouette.
	var plate := SurfaceTool.new()
	plate.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rows: Array[PackedVector3Array] = []
	for i in 33:
		var y := i/16.0-1.0
		var width := .192-.061*y*y
		var row := PackedVector3Array()
		for j in 13:
			var x := j/6.0-1.0
			row.append(Vector3(x*width,.5*y,.018-.063*y*y-.016*x*x))
		rows.append(row)
		if i:
			for j in 12:
				_guard_strip(plate,rows[i-1][j],rows[i-1][j+1],row[j],row[j+1],false)
	# Keep the translucent rim in a single layer over the face.
	for i in rows.size():
		var row := rows[i]
		if i:
			for j in [0,12]:
				var a := rows[i-1][j]
				var b := row[j]
				_guard_strip(plate,a,b,Vector3(a.x,a.y,-.075),Vector3(b.x,b.y,-.075),true)
		if i==0 or i==32:
			for j in 12:
				var a := row[j]
				var b := row[j+1]
				_guard_strip(plate,a,b,Vector3(a.x,a.y,-.075),Vector3(b.x,b.y,-.075),true)
	# Two short translucent mounts join the emitter to the inner face.
	# Leave the space behind the luminous face open for the fingers.
	for y: float in [.084,-.117]:
		for sign_x: float in [-1,1]:
			var x := .006*sign_x
			_guard_strip(plate,Vector3(x,y-.012,-.074),Vector3(x,y+.012,-.074),
				Vector3(x,y-.022,.016),Vector3(x,y+.022,.016),true)
	raygust_plate = plate.commit()
	return raygust_plate

static func _guard_strip(surface: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, rim: bool) -> void:
	for p: Vector3 in [a,b,c,b,d,c]:
		var y := p.y*2.0
		surface.set_uv(Vector2(p.x/(.192-.061*y*y),y))
		surface.set_color(Color.WHITE if rim else Color.BLACK)
		surface.add_vertex(p)


static func _material(color: String) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(color)
	mat.roughness = 0.57
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return mat

static func stowed_blade(pelvis: Node3D,side: float) -> Node3D:
	var sheath := Node3D.new()
	pelvis.add_child(sheath)
	sheath.position = Vector3(-side*0.206,0.87,0.029)
	sheath.basis = Basis.looking_at(Vector3(-side*0.11,-0.32,0.94),Vector3.UP)
	_build_kogetsu_fittings()
	var grip := MeshInstance3D.new()
	grip.name = "Hilt"
	grip.mesh = kogetsu_grip
	grip.position.z = SHEATH_MOUTH
	sheath.add_child(grip)
	var saya := MeshInstance3D.new()
	saya.name = "Saya"
	saya.mesh = kogetsu_scabbard
	sheath.add_child(saya)
	var clip := MeshInstance3D.new()
	clip.name = "BeltClip"
	clip.mesh = kogetsu_belt_clip
	clip.position = Vector3(-side*0.026,0.015,-0.055)
	saya.add_child(clip)
	sheath.hide()
	return sheath

static func _sleeve(parent: Node3D, start: float, end: float, x: float, y: float, color: String, sides: int) -> void:
	var section := CylinderMesh.new()
	section.radial_segments = sides
	section.rings = 0
	section.top_radius = 1.0
	section.bottom_radius = 1.0
	section.height = end-start
	var part := MeshInstance3D.new()
	part.mesh = section
	part.material_override = _material(color)
	parent.add_child(part)
	part.position.z = -(start+end)*0.5
	part.rotation.x = -PI*0.5
	part.scale = Vector3(x,1,y)

static func _build_kogetsu(sword: Node3D) -> void:
	_build_kogetsu_fittings()
	var edge := MeshInstance3D.new()
	edge.name = "KogetsuSteel"
	edge.mesh = kogetsu_blade
	var spine := PackedVector3Array()
	if BladeLight.straight_halo==null:
		for row: Vector3 in BLADE_STATIONS:
			spine.append(_blade_section(row,1.0)[0])
	BladeLight.fit(edge,spine,cutting_edge)
	sword.add_child(edge)
	var grip := MeshInstance3D.new()
	grip.name = "BorderGrip"
	grip.mesh = kogetsu_grip
	sword.add_child(grip)

static func _build_kogetsu_fittings() -> void:
	if kogetsu_blade!=null: return
	var steel := _material("ffffff")
	steel.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	steel.vertex_color_use_as_albedo = true
	steel.vertex_color_is_srgb = true
	var blade := SurfaceTool.new()
	blade.begin(Mesh.PRIMITIVE_TRIANGLES)
	blade.set_material(steel)
	for side: float in [-1.0,1.0]:
		for row in range(1,BLADE_STATIONS.size()):
			var a: Vector3 = BLADE_STATIONS[row-1]
			var b: Vector3 = BLADE_STATIONS[row]
			var lo := _blade_section(a,side)
			var hi := _blade_section(b,side)
			for face in 3:
				blade.set_color(blade_tint(face,a.x))
				var normal := (hi[face]-lo[face]).cross(lo[face+1]-lo[face]).normalized()
				if normal.x*side<0: normal = -normal
				blade.set_normal(normal)
				for point in [lo[face],hi[face],hi[face+1],lo[face],hi[face+1],lo[face+1]]:
					blade.add_vertex(point)
	kogetsu_blade = blade.commit()

	var shell := _material("ffffff")
	shell.vertex_color_use_as_albedo = true
	shell.vertex_color_is_srgb = true
	shell.metallic = 0.12
	kogetsu_grip = _grip_shell(shell)
	kogetsu_scabbard = _scabbard_shell(shell)
	kogetsu_belt_clip.size = Vector3(0.033,0.021,0.024)
	kogetsu_belt_clip.material = _material("515d71")

# Rings give depth along the sword, half thickness, half height and vertical offset.
static func _grip_shell(material: Material) -> ArrayMesh:
	var pale := Color("bbc4cf")
	var graphite := Color("39404e")
	var cool := Color("8d9caf")
	var rings: Array[Vector4] = [Vector4(-0.155,0,0,0), Vector4(-0.155,0.015,0.018,0), Vector4(-0.151,0.018,0.021,0)]
	var tints: Array[Color] = [cool,pale]
	for j in 7:
		var d := -0.138+0.0215*j
		rings.append_array([Vector4(d,0.018,0.021,0),Vector4(d+0.0013,0.0172,0.020,0),
			Vector4(d+0.0032,0.0172,0.020,0),Vector4(d+0.0044,0.018,0.021,0)])
		tints.append_array([pale,cool,graphite,graphite])
	rings.append_array([Vector4(0.017,0.018,0.021,0),Vector4(0.021,0.017,0.020,0),
		Vector4(0.026,0.019,0.023,-0.001),Vector4(0.030,0.020,0.024,-0.001),
		Vector4(0.098,0.020,0.025,-0.001),Vector4(0.101,0.022,0.027,-0.001),
		Vector4(0.109,0.022,0.027,-0.001),Vector4(0.113,0.014,0.024,-0.003),
		Vector4(0.123,0.011,0.023,-0.003),Vector4(0.123,0,0,-0.003)])
	tints.append_array([pale,graphite,graphite,cool,cool,graphite,Color("b3c0d1"),cool,Color("aab7c4"),graphite])
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_material(material)
	_ring_rows(surface,rings,tints,0.19)
	for side: float in [-1.0,1.0]:
		# A silver keyhole-shaped inlay with a dark pin on each broad flat.
		for inset in 2:
			var half_width := 0.0026 if inset==0 else 0.00145
			surface.set_color(graphite if inset==0 else Color("d3d9e0"))
			var x := side*(0.0201+0.00014*inset)
			for corner in [Vector2(-1,0.030),Vector2(1,0.030),Vector2(1,0.075),Vector2(-1,0.030),Vector2(1,0.075),Vector2(-1,0.075)]:
				surface.add_vertex(Vector3(x,corner.x*half_width,-corner.y))
		_disc(surface,side*0.0203,0.075,0.0063,graphite)
		_disc(surface,side*0.0205,0.075,0.0049,Color("d3d9e0"))
		_disc(surface,side*0.0207,0.075,0.0018,graphite)
		for j in 7: _disc(surface,side*0.0181,-0.145+j*0.0215,0.0016,graphite)
	surface.generate_normals()
	return surface.commit()

static func _disc(surface: SurfaceTool, x: float, depth: float, radius: float, tint: Color) -> void:
	surface.set_color(tint)
	var center := Vector3(x,0,-depth)
	for i in 12:
		surface.add_vertex(center)
		for j: int in [i,i+1]:
			var a := TAU*j/12.0
			surface.add_vertex(center+Vector3(0,sin(a)*radius,cos(a)*radius))

static func _scabbard_shell(material: Material) -> ArrayMesh:
	var graphite := Color("3e4b60")
	var lacquer := Color("8292aa")
	var outer: Array[Vector4] = []
	var inner: Array[Vector4] = []
	for station: Vector3 in BLADE_STATIONS:
		var center := station.z-station.y*0.5
		var height := maxf(station.y*0.5+0.003,0.008)
		var depth := maxf(0,station.x-SHEATH_MOUTH)
		inner.append(Vector4(depth,0.0095,height,center))
		outer.append(Vector4(depth,0.014,height+0.0035,center))
	# The ferrule enters the first centimetre beneath the rim when stowed.
	inner[0] = Vector4(0.0,0.016,0.027,-0.003)
	inner.insert(1,Vector4(0.012,0.016,0.027,-0.003))
	inner.insert(2,Vector4(0.030,0.0095,0.024,-0.0035))
	outer[0] = Vector4(0.0,0.018,0.029,-0.003)
	outer.insert(1,Vector4(0.012,0.018,0.029,-0.003))
	outer.insert(2,Vector4(0.030,0.014,0.0275,-0.0035))
	outer.append_array([Vector4(0.875,0.011,0.009,0.049),Vector4(0.881,0.007,0.005,0.052),Vector4(0.883,0,0,0.053)])
	inner.append(Vector4(0.873,0,0,0.047))
	# Wrap the true interior back to the open mouth and turn the rim outward.
	inner.reverse()
	var rows: Array[Vector4] = inner.duplicate()
	rows.append_array(outer)
	var tints: Array[Color] = []
	for i in inner.size()-1: tints.append(graphite)
	tints.append(Color("bac6d3"))
	for i in outer.size()-1: tints.append(lacquer)
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_material(material)
	_ring_rows(surface,rows,tints)
	# The belt keeper circles the upper casing. Its inner-side clip meets the belt.
	var band: Array[Vector4] = [Vector4(0.038,0.0141,0.0276,-0.0040),Vector4(0.041,0.016,0.0288,-0.0041),
		Vector4(0.070,0.016,0.0287,-0.0047),Vector4(0.073,0.0141,0.0274,-0.0047)]
	_ring_rows(surface,band,[graphite,Color("526074"),graphite])
	surface.generate_normals()
	return surface.commit()

static func _ring_rows(surface: SurfaceTool, rings: Array[Vector4], tints: Array[Color], slope := 0.0) -> void:
	const SIDES := 12
	for row in range(1,rings.size()):
		surface.set_color(tints[row-1])
		for side in SIDES:
			var corners := PackedVector3Array()
			for ring: Vector4 in [rings[row-1],rings[row]]:
				for segment: int in [side,side+1]:
					var angle := TAU*segment/SIDES
					# Broad side flats with bevelled corners like the anime casing.
					var x := clampf(cos(angle)*1.2,-1,1)*ring.y
					var y := clampf(sin(angle)*1.2,-1,1)*ring.z
					corners.append(Vector3(x,ring.w+y,-ring.x+y*slope))
			for index in [0,1,2,2,1,3]:
				surface.add_vertex(corners[index])

static func blade_tint(face: int, depth: float) -> Color:
	return TIP_FACES[face] if depth>=0.918 else STEEL_FACES[face]

static func _blade_section(station: Vector3, side: float) -> PackedVector3Array:
	var w := station.y
	var back := station.z
	var thick := minf(0.0048,w*0.25)
	return PackedVector3Array([Vector3(0,back,-station.x),Vector3(side*thick,back-w*0.13,-station.x),
		Vector3(side*thick*1.14,back-w*0.43,-station.x),Vector3(0,back-w,-station.x)])

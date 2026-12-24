# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted
## Install the new 1F loading bays on an instance of the pinned mall. Older
## recordings still need the original solids, instance slots and damage keys.
const Controls := preload("city_walk_controls.gd")
const LOADS := [
	# X0, Z0, X1, Z1, top in metres. Same order as field/receiving.rs.
	[25.1,-19.55,28.85,-18.35,2.62], [29.0,-19.55,32.75,-18.35,2.62],
	[25.1,-11.65,28.85,-10.45,2.62], [29.0,-11.65,32.75,-10.45,2.62],
	[25.55,-13.20,28.35,-12.02,1.12], [33.68,-18.08,35.90,-16.88,1.28],
]
const CARTON := ["bb8d59","d3ad7a","bd946c","c99965","a97950"]
const STEEL := "375369"
const BEAM := "dc743a"
const YELLOW := "f4bc46"
const HIDDEN := Transform3D(Basis(Vector3(.001,0,0),Vector3(0,.001,0),Vector3(0,0,.001)),Vector3(0,-100,0))
var pieces := []
var rows := []

func install(scene: Node3D) -> bool:
	var solids: Array = scene.get_meta("field_solids").duplicate()
	var spec: Dictionary = scene.get_meta("rupture_bindings").duplicate()
	var owners: Dictionary = spec.owners.duplicate()
	var bindings: Dictionary = scene.get_meta("public_visual_bindings").duplicate()
	var slots := []
	var windows := []
	for i in solids.size():
		var box: AABB = solids[i]
		var center := box.get_center()
		if absf(center.x)>25 and absf(center.x)<36 and absf(center.z+15)<4.1 and box.position.y>=0 and box.end.y<1:
			slots.append(i)
		if Vector3(absf(center.x),center.y,center.z).is_equal_approx(Vector3(23.16,1.43,-18.34)):
			windows.append(i)
	if slots.size()!=2*LOADS.size() or windows.size()!=2: return false
	# The cafe and bakery had different numbers of fixtures. Retire both
	# sets first, then assign six independently destructible loads per wing.
	for i: int in slots+windows:
		var key := Controls._cm(solids[i])
		if not owners.has(key): return false
		for row: Array in owners[key].rows:
			var old: MultiMesh = scene.get_node(row[0]).multimesh
			old.set_instance_transform(row[1],HIDDEN)
		owners.erase(key)
		bindings.erase(key)
	for i: int in windows:
		var side := signf((solids[i] as AABB).position.x)
		var panel := AABB(Vector3(23 if side>0 else -23.32,.32,-20),Vector3(.32,2.22,3.32))
		solids[i] = panel
		rows = []
		_box(panel.get_center(),panel.size,"d2c9b9")
		_box(Vector3(side*23.322,.48,-18.34),Vector3(.01,.32,3.32),"68808a")
		_box(Vector3(side*23.322,.65,-18.34),Vector3(.01,.035,3.32),YELLOW)
		_bind(panel,owners,bindings)
	var index := 0
	for side: int in [-1,1]:
		_clear_door_track(scene,owners,side)
		for j in LOADS.size():
			var load_box: Array = LOADS[j]
			var corner := Vector3(load_box[0] if side>0 else -load_box[2],0,load_box[1])
			var body := AABB(corner,Vector3(load_box[2]-load_box[0],load_box[4],load_box[3]-load_box[1]))
			solids[slots[index]] = body
			index += 1
			rows = []
			if body.size.y>2: _rack(body,j+int(side>0))
			else: _pallet(body)
			_bind(body,owners,bindings)
		# Floor paint stays on the ground when cargo is removed.
		rows = []
		_lane(side)
		# Keep inspection signage visible beside the new racks.
		var wall := AABB(Vector3(23.32 if side>0 else -37.68,0,-20),Vector3(14.36,3.4,.26))
		var rec: Dictionary = owners[Controls._cm(wall)].duplicate()
		rec.rows = rec.rows.duplicate(true)
		for row: Array in rec.rows:
			if row[0]==^"Stock" and row[2].origin.y>1:
				row[2].origin.x = side*35.22
				scene.get_node(row[0]).multimesh.set_instance_transform(row[1],row[2])
		for path: NodePath in rec.labels: scene.get_node(path).position.x = side*35.22
		owners[Controls._cm(wall)] = rec
	spec.owners = owners
	scene.set_meta("field_solids",solids)
	scene.set_meta("rupture_bindings",spec)
	scene.set_meta("public_visual_bindings",bindings)
	var draw := MultiMeshInstance3D.new()
	draw.name = "Receiving"
	var stock := scene.get_node("Stock") as MultiMeshInstance3D
	draw.material_override = stock.material_override
	draw.layers = stock.layers
	draw.cast_shadow = stock.cast_shadow
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.mesh = stock.multimesh.mesh
	batch.instance_count = pieces.size()
	for row: Array in pieces:
		batch.set_instance_transform(row[1],row[2])
		batch.set_instance_color(row[1],row[3])
	draw.multimesh = batch
	scene.add_child(draw)
	return _doors(scene)

func _bind(body: AABB, owners: Dictionary, bindings: Dictionary) -> void:
	var key := Controls._cm(body)
	owners[key] = {"body":body,"rows":rows,"panes":{},"labels":[]}
	bindings[key] = {^"Receiving":PackedInt32Array(range(pieces.size()-rows.size(),pieces.size()))}

func _clear_door_track(scene: Node3D, owners: Dictionary, side: int) -> void:
	# The open leaf covers half the old sign. Fit the board on the fixed jamb.
	var wall := AABB(Vector3(23 if side>0 else -23.32,0,-13.32),Vector3(.32,2.54,3.32))
	var key := Controls._cm(wall)
	var rec: Dictionary = owners[key].duplicate(true)
	for row: Array in rec.rows:
		if row[0]!=^"Stock": continue
		row[2].origin.z = -10.86
		row[2].basis.x = row[2].basis.x.normalized()*1.42
		scene.get_node(row[0]).multimesh.set_instance_transform(row[1],row[2])
	for path: NodePath in rec.labels: scene.get_node(path).position.z = -10.86
	owners[key] = rec

func _service_opening(p: Vector3) -> bool:
	return p.y<3 and absf(p.z+15)<5 and (is_equal_approx(absf(p.x),22.95) or is_equal_approx(absf(p.x),37.84))

func _doors(scene: Node3D) -> bool:
	var doors: Dictionary = scene.get_meta("door_visual_bindings").duplicate(true)
	var leaves := []
	for group: Array in doors.values():
		for leaf: Dictionary in group:
			var p: Vector3 = leaf.opening.get_center()
			if not _service_opening(p): continue
			leaf.camera_key = "%s.%s"%[leaf.path,leaf.slot]
			if leaf.path==^"Doors_shutter": continue
			if leaf.path==^"Doors_retail":
				# Match the worker's 20 mm overlap at each jamb. The two
				# leading edges still meet at -15 and slide back 1.64 m.
				var closed: Transform3D = leaf.closed
				closed.origin.x = signf(p.x)*22.968
				closed.basis.x = closed.basis.x.normalized()*1.70
				closed.origin.z = -15-closed.basis.x.z
				leaf.closed = closed
				leaf.opened = closed.translated(-closed.basis.x.normalized()*1.64)
			scene.get_node(leaf.path).multimesh.set_instance_transform(leaf.slot,HIDDEN)
			leaf.path = ^"Doors_steel"
			leaf.slot = leaves.size()
			leaves.append(leaf)
	if leaves.size()!=6: return false
	var draw := MultiMeshInstance3D.new()
	draw.name = "Doors_steel"
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = _steel_leaf()
	batch.instance_count = leaves.size()
	for leaf: Dictionary in leaves: batch.set_instance_transform(leaf.slot,leaf.closed)
	draw.multimesh = batch
	scene.add_child(draw)
	scene.set_meta("door_visual_bindings",doors)
	var fixed := []
	for panel: Array in scene.get_meta("camera_panels"):
		if not _service_opening(panel[0].get_center()): fixed.append(panel)
	scene.set_meta("camera_panels",fixed)
	return true

# Poses scale width and height from the bottom hinge. Depth stays in metres.
func _steel_leaf() -> ArrayMesh:
	var parts := [
		[Vector3(.5,.5,0),Vector3(1,1,.064),"30434e"],
		[Vector3(.5,.50,0),Vector3(.969,.975,.066),"788f9a"],
		[Vector3(.5,.103,0),Vector3(.967,.173,.070),"adb9bd"],
		[Vector3(.5,.614,0),Vector3(.966,.043,.069),STEEL],
		[Vector3(.5,.614,0),Vector3(.966,.021,.071),YELLOW],
		[Vector3(.875,.444,0),Vector3(.074,.172,.070),"30434e"],
		[Vector3(.875,.444,0),Vector3(.024,.145,.082),"d0dadc"],
	]
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = .54
	mat.metallic = .18
	var cube := BoxMesh.new().get_mesh_arrays()
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_material(mat)
	for part: Array in parts:
		surface.set_color(Color(part[2]))
		for i: int in cube[Mesh.ARRAY_INDEX]:
			surface.set_normal(cube[Mesh.ARRAY_NORMAL][i])
			surface.add_vertex(part[0]+cube[Mesh.ARRAY_VERTEX][i]*part[1])
	surface.index()
	return surface.commit()

func _box(at: Vector3, size: Vector3, tint: String, rotation := Vector3.ZERO) -> void:
	var pose := Transform3D(Basis.from_euler(rotation).scaled_local(size),at)
	var row := [^"Receiving",pieces.size(),pose,Color(tint)]
	rows.append(row)
	pieces.append(row)

func _rack(body: AABB, variant: int) -> void:
	var c := body.get_center()
	var span := body.size.x
	var depth := body.size.z
	var h := body.size.y
	for dx: float in [-1,1]:
		for dz: float in [-1,1]:
			var at := c+Vector3(dx*(span-.09)*.5,0,dz*(depth-.09)*.5)
			_box(at+Vector3.UP*.17,Vector3(.09,h-.34,.09),STEEL)
			_box(Vector3(at.x,.17,at.z),Vector3(.09,.34,.09),YELLOW)
		for level in 3:
			var brace := c+Vector3(dx*(span*.5-.018),.53+.82*level-c.y,0)
			var tilt := atan2(.82,depth-.09)*(1 if level%2 else -1)
			_box(brace,Vector3(.032,.052,Vector2(.82,depth-.09).length()),"607884",Vector3(tilt,0,0))
	for tier in 4:
		var y := h-.059 if tier==3 else .12+tier*.82
		_box(Vector3(c.x,y,c.z),Vector3(span-.10,.095,depth),BEAM)
		_box(Vector3(c.x,y+.04,c.z),Vector3(span-.18,.038,depth-.09),"9a9f9c")
		if tier==3: break
		var count := 4+(tier+variant)%3
		var width := (span-.22)/count
		for i in count:
			var at := Vector3(body.position.x+.11+width*(i+.5),y+.06,c.z)
			var hue := (i+2*tier+variant)%5
			if (tier+variant)%4==2:
				_tote(at,Vector3(width-.028,.68,depth-.17),i%2)
			else:
				_carton(at,Vector3(width-.024,.68-.018*(hue%3),depth-.16),hue)

func _pallet(body: AABB) -> void:
	var c := body.get_center()
	var w := body.size.x*.5-.035
	for i in 2:
		var x := c.x+(i-.5)*body.size.x*.5
		for dx: float in [-1,0,1]:
			_box(Vector3(x+dx*(w-.12)*.5,.07,c.z),Vector3(.115,.14,body.size.z),"846142")
		_box(Vector3(x,.15,c.z),Vector3(w,.045,body.size.z),"bc9462")
		var h := (body.size.y-.18)*.5
		for level in 2:
			for j in 2:
				var at := Vector3(x+(j-.5)*w*.5,.18+level*h,c.z)
				_carton(at,Vector3(w*.5-.018,h-.012,body.size.z-.055),(i+2*level+j)%5)
		for dz: float in [-.32,.32]:
			var strap := Vector3(x,body.size.y*.5,c.z+dz)
			_box(strap+Vector3.UP*(body.size.y*.5-.006),Vector3(w,.012,.043),"385a5d")
			for dx: float in [-1,1]:
				_box(strap+Vector3.RIGHT*dx*(w*.5-.006),Vector3(.012,body.size.y,.043),"385a5d")

func _carton(base: Vector3, size: Vector3, hue: int) -> void:
	_box(base+Vector3.UP*size.y*.5,size,CARTON[hue])
	_box(base+Vector3.UP*(size.y+.002),Vector3(.071,.004,size.z),"e7c38c")
	for dz: float in [-1,1]:
		var face := base+Vector3(0,size.y,dz*(size.z*.5+.003))
		_box(face-Vector3.UP*.054,Vector3(.071,.108,.006),"e7c38c")
		var label := face+Vector3(size.x*.18,-size.y*.55,0)
		_box(label,Vector3(.19,.128,.008),"efe6ce")
		_box(label+Vector3(0,.012,dz*.006),Vector3(.13,.04,.006),"55504b")

func _tote(base: Vector3, size: Vector3, variant: int) -> void:
	_box(base+Vector3.UP*size.y*.5,size,"547987" if variant else "688b90")
	_box(base+Vector3.UP*size.y,Vector3(size.x+.022,.056,size.z+.022),"34515d")
	for dz: float in [-1,1]:
		_box(base+Vector3(0,size.y-.11,dz*size.z*.5),Vector3(.21,.056,.012),"263e4c")

func _lane(side: int) -> void:
	# Keep the turning area on the staff-door side clear of stored goods.
	for z: float in [-16.4,-13.6]:
		_box(Vector3(side*30.5,.025,z),Vector3(14.3,.009,.095),YELLOW)
	for x: float in [24.2,30.5,36.75]:
		for sign_z: float in [-1,1]:
			_box(Vector3(side*x,.025,-15+sign_z*.24),Vector3(.095,.008,.64),YELLOW,Vector3(0,sign_z*side*.72,0))
	for x: float in [25.12,28.77,33.28,36.28]:
		var z := -12.5 if x<30 else -17.96
		_box(Vector3(side*x,.025,z),Vector3(.07,.009,1.6),"e9e3cc")

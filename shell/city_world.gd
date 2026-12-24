# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted
# The lasting changes to the field that the server has shown this seat:
# terrain broken by Triggers. Each arrives once on the seat's world
# feed. Collision for the seat's own prediction, camera and reticle changes
# with it, and frozen's own presenter draws it. Nothing here is sent back.

const Rupture := preload("res://shell/city_rupture.gd")

var scenery: Node3D
var geometry: RefCounted
var rupture: RefCounted
var bindings := {}  # Authored solid (centimetre key) -> scenery batch -> its instance slots.
var hidden := {}    # Batch path -> slot -> the transform it had, for a rematch.
var seen := {}      # Change ids applied.
var cue := Callable()  # The field's sounds at a place, while what is shown is happening now.
var told_at := -INF  # When what is told now happened, on the match clock; long ago while a field or a seek is catching up.
var heard := {}     # Cue -> the clock when it last sounded: one blast makes many changes, and one sound.

# What frozen falling_scenery_art.gd::sync asks of the match (RankStage), answered
# from the worker's latest pose of each falling tree or pole.
class Falling extends RefCounted:
	var falls := {}           # Body -> {"age","duration"}: frozen stops posing a shaft at rest.
	var support_cables := {}  # Cables arrive as items of their own.
	var poses := {}           # Body -> [from, to, arrival]: eased over one view period.
	var clock := 0.0
	var moving := {}          # Bodies told to move since they last came to rest.

	func ensure(body: AABB) -> void:
		if not poses.has(body): poses[body] = [Transform3D.IDENTITY,Transform3D.IDENTITY,clock]
		falls[body] = {"age":0.0,"duration":0.6}

	func pose(body: AABB, to: Transform3D) -> void:
		poses[body] = [fall_transform(body) if poses.has(body) else to,to,clock]
		moving[body] = true
		falls[body] = {"age":0.0,"duration":0.6}

	func fall_transform(body: AABB, _ahead := 0.0) -> Transform3D:
		var entry: Array = poses[body]
		return (entry[0] as Transform3D).interpolate_with(entry[1],clampf((clock-float(entry[2]))/0.05,0.0,1.0))

	# The bodies that have just come to rest: the worker poses each on every view while it falls.
	func advance(dt: float) -> Array:
		clock += dt
		for state: Dictionary in falls.values(): state.age += dt
		var landed := moving.keys().filter(func(body: AABB) -> bool: return falls[body].age>0.2)
		for body: AABB in landed: moving.erase(body)
		return landed

var stage := Falling.new()
var wires: MultiMesh
var wire_rest := {}        # Instance slot -> transform at rest.
var door_rows := {}        # Leaf index -> the scenery leaves it can be (door_visual_bindings).
var door_found := {}       # "door.leaf" -> its scenery leaf.
var door_rest := {}        # Batch path -> slot -> transform at rest.
var ice: MeshInstance3D
var ice_rest: Image
var ice_holes_image: Image
var ice_mask: ImageTexture
var ice_stored: Texture2D  # The baked mask, put back at reset.
var ice_holes := 0         # Floes broken out of the sheet so far.
var ice_gaps: Array[PackedVector2Array] = []  # Their triangles, seen from above.

func bind(field: Node3D, public_geometry: RefCounted) -> void:
	scenery = field
	geometry = public_geometry
	bindings = field.get_meta("public_visual_bindings",{})
	door_rows = field.get_meta("door_visual_bindings",{})
	geometry.bind_doors(door_rows)
	_closed_leaves()
	var lines := field.get_node_or_null("PowerLines") as MultiMeshInstance3D
	if lines: wires = lines.multimesh
	ice = field.get_node_or_null("River ice") as MeshInstance3D
	rupture = Rupture.new()
	rupture.falling = stage.ensure
	rupture.bind(field,public_geometry)

# On the audience feed there is no packet until a leaf first moves.
func _closed_leaves() -> void:
	for group: Array in door_rows.values():
		for row: Dictionary in group:
			if not row.has("camera_key"): continue
			var pose: Transform3D = row.closed
			geometry.set_leaf(row.camera_key,pose.origin,pose.origin+pose.basis.x,pose.basis.y.length(),false,true)

# A rematch or a rejoin builds its field from the same scene resources, whose
# shared meshes this match edited in place. Put everything back, as frozen
# does on Battle.field_restored.
func reset() -> void:
	rupture.reset()
	for path: NodePath in hidden:
		var batch := scenery.get_node_or_null(path) as MultiMeshInstance3D
		if batch:
			for slot: int in hidden[path]: batch.multimesh.set_instance_transform(slot,hidden[path][slot])
	hidden.clear()
	for slot: int in wire_rest: wires.set_instance_transform(slot,wire_rest[slot])
	wire_rest.clear()
	for path: NodePath in door_rest:
		var leaves := scenery.get_node_or_null(path) as MultiMeshInstance3D
		if leaves:
			for slot: int in door_rest[path]: leaves.multimesh.set_instance_transform(slot,door_rest[path][slot])
	door_rest.clear()
	door_found.clear()
	geometry.door_leaves.clear()
	geometry.bind_doors(door_rows)
	_closed_leaves()
	if ice_mask:
		(ice.material_override as ShaderMaterial).set_shader_parameter("holes",ice_stored)
		ice_mask = null
	ice_holes = 0
	ice_gaps.clear()
	stage = Falling.new()
	rupture.falling = stage.ensure
	seen.clear()

# Each frame: frozen main.gd calls view.rupture.supports.sync(battle.rank_stage).
# `now` is the match clock of the picture, for the vehicles an Escudo has thrown.
func advance(dt: float, now: float) -> void:
	for at: Vector3 in rupture.fly(now): _sound("support_land",at)
	for body: AABB in stage.advance(dt): _sound("support_land",stage.fall_transform(body)*body.get_center())
	if rupture.original: rupture.original.supports.sync(stage)

func _sound(kind: String, at: Vector3) -> void:
	if not cue.is_valid() or stage.clock-float(heard.get(kind,-1.0))<0.05: return
	heard[kind] = stage.clock
	cue.call(kind,at)

# Frozen battle.gd::_apply_field_damage and shatter_windows: glass, then the wall.
func _sound_of_damage(op: Dictionary) -> void:
	var at := _point(op.point_mm)
	var glass: bool = op.op=="pane" or op.op=="ruined" and op.kind=="glass" or op.op=="face" and not op.lost.is_empty()
	if glass: _sound("pane_break",at)
	if op.op=="destroyed" or op.op=="ruined" and op.kind!="glass" or op.op=="face" and not op.opened_m.is_empty(): _sound("breach",at)

static func _point(v: Array) -> Vector3:
	return Vector3(v[0],v[2],v[1])/1000.0

static func _numbers(v: Variant, n: int) -> bool:
	if not v is Array or v.size() != n: return false
	for x: Variant in v:
		if typeof(x) not in [TYPE_INT,TYPE_FLOAT] or absf(float(x)) > 2147483647: return false
	return true

# ["shaft", {id, owner, base, tip, radius, pivot, parts}]: the upper part of a
# felled tree or pole, from its cut (pivot) to its tip, as the worker has it now.
func shaft(d: Dictionary) -> void:
	if not _numbers(d.get("owner"),6) or not _numbers(d.get("base"),3) or not _numbers(d.get("tip"),3) or not _numbers(d.get("pivot"),3): return
	var rec: Dictionary = rupture.owners.get(geometry._key(d.owner),{})
	var base := _point(d.base)
	var tip := _point(d.tip)
	if rec.is_empty() or base.is_equal_approx(tip): return
	var turn := Basis(Quaternion(Vector3.UP,base.direction_to(tip)))
	stage.pose(rec.body,Transform3D(turn,base-turn*_point(d.pivot)))

# ["cable", {id, points, width}]: a power line between two poles, as it hangs now.
func cable(d: Dictionary) -> void:
	if not wires or not d.get("points") is Array or d.points.size() < 2 or not _numbers([d.get("id"),d.get("width")],2): return
	var segments: int = d.points.size()-1
	var first := int(d.id)*segments
	if first < 0 or first+segments > wires.instance_count: return
	var art: Script = load("res://battle_frontend/falling_scenery_art.gd")
	for i in segments:
		if not _numbers(d.points[i],3) or not _numbers(d.points[i+1],3): return
		if not wire_rest.has(first+i): wire_rest[first+i] = wires.get_instance_transform(first+i)
		wires.set_instance_transform(first+i,art.cable_segment(_point(d.points[i]),_point(d.points[i+1]),float(d.width)/1000.0))

# ["door", {id, leaf, a, b, height, broken}]: one leaf's sill, end to end, as
# the worker has it. The scenery leaf that fits it is posed between its authored
# closed and open poses; a broken leaf is gone.
func door(d: Dictionary) -> void:
	if not _numbers(d.get("a"),3) or not _numbers(d.get("b"),3) or not _numbers([d.get("id"),d.get("leaf"),d.get("height")],3): return
	var key := "%d.%d" % [int(d.id),int(d.leaf)]
	var a := _point(d.a)
	var b := _point(d.b)
	var known := door_found.has(key)
	var rows: Array = [door_found[key]] if known else door_rows.get(int(d.leaf),[])
	var fit := {}
	var pose := Transform3D.IDENTITY
	for row: Dictionary in rows:
		var batch := scenery.get_node_or_null(row.path) as MultiMeshInstance3D
		if not batch: continue
		var tried := _leaf_pose(row,batch.to_local(a),batch.to_local(b))
		if not (known and d.get("broken") == true):
			# One leaf only may fit the reported sill, to the millimetres of the wire.
			if batch.to_global(tried.origin).distance_to(a) > 0.005 or batch.to_global(tried.origin+tried.basis.x).distance_to(b) > 0.005: continue
			if absf((batch.global_transform.basis*tried.basis.y).length()-float(d.height)/1000.0) > 0.005: continue
		if not fit.is_empty(): return
		fit = row
		pose = tried
	geometry.set_leaf(fit.get("camera_key",key),a,b,float(d.height)/1000.0,d.get("broken")==true,fit.has("camera_key"))
	if fit.is_empty(): return
	door_found[key] = fit
	var leaves := scenery.get_node(fit.path) as MultiMeshInstance3D
	geometry.set_door(fit.opening,int(d.leaf),_leaf_amount(fit,leaves.to_local(a),leaves.to_local(b)),d.get("broken") == true)
	if d.get("broken") == true: pose.basis = Basis.from_scale(Vector3.ONE*0.0001)
	var target := leaves.multimesh
	if not door_rest.has(fit.path): door_rest[fit.path] = {}
	if not door_rest[fit.path].has(int(fit.slot)): door_rest[fit.path][int(fit.slot)] = target.get_instance_transform(int(fit.slot))
	target.set_instance_transform(int(fit.slot),pose)

# How far open a leaf stands (the worker's door amount): the sill travels for a
# sliding or rolling leaf; its direction turns for a hinged one.
static func _leaf_amount(row: Dictionary, a: Vector3, b: Vector3) -> float:
	var closed: Transform3D = row.closed
	var travel := (row.opened as Transform3D).origin-closed.origin
	var swing := float(row.swing)
	if not travel.is_zero_approx():
		return clampf((a-closed.origin).dot(travel)/travel.length_squared(),0.0,1.0)
	if swing != 0.0 and not a.is_equal_approx(b):
		return clampf(closed.basis.x.signed_angle_to(b-a,Vector3.UP)/swing,0.0,1.0)
	return 0.0

static func _leaf_pose(row: Dictionary, a: Vector3, b: Vector3) -> Transform3D:
	var closed: Transform3D = row.closed
	var opened: Transform3D = row.opened
	var travel := opened.origin-closed.origin
	var swing := float(row.swing)
	var fraction := _leaf_amount(row,a,b)
	var basis := closed.basis
	if swing != 0.0: basis = Basis(Vector3.UP,swing*fraction)*basis
	else: basis.y = closed.basis.y.lerp(opened.basis.y,fraction)  # A shutter keeps its authored top as its sill rises.
	return Transform3D(basis,closed.origin+travel*fraction)

# Frozen river_ice.gd::intact, for what a swimmer is told: whole ice lies over this point.
func iced(p := Vector2.INF) -> bool:
	if not ice or not ice.is_visible_in_tree(): return false
	return not p.is_finite() or not ice_gaps.any(func(gap: PackedVector2Array) -> bool:
		return Geometry2D.point_is_inside_triangle(p,gap[0],gap[1],gap[2]))

# Frozen river_ice_art.gd::fracture: the floes inside the broken outline leave
# the sheet's mask and burst into shards.
func _break_ice(outline: Array, point: Vector3) -> void:
	if not ice or outline.size() < 3: return
	var polygon := PackedVector2Array()
	for p: Variant in outline:
		if not _numbers(p,2): return
		polygon.append(Vector2(p[0],p[1])/1000.0)
	var paint := ice.material_override as ShaderMaterial
	if not paint: return
	if not ice_mask:
		# The baked sheet carries its mask as a stored texture; frozen paints a live one.
		var stored := paint.get_shader_parameter("holes") as Texture2D
		if not stored: return
		ice_stored = stored
		ice_rest = stored.get_image()
		if ice_rest.is_compressed(): ice_rest.decompress()
		ice_rest.convert(Image.FORMAT_R8)
		ice_holes_image = ice_rest.duplicate()
		ice_mask = ImageTexture.create_from_image(ice_holes_image)
		paint.set_shader_parameter("holes",ice_mask)
	var holes := ice_holes_image
	var mask := ice_mask
	# Each of the sheet's triangles carries its floe's cell in UV2 (river_ice_art.gd::_build).
	var arrays := ice.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var cells: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var broken := {}
	for i in range(0,indices.size(),3):
		var centre := (vertices[indices[i]]+vertices[indices[i+1]]+vertices[indices[i+2]])/3.0
		if not Geometry2D.is_point_in_polygon(Vector2(centre.x,centre.z),polygon): continue
		ice_gaps.append(PackedVector2Array([0,1,2].map(func(k: int) -> Vector2:
			return Vector2(vertices[indices[i+k]].x,vertices[indices[i+k]].z))))
		var cell := Vector2i((cells[indices[i]]*Vector2(holes.get_size())).floor())
		if not broken.has(cell): broken[cell] = AABB(vertices[indices[i]],Vector3.ZERO)
		for k in 3: broken[cell] = (broken[cell] as AABB).expand(vertices[indices[i+k]])
	if broken.is_empty(): return
	_sound("ice_crack",point)
	for cell: Vector2i in broken: holes.set_pixelv(cell,Color.WHITE)
	mask.update(holes)
	ice_holes += broken.size()
	var shards := PrismMesh.new()
	var ink := StandardMaterial3D.new()
	ink.vertex_color_use_as_albedo = true
	ink.roughness = 0.20
	for cell: Vector2i in broken:
		var burst: Node3D = load("res://battle_frontend/field_fragments.gd").new()
		burst.launch({"body":broken[cell],"kind":"ice"},point,shards,ink)
		ice.add_child(burst)
		ice.get_tree().create_timer(burst.duration+0.1).timeout.connect(burst.queue_free)

# ["change", {id, removed, cover_keys, rubble, ice, rupture?}]
func change(c: Dictionary, ruined := {}) -> void:
	if not _valid(c) or seen.has(int(c.id)): return
	seen[int(c.id)] = true
	geometry.change(c.removed,c.cover_keys,c.rubble)
	if not c.ice.is_empty():
		var at: Vector2 = Vector2.ZERO
		for p: Variant in c.ice:
			if _numbers(p,2): at += Vector2(p[0],p[1])/1000.0/c.ice.size()
		_break_ice(c.ice,Vector3(at.x,ice.position.y if ice else 0.0,at.y))
	var roof: Variant = c.get("roof")
	if roof is Array and roof.size() == 2 and _boxes([roof[0]],1) and _boxes(roof[1],4096): geometry.cut_roof(roof[0],roof[1])
	var vault: Variant = c.get("vault")
	if vault is Array and vault.size() == 2 and typeof(vault[0]) in [TYPE_INT,TYPE_FLOAT] and _boxes(vault[1],8192):
		# All the openings this unit now has: the seat's own vaults are predicted from them.
		var panes: Array[AABB] = []
		for row: Array in vault[1]:
			var low := Vector3(row[0],row[4],row[1])/1000.0
			panes.append(AABB(low,Vector3(row[2],row[5],row[3])/1000.0-low))
		geometry.vaults[int(vault[0])] = panes
	# Frozen's presenter owns what it can draw: a pane, a breached or ruined
	# building, wear. Anything else that was removed simply leaves the scene.
	# A seek across a collapse still needs every collision delta, but a
	# breached wall rebuilt only to be destroyed in this draw is invisible.
	var op: Variant = c.get("rupture")
	if op is Dictionary and op.get("op")=="face" and ruined.has(op.get("owner")): return
	if rupture.change(c,told_at):
		_sound_of_damage(op)
		return
	if rupture.owns_facade_change(c): return
	for key: Array in c.cover_keys:
		var batches: Dictionary = bindings.get(geometry._key(key),{})
		for path: NodePath in batches:
			var batch := scenery.get_node_or_null(path) as MultiMeshInstance3D
			if not batch: continue
			if not hidden.has(path): hidden[path] = {}
			for slot: int in batches[path]:
				if not hidden[path].has(slot): hidden[path][slot] = batch.multimesh.get_instance_transform(slot)
				batch.multimesh.set_instance_transform(slot,Transform3D(Basis.from_scale(Vector3.ONE*0.0001),Vector3.DOWN*100))

static func _boxes(rows: Variant, limit: int) -> bool:
	if not rows is Array or rows.size() > limit: return false
	for row: Variant in rows:
		if not row is Array or row.size() != 6: return false
		for n: Variant in row:
			if typeof(n) not in [TYPE_INT,TYPE_FLOAT] or absf(float(n)) > 2147483647 or float(n) != floorf(float(n)): return false
	return true

func _valid(c: Dictionary) -> bool:
	return typeof(c.get("id")) in [TYPE_INT,TYPE_FLOAT] and _boxes(c.get("removed"),8192) and _boxes(c.get("cover_keys"),8192) \
		and _boxes(c.get("rubble"),8192) and c.removed.size() == c.cover_keys.size() and c.get("ice") is Array

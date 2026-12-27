# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted
# Terrain damage as frozen draws it: the worker's disclosed change, checked,
# becomes the `unit` that frozen field_rupture.gd::update is given by
# Battle.structure_hit. The baked scene itself has no damage scripts.
# (The same for every field.)
const PRESENTER := "res://battle_frontend/field_rupture.gd"
const Quiet := preload("res://shell/city_quiet_node.gd")
const Rooms := preload("res://shell/city_rooms.gd")
var original
var owners := {}
var glass: MultiMesh
var changed_slots := {}
var last_wear := {}
var geometry: RefCounted
var detailed := false
var facade_owners := {}
var facade_pieces := {}
var last_detail := {}
var holes := {}
var missing_glass := {}
var rooms: Rooms  # The furniture and inner walls near the eye.
var struck := Callable()  # Told what each change did to its thing: worn, thrown or down (cover_marks.gd).
var falling := Callable()  # Told each body that starts to fall, before frozen's art takes it.
# Vehicles an Escudo threw clear, by authored body: the change that said so and how far from the
# authored place the vehicle now stands. `flights` holds the throws still being drawn.
var thrown := {}
var flights := {}
var ruined := {}
var cars := {}  # Of a carport thrown empty: the box of the car under it, as authored.
var listed: Array[AABB] = []  # The places added to frozen's tables for them.
const THROW_SECONDS := 0.55
const THROW_HOP := 0.7
const THROW_TILT := 0.22

func bind(field: Node3D, public_geometry: RefCounted) -> void:
	rooms = Rooms.new()
	rooms.name = "RoomFittings"
	field.add_child(rooms)
	rooms.setup(field,Rooms.list_of(field))
	var spec: Dictionary = field.get_meta("rupture_bindings", {})
	if spec.get("version") not in [1,2]: return
	detailed = spec.version == 2
	if not ResourceLoader.exists(PRESENTER): return
	owners = spec.owners
	var rows := {}
	var windows := {}
	var signs := {}
	for rec: Dictionary in owners.values():
		var body: AABB = rec.body
		rows[body] = []
		for row: Array in rec.rows:
			var batch := field.get_node(row[0]) as MultiMeshInstance3D
			var entry := row.duplicate()
			entry[0] = batch.multimesh
			rows[body].append(entry)
			if row[0] == NodePath("Facade") and row.size() == 4: facade_owners[body] = true
		windows[body] = {}
		for pane: Array in rec.panes.values(): windows[body][pane[0]] = pane[1]
		signs[body] = []
		for path: NodePath in rec.labels: signs[body].append(field.get_node(path))
	field.set_meta("structure_instances",rows)
	field.set_meta("window_glazing",windows)
	field.set_meta("structure_signs",signs)
	var glazing := field.get_node_or_null("Glazing") as MultiMeshInstance3D
	if glazing: glass = glazing.multimesh
	geometry = public_geometry
	# The frozen presenter also calls this stripped script.
	var lights := field.get_node_or_null("ShopLights")
	if lights and lights.get_script() == null: lights.set_script(Quiet)
	original = load(PRESENTER).new(field,_landing,_terrain)

func _key(box: Array) -> String:
	return "%d,%d,%d,%d,%d,%d" % box

func owns_facade_change(c: Dictionary) -> bool:
	# Collision for an observed building can arrive before its visible art.
	# Keep those pieces in the movement index without drawing proxy boxes.
	var authored := false
	for key: Array in c.cover_keys:
		var k := _key(key)
		var rec: Dictionary = owners.get(k,{})
		if (not rec.is_empty() and facade_owners.has(rec.body)) or facade_pieces.has(k):
			authored = true
	if authored:
		for box: Array in c.rubble:
			var cm := []
			for mm in box: cm.append(roundi(float(mm)/10.0))
			facade_pieces[_key(cm)] = true
	return authored

# Where frozen's debris comes to rest: the street, or the highest surface under the point.
func _terrain(p: Vector3) -> float:
	return geometry.street(p.z)

func _landing(p: Vector3) -> float:
	return geometry.surface_below(p)

func _numbers(v: Variant, n: int, integral := false) -> bool:
	if not v is Array or v.size() != n: return false
	for x in v:
		if typeof(x) not in [TYPE_INT,TYPE_FLOAT] or not is_finite(float(x)): return false
		if absf(float(x)) > 2147483647 or (integral and float(x) != floorf(float(x))): return false
	return true

func _boxes(v: Variant, out: Array[AABB]) -> bool:
	if not v is Array or v.size() > 8192: return false
	for b in v:
		if not _numbers(b,6): return false
		var lo := Vector3(b[0],b[4],b[1])
		var hi := Vector3(b[2],b[5],b[3])
		if hi.x <= lo.x or hi.y <= lo.y or hi.z <= lo.z: return false
		out.append(AABB(lo,hi-lo))
	return true

# Where a unit stands now, for frozen's art of its damage.
func _standing(body: AABB) -> AABB:
	return AABB(body.position+thrown[body][1],body.size) if thrown.has(body) and not cars.has(body) else body

func _place(body: AABB, carried: Transform3D) -> void:
	for entry: Array in original.field.get_meta("structure_instances")[body]:
		if cars.has(body) and not cars[body].grow(0.12).has_point(entry[2].origin): continue
		entry[0].set_instance_transform(entry[1],carried*entry[2])

# A thrown vehicle `u` of its way through the air: the side that was struck lifts.
static func _in_flight(body: AABB, from: Vector3, to: Vector3, u: float) -> Transform3D:
	var arc := 4.0*u*(1.0-u)
	var across := Vector3.UP.cross((to-from).slide(Vector3.UP)).normalized()
	var tilt := Basis(across,THROW_TILT*arc) if across.is_normalized() else Basis.IDENTITY
	var middle := body.get_center()
	return Transform3D(tilt,from.lerp(to,u)+Vector3.UP*THROW_HOP*arc+middle-tilt*middle)

# Each frame, with the match clock of the picture. Returns where vehicles have just landed.
func fly(now: float) -> Array[Vector3]:
	var landed: Array[Vector3] = []
	for body: AABB in flights.keys():
		var flight: Dictionary = flights[body]
		var u := maxf(0.0,(now-flight.began)/THROW_SECONDS)
		if u<1.0:
			flight.drawn = true
			_place(body,_in_flight(cars.get(body,body),flight.from,thrown[body][1],u))
			continue
		flights.erase(body)
		_place(body,Transform3D(Basis.IDENTITY,thrown[body][1]))
		if not flight.has("drawn"): continue
		var car: AABB = cars.get(body,body)
		var at := AABB(car.position+thrown[body][1],car.size)
		var foot := at.get_center()-Vector3.UP*at.size.y*0.5
		landed.append(foot)
		if DisplayServer.get_name()!="headless": original._dust(at,foot,false,"vehicle")
	return landed

# `began`: when what the change tells happened, on the match clock; long ago if it is not said.
func change(c: Dictionary, began := -INF) -> bool:
	if not original: return false
	if c.get("interior",false) or int(c.id) < 0: return false
	var payload: Variant = c.get("rupture")
	if not payload is Dictionary: return false
	var op: Dictionary = payload
	if op.get("v") != 1 or not _numbers(op.get("owner"),6,true) or not _numbers(op.get("point_mm"),3,true): return false
	if not op.get("kind") is String or not op.get("op") is String: return false
	var rec: Dictionary = owners.get(_key(op.owner),{})
	if rec.is_empty(): return false
	var unit := {"body":_standing(rec.body),"kind":op.kind}
	var p: Array = op.point_mm
	var point := Vector3(p[0],p[2],p[1])/1000.0
	var body: AABB = rec.body
	match op.op:
		"face", "destroyed":
			if not detailed or not facade_owners.has(body): return false
			# A round strikes the building itself; a Meteor detonates just off the
			# wall or somewhere inside its 6 m reach.
			if not body.grow(8.0).has_point(point): return false
			if op.op == "destroyed":
				if op.kind not in ["house","shop","building"]: return false
				var rubble: Array[AABB] = []
				if not _boxes(op.get("rubble_m"),rubble) or rubble.size() != c.rubble.size(): return false
				for i in rubble.size():
					var r := rubble[i]
					var wire: Array = c.rubble[i]
					if not _numbers(wire,6,true): return false
					var low := Vector3(wire[0],wire[4],wire[1])/1000.0
					var high := Vector3(wire[2],wire[5],wire[3])/1000.0
					if low.distance_to(r.position)>0.001 or high.distance_to(r.end)>0.001: return false
				unit.ruined = true
				unit.rubble = rubble
				rooms.destroy(body)
			else:
				if op.get("prev") != last_detail.get(body,-1): return false
				var opened: Array[AABB] = []
				var shell: Array[AABB] = []
				var pieces: Array[AABB] = []
				var fittings: Array[AABB] = []
				if not _boxes(op.get("opened_m"),opened): return false
				if not _boxes(op.get("furniture_m",[]),fittings): return false
				if not _boxes(op.get("shell_m"),shell) or not _boxes(op.get("equipment_m"),pieces): return false
				if not op.get("lost") is Array: return false
				var lost: Array = []
				for key in op.lost:
					if not _numbers(key,6,true) or not glass: return false
					var pane: Array = rec.panes.get(_key(key),[])
					if pane.is_empty(): return false
					lost.append(pane)
				if not missing_glass.has(body): missing_glass[body] = {}
				for pane: Array in lost:
					missing_glass[body][pane[0]] = true
					changed_slots[pane[1]] = pane[2]
				rooms.remove(body,fittings)
				last_detail[body] = int(c.id)
				# Glazing and free-standing items can change without opening
				# masonry. Frozen's facade rebuild requires at least one cut.
				if opened.is_empty():
					for pane: Array in lost:
						unit.shattered = pane[0]
						original.update(unit,point)
					return true
				if not holes.has(body): holes[body] = []
				holes[body].append_array(opened)
				rooms.cut(body,holes[body])
				unit.merge({"opened":opened,"holes":holes[body],"shell":shell,"pieces":pieces,"broken_glass":missing_glass[body]})
		"wear":
			if not _numbers([op.get("wear"),op.get("integrity")],2): return false
			if op.wear < 0 or op.wear >= op.integrity: return false
			# A seat may learn an older change after a newer one.
			if int(c.id) <= int(last_wear.get(rec.body,-1)): return true
			last_wear[rec.body] = int(c.id)
			unit.wear = float(op.wear)
			unit.integrity = float(op.integrity)
			if struck.is_valid(): struck.call(body,op.op,unit)
		"ruined":
			# Any other unit brought down whole (a fence, tree, pole, pane, vehicle):
			# frozen hides it and leaves its wreckage; a tree or pole falls from its cut.
			var slabs: Array[AABB] = []
			for wire: Array in c.rubble:
				var low := Vector3(wire[0],wire[4],wire[1])/1000.0
				slabs.append(AABB(low,Vector3(wire[2],wire[5],wire[3])/1000.0-low))
			flights.erase(body)
			ruined[body] = true
			unit.ruined = true
			unit.rubble = slabs
			unit.wear = 1.0
			unit.integrity = 1.0
			if struck.is_valid(): struck.call(body,op.op,unit)
			if op.has("fall_pivot_mm"):
				var cut: Variant = op.fall_pivot_mm
				if not _numbers(cut,3,true) or op.kind not in ["tree","pole"]: return false
				unit.fall = {"pivot":Vector3(cut[0],cut[2],cut[1])/1000.0}
				falling.call(body)
		"moved":
			if not _numbers(op.get("shift_mm"),3,true) or not _numbers(op.get("from_mm"),3,true): return false
			# A seat may learn an older change after a newer one.
			if ruined.has(body) or int(c.id) <= int(thrown.get(body,[-1])[0]): return true
			var shift := Vector3(op.shift_mm[0],op.shift_mm[2],op.shift_mm[1])/1000.0
			var from := Vector3(op.from_mm[0],op.from_mm[2],op.from_mm[1])/1000.0
			thrown[body] = [int(c.id),shift]
			if struck.is_valid(): struck.call(body,op.op,unit)
			if op.kind=="garden" and not cars.has(body):
				# The field's carports each make one unit with their car: only what the change moved goes.
				var boxes: Array = c.rubble.map(func(b: Array) -> AABB: return AABB(Vector3(b[0],b[4],b[1])/1000.0-shift,Vector3(b[2]-b[0],b[5]-b[4],b[3]-b[1])/1000.0))
				if boxes.is_empty(): return false
				cars[body] = boxes.reduce(func(a: AABB, b: AABB) -> AABB: return a.merge(b))
			# Frozen finds a unit's instances by its body: list them under the new place too.
			var at := _standing(body)
			for table: String in ["structure_instances","structure_signs"]:
				var rows: Dictionary = original.field.get_meta(table)
				if rows.has(at): continue
				rows[at] = rows[body]
				listed.append(at)
			# Told of a throw that is over, or of one already seen flying: the vehicle just stands there.
			if not op.get("flying") is bool: began = -INF
			flights.erase(body)
			if began==-INF: _place(body,Transform3D(Basis.IDENTITY,shift))
			else: flights[body] = {"from":from,"began":began}
			return true
		"pane":
			if not _numbers(op.get("pane"),6,true): return false
			var pane: Array = rec.panes.get(_key(op.pane),[])
			if pane.is_empty() or not glass: return false
			last_detail[body] = int(c.id)
			if not missing_glass.has(body): missing_glass[body] = {}
			missing_glass[body][pane[0]] = true
			unit.shattered = pane[0]
			changed_slots[pane[1]] = pane[2]
		_: return false
	original.update(unit,point)
	return true

# Draw frozen's damage pictures once, in front of the eye and behind the
# transfer panel, so the first broken wall in play reuses their GPU programs:
# glass, wall and timber fragments, dust, loose slabs, wreckage, a breached
# facade's new skin and its trims. cool() removes them again.
func warm(field: Node3D, eye: Vector3, forward: Vector3) -> void:
	if not original: return
	var at := eye+forward*6.0
	var body := AABB(at-Vector3.ONE*0.5,Vector3.ONE)
	for kind: String in ["wall","glass","tree","ice"]: original._scatter({"body":body,"kind":kind},at)
	for broken: bool in [false,true]: original._dust(body,at,broken,"wall")
	original._dust(body,at,true,"tree")
	original._release([body],Color("a9a59c"))
	original._wreckage({"body":body,"kind":"house","rubble":[body],"envelope":body})
	var facade := field.get_node_or_null("Facade") as MultiMeshInstance3D
	if facade:
		var maker: Node3D = load("res://battle_frontend/breached_facade.gd").new()
		var remnant := MultiMeshInstance3D.new()
		remnant.material_override = facade.material_override
		remnant.multimesh = MultiMesh.new()
		remnant.multimesh.transform_format = MultiMesh.TRANSFORM_3D
		remnant.multimesh.use_custom_data = true
		remnant.multimesh.use_colors = true
		remnant.multimesh.mesh = maker._skin(body,"house",[AABB(body.position,Vector3(1.0,0.4,0.2))])
		remnant.multimesh.instance_count = 1
		remnant.multimesh.set_instance_transform(0,Transform3D.IDENTITY)
		original.debris.add_child(remnant)
		maker.free()
	var trim := MeshInstance3D.new()
	trim.mesh = BoxMesh.new()
	trim.position = at
	trim.material_override = StandardMaterial3D.new()
	original.debris.add_child(trim)

func cool() -> void:
	if original: original.reset()

func reset() -> void:
	if original: original.reset()
	for body: AABB in thrown: _place(body,Transform3D.IDENTITY)
	for at: AABB in listed:
		for table: String in ["structure_instances","structure_signs"]: original.field.get_meta(table).erase(at)
	listed.clear()
	thrown.clear()
	flights.clear()
	ruined.clear()
	cars.clear()
	for slot: int in changed_slots: glass.set_instance_transform(slot,changed_slots[slot])
	changed_slots.clear()
	if rooms: rooms.reset()
	last_wear.clear()
	last_detail.clear()
	holes.clear()
	missing_glass.clear()
	facade_pieces.clear()

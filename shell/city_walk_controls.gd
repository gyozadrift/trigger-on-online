# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

# Public, immutable geometry. Coordinates in this file are Godot metres;
# neither a ray hit nor the result of a sweep is sent to the worker.
const CELL := 12.0
const RADIUS := 0.35
const HEIGHT := 1.82
const STEP := 0.20
const TUCKED := 1.12
const CONTACT := 0.0006  # Half a millimetre of position rounding, and float error.
var stage_name := ""  # Frozen shoulder_camera.gd reads the field by name.
var walk_bounds := Rect2()
var profile: Array[Vector2] = []
var buckets := {}
var large: Array[AABB] = []
# The cells' solids by the last walk (_solids_near): the plan they cover, and
# whether a solid has come or gone since.
var near_area := Rect2()
var near_solids: Array[AABB] = []
var near_known := false
var roofs := {}
var roofs_authored := {}  # As bound, for restore().
var interiors := {}
var panels := {}
var door_leaves := {}
# The worker's doors as they stop a walking body (doors.rs Door::clear and Door::blocks):
# each doorway's opening and leaves, and from the worker's door packets its amount
# open, whether it was last seen opening, and its broken leaves.
var doors: Array[Dictionary] = []
var doorways := {}       # Opening -> its index in doors.
var door_cells := {}     # Cell -> the doors a body there can hold open or meet.
# The doors as the prediction moves them, from the worker's last view of them
# (predict_doors): index -> [amount, hold, door_time then]. A door enters when
# the prediction first meets it.
var door_states := {}
var door_time := 0.0     # Seconds since the worker's view the prediction starts from.
# Terrain changes the worker has shown this seat. An authored solid is
# named by its centimetre key; a piece installed later by its exact millimetres.
var authored := {}
var installed := {}
var lost := {}    # Authored key -> [its solid, its interior or null]: what restore() puts back.
var authored_exact := {}  # Millimetre key of each authored solid still standing.
var vaults := {}  # Unit id -> the window openings its damage has left (Array[AABB]).
# Escudo panels the worker has shown this seat: [world, inverse, bottom, top, size] each.
# They stop the body, the reticle and the camera as the worker's do (escudo.rs): at the
# height each has reached, 2 m unless it is still growing or something stopped it.
const ESCUDO := Vector3(2.4,2.0,0.54)
var escudos: Array = []
# The sight and the muzzle's line pass glass as frozen's do (battle.gd::cover_hit 1196-1210
# at no padding): a building's window apertures, by cell, each
# with its body (frozen field_windows.gd::layout, as the rupture bindings list them), and the
# field's glass units (kind "glass"). The camera's padded line still stops at the glass.
const WALL := 0.24  # Frozen building_shell.gd:5 THICKNESS.
var windows := {}
var glass := {}

func set_escudos(poses: Array[Transform3D], heights: Array[float] = []) -> void:
	escudos.clear()
	for i in poses.size():
		var world := poses[i]
		var size := Vector3(ESCUDO.x,heights[i] if i<heights.size() else ESCUDO.y,ESCUDO.z)
		var half := absf(world.basis.x.y)*size.x*0.5+absf(world.basis.y.y)*size.y*0.5+absf(world.basis.z.y)*size.z*0.5
		escudos.append([world,world.affine_inverse(),world.origin.y-half,world.origin.y+half,size])

# Frozen escudo_panel.gd::touches_feet: a standing body's circle against the panel's plan.
static func _escudo_touches(panel: Array, p: Vector3, radius: float) -> bool:
	var world: Transform3D = panel[0]
	var local: Vector3 = (panel[1] as Transform3D)*Vector3(p.x,world.origin.y,p.z)
	var upright := absf(world.basis.y.y)>0.9
	var across := local.z if upright else local.y
	var depth: float = ESCUDO.z if upright else panel[4].y
	var outside := Vector2(maxf(0.0,absf(local.x)-ESCUDO.x*0.5),maxf(0.0,absf(across)-depth*0.5))
	return outside.length_squared()<=radius*radius

func cell(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / CELL), floori(p.z / CELL))

func bind(scenery: Node3D, slug: String, field_name: String) -> bool:
	stage_name = field_name
	var path := OS.get_executable_path().get_base_dir().path_join("fields/%s.json" % slug)
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary or data.get("format") != 1 or data.get("field") != slug: return false
	var n := int(data.get("solid_count", 0))
	var bounds: Variant = data.get("bounds_cm")
	if n < 1 or n > 100000 or not data.get("solids") is String or not bounds is Array or bounds.size() != 4: return false
	walk_bounds = Rect2(Vector2(bounds[0], bounds[1]) / 100.0, Vector2(bounds[2]-bounds[0], bounds[3]-bounds[1]) / 100.0)
	if not walk_bounds.has_area(): return false
	# The field's ground along Z (Forest hills, Cityscape C's terraces), in metres.
	profile.clear()
	for row: Variant in data.get("street_profile_cm", []):
		if not row is Array or row.size() != 2: return false
		profile.append(Vector2(row[0],row[1])/100.0)
	var solids: Array = scenery.get_meta("field_solids",[])
	if solids.size() != n: return false
	# This field's own list: buildings leave it as they are opened or broken.
	interiors = (scenery.get_meta("camera_interiors") as Dictionary).duplicate()
	for panel: Array in scenery.get_meta("camera_panels"):
		var bounds3: AABB = panel[0]
		var lo := cell(bounds3.position)
		var hi := cell(bounds3.end)
		for x in range(lo.x,hi.x+1):
			for z in range(lo.y,hi.y+1):
				var key := Vector2i(x,z)
				if not panels.has(key): panels[key] = []
				panels[key].append(panel)
	for box: AABB in solids:
		if not box.has_volume(): continue
		authored[_cm(box)] = box
		authored_exact[_mm(box)] = true
		_index(box)
	for authored_roof: Dictionary in scenery.get_meta("roof_surfaces", []):
		# This field's own copy: a cut roof is replaced by its remaining sections.
		var roof := authored_roof.duplicate()
		roof.whole = roof.bounds
		roof.ridge = (roof.rect as Rect2).get_center()
		roof.whole_planes = roof.planes
		var box: AABB = roof.bounds
		var a := cell(box.position - Vector3.ONE*RADIUS)
		var b := cell(box.end + Vector3.ONE*RADIUS)
		for x in range(a.x,b.x+1):
			for z in range(a.y,b.y+1):
				var key := Vector2i(x,z)
				if not roofs.has(key): roofs[key] = []
				roofs[key].append(roof)
	for key: Vector2i in roofs: roofs_authored[key] = (roofs[key] as Array).duplicate()
	_index_glazing(scenery)
	return true

func _index_glazing(scenery: Node3D) -> void:
	for rec: Dictionary in (scenery.get_meta("rupture_bindings",{}) as Dictionary).get("owners",{}).values():
		for pane: Array in (rec.get("panes",{}) as Dictionary).values():
			var aperture: AABB = pane[0]
			var lo := cell(aperture.position)
			var hi := cell(aperture.end)
			for x in range(lo.x,hi.x+1):
				for z in range(lo.y,hi.y+1):
					var key := Vector2i(x,z)
					if not windows.has(key): windows[key] = []
					windows[key].append([aperture,rec.body])
	for row: Array in (scenery.get_meta("ambience_sources",{}) as Dictionary).get("structures",[]):
		if row[1]=="glass": glass[row[0]] = true

func _index(box: AABB) -> void:
	near_known = false
	var a := cell(box.position)
	var b := cell(box.end)
	if (1+b.x-a.x)*(1+b.y-a.y) > 256:
		large.append(box)
		return
	for x in range(a.x, b.x+1):
		for z in range(a.y, b.y+1):
			var key := Vector2i(x,z)
			if not buckets.has(key): buckets[key] = []
			buckets[key].append(box)

func _unindex(box: AABB) -> void:
	near_known = false
	large.erase(box)
	var a := cell(box.position)
	var b := cell(box.end)
	for x in range(a.x, b.x+1):
		for z in range(a.y, b.y+1):
			var group: Array = buckets.get(Vector2i(x,z),[])
			group.erase(box)

# The worker's public key for an authored solid: its bounds in whole
# centimetres, X0 Z0 X1 Z1 Y0 Y1 (arena.rs::cover_key).
static func _cm(box: AABB) -> String:
	return "%d,%d,%d,%d,%d,%d" % [roundi(box.position.x*100),roundi(box.position.z*100),roundi(box.end.x*100),roundi(box.end.z*100),roundi(box.position.y*100),roundi(box.end.y*100)]

static func _key(numbers: Array) -> String:
	return "%d,%d,%d,%d,%d,%d" % numbers

# Frozen RankStage.open_access_at (Rust Field::approach): a fighter at a
# building's entrance, or at the opening in its roof, turns that building from
# one closed volume into its walls and floors. The worker does this for every
# fighter; here it follows the seat's own, so its prediction can walk in.
func approach(p: Vector3) -> void:
	var near := cell(p)
	for box: AABB in large+buckets.get(near,[]):
		if not interiors.has(box): continue
		var room: Dictionary = interiors[box]
		var door: AABB = room.entrance
		var roof: Rect2 = room.roof_opening
		var at := Vector2(p.x,p.z)
		var at_door := absf(p.y-box.position.y) < 2.3 and Rect2(door.position.x,door.position.z,door.size.x,door.size.z).grow(1.25).has_point(at)
		var at_roof := p.y >= box.end.y-0.4 and p.y < box.end.y+2.0 and roof.has_area() and roof.grow(1.0).has_point(at)
		if at_door or at_roof: open(box)

func open(box: AABB) -> void:
	if not interiors.has(box): return
	var parts: Array = interiors[box].parts
	interiors.erase(box)
	_unindex(box)
	authored.erase(_cm(box))
	for part: AABB in parts:
		installed[_mm(part)] = part
		_index(part)

static func _mm(box: AABB) -> String:
	return "%d,%d,%d,%d,%d,%d" % [roundi(box.position.x*1000),roundi(box.position.z*1000),roundi(box.end.x*1000),roundi(box.end.z*1000),roundi(box.position.y*1000),roundi(box.end.y*1000)]

# One terrain change from the worker: the solids it removed (each by its
# authored key and by its exact bounds) and the pieces left in their place.
func change(removed: Array, keys: Array, rubble: Array) -> void:
	for i in removed.size():
		var exact := _key(removed[i])
		if installed.has(exact):
			_unindex(installed[exact])
			installed.erase(exact)
			continue
		var name := _key(keys[i])
		if not authored.has(name): continue
		var box: AABB = authored[name]
		lost[name] = [box,interiors.get(box)]
		authored_exact.erase(_mm(box))
		# Still one closed volume here: the worker's pieces replace it whole.
		interiors.erase(box)
		authored.erase(name)
		_unindex(box)
	for row: Array in rubble:
		var exact := _key(row)
		if installed.has(exact): continue
		var low := Vector3(row[0],row[4],row[1])/1000.0
		var piece := AABB(low,Vector3(row[2],row[5],row[3])/1000.0-low)
		# A building's first change lists every piece it now has, among them
		# authored ones it kept (a canopy, rooftop plant). Those are here already:
		# a second copy would outlive the authored one's later removal. Matched
		# to the millimetre: rounding a millimetre value to centimetres again
		# can land on the other side of a half.
		if authored_exact.has(exact): continue
		installed[exact] = piece
		_index(piece)

func _roof_cells(roof: Dictionary) -> void:
	var box: AABB = roof.bounds
	var a := cell(box.position - Vector3.ONE*RADIUS)
	var b := cell(box.end + Vector3.ONE*RADIUS)
	for x in range(a.x,b.x+1):
		for z in range(a.y,b.y+1):
			var key := Vector2i(x,z)
			if not roofs.has(key): roofs[key] = []
			roofs[key].append(roof)

# A pitched roof the worker cut or brought down: the authored roof (by its
# bounds, in millimetres) gives way to the sections of it that are left
# (frozen rank_stage.gd::_open_roof: the roof's own planes, closed in by each
# section's four sides).
func cut_roof(whole: Array, sections: Array) -> void:
	var low := Vector3(whole[0],whole[4],whole[1])/1000.0
	var high := Vector3(whole[2],whole[5],whole[3])/1000.0
	# The baked surface spans its original cells even after a breach.
	# Only those cells can contain a section of this roof.
	var found := {}
	for roof: Dictionary in roofs_authored.get(cell((low+high)*0.5),[]):
		var box: AABB = roof.whole
		if box.position.distance_to(low) < 0.002 and box.end.distance_to(high) < 0.002:
			found = roof
			break
	if found.is_empty(): return
	var gone: AABB = found.whole
	var a := cell(gone.position-Vector3.ONE*RADIUS)
	var b := cell(gone.end+Vector3.ONE*RADIUS)
	for x in range(a.x,b.x+1):
		for z in range(a.y,b.y+1):
			var key := Vector2i(x,z)
			roofs[key] = (roofs[key] as Array).filter(func(roof: Dictionary) -> bool: return roof.whole != gone)
	for row: Array in sections:
		var rect := Rect2(row[0]/1000.0,row[1]/1000.0,(row[2]-row[0])/1000.0,(row[3]-row[1])/1000.0)
		var patch := found.duplicate()
		patch.rect = rect
		patch.bounds = AABB(Vector3(rect.position.x,gone.position.y,rect.position.y),Vector3(rect.size.x,gone.size.y,rect.size.y))
		var planes: Array[Plane] = []
		planes.assign(found.whole_planes)
		planes.append_array([Plane(Vector3.LEFT,-rect.position.x),Plane(Vector3.RIGHT,rect.end.x),
			Plane(Vector3.FORWARD,-rect.position.y),Plane(Vector3.BACK,rect.end.y)])
		patch.planes = planes
		_roof_cells(patch)

# The field as authored again: a replay rebuilds it from its own record.
func restore() -> void:
	roofs.clear()
	for key: Vector2i in roofs_authored: roofs[key] = (roofs_authored[key] as Array).duplicate()
	for piece: AABB in installed.values(): _unindex(piece)
	installed.clear()
	for name: Variant in lost:
		var box: AABB = lost[name][0]
		authored[name] = box
		authored_exact[_mm(box)] = true
		if lost[name][1] != null: interiors[box] = lost[name][1]
		_index(box)
	lost.clear()
	vaults.clear()

func _nearest(group: Array, origin: Vector3, end: Vector3, radius: float, limit: float, panes := false) -> float:
	for box: AABB in group:
		if panes and glass.has(box): continue
		var shape := box.grow(radius)
		var hit: Variant = shape.intersects_segment(origin,end)
		if hit == null: continue
		if interiors.has(box):
			var room: Dictionary = interiors[box]
			var opening: Rect2 = room.roof_opening
			if radius==0 or box.has_point(origin) or (room.entrance as AABB).grow(radius+.01).has_point(hit) or (opening.has_area() and absf(hit.y-box.end.y)<=radius+.01 and opening.grow(radius+.01).has_point(Vector2(hit.x,hit.z))):
				for part: AABB in room.parts:
					var surface: Variant = part.grow(radius).intersects_segment(origin,end)
					if surface != null and panes: surface = _past_window(part,origin,end,surface)
					if surface != null: limit = minf(limit,origin.distance_to(surface))
				continue
		if panes:
			hit = _past_window(box,origin,end,hit)
			if hit == null: continue
		limit = minf(limit,origin.distance_to(hit))
	return limit

# Frozen field_windows.gd::slab_face: the wall of `body` a slab stands in (0 +z, 1 +x, 2 -z,
# 3 -x), else -1.
static func _face(body: AABB, slab: AABB) -> int:
	if slab.position.z>=body.end.z-WALL-0.001: return 0
	if slab.position.x>=body.end.x-WALL-0.001: return 1
	if slab.end.z<=body.position.z+WALL+0.001: return 2
	if slab.end.x<=body.position.x+WALL+0.001: return 3
	return -1

# Frozen field_windows.gd::shell_hit 118-139: a line that meets a wall at `p` inside one of
# its building's window apertures passes the pane, and meets the wall only where it leaves
# the aperture's sides before the wall's far face. Null when it passes. A wall the worker
# has cut is its pieces, each still inside the body.
func _past_window(slab: AABB, a: Vector3, b: Vector3, p: Vector3) -> Variant:
	for window: Array in windows.get(cell(p),[]):
		var aperture: AABB = window[0]
		var body: AABB = window[1]
		if not aperture.grow(0.0001).has_point(p) or not body.grow(0.001).encloses(slab): continue
		var face := _face(body,slab)
		if face<0 or face!=_face(body,aperture): continue
		var q: Variant = b if slab.has_point(b) else slab.intersects_segment(b,a)
		if q==null or aperture.grow(0.0001).has_point(q): return null
		return aperture.intersects_segment(q,p)
	return p

# `panes`: the line passes window glass, as the sight and the muzzle's line do (no radius).
func distance(origin: Vector3, end: Vector3, radius: float, allow_panel_exit := false, panes := false) -> float:
	var limit := _nearest(large,origin,end,radius,origin.distance_to(end),panes)
	var a := cell(origin.min(end)-Vector3.ONE*radius)
	var b := cell(origin.max(end)+Vector3.ONE*radius)
	for x in range(a.x,b.x+1):
		for z in range(a.y,b.y+1):
			var key := Vector2i(x,z)
			if buckets.has(key): limit = _nearest(buckets[key],origin,end,radius,limit,panes)
			for panel: Array in panels.get(key,[]) if radius>0 else []:
				var inv: Transform3D = panel[1]
				var point: Variant = (panel[2] as AABB).grow(radius).intersects_segment(inv*origin,inv*end)
				if point != null: limit = minf(limit,origin.distance_to(inv.affine_inverse()*point))
			for roof: Dictionary in roofs.get(key,[]):
				if (roof.bounds as AABB).grow(radius).intersects_segment(origin,end)==null: continue
				# A field's own roofs carry plain arrays. Assigning one to a typed variable
				# fails, silently in a release: the sight was lost and the worker turned the seat away.
				var planes: Array[Plane] = []
				planes.assign(roof.planes)
				for i in planes.size(): planes[i].d += radius
				var cut := Geometry3D.segment_intersects_convex(origin,end,planes)
				if not cut.is_empty(): limit = minf(limit,origin.distance_to(cut[0]))
	for leaf: Array in door_leaves.values():
		if radius>0 and not leaf[2]: continue
		var local: Transform3D = leaf[0]
		var surface: Variant = (leaf[1] as AABB).grow(radius).intersects_segment(local*origin,local*end)
		if surface!=null: limit = minf(limit,(local*origin).distance_to(surface))
	for panel: Array in escudos:
		var inverse: Transform3D = panel[1]
		var box := AABB(-panel[4]*0.5,panel[4]).grow(radius)
		if allow_panel_exit and box.has_point(inverse*origin): continue
		var point: Variant = box.intersects_segment(inverse*origin,inverse*end)
		if point != null: limit = minf(limit,origin.distance_to((panel[0] as Transform3D)*point))
	return limit

func set_leaf(key: String, a: Vector3, b: Vector3, height: float, broken: bool, camera: bool) -> void:
	if broken or a.is_equal_approx(b):
		door_leaves.erase(key)
		return
	var across := a.direction_to(b)
	var local := Transform3D(Basis(across,Vector3.UP,across.cross(Vector3.UP)),a).inverse()
	door_leaves[key] = [local,AABB(Vector3(0,0,-0.032),Vector3(a.distance_to(b),height,0.064)),camera]

# The field's doorways from door_visual_bindings, all closed and whole. A row's closed
# pose is its leaf's hinge (origin), span (X) and height (Y); its open pose adds the
# travel, its swing is the turn, and a shutter's open pose keeps its top: the field's
# T and TL rows. The door batches stand at the origin (as _closed_leaves takes them).
func bind_doors(rows: Dictionary) -> void:
	doors.clear()
	doorways.clear()
	door_cells.clear()
	door_states.clear()
	for index: int in rows:
		for row: Dictionary in rows[index]:
			var opening: AABB = row.opening
			if not doorways.has(opening):
				doorways[opening] = doors.size()
				var size := opening.size
				# Every door of the fields faces along its opening's long side, half its
				# width each way from the middle. Door::depth takes both offsets unsigned.
				doors.append({"rect":Rect2(opening.position.x,opening.position.z,size.x,size.z),"bottom":opening.position.y,"top":opening.end.y,
					"across":Vector2(1,0) if size.x >= size.z else Vector2(0,1),"half":maxf(size.x,size.z)*0.5,"leaves":{},"amount":0.0,"opening":false,
					"posed":-1.0,"slabs":[],"bound":Rect2()})
			var closed: Transform3D = row.closed
			var opened: Transform3D = row.opened
			doors[doorways[opening]].leaves[index] = {"origin":closed.origin,"span":closed.basis.x,"height":closed.basis.y.y,
				"travel":opened.origin-closed.origin,"angle":float(row.swing),"shutter":not opened.basis.y.is_equal_approx(closed.basis.y),"broken":false}
	for i in doors.size():
		var door := doors[i]
		# Where a body can come within 0.35 m of a leaf, however far the leaf turns
		# or slides, and where it can hold the door open (3 m off its line, 0.55 m
		# past its jambs).
		var meets: Rect2 = door.rect
		for leaf: Dictionary in door.leaves.values():
			var hinge := Vector2(leaf.origin.x,leaf.origin.z)
			var sweep := Rect2(hinge,Vector2.ZERO).expand(hinge+Vector2(leaf.travel.x,leaf.travel.z))
			meets = meets.merge(sweep.grow(Vector2(leaf.span.x,leaf.span.z).length()+0.032+RADIUS+0.01))
		door.meets = meets
		var reach := meets.merge((door.rect as Rect2).grow(3.0))
		door.reach = reach
		var lo := cell(Vector3(reach.position.x,0,reach.position.y))
		var hi := cell(Vector3(reach.end.x,0,reach.end.y))
		for x in range(lo.x,hi.x+1):
			for z in range(lo.y,hi.y+1):
				var key := Vector2i(x,z)
				if not door_cells.has(key): door_cells[key] = []
				door_cells[key].append(i)

# The worker's door packet: how far open the leaf's door stands (its leaves move
# together) and whether this leaf is broken. A door moves only while someone holds
# it open (opening) or nobody does (closing): which, the packets show as it moves.
# Its other leaves repeat the amount, give or take a millimetre at the leaf's end.
# Another body can open it faster than 4.2 a second (its nearness, or Door::clear at
# 0.72 m): the packets cannot show that, so such a door opens late here for a few ticks.
func set_door(opening: AABB, leaf: int, amount: float, broken: bool) -> void:
	if not doorways.has(opening): return
	var door := doors[doorways[opening]]
	if absf(amount-door.amount) > 0.01: door.opening = amount > door.amount
	door.amount = amount
	door.leaves[leaf].broken = broken
	door.posed = -1.0
	door_states.erase(doorways[opening])

# A prediction starts from the worker's view: each door as its packets last showed
# it, held while it was opening (for 0.65 s, longer than any prediction) and not
# while it was closing.
func predict_doors() -> void:
	door_states.clear()
	door_time = 0.0

# Rust Door::depth: how far a body stands off the doorway's line, when it is in
# front of the doorway and on its floor; otherwise INF.
static func _door_depth(door: Dictionary, p: Vector3, y: float) -> float:
	var rel := Vector2(p.x,p.z)-(door.rect as Rect2).get_center()
	var across: Vector2 = door.across
	if y+1.1 < door.bottom or y >= door.top-0.15 or absf(across.dot(rel)) > door.half+0.55: return INF
	return absf(across.x*rel.y-across.y*rel.x)

# Rust Leaf::pose: the 64 mm slab turned about its hinge or slid along its travel,
# as [hinge, direction, width, height]. A shutter shortens as it rises.
static func _slab(leaf: Dictionary, t: float) -> Array:
	var span: Vector3 = leaf.span
	var turn: float = leaf.angle*t
	var x := cos(turn)*span.x+sin(turn)*span.z
	var z := cos(turn)*span.z-sin(turn)*span.x
	var width := sqrt(x*x+z*z)
	var travel: Vector3 = leaf.travel
	var height: float = leaf.height-t*travel.y if leaf.shutter else leaf.height
	return [leaf.origin+travel*t,Vector2(x,z)/width,width,height]

# Rust Leaf::gap: the square of a point's distance from the slab, on the plan.
static func _gap(slab: Array, p: Vector3) -> float:
	var hinge: Vector3 = slab[0]
	var d: Vector2 = slab[1]
	var x := p.x-hinge.x
	var z := p.z-hinge.z
	var along := x*d.x+z*d.y
	var off := z*d.x-x*d.y
	return pow(along-clampf(along,0.0,slab[2]),2)+pow(off-clampf(off,-0.032,0.032),2)

# Rust Door::advance for `seconds` (the worker's tick, 1/60 s, or part of one): a
# body within 3 m of the doorway (`depth`) holds the door for 0.65 s and opens it at
# once as far as its nearness says; a held door opens 4.2 a second, any other
# closes 2 a second.
static func _door_step(state: Array, seconds: float, depth := INF) -> void:
	var near := 0.0
	if depth <= 3.0:
		state[1] = 0.65
		var v := clampf((depth-0.72)/(1.65-0.72),0.0,1.0)
		near = 1.0-v*v*(3.0-2.0*v)
	else: state[1] = maxf(state[1]-seconds,0.0)
	state[0] = maxf(minf(state[0]+4.2*seconds,1.0) if state[1] > 0.0 else maxf(state[0]-2.0*seconds,0.0),near)

# The door as the prediction has moved it to door_time. Since the walk last met it
# the body has been more than 3 m off it, so it moved as if nobody here were near.
func _door_state(i: int) -> Array:
	if not door_states.has(i): door_states[i] = [doors[i].amount,0.65 if doors[i].opening else 0.0,0.0]
	var state: Array = door_states[i]
	while state[2] < door_time-0.000001:
		var seconds := minf(1.0/60.0,door_time-state[2])
		_door_step(state,seconds)
		state[2] += seconds
	return state

# The worker's tick moves the doors for where the body stands (arena.rs, before the
# fighters step): the doors given, from this body alone.
func _advance_doors(near: Array, p: Vector3, y: float, seconds: float) -> void:
	for i: int in near: _door_step(_door_state(i),seconds,_door_depth(doors[i],p,y))
	door_time += seconds
	for i: int in near: door_states[i][2] = door_time

# A body that does not walk (standing, or vaulting a window) holds the doors by it
# open all the same while the time passes.
func stand(p: Vector3, seconds: float) -> void:
	_advance_doors(door_cells.get(cell(p),[]),p,p.y,seconds)

func _door_amount(i: int) -> float:
	return _door_state(i)[0]

# The door's whole leaves at `amount` (_slab), and the plan a body within 0.35 m of
# one stands in. Most doors stand still while a body walks by: they keep their pose.
func _pose(door: Dictionary, amount: float) -> void:
	if door.posed == amount: return
	door.posed = amount
	var slabs := []
	var bound := Rect2()
	for leaf: Dictionary in door.leaves.values():
		if leaf.broken: continue
		var slab := _slab(leaf,amount)
		var hinge: Vector3 = slab[0]
		var along: Vector2 = slab[1]*slab[2]
		var plan := Rect2(hinge.x,hinge.z,0,0).expand(Vector2(hinge.x+along.x,hinge.z+along.y)).grow(0.032+RADIUS)
		bound = plan if slabs.is_empty() else bound.merge(plan)
		slabs.append(slab)
	door.slabs = slabs
	door.bound = bound

# Rust Door::blocks, for the doors given: a move that brings the body within 0.35 m
# of a whole leaf at its height, and nearer than it was, is refused.
func _door_blocks(near: Array, from: Vector3, to: Vector3, y: float) -> bool:
	for i: int in near:
		var door := doors[i]
		var rect: Rect2 = door.rect
		# Rect::contains 12 m out: its far edges are open.
		if to.x < rect.position.x-12 or to.x >= rect.end.x+12 or to.z < rect.position.y-12 or to.z >= rect.end.y+12: continue
		if not (door.meets as Rect2).has_point(Vector2(to.x,to.z)): continue  # No leaf can be near.
		_pose(door,_door_amount(i))
		if not (door.bound as Rect2).has_point(Vector2(to.x,to.z)): continue
		for slab: Array in door.slabs:
			var hinge: Vector3 = slab[0]
			var gap := _gap(slab,to)
			if y+HEIGHT > hinge.y and y+0.08 < hinge.y+slab[3] and gap < RADIUS*RADIUS and gap < _gap(slab,from)-0.000001: return true
	return false

func cover_hit(origin: Vector3, end: Vector3, radius: float) -> Dictionary:
	var reach := distance(origin,end,radius)
	return {"position":origin.move_toward(end,reach)} if reach < origin.distance_to(end) else {}

func _surface(roof: Dictionary, p: Vector2, radius := RADIUS) -> float:
	var offset := absf((p-roof.ridge).dot(roof.cross_axis))
	return roof.bounds.end.y - maxf(0,offset-radius)*roof.pitch

# Rust Field::sheltered: a pitched roof overhead keeps the snow off as a flat one does.
func under_roof(p: Vector3) -> bool:
	var at := Vector2(p.x,p.z)
	for roof: Dictionary in roofs.get(cell(p),[]):
		if roof.rect.has_point(at) and _surface(roof,at,0.0) >= p.y: return true
	return false

func sole_height(p: Vector2, model: Node3D) -> float:
	var floor_y: float = model.support_y
	for roof: Dictionary in roofs.get(cell(Vector3(p.x,0,p.y)),[]):
		if not roof.rect.has_point(p): continue
		var y := _surface(roof,p,0.0)
		if absf(y-floor_y) <= 0.45: return y
	return floor_y

# The highest solid top at or under a point, or the street: where frozen's
# falling debris comes to rest (field_rupture.gd's landing height).
# The fraction of a rise a point can make before it meets a solid above it (1.0: all of it).
func overhead(p: Vector3, rise: float) -> float:
	var end := p+Vector3.UP*rise
	var limit := rise
	for group: Array in [large,buckets.get(cell(p),[])]:
		for box: AABB in group:
			# An enterable building is its walls, floors and roof, not its closed volume.
			for solid: AABB in (interiors[box].parts if interiors.has(box) else [box]):
				var hit: Variant = solid.intersects_segment(p,end)
				if hit != null: limit = minf(limit,p.distance_to(hit))
	for panel: Array in escudos:
		var inverse: Transform3D = panel[1]
		var hit: Variant = AABB(-panel[4]*0.5,panel[4]).intersects_segment(inverse*p,inverse*end)
		if hit != null: limit = minf(limit,p.distance_to((panel[0] as Transform3D)*hit))
	return limit/rise

func surface_below(p: Vector3) -> float:
	var ground := street(p.z)
	for group: Array in [large,buckets.get(cell(p),[])]:
		for box: AABB in group:
			if box.end.y <= p.y and p.x >= box.position.x and p.x <= box.end.x and p.z >= box.position.z and p.z <= box.end.z:
				ground = maxf(ground,box.end.y)
	return ground

# Rust Field::street, frozen RankStage.street_height.
func street(z: float) -> float:
	if profile.is_empty(): return 0.0
	if z <= profile[0].x: return profile[0].y
	for i in range(1,profile.size()):
		if z < profile[i].x:
			var a := profile[i-1]
			var b := profile[i]
			return a.y+(b.y-a.y)*(z-a.x)/(b.x-a.x)
	return profile[-1].y

# Rust motion.rs::support for a fighter on dry ground: the street, or the
# highest box or roof surface under the body that its feet can reach.
func support(p: Vector3, rise: float) -> float:
	var ceiling := p.y+rise+0.001
	var top := street(p.z)
	var groups := [large]
	if near_known and near_area.encloses(Rect2(p.x,p.z,0,0)): groups.append(near_solids)
	else:
		var lo := cell(p-Vector3.ONE*RADIUS)
		var hi := cell(p+Vector3.ONE*RADIUS)
		for x in range(lo.x,hi.x+1):
			for z in range(lo.y,hi.y+1): groups.append(buckets.get(Vector2i(x,z),[]))
	for group: Array in groups:
		for box: AABB in group:
			if box.position.y <= ceiling and box.end.y > top and box.end.y <= ceiling \
					and p.x >= box.position.x-RADIUS and p.x <= box.end.x+RADIUS and p.z >= box.position.z-RADIUS and p.z <= box.end.z+RADIUS:
				top = box.end.y
	for panel: Array in escudos:
		if panel[2] <= ceiling and panel[3] > top and panel[3] <= ceiling and _escudo_touches(panel,p,RADIUS): top = panel[3]
	var xz := Vector2(p.x,p.z)
	for roof: Dictionary in roofs.get(cell(p),[]):
		if roof.bounds.position.y <= maxf(ceiling,top+0.005) and roof.rect.grow(RADIUS).has_point(xz):
			var y := _surface(roof,xz)
			if y <= ceiling: top = maxf(top,y)
	return top

# Rust motion.rs::clear. A position on the wire may round onto the wall.
func body_clear(p: Vector3, height: float) -> bool:
	if not walk_bounds.grow(-RADIUS).has_point(Vector2(p.x,p.z)): return false
	var reach := RADIUS-CONTACT
	var groups := [large]
	var lo := cell(p-Vector3.ONE*RADIUS)
	var hi := cell(p+Vector3.ONE*RADIUS)
	for x in range(lo.x,hi.x+1):
		for z in range(lo.y,hi.y+1): groups.append(buckets.get(Vector2i(x,z),[]))
	for group: Array in groups:
		for box: AABB in group:
			if box.end.y > p.y+0.08 and box.position.y < p.y+height-0.04 \
					and p.x >= box.position.x-reach and p.x <= box.end.x+reach and p.z >= box.position.z-reach and p.z <= box.end.z+reach:
				return false
	var xz := Vector2(p.x,p.z)
	for roof: Dictionary in roofs.get(cell(p),[]):
		if roof.bounds.position.y<=p.y+height-.04 and roof.rect.grow(reach).has_point(xz) and _surface(roof,xz)>p.y+.001:
			return false
	# A panel gives none of the solids' 8 cm of grace (frozen battle.gd::can_walk).
	for panel: Array in escudos:
		if p.y+0.001 < panel[3] and p.y+height > panel[2] and _escudo_touches(panel,p,RADIUS): return false
	return true

# Rust Fighter::find_vault, frozen window_vault.gd::start: a window opening
# the fighter faces from just outside it, with room to pass tucked. Returns the
# sill height, the point to line up on and the point beyond the opening.
func find_vault(p: Vector3, dir: Vector2, grounded: bool) -> Dictionary:
	var at := Vector2(p.x,p.z)
	for panes: Array in vaults.values():
		for pane: AABB in panes:
			var wide := pane.size.x
			var deep := pane.size.z
			var axis := Vector2.RIGHT if wide < deep else Vector2.DOWN
			var span := Vector2(-axis.y,axis.x)
			var center := Vector2(pane.get_center().x,pane.get_center().z)
			var rel := at-center
			var side := rel.dot(axis)
			var through := axis*(-1.0 if side >= 0.0 else 1.0)
			var half := minf(wide,deep)*0.5
			var room := maxf(wide,deep)*0.5-RADIUS-0.012
			var across := rel.dot(span)
			var sill := pane.position.y+0.008
			if dir.dot(through) < 0.6 or absf(side) > half+RADIUS+0.68 or absf(side) < half+RADIUS-0.02 or room <= 0.0 \
					or absf(across) > room+0.24 or pane.size.y < TUCKED+0.012 or sill < p.y-0.12 or sill > p.y+1.60:
				continue
			for lane: Vector2 in [center+span*clampf(across,-room,room),center]:
				var end := lane+through*(maxf(half,0.16)+RADIUS+0.10)
				if grounded and sill-p.y < 0.05 and body_clear(Vector3(lane.x,p.y,lane.y),HEIGHT): break
				if body_clear(Vector3(lane.x,sill,lane.y),TUCKED) and body_clear(Vector3(end.x,sill,end.y),TUCKED):
					return {"sill":sill,"lane":lane-through*absf(side),"end":end}
	return {}

# Rust Fighter::wall, frozen battle.gd: a wall the fighter runs at, within
# reach at knee or chest height. Holding jump against it climbs.
func wall(p: Vector3, dir: Vector2) -> bool:
	if dir.is_zero_approx(): return false
	var forward := dir.normalized()
	var reach := Vector3(forward.x,0,forward.y)*(RADIUS+0.43)
	var groups := [large]
	var gables := []
	var lo := cell(p.min(p+reach))
	var hi := cell(p.max(p+reach))
	for x in range(lo.x,hi.x+1):
		for z in range(lo.y,hi.y+1):
			groups.append(buckets.get(Vector2i(x,z),[]))
			gables.append_array(roofs.get(Vector2i(x,z),[]))
	for h: float in [0.34,0.96]:
		var start := p+Vector3.UP*h
		var nearest := INF
		var normal := Vector2.ZERO
		# Use the surviving vertical faces only. The gable's bounding
		# box also contains empty space above its sloping surface.
		var faces: Array[AABB] = []
		for roof: Dictionary in gables:
			var hit: Variant = (roof.bounds as AABB).intersects_segment(start,start+reach)
			if hit != null and hit.y<=_surface(roof,Vector2(hit.x,hit.z),0.0):
				faces.append(roof.bounds)
		for group: Array in groups+[faces]:
			for box: AABB in group:
				var hit: Variant = box.intersects_segment(start,start+reach)
				if hit == null or start.distance_to(hit) >= nearest: continue
				nearest = start.distance_to(hit)
				var sides := [hit.x-box.position.x,box.end.x-hit.x,hit.z-box.position.z,box.end.z-hit.z]
				var side := 0
				for i in range(1,4):
					if absf(sides[i]) < absf(sides[side]): side = i
				normal = [Vector2.LEFT,Vector2.RIGHT,Vector2.UP,Vector2.DOWN][side]
		if forward.dot(normal) < -0.44: return true
	return false

func _can_step(pos: Vector3, nearby: Array, rise: float) -> bool:
	var xz := Vector2(pos.x,pos.z)
	if not walk_bounds.grow(-RADIUS).has_point(xz): return false
	var ceiling := pos.y+HEIGHT-.04
	# The worker's position arrives rounded to the millimetre. Sliding along a
	# wall, that can land exactly in contact with it, where a strict test would
	# refuse every step along the wall. Contact within the rounding is clear.
	var reach := RADIUS-CONTACT
	for box: AABB in nearby:
		if box.position.y>ceiling or box.end.y<=pos.y+rise+.001: continue
		if pos.x>=box.position.x-reach and pos.x<=box.end.x+reach and pos.z>=box.position.z-reach and pos.z<=box.end.z+reach:
			return false
	for roof: Dictionary in roofs.get(cell(pos),[]):
		if roof.bounds.position.y<=ceiling and roof.rect.grow(reach).has_point(xz) and _surface(roof,xz)>pos.y+rise+.001:
			return false
	for panel: Array in escudos:
		var overhead: bool = panel[2]<pos.y+HEIGHT if rise==0.0 else panel[2]<=ceiling
		if overhead and panel[3]>pos.y+rise+.001 and _escudo_touches(panel,pos,reach): return false
	return true

# The cells' solids a body can touch anywhere on `area` (a plan): the prediction
# walks a tick (7 cm) at a time, and a city's 12 m cell can hold nearly a thousand.
# Those a metre round are kept for the next walks and supports, until a solid comes
# or goes. The few large solids are not kept: tests add theirs directly.
func _solids_near(area: Rect2) -> Array[AABB]:
	if near_known and near_area.encloses(area): return near_solids
	near_area = area.grow(1.0)
	near_known = true
	near_solids = []
	var reach := near_area.grow(RADIUS+0.01)
	var lo := cell(Vector3(reach.position.x,0,reach.position.y))
	var hi := cell(Vector3(reach.end.x,0,reach.end.y))
	for x in range(lo.x,hi.x+1):
		for z in range(lo.y,hi.y+1):
			for box: AABB in buckets.get(Vector2i(x,z),[]):
				if box.position.x <= reach.end.x and box.end.x >= reach.position.x and box.position.z <= reach.end.y and box.end.z >= reach.position.y:
					near_solids.append(box)
	return near_solids

# `seconds` is how long the move takes: the worker opens doors as time passes.
func walk(start: Vector3, motion: Vector3, airborne := false, seconds := 0.0) -> Vector3:
	if motion.is_zero_approx():
		if seconds > 0.0: stand(start,seconds)
		return start
	var target := start+motion
	var path := Rect2(Vector2(start.x,start.z),Vector2.ZERO).expand(Vector2(target.x,target.z))
	var nearby: Array = _solids_near(path) if large.is_empty() else large+_solids_near(path)
	# The doors whose reach the path crosses: door_cells lists a door in every cell its reach covers.
	var lo := cell(start.min(target))
	var hi := cell(start.max(target))
	var near_doors := []
	for x in range(lo.x,hi.x+1):
		for z in range(lo.y,hi.y+1):
			for i: int in door_cells.get(Vector2i(x,z),[]):
				if i not in near_doors and (doors[i].reach as Rect2).intersects(path,true): near_doors.append(i)
	# Frozen Battle.push_agent tests X then Z for each quarter-metre step.
	# Sliding a ray to its first hit lets a dash skim past a rooftop post.
	var steps := maxi(1,ceili(motion.length()/.25))
	var part := motion/steps
	var end := start
	# Only grounded movement can step up or follow the pitch of a roof.
	var rise := 0.0 if airborne else STEP
	# The worker's tick advances its doors once, from where the body starts it
	# (arena.rs), before the body moves: a walk is a tick or part of one.
	if seconds > 0.0: _advance_doors(near_doors,start,start.y,seconds)
	for i in steps:
		# Rust Field::step: each step first opens every door the body comes within
		# 0.72 m of (Door::clear), so a closed door never stops a body walking into
		# its doorway.
		for d: int in near_doors:
			if _door_depth(doors[d],end+part,start.y) <= 0.72:
				var state := _door_state(d)
				state[0] = 1.0
				state[1] = 0.65
		if part.x!=0 and not _door_blocks(near_doors,end,end+Vector3.RIGHT*part.x,start.y) and _can_step(end+Vector3.RIGHT*part.x,nearby,rise): end.x+=part.x
		if part.z!=0 and not _door_blocks(near_doors,end,end+Vector3.BACK*part.z,start.y) and _can_step(end+Vector3.BACK*part.z,nearby,rise): end.z+=part.z
	if airborne: return end
	var p := Vector2(end.x,end.z)
	for roof: Dictionary in roofs.get(cell(end),[]):
		var area: Rect2 = roof.rect.grow(RADIUS)
		if not area.has_point(p) or end.y+HEIGHT <= roof.bounds.position.y: continue
		var previous := Vector2(start.x,start.z)
		var surface := _surface(roof,p)
		if absf(surface-start.y)<=STEP or (area.has_point(previous) and absf(_surface(roof,previous)-start.y)<0.025):
			end.y = surface
		elif surface > start.y: return start
	return end

# Reticle prediction only. Test the pictured joints before sending a direction
# and range. The worker independently resolves every contact.
static func _sphere_entry(rel: Vector3, ray: Vector3, radius: float, limit: float) -> float:
	var a := ray.length_squared()
	var b := rel.dot(ray)
	var c := rel.length_squared()-radius*radius
	if c<=0: return 0.0
	var disc := b*b-a*c
	if a<1e-9 or b>=0 or disc<0: return limit
	return minf(limit,c/(-b+sqrt(disc)))

static func _capsule_entry(eye: Vector3, ray: Vector3, a: Vector3, b: Vector3, radius: float, limit: float) -> float:
	var axis := a.direction_to(b)
	var origin := eye-a
	var along := origin.dot(axis)
	var slope := ray.dot(axis)
	var t := _sphere_entry(origin-axis*along,ray-axis*slope,radius,limit)
	if along+t*slope>=0.0 and along+t*slope<=a.distance_to(b): limit = t
	limit = _sphere_entry(origin,ray,radius,limit)
	return _sphere_entry(eye-b,ray,radius,limit)

func _body_distance(eye: Vector3, ray: Vector3, subject, limit: float) -> float:
	if subject is Vector3: return limit # Not pictured yet.
	var feet: Vector3 = subject.pictured
	var delta := feet+Vector3.UP*0.9-eye
	if delta.distance_squared_to(ray*clampf(delta.dot(ray),0,limit))>4.0: return limit
	var q: PackedVector3Array = subject.contact_joints()
	var facing: Vector2 = subject.actor.facing
	var frame := Basis(Vector3.UP,atan2(-facing.x,-facing.y))
	var up := q[10].direction_to(q[8])
	var back := frame.x.cross(up).normalized()
	var torso := Basis(up.cross(back),up,back)
	for i in 3:
		var axes := (torso if i==1 else frame).transposed()
		var radii: Vector3 = [Vector3(.143,.176,.151),Vector3(.193,.297,.143),Vector3(.176,.195,.136)][i]
		limit = _sphere_entry((axes*(eye-q[8+i]))/radii,(axes*ray)/radii,1.0,limit)
	for limb in 4:
		var arm := limb<2
		var base := (11 if arm else 0)+4*(limb%2)
		if subject.actor.lost_limbs.has(["left_arm","right_arm","left_leg","right_leg"][limb]):
			var end := q[base].lerp(q[base+1],.48 if arm else .46)
			limit = _capsule_entry(eye,ray,q[base],end,.059 if arm else .077,limit)
		else:
			for k in 3:
				var r: float = [.073,.060,.056][k] if arm else [.085,.065,.066][k]
				limit = _capsule_entry(eye,ray,q[base+k],q[base+k+1],r,limit)
	return limit

# Frozen combat.gd::cube_hit as the sight uses it: how far along the ray a Meteor cube
# lies. A prepared piece is its cube in the formed attitude; one in flight is a ball.
static func _cube_distance(eye: Vector3, ray: Vector3, cube: Dictionary, limit: float) -> float:
	var from: Vector3 = eye-cube.pos
	if cube.has("radius"):
		var along := -from.dot(ray)
		var disc := along*along-from.length_squared()+float(cube.radius)*float(cube.radius)
		if disc<0.0 or along-sqrt(disc)<0.0: return limit
		return minf(limit,along-sqrt(disc))
	var turn := Basis.from_euler(Vector3(0.23,0.44,-0.12)).transposed()
	var size := Vector3.ONE*float(cube.edge)
	var start := turn*from
	var entry: Variant = AABB(-size*0.5,size).intersects_segment(start,turn*(from+ray*limit))
	return limit if entry == null else minf(limit,start.distance_to(entry))

# The distance from the chest to the point the last aim() found, in metres; and whether
# that point is on something (frozen shoulder_camera.gd::trigger_sight `ranged_contact`).
var aim_range := 0.0
var aim_contact := false
# The fighter's rig the last aim() rested on, else null (frozen shoulder_camera.gd::_sight_hit
# `target_id`; trigger_sight clears it for a Meteor cube before it).
var aim_subject = null

# How far a ray from the eye runs before the ground or scenery, up to `reach`; past window
# glass with `panes`.
func _surface_reach(eye: Vector3, ray: Vector3, reach: float, panes := false) -> float:
	if stage_name == "Riverbank A":
		# Frozen FieldSurface.obstruction: the ground plane stops at the channel,
		# where the river bed is the surface the reticle rests on.
		var surface: Dictionary = load("res://battle_frontend/field_surface.gd").segment(eye,eye+ray*reach,true,{})
		if not surface.is_empty(): reach = eye.distance_to(surface.position)
	else:
		# The ground is linear only between consecutive street samples.
		var breaks := PackedFloat32Array([reach])
		if absf(ray.z)>0.00001:
			for sample: Vector2 in profile:
				var d := (sample.x-eye.z)/ray.z
				if d>0 and d<reach: breaks.append(d)
			breaks.sort()
		var start := 0.0
		var clearance := eye.y-street(eye.z)
		for d in breaks:
			var p := eye+ray*d
			var gap := p.y-street(p.z)
			if clearance<=0.0: return start
			if gap<=0.0:
				reach = lerpf(start,d,clearance/(clearance-gap))
				break
			start = d
			clearance = gap
	return distance(eye,eye+ray*reach,0.0,false,panes)

# The length of a segment that is clear of the ground and scenery (the Viper preview); the
# muzzle's line passes window glass (`panes`), as frozen reticle.gd::muzzle_obstructed's.
func clear_length(from: Vector3, to: Vector3, panes := false) -> float:
	var span := from.distance_to(to)
	return span if span<0.0001 else _surface_reach(from,from.direction_to(to),span,panes)

# `sight`: how far the sight runs. 55 m; a rifle's runs to the camera's far plane
# (frozen shoulder_camera.gd::_surface_hit). It passes window glass into the room, as frozen's
# FieldSurface.obstruction does.
# Only bodies already drawn in this seat's view bias aim.
func aim(camera: Camera3D, feet: Vector3, bodies: Array = [], cubes: Array = [], sight := 55.0) -> Vector3:
	var ray := -camera.global_basis.z
	var eye := camera.global_position
	var reach := _surface_reach(eye,ray,sight,true)
	aim_subject = null
	for body in bodies:
		var at := _body_distance(eye,ray,body,reach)
		if at<reach:
			reach = at
			aim_subject = body
	# The reticle rests on a Meteor cube before what is behind it, so it can be shot.
	for cube: Dictionary in cubes:
		var before := reach
		reach = _cube_distance(eye,ray,cube,reach)
		if reach<before: aim_subject = null
	aim_contact = reach<sight-0.001
	var target := eye+ray*reach
	var direction := (feet+Vector3.UP*1.16).direction_to(target)
	# The worker is told how far along this direction the point lies: the camera sees
	# past things the chest's own line meets.
	aim_range = (feet+Vector3.UP*1.16).distance_to(target)
	return ray if direction.is_zero_approx() else direction

# Frozen shoulder_camera.gd::trigger_sight `bank`: where a Viper's course is aimed.
# On a fighter it lies at the body's depth; in open air or on a cube 0.30 m past the
# reticle point; on ground or a roof it is the point; on a wall 3 m beyond it. The
# worker finds its own mark the same way (arena.rs::viper_mark); this one is for the
# course preview.
func viper_mark(camera: Camera3D, feet: Vector3, bodies: Array = [], cubes: Array = []) -> Vector3:
	var ray := -camera.global_basis.z
	var eye := camera.global_position
	var surface := _surface_reach(eye,ray,55.0)
	var reach := surface
	# The fighter the reticle meets first.
	var peer := Vector3.INF
	var body := reach
	for other in bodies:
		var at := _body_distance(eye,ray,other,body)
		if at<body:
			body = at
			peer = other.contact_joints()[9]
	if peer.is_finite():
		if body<reach:
			var flat := Vector2(ray.x,ray.z)
			var depth := Vector2(peer.x-eye.x,peer.z-eye.z).dot(flat)/flat.length_squared() if flat.length_squared()>1e-8 else body
			var cube_first := false
			for cube: Dictionary in cubes:
				if _cube_distance(eye,ray,cube,body)<body: cube_first = true
			if not cube_first: return eye+ray*clampf(depth,body,surface)
	var open := reach>=55.0-0.001
	for cube: Dictionary in cubes:
		var before := reach
		reach = _cube_distance(eye,ray,cube,reach)
		if reach<before: open = true
	var target := eye+ray*reach
	if open: return target+ray*0.30
	# The surface's normal from two neighbouring rays (frozen: abs(normal.y) > 0.45 is a floor).
	var right := (ray+camera.global_basis.x*0.002).normalized()
	var up := (ray+camera.global_basis.y*0.002).normalized()
	var a := _surface_reach(eye,right,55.0)
	var b := _surface_reach(eye,up,55.0)
	if a<55.0-0.001 and b<55.0-0.001:
		var normal := (eye+right*a-target).cross(eye+up*b-target).normalized()
		if absf(normal.y)>0.45: return target
	var ahead := Vector2(target.x-feet.x,target.z-feet.z).normalized()
	return target+Vector3(ahead.x,0,ahead.y)*3.0

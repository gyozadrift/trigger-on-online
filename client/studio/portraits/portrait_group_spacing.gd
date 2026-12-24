# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

# World-space silhouettes are built once per still photograph. The local render
# meshes and their skinning stay untouched when the floor marks move in depth.
static func jacket(model: Dictionary) -> Dictionary:
	return garment(model,"Jersey")

static func garment(model: Dictionary,piece: String) -> Dictionary:
	model.kit._skin_surface(model.uniform,piece)
	var points: PackedVector3Array = model.kit.rig.global_transform*model.kit.posed_surfaces[piece].points
	var faces := PackedVector3Array()
	for i in model.kit.fitted_surfaces[piece].indices: faces.append(points[i])
	return triangles(faces)

static func triangles(faces: PackedVector3Array) -> Dictionary:
	var bounds := AABB(faces[0],Vector3.ZERO)
	for p in faces: bounds = bounds.expand(p)
	var shell := TriangleMesh.new()
	shell.create_from_faces(faces)
	return {"faces":faces,"shell":shell,"bounds":bounds}

static func cuts(first: Dictionary,second: Dictionary,shift: Vector3) -> bool:
	var limit: AABB = second.bounds
	limit.position -= shift
	if not first.bounds.intersects(limit): return false
	var faces: PackedVector3Array = first.faces
	for i in range(0,faces.size(),3):
		var a := faces[i]
		var b := faces[i+1]
		var c := faces[i+2]
		if not AABB(a,Vector3.ZERO).expand(b).expand(c).grow(.0001).intersects(limit): continue
		if not second.shell.intersect_segment(a+shift,b+shift).is_empty(): return true
		if not second.shell.intersect_segment(b+shift,c+shift).is_empty(): return true
		if not second.shell.intersect_segment(c+shift,a+shift).is_empty(): return true
	return false

static func intersects(first: Dictionary,second: Dictionary,offset := Vector3.ZERO) -> bool:
	return cuts(first,second,offset) or cuts(second,first,-offset)

static func settle(row: Array) -> void:
	var by_id := {}
	for entry: Dictionary in row:
		by_id[entry.id] = entry
	var groups := []
	var paired := {}
	for entry: Dictionary in row:
		var target = entry.model.get("portrait_support")
		if target!=null and by_id.has(target):
			groups.append([entry,by_id[target]])
			paired[entry.id] = true
			paired[target] = true
	for entry: Dictionary in row:
		if paired.has(entry.id): continue
		if entry.role!="Operator": groups.append([entry])
	for entry: Dictionary in row:
		if entry.role=="Operator": groups.append([entry])
	var fixed := []
	for group: Array in groups:
		var surfaces := []
		for entry: Dictionary in group: surfaces.append(jacket(entry.model))
		var shift := Vector3.ZERO
		if group[0].role=="Operator":
			var chassis: MeshInstance3D = group[0].model.tablet.get_node("Chassis")
			surfaces.append(triangles(chassis.global_transform*chassis.mesh.get_faces()))
			var flank: bool = group[0].id==row.front().id or group[0].id==row.back().id
			var outward := signf(group[0].model.root.position.x) if flank else 0.
			shift = _tablet_clearance(surfaces,fixed,outward)
		else:
			# Move linked friends together to preserve their shoulder contact.
			var depth_step := -.025 if group[0].model.root.position.z<0 else .025
			while _overlaps_group(surfaces,fixed,shift): shift.z += depth_step
		for entry: Dictionary in group:
			entry.model.root.position += shift
		for surface: Dictionary in surfaces:
			fixed.append({"surface":surface,"offset":shift})

static func _tablet_clearance(surfaces: Array,fixed: Array,outward: float) -> Vector3:
	# A small sideways step on the end of a row can clear the tablet
	# without putting its owner a full stride ahead of the group.
	var distance := 0.
	while true:
		for lateral: float in [0.,.05,.10] if outward!=0. else [0.]:
			if lateral>distance: continue
			var depth := distance-lateral
			for z: float in [-depth,depth] if depth>0. else [0.]:
				var offset := Vector3(outward*lateral,0,z)
				if not _overlaps_group(surfaces,fixed,offset): return offset
		distance += .025
	return Vector3.ZERO

static func _overlaps_group(surfaces: Array,fixed: Array,shift: Vector3) -> bool:
	for surface: Dictionary in surfaces:
		for previous: Dictionary in fixed:
			if intersects(surface,previous.surface,shift-previous.offset):
				return true
	return false

# An open hand or bent sleeve in front of another jersey can appear to belong
# to the other person. Measure the actual silhouettes at the menu camera angle.
static func clear_trio_gestures(row: Array,slope: float) -> void:
	var centre := _silhouette(row[1].model,slope)
	for i in [0,2]:
		var entry: Dictionary = row[i]
		if entry.model.get("portrait_support")==row[1].id or row[1].model.get("portrait_support")==entry.id:
			continue
		var flank := _silhouette(entry.model,slope)
		var direction := signf(entry.model.root.position.x-row[1].model.root.position.x)
		var offset := 0.
		# The tablet and both hands stay in front while an outside sleeve
		# can overlap its neighbor, as in the larger squad photos.
		var clearance := -.105 if entry.role=="Operator" or row[1].role=="Operator" else .022
		for j in centre.size():
			var a: Vector2 = centre[j]
			var b: Vector2 = flank[j]
			if a.x>a.y or b.x>b.y: continue
			var gap := b.x-a.y if direction>0 else a.x-b.y
			offset = maxf(offset,clearance-gap)
		entry.model.root.position.x += direction*offset

static func _silhouette(model: Dictionary,slope: float) -> Array[Vector2]:
	var strips: Array[Vector2] = []
	strips.resize(40)
	strips.fill(Vector2(INF,-INF))
	model.kit._skin_surface(model.uniform,"Jersey")
	var rig: Transform3D = model.kit.rig.global_transform
	_project(strips,rig*model.kit.posed_surfaces.Jersey.points,model.kit.fitted_surfaces.Jersey.indices,slope)
	for glove: MeshInstance3D in model.gloves:
		for surface in glove.mesh.get_surface_count():
			var world: PackedVector3Array = glove.global_transform*preload("res://game/field_kit.gd").fitted_points(glove,surface)
			_project(strips,world,glove.mesh.surface_get_arrays(surface)[Mesh.ARRAY_INDEX],slope)
	return strips

static func _project(strips: Array[Vector2],points: PackedVector3Array,indices: PackedInt32Array,slope: float) -> void:
	for i in range(0,indices.size(),3):
		for side in 3:
			var a := points[indices[i+side]]
			var b := points[indices[i+(side+1)%3]]
			var ay := a.y+a.z*slope
			var by := b.y+b.z*slope
			if is_equal_approx(ay,by): continue
			var low := maxi(0,ceili((minf(ay,by)-.82)/.025))
			var high := mini(strips.size()-1,floori((maxf(ay,by)-.82)/.025))
			for j in range(low,high+1):
				var x := lerpf(a.x,b.x,(.82+j*.025-ay)/(by-ay))
				strips[j] = Vector2(minf(strips[j].x,x),maxf(strips[j].y,x))

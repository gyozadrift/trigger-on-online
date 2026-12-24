# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

# Shape the low ponytail over the supporting sleeve. The back locks follow
# two tangent arcs and hang vertically again below the arm.
const BEND_START := 0.15
const RADIUS := 0.087
const TURN := 1.47
const REAR := Vector3(0.31457,0,0.94924)
static var _over_sleeve := {}

static func drape_low_ponytail(model: Dictionary) -> void:
	var hair: MeshInstance3D = model.head.find_child("Hair",true,false)
	var original: ArrayMesh = hair.mesh
	if original in _over_sleeve.values(): return
	if not _over_sleeve.has(original):
		_over_sleeve[original] = _draped_mesh(original)
	var finishes: Array[Material] = []
	for i in original.get_surface_count():
		finishes.append(hair.get_surface_override_material(i))
	hair.mesh = _over_sleeve[original]
	for i in finishes.size():
		hair.set_surface_override_material(i,finishes[i])

static func _draped_mesh(original: ArrayMesh) -> ArrayMesh:
	var fitted := ArrayMesh.new()
	var half_sweep := RADIUS*(1.0-cos(TURN))
	var half_drop := RADIUS*sin(TURN)
	for i in original.get_surface_count():
		var arrays := original.surface_get_arrays(i)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		for k in points.size():
			var point := points[k]
			if point.y>=BEND_START or point.z<=0.055: continue
			var length := BEND_START-point.y
			var t := length/RADIUS
			var angle := clampf(minf(t,2*TURN-t),0,TURN)
			var sweep := RADIUS*(1.0-cos(angle))
			var drop := RADIUS*sin(angle)
			if t>TURN:
				sweep = 2*half_sweep-sweep
				drop = 2*half_drop-drop+maxf(0,length-2*TURN*RADIUS)
			var offset := REAR*sweep+Vector3.UP*(length-drop)
			var weight := smoothstep(0.055,0.120,point.z)
			points[k] = point+offset*weight
			# Match the lighting to the bend, including its fade at the temples.
			var u := clampf((point.z-0.055)/0.065,0,1)
			var slope := (cos(angle)-1.0)*Vector3.UP-sin(angle)*REAR
			var bend := Basis(Vector3.RIGHT,Vector3.UP+slope*weight,
				Vector3.BACK+offset*(6.0*u*(1.0-u)/0.065))
			normals[k] = (bend.inverse().transposed()*normals[k]).normalized()
		arrays[Mesh.ARRAY_VERTEX] = points
		arrays[Mesh.ARRAY_NORMAL] = normals
		fitted.add_surface_from_arrays(original.surface_get_primitive_type(i),arrays)
		fitted.surface_set_material(i,original.surface_get_material(i))
	return fitted

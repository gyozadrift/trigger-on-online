# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted
## The two packs have independent copies of the rig. Rebuild their shared
## garment morphs once, before badges, wardrobe layers or poses sample them.
const BODY := [0,3,4,5] # CompactFit, Frame, Volume, Contour
const UNDERARM := [Vector2(-.055,0),Vector2(.075,.035),Vector2(.042,.095),Vector2(-.02,.035)]

static func prepare(kit: Script) -> void:
	if kit.SQUAD_CUTS.has_meta(&"fitted_seams"): return
	var costume: Node = kit.UNIFORM.instantiate()
	var base: ArrayMesh = costume.get_node("Skeleton3D/Uniform").mesh
	costume.free()
	_rebuild(base)
	_rebuild(kit.SQUAD_CUTS)
	kit.SQUAD_CUTS.set_meta(&"fitted_seams",true)

static func _rebuild(mesh: ArrayMesh) -> void:
	# Leave the neck surface, material identities, bones and UVs intact.
	var parts := []
	var surfaces: Array = mesh.get("_surfaces")
	for i in range(1,mesh.get_surface_count()):
		var rest := mesh.surface_get_arrays(i)
		var material := mesh.surface_get_material(i)
		var shapes := mesh.surface_get_blend_shape_arrays(i)
		if material.resource_name=="Jersey":
			_jacket(rest[Mesh.ARRAY_VERTEX],shapes)
		elif material.resource_name=="Trousers":
			_legs(rest[Mesh.ARRAY_VERTEX],shapes)
		# ArrayMesh exposes the imported LODs only in its serialized data.
		# The pinned kit has fewer than 2,000 vertices per surface (16-bit indices).
		var levels: Dictionary = {}
		var lods: Array = surfaces[i].get("lods",[])
		for j in range(0,lods.size(),2):
			var data: PackedByteArray = lods[j+1]
			var indices := PackedInt32Array()
			indices.resize(data.size()>>1)
			for k in indices.size(): indices[k] = data.decode_u16(k*2)
			levels[lods[j]] = indices
		parts.append([rest,shapes,material,mesh.surface_get_name(i),levels])
	for i in range(mesh.get_surface_count()-1,0,-1): mesh.surface_remove(i)
	for part in parts:
		var slot := mesh.get_surface_count()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,part[0],part[1],part[4])
		mesh.surface_set_material(slot,part[2])
		mesh.surface_set_name(slot,part[3])

## A squad photograph rests one friend's hand where a ray meets the other's jacket. On the
## rebuilt shape some rays miss and the friends stand apart, so the studio finds its poses
## on the original garment and changes into a rebuilt copy just before the exposure.
static func wear(model: Dictionary) -> void:
	var uniform: MeshInstance3D = model.uniform
	var mesh: ArrayMesh = uniform.mesh
	if not mesh.has_meta(&"fitted_copy"):
		var copy: ArrayMesh = mesh.duplicate()
		_rebuild(copy)
		mesh.set_meta(&"fitted_copy",copy)
	var weights := range(mesh.get_blend_shape_count()).map(func(i): return uniform.get_blend_shape_value(i))
	uniform.mesh = mesh.get_meta(&"fitted_copy")
	for i in weights.size(): uniform.set_blend_shape_value(i,weights[i])

static func _legs(base: PackedVector3Array, shapes: Array) -> void:
	# A volume increase around each leg's own center can carry the inner
	# folds across the opposite leg. Anchor both sides at the inseam.
	for shape in shapes:
		var points: PackedVector3Array = shape[Mesh.ARRAY_VERTEX]
		for v in base.size():
			var p := base[v]
			var blend := smoothstep(.30,.445,p.y)*(1.0-smoothstep(.80,.89,p.y))
			var seam := blend*(1.0-smoothstep(0,.059,absf(p.x)))
			points[v].x = lerpf(points[v].x,p.x,seam)
		shape[Mesh.ARRAY_VERTEX] = points

static func _jacket(base: PackedVector3Array, shapes: Array) -> void:
	# Blend both sides of each armpit in the same space. The original
	# sleeve expands about the arm while the adjacent fabric expands about
	# the spine. Stacking Frame and Volume used to invert their shared fold.
	for b in BODY.size():
		var points: PackedVector3Array = shapes[BODY[b]][Mesh.ARRAY_VERTEX]
		var ease: Vector2 = UNDERARM[b]
		for v in base.size():
			var p := base[v]
			var x := absf(p.x)
			var blend := smoothstep(1.10,1.245,p.y)*(1.0-smoothstep(1.355,1.425,p.y))
			blend *= smoothstep(.075,.119,x)*(1.0-smoothstep(.17,.23,x))
			var delta := points[v]-p
			if b==1 or b==2:
				# Keep shoulder breadth but taper the sides and the front of
				# the jacket to leave room for the moving upper arm.
				var chest := smoothstep(.88,1.02,p.y)*(1.0-smoothstep(1.32,1.44,p.y))
				var trunk := 1.0-smoothstep(.135,.215,x)
				delta.x *= 1.0-.59*chest*trunk
				delta.z *= 1.0-.56*chest
				var sleeve := smoothstep(1.09,1.21,p.y)*(1.0-smoothstep(1.32,1.40,p.y))
				delta.x += signf(p.x)*.0045*sleeve*smoothstep(.172,.224,x)
			points[v] = p+delta.lerp(Vector3(p.x*ease.x,0,p.z*ease.y),blend)
		shapes[BODY[b]][Mesh.ARRAY_VERTEX] = points

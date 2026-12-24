# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

# The field top has a stitched shoulder opening, three hood islands and two
# drawstrings. A shirt needs a facing that joins that opening to its own neck.
static var shirt_indices := PackedInt32Array()
static var lining_indices := PackedInt32Array()
static var seam: Array[int] = []
static var span := 0

static func _read_pattern(raw: Array) -> void:
	var binding: PackedVector3Array = raw[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = raw[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = raw[Mesh.ARRAY_INDEX]
	var cowl := {}
	for i in range(0,indices.size(),3):
		var hood := true
		var cord := true
		for j in 3:
			var v := indices[i+j]
			var q := uv[v]
			hood = hood and binding[v].y>1.34 and q.x>.239 and q.x<.761 and q.y<.413
			cord = cord and absf(absf(q.x-.5)-.149)<.0049 and q.y>.425 and q.y<.622
		for j in 3:
			var v := indices[i+j]
			if hood: cowl[binding[v].snapped(Vector3.ONE*.00001)] = true
			elif not cord: shirt_indices.append(v)
	var stitches := {}
	for v in shirt_indices:
		var location := binding[v].snapped(Vector3.ONE*.00001)
		if cowl.has(location): stitches[location] = v
	seam.assign(stitches.values())
	seam.sort_custom(func(a: int,b: int): return atan2(binding[a].x,binding[a].z)<atan2(binding[b].x,binding[b].z))
	span = binding.size()
	for i in seam.size():
		var j := (i+1)%seam.size()
		shirt_indices.append_array(PackedInt32Array([seam[i],span+i,seam[j],seam[j],span+i,span+j]))
	lining_indices = shirt_indices.duplicate()
	for i in seam.size():
		var a := span+i
		var b := span+(i+1)%seam.size()
		var inset := seam.size()
		lining_indices.append_array(PackedInt32Array([a,a+inset,b,b,a+inset,b+inset]))

static func cut(arrays: Array,raw: Array,inner: bool,ribcage: int,neck: int,standing_band: bool=false) -> void:
	if seam.is_empty(): _read_pattern(raw)
	# The shirt can build on a fitted outer pattern. Always start at its
	# original vertex count, before appending the shirt's separate inner ring.
	for slot in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TANGENT, Mesh.ARRAY_TEX_UV,
			Mesh.ARRAY_TEX_UV2, Mesh.ARRAY_COLOR, Mesh.ARRAY_BONES, Mesh.ARRAY_WEIGHTS]:
		if arrays[slot]==null: continue
		var stride := 4 if slot in [Mesh.ARRAY_TANGENT,Mesh.ARRAY_BONES,Mesh.ARRAY_WEIGHTS] else 1
		var stream = arrays[slot]
		stream.resize(span*stride)
		for v in seam:
			for j in stride: stream.append(stream[v*stride+j])
		if inner: stream.append_array(stream.slice(span*stride))
		arrays[slot] = stream
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var paint: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var pattern: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	for v in range(span,points.size()):
		var edge := points[seam[(v-span)%seam.size()]]
		var n := Vector2(edge.x/.15,edge.z/.075).normalized()
		var rim := Vector3(n.x*(.050 if inner else .059),1.434+n.y*.024+(.004 if not inner else 0.0),n.y*(.041 if inner else .047)-.006)
		# Fold the shirt's facing beneath the neck. Its visible edge keeps
		# the original cut while the inset closes the view into the jacket.
		points[v] = Vector3(rim.x*.45,rim.y-.012,(rim.z+.006)*.45-.006) if v>=span+seam.size() else rim
		normals[v] = Vector3(n.x*.3,1.0,n.y*.4).normalized()
		if standing_band:
			# A buttoned shirt stands around the neck. Its upper edge narrows
			# towards the throat while the outer fold meets the collar leaves.
			var inside := v>=span+seam.size()
			rim = Vector3(n.x*(.051 if inside else .057),
				1.428+n.y*.021+(.020 if inside else 0.),n.y*(.044 if inside else .050)-.006)
			rim.y -= (.013 if inside else .004)*maxf(0.,-n.y)*(1.-smoothstep(.005,.039,absf(rim.x)))
			points[v] = rim
			normals[v] = Vector3(n.x,.23,n.y).normalized()
		paint[v] = Color((rim.z+.3)/.6,0,clampf(rim.y-.55,0,1))
		pattern[v] = Vector2(rim.x,rim.y)
		# The old shoulder opening is partly bound to the upper arms.
		# Its new inner edge stays at the base of the neck when an arm lifts.
		bones[4*v] = ribcage
		bones[4*v+1] = neck
		weights[4*v] = .6
		weights[4*v+1] = .4
		weights[4*v+2] = 0.0
		weights[4*v+3] = 0.0
	arrays[Mesh.ARRAY_INDEX] = lining_indices if inner else shirt_indices
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = paint
	arrays[Mesh.ARRAY_TEX_UV2] = pattern
	arrays[Mesh.ARRAY_BONES] = bones
	arrays[Mesh.ARRAY_WEIGHTS] = weights

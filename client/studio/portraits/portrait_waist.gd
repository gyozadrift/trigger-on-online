# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const Kit := preload("res://game/field_kit.gd")
const HAND_FITS := preload("res://game/art/portrait_hand_fits.res")
const HEM_FITS := [0,1,2,0,2,2,1,0,1,2]

# Fit the wrist to the visible clothing. A casual top has its own tailored
# surface and may end above the trousers, even though the uniform still exists.
static func _waist_mesh(m: Dictionary,side: float) -> TriangleMesh:
	var item: MeshInstance3D = m.get("dressed_jacket",m.uniform)
	var chest: Transform3D = m.chest.global_transform.affine_inverse()*m.kit.rig.global_transform
	var faces := PackedVector3Array()
	for surface in item.mesh.get_surface_count():
		if m.uniform.mesh.surface_get_material(surface).resource_name not in ["Jersey","Trousers"]: continue
		var arrays := item.mesh.surface_get_arrays(surface)
		var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		var points: PackedVector3Array = chest*m.kit.dressed_points(item,surface)
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for i in range(0,indices.size(),3):
			var v := indices[i]
			var p := points[v]
			if colors[v].g>.45 or p.x*side<-.03 or p.y<.76 or p.y>1.24: continue
			faces.append(points[v])
			faces.append(points[indices[i+1]])
			faces.append(points[indices[i+2]])
	var mesh := TriangleMesh.new()
	mesh.create_from_faces(faces)
	return mesh

static func fit(m: Dictionary,side: int,pocket: bool) -> Dictionary:
	var flank := -1.0 if side==0 else 1.0
	# Start on the nearest authored hem (standard, cropped or long). settle()
	# then projects the fingers onto this recruit's actual posed garment.
	var cut: int = HEM_FITS[m.kit.cut] if m.uniform.visible else -1
	var category := "pocket" if pocket else "hip"
	var suffix := "-%d-%d-%s-%d"%[m.appearance.body,cut,category,side]
	var recipes: Dictionary = HAND_FITS.get_meta("recipes")
	var key: String = m.waist_pose+suffix
	if not recipes.has(key):
		# A group reach can be lowered to a pocket even in a role whose
		# solo pose never uses it. The Laid-back member fits both hand sides.
		key = "Laid-back-Member"+suffix
	var recipe: PackedFloat32Array = recipes[key]
	var angle := deg_to_rad(recipe[0])
	var normal := Vector3(flank*cos(angle),0,-sin(angle))
	var tangent := Vector3(-flank*sin(angle),0,-cos(angle))
	var fingers := (normal*recipe[1]+tangent*recipe[2]-Vector3.UP).normalized()
	var y := -fingers
	var x := (normal*flank).slide(y).normalized().rotated(y,recipe[3]*flank)
	var wrist := tangent*recipe[4]+Vector3.UP*recipe[5]+normal*recipe[6]
	m.gloves[side].set_blend_shape_value(0,.30 if pocket else .22)
	return {"hand":Transform3D(Basis(x,y,x.cross(y)),wrist),"normal":normal}

# Lifting the elbow slightly tugs the jersey. Settle on the posed cloth after
# the arm IK has run, checking the interior of glove triangles at the binding.
static func settle(m: Dictionary,side: int,normal: Vector3) -> float:
	m.kit.animate(m)
	var cloth := _waist_mesh(m,-1.0 if side==0 else 1.0)
	var glove: MeshInstance3D = m.gloves[side]
	var relative: Transform3D = m.chest.global_transform.affine_inverse()*glove.global_transform
	var hand := relative*Kit.fitted_points(glove,0)
	var indices: PackedInt32Array = glove.mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX]
	var samples := {}
	for i in range(0,indices.size(),3):
		var a := hand[indices[i]]
		var b := hand[indices[i+1]]
		var c := hand[indices[i+2]]
		for q: Vector3 in [a,b,c,(a+b)*.5,(b+c)*.5,(c+a)*.5,(a+b+c)/3.]:
			samples[q.snapped(Vector3.ONE*.0002)] = true
	var offset := -INF
	for p: Vector3 in samples:
		var hit := cloth.intersect_segment(p+normal*.15,p-normal*.18)
		if not hit.is_empty(): offset=maxf(offset,normal.dot(hit.position-p))
	if not is_finite(offset): return 0.
	offset += .0016
	# A fold or trim corner can enter between samples. Test the actual triangle
	# edges in both directions so a sharp jacket hem cannot pierce the hand.
	var bounds := AABB(hand[0],Vector3.ZERO)
	for p in hand: bounds=bounds.expand(p)
	bounds = bounds.grow(.012)
	bounds.position += normal*offset
	var nearby := PackedVector3Array()
	var cloth_faces := cloth.get_faces()
	for i in range(0,cloth_faces.size(),3):
		var face_bounds := AABB(cloth_faces[i],Vector3.ZERO).expand(cloth_faces[i+1]).expand(cloth_faces[i+2]).grow(.0001)
		if bounds.intersects(face_bounds): nearby.append_array(cloth_faces.slice(i,i+3))
	if nearby.is_empty(): return offset
	# Work in centimetres for the intersection test. Godot's triangle
	# tolerance otherwise discards narrow fingertip and jacket-trim facets.
	for i in nearby.size(): nearby[i] *= 100.
	var patch := TriangleMesh.new()
	patch.create_from_faces(nearby)
	var faces := PackedVector3Array()
	for idx in indices: faces.append(hand[idx]*100.)
	var glove_mesh := TriangleMesh.new()
	glove_mesh.create_from_faces(faces)
	for attempt in 12:
		var translation := normal*(offset*100.)
		if not _crosses(faces,translation,patch) and not _crosses(nearby,-translation,glove_mesh): break
		offset += .00065
	return offset

static func _crosses(faces: PackedVector3Array,offset: Vector3,mesh: TriangleMesh) -> bool:
	for i in range(0,faces.size(),3):
		for j in 3:
			if not mesh.intersect_segment(faces[i+j]+offset,faces[i+(j+1)%3]+offset).is_empty(): return true
	return false

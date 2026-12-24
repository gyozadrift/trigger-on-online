# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

# Fit hands that cross the body to the outer face of the opposite sleeve.
# Skin weights identify that sleeve even when both elbows overlap on screen.
static func outer_surface(model: Dictionary,side: int) -> TriangleMesh:
	var cloth: MeshInstance3D = model.get("dressed_jacket",model.uniform)
	var sleeve := "R" if side==0 else "L"
	var faces := PackedVector3Array()
	var chest_inverse: Transform3D = model.chest.global_transform.affine_inverse()
	for i in cloth.mesh.get_surface_count():
		if model.uniform.mesh.surface_get_material(i).resource_name!="Jersey": continue
		var arrays := cloth.mesh.surface_get_arrays(i)
		var joints: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var points: PackedVector3Array = chest_inverse*model.kit.rig.global_transform*model.kit.dressed_points(cloth,i)
		var belongs := PackedByteArray()
		belongs.resize(points.size())
		for v in points.size():
			var strongest := v*4
			for j in range(strongest+1,strongest+4):
				if weights[j]>weights[strongest]: strongest=j
			var joint := cloth.skin.get_bind_name(joints[strongest])
			if joint in ["Arm"+sleeve,"ElbowFold"+sleeve,"Forearm"+sleeve]: belongs[v]=1
		for j in range(0,indices.size(),3):
			if belongs[indices[j]]+belongs[indices[j+1]]+belongs[indices[j+2]]==0: continue
			faces.append(points[indices[j]])
			faces.append(points[indices[j+1]])
			faces.append(points[indices[j+2]])
	var shell := TriangleMesh.new()
	shell.create_from_faces(faces)
	return shell

static func contact_offset(model: Dictionary,side: int,outward: Vector3) -> float:
	var shell := outer_surface(model,side)
	var glove: MeshInstance3D = model.gloves[side]
	var to_chest: Transform3D = model.chest.global_transform.affine_inverse()*glove.global_transform
	var offset := -INF
	for surface in glove.mesh.get_surface_count():
		var points: PackedVector3Array = to_chest*preload("res://game/field_kit.gd").fitted_points(glove,surface)
		for p in points:
			var hit := shell.intersect_segment(p+outward*.18,p-outward*.10)
			if not hit.is_empty(): offset=maxf(offset,outward.dot(hit.position-p))
	return clampf(offset+.003,0,.12)

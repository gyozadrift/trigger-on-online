# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

static var core := StandardMaterial3D.new()
static var halo := ShaderMaterial.new()
static var straight_halo: ArrayMesh

static func _static_init() -> void:
	core.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	core.cull_mode = BaseMaterial3D.CULL_DISABLED
	core.vertex_color_use_as_albedo = true
	core.vertex_color_is_srgb = true
	halo.shader = preload("res://battle_frontend/kogetsu_halo.gdshader")

# The feather follows the actual curved cross sections. Its screen width
# shrinks with the projected face when the blade turns edge-on.
static func fill(mesh: ArrayMesh, spine: PackedVector3Array, bevel: PackedVector3Array) -> void:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var tangents := PackedFloat32Array()
	var uvs := PackedVector2Array()
	var widths := PackedVector2Array()
	for i in bevel.size():
		var center := (bevel[i]+spine[i])*0.5
		var start := maxi(0,i-1)
		var end := mini(bevel.size()-1,i+1)
		var along := (bevel[end]+spine[end]-bevel[start]-spine[start]).normalized()
		var across := bevel[i].direction_to(spine[i])
		for side in 2:
			vertices.append(center)
			normals.append(along)
			tangents.append_array(PackedFloat32Array([across.x,across.y,across.z,1.0]))
			uvs.append(Vector2(float(i)/float(bevel.size()-1),float(side)))
			widths.append(Vector2(bevel[i].distance_to(spine[i])*0.5,0))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TANGENT] = tangents
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = widths
	if mesh.get_surface_count()>0: mesh.clear_surfaces()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLE_STRIP,arrays)
	mesh.surface_set_material(0,halo)

static func fit(steel: MeshInstance3D, spine: PackedVector3Array, bevel: PackedVector3Array) -> void:
	if straight_halo==null:
		straight_halo = ArrayMesh.new()
		fill(straight_halo,spine,bevel)
	var light := MeshInstance3D.new()
	light.name = "BladeHalo"
	light.mesh = straight_halo
	light.extra_cull_margin = 0.08
	light.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	steel.material_override = core
	steel.add_child(light)

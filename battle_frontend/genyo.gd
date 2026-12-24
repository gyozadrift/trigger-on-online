# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const Props := preload("res://battle_frontend/trigger_props.gd")
const HINGE := 0.35
const TIP := 0.985
const VERTICES_PER_ROW := 12
static var stations: Array[Vector3] = []
static var sections: Array[PackedVector3Array] = []
static var colors := PackedColorArray()
static var indices := PackedInt32Array()

static func _static_init() -> void:
	for i in range(1,Props.BLADE_STATIONS.size()):
		var a: Vector3 = Props.BLADE_STATIONS[i-1]
		var b: Vector3 = Props.BLADE_STATIONS[i]
		var steps := ceili((b.x-a.x)/0.055)
		for step in steps:
			stations.append(a.lerp(b,float(step)/steps))
	stations.append(Props.BLADE_STATIONS.back())
	for row in stations.size():
		var vertices := PackedVector3Array()
		for side in [1.0,-1.0]:
			var section := Props._blade_section(stations[row],side)
			for face in 3:
				var tint: Color = Props.blade_tint(face,stations[row].x)
				var start := row*VERTICES_PER_ROW+vertices.size()
				vertices.append(section[face])
				vertices.append(section[face+1])
				colors.append(tint)
				colors.append(tint)
				if row+1<stations.size():
					for offset in [0,VERTICES_PER_ROW,VERTICES_PER_ROW+1,0,VERTICES_PER_ROW+1,1]:
						indices.append(start+offset)
		sections.append(vertices)

static func row_pose(row: int, bend: Vector3) -> Transform3D:
	var depth := stations[row].x
	var length := maxf(depth-HINGE,0.0)
	if length<=0.0 or bend.is_zero_approx(): return Transform3D.IDENTITY
	var curvature := bend.length()/(TIP-HINGE)
	var angle := curvature*length
	var toward := bend.normalized()
	var basis := Basis(Vector3.FORWARD.cross(toward),angle)
	var center := Vector3.FORWARD*(HINGE+sin(angle)/curvature)+toward*((1.0-cos(angle))/curvature)
	return Transform3D(basis,center-basis*(Vector3.FORWARD*depth))

static func set_bend(steel: MeshInstance3D, bend: Vector3) -> void:
	var previous: Vector3 = steel.get_meta("genyo_bend",Vector3.ZERO)
	if previous.is_equal_approx(bend): return
	steel.set_meta("genyo_bend",bend)
	if bend.is_zero_approx():
		steel.mesh = steel.get_meta("straight_blade")
		steel.get_node("BladeHalo").mesh = Props.BladeLight.straight_halo
		steel.remove_meta("genyo_edge")
		return
	if not steel.has_meta("straight_blade"):
		steel.set_meta("straight_blade",steel.mesh)
		steel.set_meta("reshaped_blade",ArrayMesh.new())
		steel.set_meta("reshaped_halo",ArrayMesh.new())
	var vertices := PackedVector3Array()
	var edge_points := PackedVector3Array()
	var spine := PackedVector3Array()
	for row in stations.size():
		var section := row_pose(row,bend)*sections[row]
		vertices.append_array(section)
		edge_points.append(section[5])
		spine.append(section[0])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh: ArrayMesh = steel.get_meta("reshaped_blade")
	mesh.clear_surfaces()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	steel.mesh = mesh
	steel.set_meta("genyo_edge",edge_points)
	var light: ArrayMesh = steel.get_meta("reshaped_halo")
	Props.BladeLight.fill(light,spine,edge_points)
	steel.get_node("BladeHalo").mesh = light


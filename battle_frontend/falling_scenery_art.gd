# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const RankStage = preload("res://battle_frontend/rank_stage.gd")

var moving := {}
var stumps: Array[Node3D] = []
var wires: MultiMesh
var cable_rest: Array = []
var changed_cables := {}

static func cable_segment(a: Vector3, b: Vector3, width: float) -> Transform3D:
	var span := b-a
	var axes := Basis(Quaternion(Vector3.UP,span.normalized()))
	return Transform3D(axes*Basis.from_scale(Vector3(width,span.length(),width)),(a+b)*0.5)

static func build_cables(field: Node3D, cables: Array) -> void:
	var poses: Array[Transform3D] = []
	var colors := PackedColorArray()
	var rest: Array = []
	for cable: Dictionary in cables:
		var curve := RankStage.cable_curve(cable.start,cable.end,cable.sag)
		var start := poses.size()
		for i in range(1,curve.size()):
			poses.append(cable_segment(curve[i-1],curve[i],cable.width))
			colors.append(Color(cable.tint))
		rest.append(poses.slice(start))
	var sheath := CylinderMesh.new()
	sheath.radial_segments = 6
	sheath.rings = 0
	sheath.height = 1.0
	sheath.top_radius = 0.5
	sheath.bottom_radius = 0.5
	var batch := MultiMesh.new()
	batch.mesh = sheath
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.instance_count = poses.size()
	for i in poses.size():
		batch.set_instance_transform(i,poses[i])
		batch.set_instance_color(i,colors[i])
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.roughness = 0.53
	var lines := MultiMeshInstance3D.new()
	lines.name = "PowerLines"
	lines.multimesh = batch
	lines.material_override = material
	field.add_child(lines)
	field.set_meta("cable_rest_poses",rest)

func begin(field: Node3D, unit: Dictionary) -> void:
	var body: AABB = unit.body
	var pivot: Vector3 = unit.fall.pivot
	var upper_parts: Array = []
	var stump_batches := {}
	var timber := field.get_node_or_null("Woodland Trunks") as MultiMeshInstance3D
	for entry: Array in field.get_meta("structure_instances")[body]:
		var batch: MultiMesh = entry[0]
		var original: Transform3D = entry[2]
		var upper := original
		if timber and batch == timber.multimesh:
			var height := (pivot.y-original.origin.y)/original.basis.y.y
			var cut_pieces := preload("res://battle_frontend/woodland_timber.gd").split_trunk(height)
			var stump := Node3D.new()
			stump.name = "CutStump"
			for i in cut_pieces.size():
				var pieces := MultiMesh.new()
				pieces.transform_format = MultiMesh.TRANSFORM_3D
				pieces.use_colors = true
				pieces.mesh = cut_pieces[i]
				pieces.instance_count = 1
				pieces.set_instance_transform(0,original)
				pieces.set_instance_color(0,entry[3])
				var piece := MultiMeshInstance3D.new()
				piece.multimesh = pieces
				piece.material_override = timber.material_override
				stump.add_child(piece)
				if i==1: upper_parts.append([pieces,0,original])
			field.add_child(stump)
			stumps.append(stump)
			batch.set_instance_transform(entry[1],Transform3D(Basis.from_scale(Vector3.ONE*0.001),Vector3.DOWN*100))
			continue
		if (batch.mesh is BoxMesh or batch.mesh is CylinderMesh) and original.basis.y.normalized().is_equal_approx(Vector3.UP):
			var bottom := original.origin.y-original.basis.y.y*0.5
			var top := original.origin.y+original.basis.y.y*0.5
			if top<=pivot.y:
				continue
			if bottom<pivot.y:
				var lower := original
				lower.basis.y = Vector3.UP*(pivot.y-bottom)
				lower.origin.y = (bottom+pivot.y)*0.5
				if not stump_batches.has(batch.mesh): stump_batches[batch.mesh]=[]
				stump_batches[batch.mesh].append([lower,entry[3]])
				upper.basis.y = Vector3.UP*(top-pivot.y)
				upper.origin.y = (top+pivot.y)*0.5
				batch.set_instance_transform(entry[1],upper)
		upper_parts.append([batch,entry[1],upper])
	if not stump_batches.is_empty():
		var stump := Node3D.new()
		stump.name = "CutStump"
		var detail := field.get_node("Detail") as MultiMeshInstance3D
		for mesh: Mesh in stump_batches:
			var lower: Array=stump_batches[mesh]
			var pieces := MultiMesh.new()
			pieces.mesh=mesh
			pieces.transform_format=MultiMesh.TRANSFORM_3D
			pieces.use_colors=true
			pieces.instance_count=lower.size()
			for i in lower.size():
				pieces.set_instance_transform(i,lower[i][0])
				pieces.set_instance_color(i,lower[i][1])
			var stump_piece:=MultiMeshInstance3D.new()
			stump_piece.multimesh=pieces
			stump_piece.material_override=detail.material_override
			stump.add_child(stump_piece)
		field.add_child(stump)
		stumps.append(stump)
	moving[body] = upper_parts
	if not wires and field.has_meta("cable_rest_poses"):
		wires = (field.get_node("PowerLines") as MultiMeshInstance3D).multimesh
		cable_rest = field.get_meta("cable_rest_poses")

func sync(stage) -> void:
	if moving.is_empty():
		return
	var dirty := {}
	for body: AABB in moving.keys():
		var fall: Transform3D = stage.fall_transform(body)
		for entry: Array in moving[body]:
			entry[0].set_instance_transform(entry[1],fall*entry[2])
		for id: int in stage.support_cables.get(body,[]):
			dirty[id] = true
		var state: Dictionary = stage.falls[body]
		if state.age>=state.duration:
			moving.erase(body)
	for id: int in dirty:
		var curve: PackedVector3Array = stage.cable_points(id)
		var segments := curve.size()-1
		for i in segments:
			wires.set_instance_transform(id*segments+i,cable_segment(curve[i],curve[i+1],stage.cables[id].width))
		changed_cables[id] = true

func reset() -> void:
	for id: int in changed_cables:
		var poses: Array = cable_rest[id]
		for i in poses.size():
			wires.set_instance_transform(id*poses.size()+i,poses[i])
	for stump in stumps:
		stump.free()
	changed_cables.clear()
	stumps.clear()
	moving.clear()

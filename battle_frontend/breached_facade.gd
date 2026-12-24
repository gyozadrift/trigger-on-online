# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Node3D

const Shell := preload("res://battle_frontend/building_shell.gd")
const UNIT := AABB(Vector3(-0.5,-0.5,-0.5),Vector3.ONE)

func rebuild(field: Node3D,unit: Dictionary,entries: Array) -> void:
	for child in get_children():
		child.free()
	var facade: MultiMeshInstance3D = field.get_node("Facade")
	var glass := field.get_node_or_null("Glazing") as MultiMeshInstance3D
	var floors := field.get_node_or_null("Floors") as MultiMeshInstance3D
	var guards := field.get_node_or_null("Stair Guards") as MultiMeshInstance3D
	var roofing := field.get_node_or_null("Roofing") as MultiMeshInstance3D
	var reveals := field.get_node_or_null("Reveals") as MultiMeshInstance3D
	var gables := field.get_node_or_null("Gable") as MultiMeshInstance3D
	var body: AABB = unit.body
	var skin_parts:Array=unit.get("shell",[])
	if unit.has("shell"): skin_parts=_interior_surfaces(field,unit,entries)
	if glass:
		var indices: Dictionary = field.get_meta("window_glazing").get(body,{})
		for pane: AABB in unit.get("broken_glass",{}):
			glass.multimesh.set_instance_transform(indices[pane],Transform3D(Basis.from_scale(Vector3.ONE*0.001),Vector3.DOWN*100))
	for entry: Array in entries:
		var batch: MultiMesh = entry[0]
		var index: int = entry[1]
		var pose: Transform3D = entry[2]
		if entry.size()>4:
			if entry[4] is Array: continue
			# Packaged roof equipment comes off its mounting as one assembly.
			if entry[4] in unit.pieces: continue
		elif batch==facade.multimesh:
			if not unit.has("shell"): continue
			if unit.shell.is_empty():
				batch.set_instance_transform(index,Transform3D(Basis.from_scale(Vector3.ONE*0.001),Vector3.DOWN*100))
				continue
			var mesh := _skin(body,unit.kind,skin_parts)
			var remnant := MultiMeshInstance3D.new()
			remnant.material_override = facade.material_override
			remnant.multimesh = MultiMesh.new()
			remnant.multimesh.transform_format = MultiMesh.TRANSFORM_3D
			remnant.multimesh.use_custom_data = true
			remnant.multimesh.use_colors = true
			remnant.multimesh.mesh = mesh
			remnant.multimesh.instance_count = 1
			remnant.multimesh.set_instance_transform(0,pose)
			var family := batch.get_instance_custom_data(index)
			family.a += 0.5
			remnant.multimesh.set_instance_custom_data(0,family)
			remnant.multimesh.set_instance_color(0,entry[3])
			add_child(remnant)
		elif glass and batch==glass.multimesh:
			continue
		elif reveals and batch==reveals.multimesh:
			var pane_bounds := pose*UNIT
			if not unit.holes.any(func(hole: AABB): return hole.intersects(pane_bounds)): continue
		elif (floors and batch==floors.multimesh) or (roofing and batch==roofing.multimesh) or (guards and batch==guards.multimesh) or batch.mesh.resource_name=="Interior stair flight":
			if not unit.has("shell"): continue
		elif gables and batch==gables.multimesh:
			if not unit.has("roof_patches"): continue
			var roof_mesh := _roof_mesh(pose,unit.roof_patches,entry[3])
			if roof_mesh!=null:
				var roof := MeshInstance3D.new()
				roof.mesh = roof_mesh
				roof.transform = pose
				roof.material_override = gables.material_override
				add_child(roof)
		else:
			var bounds := pose*UNIT
			var parts: Array[AABB] = [bounds]
			for hole: AABB in unit.holes:
				var next: Array[AABB] = []
				for piece in parts:
					next.append_array(Shell.subtract(piece,hole))
				parts = next
			if parts.size()==1 and parts[0]==bounds:
				continue
			for piece in parts:
				var trim := MeshInstance3D.new()
				var box := BoxMesh.new()
				box.size = piece.size
				trim.mesh = box
				trim.position = piece.get_center()
				var color := StandardMaterial3D.new()
				color.albedo_color = entry[3]
				trim.material_override = color
				add_child(trim)
		batch.set_instance_transform(index,Transform3D(Basis.from_scale(Vector3.ONE*0.001),Vector3.DOWN*100))
	for sign: Label3D in field.get_meta("structure_signs").get(body,[]):
		for hole: AABB in unit.holes:
			if hole.grow(0.18).has_point(sign.position):
				sign.hide()

# A punched facade needs a new wall mesh. Floors, rails and complete flights
# already have finished render meshes; keep each until its own supports change.
func _interior_surfaces(field:Node3D,unit:Dictionary,entries:Array) -> Array:
	var shell:Dictionary={}
	for part:AABB in unit.shell: shell[part]=true
	var materials:Dictionary={}
	for child in field.get_children():
		if child is MultiMeshInstance3D: materials[child.multimesh]=child.material_override
	var skin:=shell.duplicate()
	for entry:Array in entries:
		if entry.size()<5 or not entry[4] is Array: continue
		var originals:Array=entry[4]
		var whole:=true
		for piece:AABB in originals:
			skin.erase(piece)
			if not shell.has(piece): whole=false
		if whole: continue
		var batch:MultiMesh=entry[0]
		var index:int=entry[1]
		var pose:Transform3D=entry[2]
		batch.set_instance_transform(index,Transform3D(Basis.from_scale(Vector3.ONE*0.001),Vector3.DOWN*100))
		var fragments:Array=[]
		var total:=0
		for source:AABB in originals:
			var parts:Array[AABB]=[]
			if shell.has(source): parts.append(source)
			else:
				var envelope:=source.grow(0.0003)
				for piece:AABB in unit.shell:
					if envelope.encloses(piece):
						parts.append(piece)
						skin.erase(piece)
			total+=parts.size()
			fragments.append(parts)
		if total==0: continue
		if batch.mesh.resource_name=="Interior stair flight":
			var flight:=MeshInstance3D.new()
			flight.mesh=preload("res://battle_frontend/interior_stair_mesh.gd").damaged(fragments,pose,unit.kind=="house")
			flight.transform=pose
			flight.material_override=materials[batch]
			add_child(flight)
		else:
			var node:=MultiMeshInstance3D.new()
			var boxes:=MultiMesh.new()
			boxes.transform_format=MultiMesh.TRANSFORM_3D
			boxes.use_colors=batch.use_colors
			boxes.use_custom_data=batch.use_custom_data
			boxes.mesh=batch.mesh
			boxes.instance_count=total
			for i in total:
				var piece:AABB=fragments[0][i]
				boxes.set_instance_transform(i,Transform3D(Basis.from_scale(piece.size),piece.get_center()))
				if boxes.use_colors: boxes.set_instance_color(i,entry[3])
				if boxes.use_custom_data: boxes.set_instance_custom_data(i,batch.get_instance_custom_data(index))
			node.multimesh=boxes
			node.material_override=materials[batch]
			add_child(node)
	return skin.keys()

func _skin(body: AABB,kind: String,slabs: Array) -> ArrayMesh:
	var src := BoxMesh.new().get_mesh_arrays()
	var vertices: PackedVector3Array = src[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = src[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = src[Mesh.ARRAY_INDEX]
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var columns:=Shell.columns(body,kind)
	for slab: AABB in slabs:
		var column:=AABB()
		if slab.size.x<=Shell.POST_WIDTH+0.001 and slab.size.z<=Shell.POST_WIDTH+0.001:
			for post: AABB in columns:
				if post.grow(0.001).encloses(slab):
					column=post
					break
		for i in indices:
			var p := slab.get_center()+vertices[i]*slab.size
			var n := normals[i]
			var axis := n.abs().max_axis_index()
			var exterior := body.end[axis] if n[axis]>0 else body.position[axis]
			var inner := absf(exterior-p[axis])>0.002
			var jamb := axis!=1 and minf(absf(body.end[axis]-p[axis]),absf(body.position[axis]-p[axis]))>Shell.THICKNESS+0.002
			var finish:=float(jamb)
			if axis!=1 and column.has_volume() and minf(absf(p[axis]-column.position[axis]),absf(p[axis]-column.end[axis]))<0.001: finish=2.0
			tool.set_uv2(Vector2(float(inner),finish))
			tool.set_normal(n)
			tool.add_vertex((p-body.get_center())/body.size)
	var floor_arrays := [0,1,2,0,2,3]
	var floor_corners := [Vector2(-0.5,-0.5),Vector2(0.5,-0.5),Vector2(0.5,0.5),Vector2(-0.5,0.5)]
	for i: int in floor_arrays:
		var corner: Vector2 = floor_corners[i]
		tool.set_uv2(Vector2(1,0))
		tool.set_normal(Vector3.UP)
		tool.add_vertex(Vector3(corner.x,-0.5+0.008/body.size.y,corner.y))
	return tool.commit()

func _roof_mesh(pose: Transform3D,patches: Array,pigment: Color) -> ArrayMesh:
	if patches.is_empty(): return null
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.set_color(pigment)
	var inv := pose.affine_inverse()
	for rect: Rect2 in patches:
		var p := inv*Vector3(rect.position.x,pose.origin.y,rect.position.y)
		var q := inv*Vector3(rect.end.x,pose.origin.y,rect.end.y)
		var lo := p.min(q)
		var hi := p.max(q)
		for half: int in [-1,1]:
			var z0 := maxf(lo.z,-0.5 if half<0 else 0.0)
			var z1 := minf(hi.z,0.0 if half<0 else 0.5)
			if z1-z0<0.00001: continue
			var a := Vector3(lo.x,maxf(0,1.0-2.0*absf(z0)),z0)
			var b := Vector3(hi.x,a.y,z0)
			var c := Vector3(hi.x,maxf(0,1.0-2.0*absf(z1)),z1)
			var d := Vector3(lo.x,c.y,z1)
			_quad(tool,[a,b,c,d],Vector3(0,0.5,half).normalized())
			var ring := [a,b,c,d]
			for i in 4:
				var u: Vector3 = ring[i]
				var v: Vector3 = ring[(i+1)%4]
				_quad(tool,[u,u*Vector3(1,0,1),v*Vector3(1,0,1),v],(v-u).cross(Vector3.UP).normalized()*-1.0)
	return tool.commit()

func _quad(tool: SurfaceTool,vertices: Array,normal: Vector3) -> void:
	for order in [[0,1,2],[0,2,3]]:
		var a: Vector3 = vertices[order[0]]
		var b: Vector3 = vertices[order[1]]
		var c: Vector3 = vertices[order[2]]
		var cross := (b-a).cross(c-a)
		if cross.length_squared()<0.00000001: continue
		tool.set_normal(normal)
		for pt in ([a,b,c] if cross.dot(normal)<0 else [a,c,b]):
			tool.add_vertex(pt)

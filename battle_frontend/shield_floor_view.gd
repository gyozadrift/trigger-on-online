# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Node3D

const Shell := preload("res://battle_frontend/building_shell.gd")
var intact_sections := {}
var falling: Array[Dictionary] = []

# Remnants keep the original room's world-space floor and ceiling finish.
# Rebuild these two small batches only when the set of held pieces changes.
func rebuild(field: Node3D, owners: Dictionary, sections: Dictionary, cube: BoxMesh, concrete: Material) -> void:
    for child in get_children(): child.free()
    intact_sections.clear()
    if owners.is_empty(): return
    var facade := field.get_node_or_null("Facade") as MultiMeshInstance3D
    var floors := field.get_node_or_null("Floors") as MultiMeshInstance3D
    var originals: Dictionary = field.get_meta("structure_instances")
    var finishes := {}
    var groups := [[],[]]
    var drawn := {}
    for part: AABB in owners:
        var owner: AABB = owners[part]
        if not finishes.has(owner):
            var finish := {"room":false,"ink":Color("a9a59c"),"custom":Color(0,0,0,0)}
            for entry: Array in originals.get(owner,[]):
                var batch: MultiMesh = entry[0]
                if facade and floors and batch==facade.multimesh:
                    finish.room = true
                    finish.custom = batch.get_instance_custom_data(entry[1])
                    break
                if (entry[2] * AABB(-Vector3.ONE*0.5,Vector3.ONE)).is_equal_approx(owner):
                    finish.ink = entry[3]
            finishes[owner] = finish
        var finish: Dictionary = finishes[owner]
        var data: Color = finish.custom
        data.b = 0.0
        data.a = float(part.position.y >= owner.end.y-Shell.THICKNESS-0.003)
        if sections.has(part):
            var section: Dictionary = sections[part]
            var material: Material = floors.material_override if finish.room else concrete
            var mesh := cut_mesh(section.planes,section.center,material,concrete)
            if mesh.get_surface_count()>0:
                var batch := MultiMesh.new()
                batch.transform_format = MultiMesh.TRANSFORM_3D
                batch.use_colors = true
                batch.use_custom_data = true
                batch.mesh = mesh
                batch.instance_count = 1
                batch.set_instance_transform(0,Transform3D.IDENTITY)
                batch.set_instance_color(0,finish.ink)
                batch.set_instance_custom_data(0,data)
                var skin := MultiMeshInstance3D.new()
                skin.multimesh = batch
                skin.position = section.center
                add_child(skin)
                intact_sections[part] = {"node":skin,"parts":section.parts}
                for member: AABB in section.parts: drawn[member] = true
        groups[int(finish.room)].append([part,finish.ink,data])
    for group in groups.size():
        var pieces: Array = groups[group].filter(func(row: Array): return not drawn.has(row[0]))
        if pieces.is_empty(): continue
        var batch := MultiMesh.new()
        batch.transform_format = MultiMesh.TRANSFORM_3D
        batch.use_colors = true
        batch.use_custom_data = group==1
        batch.mesh = cube
        batch.instance_count = pieces.size()
        for i in pieces.size():
            var part: AABB = pieces[i][0]
            batch.set_instance_transform(i,Transform3D(Basis.from_scale(part.size),part.get_center()))
            batch.set_instance_color(i,pieces[i][1])
            if batch.use_custom_data: batch.set_instance_custom_data(i,pieces[i][2])
        var skin := MultiMeshInstance3D.new()
        skin.multimesh = batch
        skin.material_override = floors.material_override if group==1 else concrete
        add_child(skin)

func release_sections(dropped: Array, floor_at: Callable) -> Array:
    if dropped.is_empty() or intact_sections.is_empty(): return dropped
    var loose := dropped.duplicate()
    for first: AABB in intact_sections:
        var section: Dictionary = intact_sections[first]
        if first not in dropped or not section.parts.all(func(part: AABB): return part in dropped): continue
        for part: AABB in section.parts: loose.erase(part)
        var skin: MultiMeshInstance3D = section.node
        var box := skin.multimesh.mesh.get_aabb()
        var sole := skin.position+Vector3(box.get_center().x,box.position.y,box.get_center().z)
        var distance := maxf(0.0,sole.y-float(floor_at.call(sole)))
        if distance>0.01:
            skin.reparent(get_parent())
            falling.append({"node":skin,"from":skin.position.y,"distance":distance,"age":0.0})
    return loose

func advance_fall(dt: float, gravity: float) -> void:
    for i in range(falling.size()-1,-1,-1):
        var part := falling[i]
        part.age += dt
        var descent: float = 0.5*gravity*part.age*part.age
        part.node.position.y = part.from-minf(part.distance,descent)
        if descent>=part.distance:
            part.node.queue_free()
            falling.remove_at(i)

# Intersect the original solid slab with the actual shield. Work relative to
# the anchor so far-away map coordinates don't lose fine edges at the bevel.
static func cut_mesh(world_planes: Array, center: Vector3, finish: Material, fracture: Material) -> ArrayMesh:
    var planes: Array[Plane] = []
    for face: Plane in world_planes:
        planes.append(Plane(face.normal,face.d-face.normal.dot(center)))
    var corners := Geometry3D.compute_convex_mesh_points(planes)
    var mesh := ArrayMesh.new()
    for side in 2:
        var surface := SurfaceTool.new()
        surface.begin(Mesh.PRIMITIVE_TRIANGLES)
        surface.set_material(finish if side==0 else fracture)
        var triangles := 0
        for face in planes:
            if (side==0)!=(absf(face.normal.y)>0.9999): continue
            var vertices: Array[Vector3] = []
            var middle := Vector3.ZERO
            for point in corners:
                if absf(face.distance_to(point))<0.00005:
                    vertices.append(point)
                    middle+=point
            if vertices.size()<3: continue
            middle/=vertices.size()
            var u := face.normal.cross(Vector3.UP if absf(face.normal.y)<0.9 else Vector3.RIGHT).normalized()
            var v := u.cross(face.normal)
            vertices.sort_custom(func(a: Vector3,b: Vector3):
                var p := a-middle
                var q := b-middle
                return atan2(p.dot(v),p.dot(u))<atan2(q.dot(v),q.dot(u)))
            for k in range(1,vertices.size()-1):
                for point in [vertices[0],vertices[k],vertices[k+1]]:
                    surface.set_normal(face.normal)
                    surface.add_vertex(point)
                triangles+=1
        if triangles>0: surface.commit(mesh)
    return mesh

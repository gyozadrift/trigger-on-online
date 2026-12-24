# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends MeshInstance3D

const FABRIC := preload("res://battle_frontend/captain_badge.gdshader")
# Down from the tab's flat top, half-width in profile, and thickness toward the sleeve.
const SECTIONS := [
    Vector3(0,.026,.015),Vector3(.010,.030,.018),Vector3(.034,.035,.022),
    Vector3(.055,.046,.039),Vector3(.078,.062,.060),Vector3(.090,.062,.061),
    Vector3(.112,.039,.060),Vector3(.140,.022,.057)]
static var badge_mesh: ArrayMesh

# Points on the dressed crown and the outer deltoid retain the uniform's bind weights.
# Their posed envelope seats the rigid upright plaque as the fabric underneath it moves.
var samples := []
var bind_bones := {}
var bind_poses := {}

func fit(uniform: MeshInstance3D,surface: int,points: PackedVector3Array,rig: Skeleton3D) -> void:
    name = "CaptainBadge"
    if not badge_mesh: badge_mesh = _mesh()
    mesh = badge_mesh
    var material := ShaderMaterial.new()
    material.shader = FABRIC
    material_override = material
    uniform.add_child(self)
    var arrays := uniform.mesh.surface_get_arrays(surface)
    var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
    var nearby := []
    for tri in range(0,indices.size(),3):
        var a := points[indices[tri]]
        var b := points[indices[tri+1]]
        var c := points[indices[tri+2]]
        if minf(a.x,minf(b.x,c.x))<-.14 and maxf(a.y,maxf(b.y,c.y))>=1.300 and minf(a.y,minf(b.y,c.y))<=1.393:
            nearby.append(tri)
    for y in [1.300,1.327,1.35,1.373,1.393]:
        for z in [-.033,0.,.033]:
            var start := Vector3(-.290,y,z)
            var nearest := INF
            var weights := {}
            var anchor := Vector3.ZERO
            for tri in nearby:
                var a := indices[tri]
                var b := indices[tri+1]
                var c := indices[tri+2]
                var hit: Variant = Geometry3D.segment_intersects_triangle(start,Vector3(-.08,y,z),points[a],points[b],points[c])
                if hit==null or start.distance_squared_to(hit)>=nearest: continue
                var barycentric := Geometry3D.get_triangle_barycentric_coords(hit,points[a],points[b],points[c])
                nearest = start.distance_squared_to(hit)
                anchor = hit
                weights.clear()
                for corner in 3:
                    var v: int = [a,b,c][corner]
                    for j in 4:
                        var bind: int = arrays[Mesh.ARRAY_BONES][4*v+j]
                        var fraction: float = arrays[Mesh.ARRAY_WEIGHTS][4*v+j]*barycentric[corner]
                        if fraction>.00001: weights[bind] = weights.get(bind,0.)+fraction
            if weights.is_empty(): continue
            var anchors := {}
            for bind in weights:
                var bone := uniform.skin.get_bind_bone(bind)
                if bone<0: bone = rig.find_bone(uniform.skin.get_bind_name(bind))
                bind_bones[bind] = bone
                bind_poses[bind] = uniform.skin.get_bind_pose(bind)
                anchors[bind] = Vector4(anchor.x,anchor.y,anchor.z,weights[bind])
            samples.append(anchors)
    place(rig,Transform3D.IDENTITY)

func place(rig: Skeleton3D,chest: Transform3D) -> void:
    var transforms := {}
    var dress_space := chest.affine_inverse()
    for bind in bind_bones:
        transforms[bind] = dress_space*rig.get_bone_global_pose(bind_bones[bind])*bind_poses[bind]
    var outside := INF
    var crown := -INF
    var centre_z := 0.
    for sample: Dictionary in samples:
        var p := Vector3.ZERO
        for bind in sample:
            var v: Vector4 = sample[bind]
            p += (transforms[bind]*Vector3(v.x,v.y,v.z))*v.w
        outside = minf(outside,p.x)
        crown = maxf(crown,p.y)
        centre_z += p.z
    transform = chest*Transform3D(Basis.IDENTITY,Vector3(outside-.009,crown+.038,centre_z/samples.size()))

static func _mesh() -> ArrayMesh:
    var tool := SurfaceTool.new()
    tool.begin(Mesh.PRIMITIVE_TRIANGLES)
    var rows := []
    for section: Vector3 in SECTIONS:
        var row := []
        for t in [-1.,-.64,-.32,0.,.32,.64,1.]:
            var z: float = section.y*t
            var offset := .010*(1.-smoothstep(.01,.085,section.x))
            var crown := smoothstep(.018,.052,section.x)
            var x: float = offset+crown*.019*pow(absf(t),2.)
            var p := Vector3(x,-section.x,z)
            row.append([p,p+Vector3.RIGHT*section.z])
        rows.append(row)
    for j in rows.size()-1:
        var steps: int = rows[j].size()-1
        for i in steps:
            var a: Array = rows[j][i]
            var b: Array = rows[j][i+1]
            var c: Array = rows[j+1][i+1]
            var d: Array = rows[j+1][i]
            _face(tool,[a[0],d[0],c[0],b[0]],true)
            _face(tool,[b[1],c[1],d[1],a[1]],false)
            if i==0: _face(tool,[a[0],a[1],d[1],d[0]],false)
            if i==steps-1: _face(tool,[c[0],c[1],b[1],b[0]],false)
            if j==0: _face(tool,[b[0],b[1],a[1],a[0]],false)
            if j==rows.size()-2: _face(tool,[d[0],d[1],c[1],c[0]],false)
    return tool.commit()

static func _face(tool: SurfaceTool,corners: Array,outside: bool) -> void:
    var normal := (Vector3(corners[1])-Vector3(corners[0])).cross(Vector3(corners[2])-Vector3(corners[0])).normalized()
    for i in [0,2,1,0,3,2]:
        var p: Vector3 = corners[i]
        tool.set_normal(normal)
        tool.set_uv(Vector2(p.z,1.426+p.y))
        tool.set_uv2(Vector2(float(outside),0))
        tool.add_vertex(p)

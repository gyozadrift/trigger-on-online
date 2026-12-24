# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends MultiMeshInstance3D

const GRAVITY := 15.0
const STONE := [Color("a7a59a"),Color("8b8980"),Color("bab8a8"),Color("716d67")]
const METAL := [Color("8d9a9a"),Color("697473"),Color("495858"),Color("bbc0b8")]
const BARK := [Color("8b745b"),Color("72614f"),Color("c49e71"),Color("e0be8a")]
const LEAVES := [Color("668463"),Color("9caa72"),Color("819867"),Color("58755e")]
const GLASS := [Color("d2e2e2"),Color("99c2ca"),Color("b8d6de")]

var origins := PackedVector3Array()
var rests: Array[Transform3D] = []
var flight := PackedFloat32Array()
var hops := PackedFloat32Array()
var speeds := PackedFloat32Array()
var turns := PackedFloat32Array()
var age := 0.0
var duration := 0.0
var transient := false

func launch(unit: Dictionary, impact: Vector3, shard: PrimitiveMesh, material: Material, ground_at := Callable()) -> void:
    var body: AABB = unit.body
    var kind: String = unit.kind
    var tree := kind=="tree"
    var pole := kind=="pole"
    var bridge := kind=="bridge"
    var fixture := tree or pole or kind in ["gate","wall","vehicle"]
    var count := 30 if fixture else clampi(roundi(sqrt(body.size.x*body.size.z)*5.5),54,96)
    if bridge: count=14
    if kind=="cut masonry": count=9
    if kind in ["pier","abutment"]:
        count=clampi(ceili(body.size.length()*4.0),12,24)
    if kind in ["glass","ice"]:
        count = 12
        transient = true
    var rng := RandomNumberGenerator.new()
    rng.seed = hash(body)
    name = "Fragments " + kind
    position = Vector3(body.get_center().x,0,body.get_center().z)
    multimesh = MultiMesh.new()
    multimesh.transform_format = MultiMesh.TRANSFORM_3D
    multimesh.use_colors = true
    multimesh.mesh = shard
    multimesh.instance_count = count
    material_override = material
    var floor_y := body.position.y+0.003
    var cut := impact.clamp(body.position,body.end)-position
    for i in count:
        var leaf := tree and i%3==0
        var palette: Array = STONE
        var width := rng.randf_range(0.13,0.45)
        var thickness := rng.randf_range(0.05,0.20)
        var length_ := width*rng.randf_range(1.0,2.25)
        if kind=="cut masonry":
            width=rng.randf_range(0.035,0.12)
            thickness=rng.randf_range(0.015,0.055)
            length_=width*rng.randf_range(1.3,2.1)
        elif kind=="glass":
            palette = GLASS
            width = rng.randf_range(0.025,0.085)
            thickness = 0.008
            length_ = width*rng.randf_range(1.5,2.8)
        elif kind=="ice":
            palette = GLASS
            width = rng.randf_range(0.12,0.38)
            thickness = rng.randf_range(0.035,0.09)
            length_ = width*rng.randf_range(1.1,1.8)
        elif tree:
            palette = LEAVES if leaf else BARK
            width = rng.randf_range(0.08,0.18) if leaf else rng.randf_range(0.035,0.10)
            thickness = 0.025 if leaf else rng.randf_range(0.025,0.07)
            length_ = width*rng.randf_range(1.4,2.3) if leaf else rng.randf_range(0.15,0.48)
        elif pole or kind=="vehicle" or (bridge and i%4==0):
            palette = METAL
            width *= 0.48 if pole else 0.85
            thickness *= 0.65
            length_ *= 0.50 if pole else 1.0
        elif kind=="house" and i%4==0:
            palette = [Color("526877"),Color("61747c")]
        elif not fixture and i%7==0:
            width *= 1.6
            length_ *= 1.6
        var angle := rng.randf_range(-PI,PI)
        var direction := Vector3(cos(angle),0,sin(angle))
        var start := Vector3(rng.randf_range(-0.47,0.47)*body.size.x,
            body.position.y+body.size.y*rng.randf_range(0.14,0.78),rng.randf_range(-0.47,0.47)*body.size.z)
        if tree or pole:
            start = cut+direction*rng.randf_range(0.02,0.12)
            if leaf:
                start += direction*rng.randf_range(0.35,0.95)
                start.y = body.end.y+rng.randf_range(0.20,1.25)
        var reach := rng.randf_range(0.32,2.15) if fixture else rng.randf_range(0.75,3.2)
        var end := start+direction*reach
        if bridge: floor_y=preload("res://battle_frontend/field_surface.gd").bed_height(position.x+end.x,position.z+end.z)
        var over_foundation := not fixture and not bridge and absf(end.x)<0.5*body.size.x and absf(end.z)<0.5*body.size.z
        end.y = (body.position.y+0.037 if over_foundation else floor_y)+thickness*0.5
        if kind=="glass":
            end = start+direction*rng.randf_range(0.2,0.75)
            end.y = maxf(0.01,body.position.y-1.30)
        elif kind=="ice":
            start = cut+direction*rng.randf_range(0.05,0.50)
            end = start+direction*rng.randf_range(0.3,1.5)
            end.y = body.position.y-0.24
        if ground_at.is_valid() and kind!="ice" and not bridge and not unit.has("envelope"):
            var world_start := Vector3(end.x,start.y+0.02,end.z)+position
            var landing_y: float = ground_at.call(world_start)
            end.y=landing_y+thickness*0.5
            # Fragments on intervening floors leave with the burst. The floor
            # itself can be removed later, while physical rubble has its own mesh.
            if kind not in ["tree","pole","vehicle"] and not is_equal_approx(landing_y,body.position.y):
                transient=true
        var tumble := rng.randf_range(-PI,PI)
        var landing := Basis(Vector3.UP,tumble)*Basis.from_scale(Vector3(width,thickness,length_))
        var velocity := rng.randf_range(1.3,4.8)
        var fall_time := (velocity+sqrt(velocity*velocity+2.0*GRAVITY*maxf(0.0,start.y-end.y)))/GRAVITY
        var bounce := rng.randf_range(0.13,0.29)
        origins.append(start)
        rests.append(Transform3D(landing,end))
        flight.append(fall_time)
        speeds.append(velocity)
        hops.append(bounce)
        turns.append(rng.randf_range(1.0,2.4)*PI*(1.0 if i%2==0 else -1.0))
        duration = maxf(duration,fall_time+bounce)
        multimesh.set_instance_color(i,palette[rng.randi_range(0,palette.size()-1)])
    _process(0.0)

func _process(dt: float) -> void:
    age += dt
    for i in rests.size():
        var resting := rests[i]
        var start := origins[i]
        if age>=flight[i]+hops[i]:
            multimesh.set_instance_transform(i,resting)
            continue
        var u := minf(1.0,age/flight[i])
        var bounce := clampf((age-flight[i])/hops[i],0.0,1.0)
        var progress := 0.86*u+0.14*bounce
        var pos := start.lerp(resting.origin,progress)
        if age<flight[i]:
            pos.y = maxf(resting.origin.y,start.y+speeds[i]*age-0.5*GRAVITY*age*age)
        else:
            pos.y = resting.origin.y+0.5*GRAVITY*hops[i]*hops[i]*bounce*(1.0-bounce)
        var tumble := Basis(Vector3.FORWARD,turns[i]*(1.0-progress))
        multimesh.set_instance_transform(i,Transform3D(tumble*resting.basis,pos))
    if age>=duration:
        if transient: hide()
        set_process(false)

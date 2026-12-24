# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

var field: Node3D
var touched := {}
var debris: Node3D
var cube := BoxMesh.new()
var chipped := PrismMesh.new()
var surface := StandardMaterial3D.new()
var puff := SphereMesh.new()
var dust_material := StandardMaterial3D.new()
var dust_colors: Array[Gradient] = []
var supports := preload("res://battle_frontend/falling_scenery_art.gd").new()
var scatters: Array[MultiMeshInstance3D] = []
var breached := {}
var ground_at: Callable
var terrain_at: Callable
var falling_chunks: MultiMeshInstance3D
var deck_fall: MultiMeshInstance3D
var held_floor: Node3D
var held_parts := {}
const MAX_MOVING_BURSTS := 12
const MAX_RETAINED_BURSTS := 64

func _init(parent: Node3D, landing_height: Callable, terrain_height: Callable) -> void:
    field = parent
    ground_at = landing_height
    terrain_at = terrain_height
    surface.vertex_color_use_as_albedo = true
    surface.roughness = 0.96
    puff.radial_segments = 6
    puff.rings = 3
    puff.radius = 0.48
    puff.height = 0.84
    dust_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    dust_material.vertex_color_use_as_albedo = true
    for tint: Color in [Color("b5ada1"),Color("bacdd0")]:
        var ramp := Gradient.new()
        ramp.colors = PackedColorArray([Color(tint,0.72),Color(tint,0.48),Color(tint,0)])
        ramp.offsets = PackedFloat32Array([0,0.46,1])
        dust_colors.append(ramp)
    debris = Node3D.new()
    debris.name = "Battlefield debris"
    parent.add_child(debris)

func update(unit: Dictionary, point: Vector3) -> void:
    var body: AABB = unit.body
    var broken: bool = unit.get("ruined",false)
    var rooms := field.get_node_or_null("RoomFittings")
    if rooms: rooms.changed(unit)
    var instances: Dictionary = field.get_meta("structure_instances")
    if not instances.has(body):
        return
    touched[body] = true
    if unit.has("shattered_fitting"):
        _scatter({"body":unit.shattered_fitting,"kind":"glass"},point)
        return
    if unit.has("shattered"):
        var glazing: MultiMesh = field.get_node("Glazing").multimesh
        var index: int = field.get_meta("window_glazing")[body][unit.shattered]
        glazing.set_instance_transform(index,Transform3D(Basis.from_scale(Vector3.ONE*0.001),Vector3.DOWN*100))
        _scatter({"body":unit.shattered,"kind":"glass"},point)
        return
    if not broken and unit.has("opened"):
        if not breached.has(body):
            breached[body] = preload("res://battle_frontend/breached_facade.gd").new()
            debris.add_child(breached[body])
        breached[body].rebuild(field,unit,instances[body])
        var hole: AABB = unit.opened[0]
        for piece: AABB in unit.opened:
            hole = hole.merge(piece)
        if not unit.get("detached",[]).is_empty():
            _release(unit.detached,Color("a9a59c"))
            hole=hole.intersection(AABB(point-Vector3.ONE*2.0,Vector3.ONE*4.0))
        if not unit.get("detached_roof",[]).is_empty():
            _drop_roof(unit,instances[body],unit.detached_roof)
        if unit.has("senku_chips"):
            for chip: AABB in unit.senku_chips:
                _scatter({"body":chip,"kind":"cut masonry"},chip.get_center())
                if DisplayServer.get_name()!="headless":
                    _dust(chip,chip.get_center(),false,"wall")
            return
        if not hole.has_volume(): return
        _scatter({"body":hole,"kind":"wall"},point)
        if DisplayServer.get_name()!="headless":
            _dust(hole,point,true,"wall")
        return
    if broken and breached.has(body):
        breached[body].free()
        breached.erase(body)
    var falls := broken and unit.has("fall")
    if falls: supports.begin(field,unit)
    for entry: Array in instances[body]:
        var batch: MultiMesh = entry[0]
        var index: int = entry[1]
        if broken:
            if falls: continue
            var transform: Transform3D = entry[2]
            transform.origin.y = -100.0
            transform.basis = Basis.from_scale(Vector3.ONE*0.001)
            batch.set_instance_transform(index,transform)
        else:
            var original: Color = entry[3]
            batch.set_instance_color(index,original.darkened(0.28*minf(1.0,unit.wear/unit.integrity)))
    if broken:
        var lights := field.get_node_or_null("ShopLights")
        if lights: lights.set_fixture_intact(body,false)
        var signs: Dictionary = field.get_meta("structure_signs")
        for sign: Label3D in signs.get(body,[]): sign.hide()
        if unit.get("support_lost",false):
            if unit.has("envelope"):
                if unit.has("roof"):
                    var gable: AABB=unit.roof
                    _drop_roof(unit,instances[body],unit.get("roof_patches",[Rect2(gable.position.x,gable.position.z,gable.size.x,gable.size.z)]))
                _release(unit.get("shell",[]),Color("a9a59c"))
                _wreckage(unit)
            elif unit.kind=="bridge":
                if not deck_fall:
                    deck_fall=preload("res://battle_frontend/falling_deck.gd").new()
                    debris.add_child(deck_fall)
                deck_fall.water_level=field.get_node("Flood current").position.y
                deck_fall.release(body,unit.rubble[0],point)
            else:
                _release([body],Color("b3afa0"))
            return
        if unit.kind=="glass":
            _scatter({"body":body,"kind":"glass"},point)
            return
        var debris_ground: float=ground_at.call(Vector3(body.get_center().x,body.position.y+0.06,body.get_center().z))
        var elevated := not unit.has("envelope") and not falls and debris_ground<body.position.y-0.4
        if elevated and unit.kind!="bridge":
            _release([body],Color("a8a699"))
        if not elevated or unit.kind=="bridge" or not unit.rubble.is_empty():
            _wreckage(unit)
        _scatter(unit,point)
    # A single blast can remove many small deck panels. Localize its dust to the impact.
    if unit.kind=="bridge" and (not broken or point.distance_to(point.clamp(body.position,body.end))>1.45): return
    if DisplayServer.get_name()!="headless":
        _dust(body,point,broken,unit.kind)

func reset() -> void:
    supports.reset()
    var rooms := field.get_node_or_null("RoomFittings")
    if rooms: rooms.reset()
    var instances: Dictionary = field.get_meta("structure_instances")
    var signs: Dictionary = field.get_meta("structure_signs")
    var lights := field.get_node_or_null("ShopLights")
    for body: AABB in touched:
        if lights: lights.set_fixture_intact(body,true)
        for entry: Array in instances[body]:
            var batch: MultiMesh = entry[0]
            batch.set_instance_transform(entry[1],entry[2])
            batch.set_instance_color(entry[1],entry[3])
        for sign: Label3D in signs.get(body,[]): sign.show()
    touched.clear()
    breached.clear()
    scatters.clear()
    falling_chunks=null
    deck_fall=null
    held_floor=null
    held_parts.clear()
    for child in debris.get_children():
        child.free()

func _scatter(unit: Dictionary,point: Vector3) -> void:
    # When several blocks collapse together, settle the oldest detail batch.
    # Each structure keeps its larger, collidable wreckage until the rematch.
    if scatters.size()>=MAX_MOVING_BURSTS:
        var oldest = scatters[scatters.size()-MAX_MOVING_BURSTS]
        if oldest.is_processing(): oldest._process(oldest.duration)
    if scatters.size()>=MAX_RETAINED_BURSTS:
        scatters.pop_front().free()
    var burst := preload("res://battle_frontend/field_fragments.gd").new()
    if not unit.has("envelope") and unit.kind not in ["bridge","tree","pole","vehicle"]:
        burst.transient = _above_terrain(unit.body)
    burst.launch(unit,point,chipped,surface,ground_at)
    debris.add_child(burst,true)
    scatters.append(burst)

func _release(boxes: Array,color: Color,frame := Transform3D.IDENTITY) -> void:
    if boxes.is_empty(): return
    if not falling_chunks:
        falling_chunks=preload("res://battle_frontend/collapse_fragments.gd").new()
        falling_chunks.material_override=surface
        debris.add_child(falling_chunks)
    for box: AABB in boxes:
        if held_parts.is_empty() or frame!=Transform3D.IDENTITY:
            falling_chunks.release(box,color,ground_at,frame)
            continue
        # Large falling slabs can include the same little piece the Shield
        # still holds. Remove it from the falling picture as well as the floor.
        var loose: Array[AABB] = [box]
        for held: AABB in held_parts:
            if not box.intersects(held): continue
            var remainder: Array[AABB] = []
            for part in loose:
                remainder.append_array(preload("res://battle_frontend/building_shell.gd").subtract(part,held))
            loose = remainder
        for part in loose: falling_chunks.release(part,color,ground_at,frame)

func shield_floor_changed(owners: Dictionary, sections: Dictionary, dropped: Array) -> void:
    held_parts = owners.duplicate()
    if not held_floor:
        held_floor = preload("res://battle_frontend/shield_floor_view.gd").new()
        debris.add_child(held_floor)
    var loose: Array = held_floor.release_sections(dropped,ground_at)
    held_floor.rebuild(field,owners,sections,cube,surface)
    _release(loose,Color("a9a59c"))

func _drop_roof(unit: Dictionary,entries: Array,patches: Array) -> void:
    var gable := field.get_node_or_null("Gable") as MultiMeshInstance3D
    if not gable or patches.is_empty(): return
    for entry: Array in entries:
        if entry[0]!=gable.multimesh: continue
        var pose: Transform3D=entry[2]
        var across := 0 if absf(pose.basis.z.normalized().x)>0.5 else 1
        var roof: AABB=unit.roof
        var footprint:=Rect2(roof.position.x,roof.position.z,roof.size.x,roof.size.z)
        var mid:=footprint.get_center()[across]
        var pitch:=2.0*roof.size.y/footprint.size[across]
        for side: int in [-1,1]:
            var half:=footprint
            half.size[across]*=0.5
            if side==1: half.position[across]=mid
            var tilt:=Basis(Vector3.RIGHT,side*atan(pitch)) if across==1 else Basis(Vector3.BACK,-side*atan(pitch))
            for area: Rect2 in patches:
                var panel:=half.intersection(area)
                if not panel.has_area(): continue
                var centre:=panel.get_center()
                var height:=roof.end.y-pitch*absf(centre[across]-mid)
                var size_:=Vector3(panel.size.x,0.13,panel.size.y)
                size_[0 if across==0 else 2]*=sqrt(1.0+pitch*pitch)
                _release([AABB(-size_*0.5,size_)],entry[3],Transform3D(tilt,Vector3(centre.x,height,centre.y)))
        break

func _wreckage(unit: Dictionary) -> void:
    var body: AABB = unit.body
    var bridge: bool = unit.kind=="bridge"
    var transforms: Array[Transform3D] = []
    var colors: Array[Color] = []
    var chips: Array[Transform3D] = []
    var chips_ink: Array[Color] = []
    var random := RandomNumberGenerator.new()
    random.seed = hash(body)
    var light_wall := Color("a6a398") if not bridge else Color("8c9a99")
    for slab: AABB in ([] if unit.has("fall") else unit.rubble):
        transforms.append(Transform3D(Basis.from_scale(slab.size),slab.get_center()))
        colors.append(light_wall.darkened(random.randf_range(0.0,0.22)))
        var along := Vector3.RIGHT if slab.size.x>slab.size.z else Vector3.BACK
        var width := slab.size.dot(along)
        var top := slab.get_center()+Vector3.UP*(slab.size.y*0.5)
        var simple := slab.size.y<0.6
        for i in (2 if simple else 4):
            var scale := Vector3(random.randf_range(0.11,0.28),random.randf_range(0.11,0.31),random.randf_range(0.12,0.25))
            var pos := top+along*random.randf_range(-0.46,0.46)*width
            chips.append(Transform3D(Basis(Vector3.UP,random.randf_range(-PI,PI))*Basis.from_scale(scale),pos))
            chips_ink.append(light_wall.darkened(0.25))
        if slab.size.y>0.9:
            var wire := Basis(Vector3.FORWARD,random.randf_range(-0.23,0.23))*Basis.from_scale(Vector3(0.047,random.randf_range(0.19,0.47),0.047))
            transforms.append(Transform3D(wire,top+along*width*0.37+Vector3.UP*0.08))
            colors.append(Color("615852"))
            # Larger pieces collect against the surviving inside corner.
            var inward := (body.get_center()-slab.get_center()).slide(Vector3.UP).normalized()
            var pile := slab.get_center()+inward*0.48
            for i in 4:
                var scale := Vector3(random.randf_range(0.36,0.78),random.randf_range(0.23,0.48),random.randf_range(0.45,0.90))
                var pos := pile+along*random.randf_range(-0.4,0.4)+inward*random.randf_range(0,0.55)
                pos.y = body.position.y+scale.y*0.5
                chips.append(Transform3D(Basis(Vector3.UP,random.randf_range(-PI,PI))*Basis.from_scale(scale),pos))
                chips_ink.append(light_wall.darkened(random.randf_range(0.08,0.30)))
    if unit.kind in ["gate","vehicle","wall"] and not _above_terrain(body):
        var c := body.get_center()
        var extent := clampf(maxf(body.size.x,body.size.z),0.45,4.6)
        var above := body.position.y+0.06
        for i in 6:
            var pos := Vector3(c.x+random.randf_range(-0.5,0.5)*extent,above,c.z+random.randf_range(-0.5,0.5)*extent)
            var scale := Vector3(random.randf_range(0.16,0.48),random.randf_range(0.06,0.17),random.randf_range(0.14,0.46))
            chips.append(Transform3D(Basis(Vector3.UP,random.randf_range(-PI,PI))*Basis.from_scale(scale),pos))
            chips_ink.append(Color("7a7972"))
    elif unit.has("envelope"):
        var c := body.get_center()
        transforms.append(Transform3D(Basis.from_scale(Vector3(body.size.x,0.025,body.size.z)),Vector3(c.x,body.position.y+0.024,c.z)))
        colors.append(Color("73706a"))
        var tile_tint := Color("4d6575") if unit.kind=="house" else Color("9a998f")
        for i in clampi(roundi(sqrt(body.size.x*body.size.z)*4.2),8,70):
            var x := random.randf_range(body.position.x+0.1,body.end.x-0.1)
            var z := random.randf_range(body.position.z+0.1,body.end.z-0.1)
            var scale := Vector3(random.randf_range(0.28,1.18),random.randf_range(0.10,0.26),random.randf_range(0.35,1.24))
            var basis := Basis.from_euler(Vector3(random.randf_range(-0.12,0.12),random.randf_range(-PI,PI),0))*Basis.from_scale(scale)
            chips.append(Transform3D(basis,Vector3(x,body.position.y+0.06,z)))
            chips_ink.append((tile_tint if i%4==0 else light_wall).darkened(random.randf_range(0.04,0.29)))
        if unit.kind in ["house","shop"]:
            for i in 5:
                var size := Vector3(random.randf_range(0.08,0.19),0.11,random.randf_range(0.65,2.3))
                var pos := Vector3(c.x+random.randf_range(-0.32,0.32)*body.size.x,body.position.y+0.13,c.z+random.randf_range(-0.33,0.33)*body.size.z)
                transforms.append(Transform3D(Basis(Vector3.UP,random.randf_range(-PI,PI))*Basis.from_scale(size),pos))
                colors.append(Color("6b594c"))
    _fragments(cube,transforms,colors)
    _fragments(chipped,chips,chips_ink)

func _above_terrain(body: AABB) -> bool:
    return body.position.y>float(terrain_at.call(body.get_center()))+0.10

func _fragments(shape: PrimitiveMesh,transforms: Array[Transform3D],colors: Array[Color]) -> void:
    if transforms.is_empty():
        return
    var batch := MultiMesh.new()
    batch.transform_format = MultiMesh.TRANSFORM_3D
    batch.use_colors = true
    batch.mesh = shape
    batch.instance_count = transforms.size()
    for i in transforms.size():
        batch.set_instance_transform(i,transforms[i])
        batch.set_instance_color(i,colors[i])
    var mesh := MultiMeshInstance3D.new()
    mesh.multimesh = batch
    mesh.material_override = surface
    debris.add_child(mesh)

func _dust(body: AABB, hit: Vector3, broken: bool, kind: String) -> void:
    var cut := broken and kind in ["pole","tree"]
    var cloud := CPUParticles3D.new()
    cloud.one_shot = true
    cloud.emitting = false
    cloud.amount = 9 if cut else (28 if broken else 7)
    cloud.lifetime = 0.75 if broken else 0.40
    cloud.explosiveness = 0.93
    cloud.direction = Vector3.UP
    cloud.spread = 80
    cloud.initial_velocity_min = 1.0
    cloud.initial_velocity_max = 5.0 if broken else 2.5
    cloud.gravity = Vector3(0,-3.1,0)
    cloud.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
    cloud.emission_box_extents = Vector3(minf(body.size.x*0.4,5.0),0.4,minf(body.size.z*0.4,5.0)) if broken and not cut else Vector3.ONE*0.18
    cloud.mesh = puff
    cloud.scale_amount_min = 0.14 if cut else 0.42
    cloud.scale_amount_max = 0.48 if cut else (1.95 if broken else 0.88)
    cloud.color_ramp = dust_colors[int(kind=="bridge")]
    cloud.material_override = dust_material
    cloud.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    cloud.position = hit.clamp(body.position,body.end) if cut else (Vector3(body.get_center().x,body.position.y+0.8,body.get_center().z) if broken else hit)
    debris.add_child(cloud)
    cloud.finished.connect(cloud.queue_free)
    cloud.emitting = true

# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const Parameters = preload("res://battle_frontend/agent_parameters.gd")
const COMPACT_LENGTH := 0.69
const SHOULDER_EXTENSION := 0.22
const ACTIVE_START := 0.16
const ACTIVE_END := 0.345
enum Form { STRAIGHT, SPLIT, FAN }
const FORM_NAMES := ["Straight","Split","Fan"]
const FORM_REACH := [1.0,0.90,0.80]
const FORM_POWER := [33.0,29.0,25.0]
# Cross sections from the palm to the swept tip. The collision edge and the
# pale bevel share these vertices in both forms.
const STATIONS := [
    Vector3(-0.075,0.010,0.000),Vector3(0.035,0.023,0.000),
    Vector3(0.115,0.058,0.004),Vector3(0.29,0.065,0.010),
    Vector3(0.49,0.045,0.027),Vector3(COMPACT_LENGTH,0.0,0.088)]
static var mesh: ArrayMesh
static var roll_mesh: ArrayMesh
static var roll_tips := PackedVector3Array()
static var cutting_edge := PackedVector3Array()

static func _static_init() -> void:
    var surface := SurfaceTool.new()
    surface.begin(Mesh.PRIMITIVE_TRIANGLES)
    var material := StandardMaterial3D.new()
    material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    material.vertex_color_use_as_albedo = true
    material.vertex_color_is_srgb = true
    material.cull_mode = BaseMaterial3D.CULL_DISABLED
    surface.set_material(material)
    for row: Vector3 in STATIONS:
        cutting_edge.append(Vector3(0,row.z-row.y,-row.x))
    # Bands converge at the same tip. Keep the outer vertices attached
    # to the field stations while the inner facet curves towards the point.
    var tones := [Color("d5ba58"),Color("f5e47e"),Color("fff6ac"),Color("ffffef")]
    for side: float in [-1.0,1.0]:
        var previous := PackedVector3Array()
        for row: Vector3 in STATIONS:
            var center := Vector3(0,row.z,-row.x)
            var crest := lerpf(.48,.15,smoothstep(.1,.49,row.x))
            var section := PackedVector3Array([
                center+Vector3.UP*row.y,
                center+Vector3(side*.16,crest,0)*row.y,
                center+Vector3(side*.24,crest-.28,0)*row.y,
                center+Vector3(side*.09,-.64,0)*row.y,
                center+Vector3.DOWN*row.y])
            if not previous.is_empty():
                for strip in tones.size():
                    surface.set_color(tones[strip])
                    if row.y>0:
                        surface.add_vertex(previous[strip])
                        surface.add_vertex(section[strip])
                        surface.add_vertex(section[strip+1])
                    surface.add_vertex(previous[strip])
                    surface.add_vertex(section[strip+1])
                    surface.add_vertex(previous[strip+1])
            previous = section

    mesh = surface.commit()
    var wheel := SurfaceTool.new()
    wheel.begin(Mesh.PRIMITIVE_TRIANGLES)
    wheel.set_material(material)
    # Each curved fin emerges from the trunk. The open ends are independent
    # blades, so the torso remains visible between them in profile.
    for fin in 6:
        var spoke := Basis(Vector3.RIGHT,TAU*fin/6.0)
        var rows := [
            Vector3(0.13,-0.02,0.066),Vector3(0.24,0.00,0.073),
            Vector3(0.37,0.060,0.045),Vector3(0.432,0.154,0.0)]
        var tip: Vector3 = rows.back()
        roll_tips.append(spoke*Vector3(0,tip.x,tip.y))
        var previous := PackedVector3Array()
        for row: Vector3 in rows:
            var mid := Vector3(0,row.x,row.y)
            var ring := PackedVector3Array([mid+Vector3.BACK*row.z,
                mid+Vector3.RIGHT*row.z*0.29,mid+Vector3.FORWARD*row.z,
                mid+Vector3.LEFT*row.z*0.29])
            if not previous.is_empty():
                for face in 4:
                    var next := (face+1)%4
                    var paint: Color = [Color("c3c562"),Color("fffbc4"),Color("e9ec89"),Color("9b9d4f")][face]
                    for vertex: Vector3 in ([previous[face],ring[next],previous[next]] if row.z==0 else [previous[face],ring[face],ring[next],previous[face],ring[next],previous[next]]):
                        wheel.set_color(paint)
                        wheel.add_vertex(spoke*vertex)
            previous = ring
    roll_mesh = wheel.commit()

static func make(parent: Node3D) -> MeshInstance3D:
    var blade := MeshInstance3D.new()
    blade.mesh = mesh
    blade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    blade.hide()
    parent.add_child(blade)
    return blade

static func update_supports(m: Dictionary, actor: Dictionary) -> void:
    var assignments: Dictionary = actor.get("scorpion_supports",{})
    var rolling := preload("res://battle_frontend/scorpion_support.gd").rolling(actor)
    var walking := preload("res://battle_frontend/scorpion_support.gd").walking_on_blades(actor)
    for side in 2:
        var fitted: bool = actor.alive and ("left_leg" if side==0 else "right_leg") in assignments.values()
        var blade: MeshInstance3D = m.support_blades[side]
        var fan: MeshInstance3D = m.roll_blades[side]
        blade.visible = fitted and not rolling
        fan.visible = fitted and rolling
        if fan.visible:
            var flank := -0.15 if side==0 else 0.15
            var belt: Vector3 = m.body.to_global(Vector3(flank,0.855,0.010))
            var ribs: Vector3 = m.chest.to_global(Vector3(flank,1.18,0))
            var curled: Vector3 = m.chest.to_global(preload("res://battle_frontend/field_performance.gd").ROLL_CENTER+Vector3.RIGHT*flank)
            var center := belt.lerp(ribs,0.55).lerp(curled,actor.get("scorpion_roll_blend",0.0))
            var basis: Basis = m.body.global_basis
            var floor_y: float = m.root.global_position.y+preload("res://battle_frontend/trion_body.gd").posture_drop(actor)
            for tip: Vector3 in roll_tips:
                center.y = maxf(center.y,floor_y-(basis*tip).y)
            fan.global_transform = Transform3D(basis,center)
        if not blade.visible: continue
        var seal: Node3D = m.wound_art.seals[side+2]
        var foot: Node3D = m.feet[side]
        var toe := foot.to_global(Vector3(0,-0.055,-0.16))
        if walking:
            var gait = m.motion
            if not preload("res://battle_frontend/field_performance.gd").active(actor) and actor.get("air_height",0.0)<=0.0:
                # Use the gait's world-space plant, including its moving recovery foot.
                # Boot pitch rolls a shoe off its toe, but would slide a rigid blade tip.
                var step = gait.feet[side]
                toe = step.point+Vector3(0,-gait.SOLE_TO_ANKLE,-0.11).rotated(Vector3.UP,step.yaw)*m.body.scale.y
            else:
                toe = foot.to_global(Vector3(0,-gait.SOLE_TO_ANKLE,-0.11))
            toe.y = maxf(toe.y,gait._sole_surface(toe)+0.003)
        var axis := seal.global_position.direction_to(toe)
        var length := seal.global_position.distance_to(toe)
        var height: float = m.body.global_basis.get_scale().y
        var width := 1.05*height
        var size := Vector3(height,width,sqrt(maxf(0.0001,length*length-pow(cutting_edge[-1].y*width,2)))/COMPACT_LENGTH)
        # Keep the broad faceted plane parallel to the shin even through full extension.
        var up: Vector3 = m.legs[side].global_basis.x.cross(axis).normalized()
        if up.is_zero_approx(): up = foot.global_basis.z.slide(axis).normalized()
        var orient := Basis.looking_at(axis,up)*Basis(Quaternion((cutting_edge[-1]*size).normalized(),Vector3.FORWARD))
        blade.global_transform = Transform3D(orient.scaled_local(size),seal.global_position)

static func long_length(actor: Dictionary) -> float:
    return 1.10*Parameters.factor(actor,"trion",0.60)

static func max_form(actor: Dictionary) -> int:
    var skill := Parameters.level(actor,"skill")
    if skill>=8: return Form.FAN
    if skill>=4: return Form.SPLIT
    return Form.STRAIGHT

static func selected_form(actor: Dictionary, hand: String) -> int:
    return clampi(actor.get(hand+"_scorpion_form",Form.STRAIGHT),Form.STRAIGHT,max_form(actor))

static func update_branches(blade: MeshInstance3D, form: int, side: int, growth: float) -> void:
    # Children share the hand or shoulder socket and its fitted sleeve pose.
    # Keep ordinary kits free of branch nodes until a branch is first drawn.
    for i in maxi(form,blade.get_child_count()):
        var branch: MeshInstance3D
        if i==blade.get_child_count():
            branch = make(blade)
        else:
            branch = blade.get_child(i)
        branch.visible = i<form and growth>0.001
        if not branch.visible: continue
        var sign_x := -1.0 if (i+side)%2==0 else 1.0
        var angle := deg_to_rad(54.0 if form==Form.FAN else 45.0)
        var basis := Basis(Vector3.UP,-sign_x*angle).scaled_local(Vector3(0.68,0.68,0.85)*growth)
        branch.transform = Transform3D(basis,Vector3(0,0.005,-0.16))

static func extension_weight(actor: Dictionary, hand: String) -> float:
    if not actor.get(hand+"_scorpion_long",false): return 0.0
    var age := float(actor.get("pose_clock",0.0))-float(actor.get(hand+"_cut_at",-INF))
    return smoothstep(0.02,0.15,age)*(1.0-smoothstep(ACTIVE_END,0.51,age))

static func form_scale(actor: Dictionary, hand: String) -> Vector3:
    var shape := extension_weight(actor,hand)
    var form: int = actor.get(hand+"_scorpion_cut_form",Form.STRAIGHT)
    var length_scale := lerpf(1.0,long_length(actor)*float(FORM_REACH[form])/COMPACT_LENGTH,shape)
    var width_scale := 1.0/sqrt(length_scale)
    return Vector3(width_scale,width_scale*lerpf(1.0,float(FORM_REACH[form]),shape),length_scale)

static func project_from_shoulder(blade: MeshInstance3D, actor: Dictionary, hand: String) -> void:
    var now := float(actor.get("pose_clock",0.0))
    var age := now-float(actor.get(hand+"_cut_at",-INF))
    blade.visible = actor.alive and age>=0.0 and age<0.45 and now>=float(actor.get(hand+"_blade_broken_until",-INF))
    if not blade.visible: return
    var shoulder := blade.get_parent_node_3d()
    var aim: Vector3 = actor[hand+"_scorpion_aim"]
    var axis := shoulder.global_position.direction_to(aim)
    if axis.is_zero_approx():
        blade.hide()
        return
    var up := Vector3.UP if absf(axis.y)<0.99 else Vector3.BACK
    var growth := smoothstep(0.0,ACTIVE_START,age)*(1.0-smoothstep(ACTIVE_END,0.45,age))
    var size := form_scale(actor,hand)*shoulder.global_basis.get_scale().abs()
    # The base stays at the sleeve. Give the compact form enough reach to clear the torso.
    size.z += SHOULDER_EXTENSION/COMPACT_LENGTH
    var point_at := Basis(Quaternion((cutting_edge[-1]*size).normalized(),Vector3.FORWARD))
    var orientation := Basis.looking_at(axis,up)*point_at
    blade.global_transform = Transform3D(orientation.scaled_local(size*maxf(0.001,growth)),shoulder.global_position)

# The rendered tip and collision stop on the last point, including when
# another Trigger or scenery truncates the cast.
static func draw_mantis(ribbon: ImmediateMesh, points: PackedVector3Array) -> void:
    ribbon.clear_surfaces()
    if points.size()<2: return
    var sections: Array[PackedVector3Array] = []
    var lengths := PackedFloat32Array([0.0])
    for i in range(1,points.size()):
        lengths.append(lengths[i-1]+points[i].distance_to(points[i-1]))
    if lengths[-1]<0.001: return
    var wide := Vector3.UP
    for i in points.size():
        var along := points[maxi(0,i-1)].direction_to(points[mini(i+1,points.size()-1)])
        wide = wide.slide(along).normalized()
        if wide.is_zero_approx(): wide = Vector3.RIGHT.slide(along).normalized()
        var crosswise := along.cross(wide)
        var u := lengths[i]/lengths[-1]
        var radius := (0.075+0.018*sin(PI*u))*(1.0-smoothstep(0.68,1.0,u))
        var center := points[i]
        sections.append(PackedVector3Array([center+wide*radius,center+crosswise*radius*0.30,
            center-wide*radius,center-crosswise*radius*0.30]))
    var paints := [Color("b8b859"),Color("fffbc4"),Color("e9ec89"),Color("8f9347")]
    for face in 4:
        ribbon.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP,mesh.surface_get_material(0))
        for section: PackedVector3Array in sections:
            ribbon.surface_set_color(paints[face])
            ribbon.surface_add_vertex(section[face])
            ribbon.surface_add_vertex(section[(face+1)%4])
        ribbon.surface_end()

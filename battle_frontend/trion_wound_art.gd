# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const Body = preload("res://battle_frontend/trion_body.gd")
var loss_mask := Vector4.ZERO
var film_tint := Vector4.ZERO
var film_parts := 0
var film_materials: Array[ShaderMaterial] = []
var seals: Array[MeshInstance3D] = []
var vapor: GPUParticles3D
var anchors := {}

func fit(m: Dictionary) -> void:
    var seal_material := StandardMaterial3D.new()
    seal_material.albedo_color = Color("21383d")
    seal_material.roughness = 0.7
    for index in 4:
        var arm := index<2
        var side := index%2
        var joint: Node3D = m.arms[side] if arm else m.legs[side]
        var cap := MeshInstance3D.new()
        var mesh := SphereMesh.new()
        mesh.radius = 1.0
        mesh.height = 2.0
        mesh.radial_segments = 12
        mesh.rings = 4
        cap.mesh = mesh
        cap.material_override = seal_material
        joint.add_child(cap)
        cap.position = Vector3(0,-0.142 if arm else -0.201,0)
        cap.scale = Vector3(0.052,0.014,0.057) if arm else Vector3(0.072,0.016,0.083)
        cap.hide()
        seals.append(cap)
        anchors[Body.LIMBS[index]] = cap
    anchors.torso = m.chest
    anchors.head = m.head
    vapor = GPUParticles3D.new()
    vapor.emitting = false
    vapor.amount = 13
    vapor.lifetime = 0.64
    vapor.local_coords = false
    vapor.visibility_aabb = AABB(Vector3(-1,-1,-1),Vector3(2,2.7,2))
    vapor.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    var motion := ParticleProcessMaterial.new()
    motion.direction = Vector3(0.15,1,0.08)
    motion.spread = 24
    motion.initial_velocity_min = 0.43
    motion.initial_velocity_max = 0.88
    motion.gravity = Vector3(0,0.21,0)
    motion.scale_min = 0.54
    motion.scale_max = 1.25
    var gradient := Gradient.new()
    gradient.offsets = PackedFloat32Array([0.0,0.13,0.62,1.0])
    gradient.colors = PackedColorArray([Color("7cf8daba"),Color("26383dcb"),Color("35434a95"),Color("545d6200")])
    var ramp := GradientTexture1D.new()
    ramp.gradient = gradient
    motion.color_ramp = ramp
    vapor.process_material = motion
    var fleck := SphereMesh.new()
    fleck.radius = 0.024
    fleck.height = 0.048
    fleck.radial_segments = 7
    fleck.rings = 3
    var pigment := StandardMaterial3D.new()
    pigment.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    pigment.vertex_color_use_as_albedo = true
    pigment.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    fleck.material = pigment
    vapor.draw_pass_1 = fleck
    m.root.add_child(vapor)

func update(m: Dictionary, actor: Dictionary) -> void:
    if actor.has("lead_film") or film_tint!=Vector4.ZERO:
        _update_lead_film(m,actor)
    var lost: Dictionary = actor.get("lost_limbs",{})
    var mask := Vector4(float(lost.has("left_arm")),float(lost.has("right_arm")),
        float(lost.has("left_leg")),float(lost.has("right_leg")))
    if mask!=loss_mask:
        loss_mask = mask
        m.root.set_meta("lost_limbs",mask)
        for garment: ShaderMaterial in m.kit.textile:
            garment.set_shader_parameter("lost_limbs",mask)
        for index in 4:
            seals[index].visible = mask[index]>0.5
        for i in 2:
            m.gloves[i].visible = mask[i]<0.5
            m.feet[i].visible = mask[i+2]<0.5
    for i in 2:
        if mask[i]>0.5:
            m.swords[i].hide()
            if m.has("rifles"):
                m.rifles[i].hide()
        if mask[i+2]>0.5:
            m.motion.feet[i].shadow.hide()
    var wounds: Array = actor.get("wounds",[])
    vapor.emitting = not wounds.is_empty() and actor.alive
    if vapor.emitting:
        var wound: Dictionary = wounds.back()
        var anchor: Node3D = anchors.get(wound.part,m.chest)
        vapor.global_position = m.chest.to_global(Vector3(0.07,1.18,-0.12)) if wound.part=="torso" else anchor.global_position

func _update_lead_film(m: Dictionary, actor: Dictionary) -> void:
    var tint := Vector4.ZERO
    var parts := 0
    if actor.has("lead_film"):
        var normal: Vector3 = m.body.global_basis.orthonormalized()*Vector3(actor.lead_film.normal)
        tint = Vector4(normal.x,normal.y,normal.z,actor.lead_film.mass/Body.MAX_LEAD_FILM_MASS)
        parts = actor.lead_film.parts
    if tint.is_equal_approx(film_tint) and parts==film_parts: return
    if film_materials.is_empty():
        film_materials.append_array(m.kit.textile)
        if m.kit.captain_badge: film_materials.append(m.kit.captain_badge.material_override)
        film_materials.append(m.mantle.material_override)
        for glove: MeshInstance3D in m.gloves:
            film_materials.append(glove.material_override)
        for part: MeshInstance3D in m.head.find_children("*","MeshInstance3D",true,false):
            if not part.mesh: continue
            for index in part.mesh.get_surface_count():
                var finish := part.get_active_material(index) as ShaderMaterial
                if finish and finish.shader==preload("res://battle_frontend/cast_face.gdshader") and finish not in film_materials:
                    film_materials.append(finish)
    film_tint = tint
    for finish: ShaderMaterial in film_materials:
        finish.set_shader_parameter("lead_film",tint)
        if parts!=film_parts: finish.set_shader_parameter("lead_film_parts",parts)
    film_parts = parts

# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const TAKE: Animation = preload("res://battle_frontend/art/kogetsu_dual.res")
const Opener = preload("res://battle_frontend/kogetsu_opener.gd")
const DURATION := 0.44
const RELEASE_TIME := 0.12
# Clip time for each display step. Both hands share it.
const CLOCK := [
    0.00000000, 0.01842979, 0.03685958, 0.05528937, 0.07352122, 0.08504319, 0.09209605, 0.09796882,
    0.10355731, 0.10927512, 0.11520460, 0.12140750, 0.12795490, 0.13491240, 0.14253250, 0.15283241,
    0.17058022, 0.18901001, 0.20743980, 0.22586959, 0.24429938, 0.26272917, 0.28115896, 0.29958875,
    0.31795906, 0.33119883, 0.34187830, 0.34976342, 0.35513970, 0.35955629, 0.36353121, 0.36732091,
    0.37104760, 0.37472405, 0.37836449, 0.38198080, 0.38556949, 0.38907069, 0.39249779, 0.39586297,
    0.39917744, 0.40248747, 0.40590955, 0.40959887, 0.41380975, 0.41908298, 0.42551878, 0.43184314,
    0.43816474, 0.44530608, 0.45301568, 0.45877263, 0.46372932, 0.46833157, 0.47268346, 0.47683484,
    0.48082766, 0.48469609, 0.48846470, 0.49215412, 0.49578430, 0.49936777, 0.50295665, 0.50670129,
    0.51081266, 0.51567248, 0.52230838, 0.53208274, 0.54250869, 0.55796755, 0.57625582, 0.59466500,
    0.61297440, 0.63140419, 0.64983398, 0.66826377, 0.68669357, 0.70512336, 0.72355315, 0.74198294,
    0.76041273, 0.77884252, 0.79727231, 0.81570210, 0.83413189, 0.85256168, 0.87099147, 0.88942126,
    0.90785105, 0.92628084, 0.94471063, 0.96314042, 0.98157021, 1.00000000]
# Forward cutting strokes in the purchased take, in display seconds.
const SWEEPS := [Vector2(0.35,0.52)*DURATION, Vector2(0.58,0.77)*DURATION]

static func active(a: Dictionary) -> bool:
    if not a.has("paired_cut_at"): return false
    var start: float = a.paired_cut_at
    var age := float(a.get("pose_clock",0.0))-start
    return age>=0.0 and age<DURATION and a.main=="Kogetsu" and a.sub=="Kogetsu" and not a.get("lost_limbs",{}).has("left_arm") and not a.get("lost_limbs",{}).has("right_arm")

static func source_time(age: float) -> float:
    var frame := clampf(age/DURATION,0.0,1.0)*(CLOCK.size()-1)
    var i := floori(frame)
    return lerpf(CLOCK[i],CLOCK[mini(i+1,CLOCK.size()-1)],frame-i)

static func blend_weight(age: float) -> float:
    var phase := age/DURATION
    return smoothstep(0.0,0.08,phase)*(1.0-smoothstep(0.89,1.0,phase))

static func rotation(track: int, t: float) -> Basis:
    return Basis(TAKE.rotation_track_interpolate(track,t))

static func pose(track: int, pos: int, t: float) -> Transform3D:
    return Transform3D(rotation(track,t),TAKE.position_track_interpolate(pos,t))

static func socket(side: int) -> Transform3D:
    var transform := Opener.socket(side==0)
    transform.basis *= Basis(Vector3.FORWARD,deg_to_rad(-20.31 if side==0 else -3.38))
    return transform

static func shoulder(chest: Transform3D, t: float, side: int) -> Transform3D:
    var arm := pose(3+side,19+side,t)
    if side==0:
        var correction := smoothstep(0.298,0.353,t)*(1.0-smoothstep(0.388,0.438,t))
        var up := chest.basis.orthonormalized().inverse()*Vector3.UP
        arm.basis = Basis(up,deg_to_rad(4.0)*correction)*arm.basis
    return arm

static func anchor(a: Dictionary, height: float) -> Transform3D:
    var direction: Vector2 = a.paired_cut_direction
    var facing := Basis(Vector3.UP,atan2(-direction.x,-direction.y))
    return Transform3D(facing.scaled(Vector3.ONE*height),Vector3.ZERO)

static func blade_at(a: Dictionary, height: float, age: float, side: int, crouch: Dictionary = {}) -> Transform3D:
    var t := source_time(age)
    var pelvis := anchor(a,height)*pose(0,16,t)
    var spine := pose(1,17,t)
    var chest := pelvis*spine
    var arm := shoulder(chest,t,side)
    var wrist := chest*arm
    if not crouch.is_empty():
        wrist.origin = Opener.crouched_shoulder(pelvis,spine,arm,crouch,side)
    wrist *= Transform3D(rotation(5+side,t),Opener.ELBOW_OFFSET)
    wrist *= Transform3D(rotation(7+side,t),Opener.WRIST_OFFSET)
    return wrist*socket(side)

# The body hit volumes consume joint locations in unscaled actor-facing space.
# Use the same purchased take as the visible figure, including the left shoulder fit.
static func apply(m: Dictionary, a: Dictionary) -> void:
    var age := float(a.pose_clock)-float(a.paired_cut_at)
    # A render frame can span two or more physics ticks. Present each newly
    # scored pose once so contact remains visible at lower display rates.
    var scored: float = a.get("paired_scored_at",-INF)
    if scored>=a.paired_cut_at and scored!=m.get("paired_presented_at",-INF):
        age = a.paired_sample_age
        m.paired_presented_at = scored
        if a.has("paired_scored_root"):
            m.root.global_position = a.paired_scored_root
    var t := source_time(age)
    var weight := blend_weight(age)
    var stride := maxf(m.motion.effort,m.motion.air_mix)
    var overlay = m.opener
    overlay.last_side = -1
    overlay.link_pose.clear()
    overlay.linking.fill(false)
    overlay.catching_up.fill(false)
    overlay.footwork.sword_side = -1
    m.opener_side = -1
    m.opener_guard_point = Vector3.INF
    overlay.underneath = overlay.snapshot()
    var pelvis := anchor(a,m.body.scale.y)*pose(0,16,t)
    m.body.transform = m.body.transform.interpolate_with(pelvis,weight)
    m.chest.transform = Opener.mix_pose(m.chest.transform,pose(1,17,t),weight)
    m.head.transform = Opener.mix_pose(m.head.transform,pose(2,18,t),weight)
    for side in 2:
        m.arms[side].transform = Opener.mix_pose(m.arms[side].transform,shoulder(m.chest.global_transform,t,side),weight)
        for j in range(1,Opener.GROUPS.size()):
            var joint: Node3D = m[Opener.GROUPS[j]][side]
            var influence := weight if j<3 else weight*(1.0-stride)
            joint.basis = joint.basis.orthonormalized().slerp(rotation(3+j*2+side,t),influence)
        m.motion.feet[side].toe_roll = lerpf(m.motion.feet[side].toe_roll,TAKE.blend_shape_track_interpolate(22+side,t),weight*(1.0-stride))
        m.swords[side].transform = Opener.mix_pose(m.swords[side].transform,socket(side),weight)
        m.motion.update_foot_shadow(m.feet[side],m.motion.feet[side],m.feet[side].global_rotation.y)

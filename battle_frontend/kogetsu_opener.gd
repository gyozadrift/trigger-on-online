# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const TAKE: Animation = preload("res://battle_frontend/art/kogetsu_opener.res")
const Hands = preload("res://battle_frontend/trigger_hands.gd")
const Props = preload("res://battle_frontend/trigger_props.gd")
const MIRROR := Basis(Vector3.LEFT,Vector3.UP,Vector3.BACK)
const ELBOW_OFFSET := Vector3(0,-0.251,0)
const WRIST_OFFSET := Vector3(0,-0.242,-0.006)
const GROUPS := ["arms","elbows","wrists","legs","knees","feet"]
# Source seconds at 60 Hz on the approved 0.90-second game clock.
const CLOCK := [
    0.282000,0.282000,0.282000,0.282000,0.282000,0.282454,0.283068,0.284211,
    0.285834,0.287932,0.290530,0.293746,0.297208,0.302123,0.310417,0.318706,
    0.327043,0.338091,0.351902,0.384054,0.397400,0.410378,0.423351,0.436324,
    0.449297,0.462270,0.475243,0.488216,0.501189,0.514162,0.527135,0.540108,
    0.553081,0.565745,0.576514,0.586792,0.596935,0.606368,0.615443,0.624573,
    0.633855,0.643411,0.653095,0.662956,0.673763,0.685197,0.696718,0.709189,
    0.722162,0.735135,0.748108,0.761081,0.774054,0.787027,0.800000]
const CONTACT := 14.0/60.0
const END := 0.90
var joints: Array[Node3D] = []
var underneath: Array[Transform3D] = []
var before_ray_ready: Array[Transform3D] = []
var ray_ready_weight := 0.0
var ray_hand := ""
var last_pose: Array[Transform3D] = []
var link_pose: Array[Transform3D] = []
var link_offset: Array[Transform3D] = []
var last_side := -1
var link_side := -1
var chamber: Array[Transform3D] = []
var chamber_start := -INF
var chamber_side := -1
var link_arm_bases: Array[Basis] = []
var dual_cuts := [-INF,-INF]
var linking := [false,false]
var catching_up := [false,false]
var previous_tip := [Vector3.INF,Vector3.INF]
var previous_axis := [Vector3.FORWARD,Vector3.FORWARD]
var previous_sleeve := [Quaternion.IDENTITY,Quaternion.IDENTITY]
var sleeve_recovering := [false,false]
var footwork := preload("res://battle_frontend/kogetsu_footwork.gd").new()
var last_actor: Dictionary
var guard_geometry: Array = []
var stop_time := -1.0
var guard_start := -INF
var guard_side := -1
var guard_progress := 0.0
var moving_guard := false

func bind(m: Dictionary) -> void:
    joints.assign([m.body,m.chest,m.head])
    for group: String in GROUPS:
        joints.append_array(m[group])
    joints.append_array(m.swords)

func snapshot() -> Array[Transform3D]:
    var result: Array[Transform3D] = []
    for joint in joints:
        result.append(joint.transform)
    return result

# Only the pelvis carries character scale. The other joints are rigid even
# when Godot decomposes transforms very close to identity.
static func mix_pose(a: Transform3D,b: Transform3D,weight: float) -> Transform3D:
    var rot := a.basis.get_rotation_quaternion().slerp(b.basis.get_rotation_quaternion(),weight).normalized()
    return Transform3D(Basis(rot),a.origin.lerp(b.origin,weight))

# FieldPerformance preserves a working arm's world basis while moving the shoulder with the crouching torso.
static func crouched_shoulder(pelvis: Transform3D, spine: Transform3D, arm: Transform3D, crouch: Dictionary, side: int) -> Vector3:
    var weight: float = crouch.weight
    var hips := pelvis.interpolate_with(crouch.joints[0],weight)
    var chest := spine.interpolate_with(crouch.joints[1],weight)
    return hips*chest*arm.origin.lerp(crouch.joints[3+side].origin,weight)

func restore() -> void:
    # The locomotion and wrist solvers accumulate their own previous frame.
    for joint: Node3D in reseated:
        joint.transform = reseated[joint]
    reseated.clear()
    for i in underneath.size():
        joints[i].transform = underneath[i]
    underneath.clear()
    for i in before_ray_ready.size():
        joints[i].transform = before_ray_ready[i]
    before_ray_ready.clear()

func raygust_ready(m: Dictionary,actor: Dictionary,hand: String,dt: float) -> void:
    # The pack cut begins with the feet planted and the hand already drawn.
    # Ease into its actual first key when Raygust is equipped and standing.
    var target := 0.0
    if hand!="":
        ray_hand = hand
        target = 1.0-smoothstep(0.0,0.34,maxf(m.motion.effort,m.motion.air_mix))
    ray_ready_weight = move_toward(ray_ready_weight,target,dt*5.0)
    if ray_ready_weight<0.001: return
    var side := Hands.index_for(ray_hand,actor.get("main_on_left",false))
    var left := side==0
    var facing: Vector2 = actor.facing
    var yaw := Basis(Vector3.UP,atan2(-facing.x,-facing.y))
    var anchor := Transform3D(yaw.scaled(Vector3.ONE*m.body.scale.y),Vector3.ZERO)
    before_ray_ready = snapshot()
    m.body.transform = m.body.transform.interpolate_with(anchor*joint_pose(0,16,0.0,left),ray_ready_weight)
    m.chest.transform = mix_pose(m.chest.transform,joint_pose(1,17,0.0,left),ray_ready_weight)
    m.head.transform = mix_pose(m.head.transform,joint_pose(2,18,0.0,left),ray_ready_weight)
    for i in 2:
        var src := 1-i if left else i
        var other := Hands.role_at(i,actor.get("main_on_left",false))
        var arm_weight := ray_ready_weight
        if i!=side and (actor[other] in m.motion.Catalog.SNIPERS or actor[other]=="Kogetsu"): arm_weight = 0.0
        if i!=side: arm_weight *= 1.0-m.motion.actions[i]
        for group in GROUPS.size():
            var joint: Node3D = m[GROUPS[group]][i]
            var pose := joint.transform
            pose.basis = rotation(3+group*2+src,0.0,left)
            if group==0: pose.origin = position(19+src,0.0,left)
            joint.transform = mix_pose(joint.transform,pose,arm_weight if group<3 else ray_ready_weight)
    var sword: Node3D = m.swords[side]
    sword.transform = mix_pose(sword.transform,socket(left),ray_ready_weight)

static func rotation(track: int,t: float,left: bool) -> Basis:
    var b := Basis(TAKE.rotation_track_interpolate(track,t))
    return MIRROR*b*MIRROR if left else b

static func position(track: int,t: float,left: bool) -> Vector3:
    var p := TAKE.position_track_interpolate(track,t)
    if left: p.x = -p.x
    return p

static func joint_pose(track: int,move: int,t: float,left: bool) -> Transform3D:
    return Transform3D(rotation(track,t,left),position(move,t,left))

static func socket(left: bool) -> Transform3D:
    return joint_pose(15,21,0.0,left)

static func blade_at(anchor: Transform3D,t: float,side: int) -> Transform3D:
    var left := side==0
    var wrist := anchor*joint_pose(0,16,t,left)*joint_pose(1,17,t,left)*joint_pose(4,20,t,left)
    wrist *= Transform3D(rotation(6,t,left),ELBOW_OFFSET)
    wrist *= Transform3D(rotation(8,t,left),WRIST_OFFSET)
    return wrist*socket(left)

# Match the pelvis actually rendered on a walking or airborne actor. The
# authored upper chain is identical in both frames of reference.
static func carried_blade(anchor: Transform3D,t: float,side: int,travel: float,pelvis: Transform3D) -> Transform3D:
    var prop := blade_at(anchor,t,side)
    if travel<=0.0: return prop
    var standing := anchor*joint_pose(0,16,t,side==0)
    return standing.interpolate_with(pelvis,travel)*standing.affine_inverse()*prop

# All actors use the same rigid arm lengths. Share native blade transforms
# so a moving Shield never requires reposing an agent during the search.
const PANEL_HZ := 960.0
const PANEL_SUBSTEPS := 5
static var native_blades: Array = [[],[]]
static var native_roots: Array = [[],[]]
static var pelvis_blades: Array = [[],[]]
static var swept_bounds: Array = [[],[]]
static var fine_blades: Array = [{},{}]
static var fine_roots: Array = [{},{}]
static var fine_pelvis_blades: Array = [{},{}]

# Use the same wrist curve as carried_blade while reusing the canonical native
# transforms for all actors. At a full stride only the pelvis-relative grip moves.
static func _carried_sample(anchor: Transform3D,pelvis: Transform3D,travel: float,source_root: Transform3D,relative: Transform3D) -> Transform3D:
    if travel>=1.0: return pelvis*relative
    return (anchor*source_root).interpolate_with(pelvis,travel)*relative

static func first_panel_time(anchor: Transform3D,side: int,guard: Dictionary,travel := 0.0,pelvis := Transform3D.IDENTITY,minimum := 0.0) -> float:
    var blades: Array = native_blades[side]
    var roots: Array = native_roots[side]
    var relative: Array = pelvis_blades[side]
    var bounds: Array = swept_bounds[side]
    var edge_box := AABB(Props.cutting_edge[0],Vector3.ZERO)
    for point: Vector3 in Props.cutting_edge: edge_box = edge_box.expand(point)
    if blades.is_empty():
        var previous := AABB()
        for i in range(ceili(CLOCK[14]*PANEL_HZ)+1):
            var blade := blade_at(Transform3D.IDENTITY,i/PANEL_HZ,side)
            var hip := joint_pose(0,16,i/PANEL_HZ,side==0)
            blades.append(blade)
            roots.append(hip)
            relative.append(hip.affine_inverse()*blade)
            var box := AABB(blade*Props.cutting_edge[0],Vector3.ZERO)
            for point: Vector3 in Props.cutting_edge: box = box.expand(blade*point)
            bounds.append(box.merge(previous).grow(0.002))
            previous = box
    var moving := travel>0.0
    var first := maxf(0.0,minimum)
    if first>CLOCK[14]: return -1.0
    var posed := carried_blade(anchor,first,side,travel,pelvis)
    if Props.deepest_panel_point(posed,guard).is_finite(): return first
    # Standing clips use precomputed bounds in facing space. Strides use the
    # carried blade's world bounds, including its motion between two poses.
    var inverse := Transform3D.IDENTITY if moving else anchor.affine_inverse()
    var across: Vector3 = Vector3.UP.cross(guard.normal)*guard.radius
    var bottom: Vector3 = guard.center-Vector3.UP*0.62
    var top: Vector3 = guard.center+Vector3.UP*0.62
    var panel := AABB(inverse*(bottom-across),Vector3.ZERO)
    panel = panel.expand(inverse*(bottom+across)).expand(inverse*(top-across)).expand(inverse*(top+across)).grow(0.0001)
    var last_box := posed*edge_box
    var fine: Dictionary = fine_blades[side]
    var hips: Dictionary = fine_roots[side]
    var grips: Dictionary = fine_pelvis_blades[side]
    for i in range(1+floori(first*PANEL_HZ),blades.size()):
        var swept: AABB = bounds[i]
        if moving:
            posed = _carried_sample(anchor,pelvis,travel,roots[i],relative[i])
            var current := posed*edge_box
            swept = last_box.merge(current).grow(0.002)
            last_box = current
        if not panel.intersects(swept): continue
        if not fine.has(i):
            var samples: Array[Transform3D] = []
            var fine_hips: Array[Transform3D] = []
            var fine_grips: Array[Transform3D] = []
            for sub in range(1,PANEL_SUBSTEPS):
                var at := (i-1+float(sub)/PANEL_SUBSTEPS)/PANEL_HZ
                var sample_ := blade_at(Transform3D.IDENTITY,at,side)
                var hip := joint_pose(0,16,at,side==0)
                samples.append(sample_)
                fine_hips.append(hip)
                fine_grips.append(hip.affine_inverse()*sample_)
            samples.append(blades[i])
            fine_hips.append(roots[i])
            fine_grips.append(relative[i])
            fine[i] = samples
            hips[i] = fine_hips
            grips[i] = fine_grips
        for j in PANEL_SUBSTEPS:
            var previous_time := (i-1+float(j)/PANEL_SUBSTEPS)/PANEL_HZ
            var at := previous_time+1.0/(PANEL_HZ*PANEL_SUBSTEPS)
            if at<=first or previous_time>=CLOCK[14]: continue
            var low := maxf(previous_time,first)
            var high := minf(at,CLOCK[14])
            var blade: Transform3D
            if at>high:
                blade = carried_blade(anchor,high,side,travel,pelvis)
            else:
                blade = _carried_sample(anchor,pelvis,travel,hips[i][j],grips[i][j]) if moving else anchor*fine[i][j]
            # A strafe can carry the tip around a rim before the heel reaches
            # the plane. Stop where the first part of the blade enters the
            # guarded footprint, including entry through its side.
            if not Props.deepest_panel_point(blade,guard).is_finite(): continue
            for step in 8:
                var mid := (low+high)*0.5
                if Props.deepest_panel_point(carried_blade(anchor,mid,side,travel,pelvis),guard).is_finite(): high = mid
                else: low = mid
            return high
    return -1.0

func apply(m: Dictionary,a: Dictionary) -> void:
    m.opener_side = -1
    m.opener_guard_point = Vector3.INF
    linking.fill(false)
    if not is_same(last_actor,a):
        chamber_start = -INF
        chamber_side = -1
        last_side = -1
        guard_side = -1
        dual_cuts.fill(-INF)
        previous_tip.fill(Vector3.INF)
        catching_up.fill(false)
        sleeve_recovering.fill(false)
        link_pose.clear()
        last_actor = a
    var side := -1
    var age := INF
    for i in 2:
        var role := Hands.role_at(i,a.get("main_on_left",false))
        if a[role]!="Kogetsu" or not a.has(role+"_cut_at") or a.get(role+"_senku",false):
            continue
        var elapsed := float(a.get("pose_clock",0.0))-float(a[role+"_cut_at"])
        if a[role+"_cut_stage"]==0 and a[role+"_cut_at"]!=dual_cuts[i] and elapsed>=0.0 and elapsed<END and (side<0 or elapsed>age):
            if not a.get("lost_limbs",{}).has("left_arm" if i==0 else "right_arm"):
                side = i
                age = elapsed
    var solo := 1.0
    if side>=0:
        var other := Hands.role_at(1-side,a.get("main_on_left",false))
        var other_age := float(a.get("pose_clock",0.0))-float(a.get(other+"_cut_at",-INF))
        # The idle second sword rides the rotating chest before its hand
        # joins a dual attack. Keep that passive hand steady as well.
        if a[other]=="Kogetsu" and other_age>=0.72:
            linking[1-side] = true
        if a[other]=="Kogetsu" and other_age>=0.0 and other_age<0.72:
            # Simultaneous actions have independent aims and share the
            # established dual-wield torso. Hand it back before either hit.
            solo = 1.0-smoothstep(0.0,0.16,minf(age,other_age))
            linking[side] = true
            if solo<=0.0:
                dual_cuts[side] = a[Hands.role_at(side,a.get("main_on_left",false))+"_cut_at"]
                dual_cuts[1-side] = a[other+"_cut_at"]
                side = -1
                last_side = -1
                link_pose.clear()
    if side<0:
        if last_side>=0:
            var hand := Hands.role_at(last_side,a.get("main_on_left",false))
            if a[hand]=="Kogetsu" and a.get(hand+"_cut_stage",-1)==1:
                link_pose = last_pose
                link_side = last_side
                link_offset.clear()
                var start_axes := arm_bases(link_pose,link_side)
                var base := snapshot()
                var next_axes := arm_bases(base,link_side)
                link_arm_bases.clear()
                for i in start_axes.size():
                    link_arm_bases.append(next_axes[i].inverse()*start_axes[i])
                for i in joints.size():
                    var delta := base[i].basis.orthonormalized().inverse()*link_pose[i].basis.orthonormalized()
                    link_offset.append(Transform3D(delta,link_pose[i].origin-base[i].origin))
        last_side = -1
        if not link_pose.is_empty():
            var youngest: float = m.motion.ages[link_side]
            var weight := 1.0-smoothstep(0.0,0.195,youngest)
            if weight>0.0:
                linking[link_side] = true
                underneath = snapshot()
                var live_axes := arm_bases(underneath,link_side)
                # Fade the difference captured once at the join. Re-solving
                # the shortest arc against a moving wrist each frame can
                # switch direction as its rotation passes 180 degrees.
                for i in joints.size():
                    var pose := underneath[i]
                    pose.basis *= Basis.IDENTITY.slerp(link_offset[i].basis,weight)
                    pose.origin += link_offset[i].origin*weight
                    joints[i].transform = pose
                for n in 4:
                    var index: int = [3,5,7,15][n]+link_side
                    joints[index].global_basis = (m.root.global_basis*live_axes[n]*Basis.IDENTITY.slerp(link_arm_bases[n],weight)).scaled(Vector3.ONE*m.body.scale.y)
            else: link_pose.clear()
        return
    last_side = side
    link_pose.clear()
    var hand := Hands.role_at(side,a.get("main_on_left",false))
    # Interpolate between physics ticks. Land the scoring frame on the exact
    # contact sample, including at render rates below the simulation rate.
    var displayed: float = m.motion.ages[side]
    var near_beat := 1.0-smoothstep(0.025,0.12,absf(age-CONTACT))
    age = lerpf(displayed,age,near_beat)
    var frame := clampf(age*60.0,0.0,CLOCK.size()-1)
    var i0 := floori(frame)
    var t := lerpf(CLOCK[i0],CLOCK[mini(i0+1,CLOCK.size()-1)],frame-i0)
    var left := side==0
    var facing: Vector2 = a[hand+"_cut_direction"]
    var yaw := Basis(Vector3.UP,atan2(-facing.x,-facing.y))
    var height: float = m.body.scale.y
    var advance := smoothstep(1.80,2.04,float(a.get(hand+"_cut_range",0.0)))*0.25
    advance *= smoothstep(0.035,0.19,age)*(1.0-smoothstep(0.30,0.65,age))
    var anchor := Transform3D(yaw.scaled(Vector3.ONE*height),yaw*Vector3.FORWARD*advance)
    var world: Transform3D = m.root.global_transform*anchor
    var gait := maxf(m.motion.effort,m.motion.air_mix)
    var pelvis: Transform3D = m.body.global_transform
    m.opener_contact_pose = carried_blade(world,CLOCK[14],side,gait,pelvis)
    var panel_recoil := Vector3.ZERO
    var guard: Dictionary = a.get(hand+"_cut_guard",{})
    if not guard.is_empty():
        if side!=guard_side or a[hand+"_cut_at"]!=guard_start:
            guard_start = a[hand+"_cut_at"]
            guard_side = side
            guard_progress = 0.0
            moving_guard = false
        moving_guard = moving_guard or gait>0.0
        # A moving hip can put a much earlier wind-up pose behind the
        # Shield. Keep the current crossing, allowing it to move slightly
        # earlier as the planted panel and the walking pelvis move together.
        var search_from := maxf(0.0,guard_progress-0.035) if moving_guard else 0.0
        var geometry := [side,world,guard.center,guard.normal,guard.radius,gait,pelvis if gait>0.0 else Transform3D.IDENTITY,search_from]
        if geometry!=guard_geometry:
            guard_geometry = geometry
            stop_time = first_panel_time(world,side,guard,gait,pelvis,search_from)
        var cutoff := stop_time
        if cutoff>=0.0:
            t = minf(t,cutoff*(1.0-smoothstep(0.255,0.745,age)))
            # While the take is approaching or rebounding, the legacy guard
            # solver must not pull the blade on to the panel a second time.
            var stopped := carried_blade(world,cutoff,side,gait,pelvis)
            m.opener_guard_point = Props.edge_panel(stopped,guard)
            var deep := Props.deepest_panel_point(stopped,guard)
            if deep.is_finite():
                var depth: float = (deep-guard.center).dot(guard.normal)
                panel_recoil = guard.normal*maxf(0.0,-depth-0.0001)
                m.opener_guard_point = deep+panel_recoil
        guard_progress = maxf(guard_progress,minf(t,CLOCK[14]))
    else:
        guard_geometry.clear()
        guard_side = -1
    underneath = snapshot()
    if chamber_start!=a[hand+"_cut_at"] or chamber_side!=side:
        chamber_start = a[hand+"_cut_at"]
        chamber_side = side
        chamber = underneath.duplicate()
    var from := chamber if age<0.14 and gait<0.04 else underneath
    var blend := solo*smoothstep(0.0,0.14,age)*(1.0-smoothstep(0.66,END,age))
    var base := anchor*joint_pose(0,16,t,left)
    m.body.transform = from[0].interpolate_with(base,blend*(1.0-gait))
    m.chest.transform = mix_pose(from[1],joint_pose(1,17,t,left),blend)
    m.head.transform = mix_pose(from[2],joint_pose(2,18,t,left),blend)
    for i in 2:
        var src := 1-i if left else i
        var arm_mix := blend
        if i!=side:
            var other: String = a[Hands.role_at(i,a.get("main_on_left",false))]
            arm_mix *= 1.0-m.motion.actions[i]
            if other=="Kogetsu" or other in m.motion.Catalog.SNIPERS: arm_mix = 0.0
        for j in GROUPS.size():
            var index := 3+j*2+i
            var target := underneath[index]
            target.basis = rotation(3+j*2+src,t,left)
            if j==0: target.origin = position(19+src,t,left)
            var weight := arm_mix if j<3 else blend*(1.0-gait)
            joints[index].transform = mix_pose(from[index] if i==side or j>=3 else underneath[index],target,weight)
        m.motion.feet[i].toe_roll = lerpf(m.motion.feet[i].toe_roll,TAKE.blend_shape_track_interpolate(22+src,t),blend*(1.0-gait))
    m.swords[side].transform = mix_pose(from[15+side],socket(left),blend)
    if solo==1.0: m.opener_side = side
    if panel_recoil.length_squared()>0.0:
        footwork.offset_pelvis(m,panel_recoil*blend,true)
    if m.opener_guard_point.is_finite() and moving_guard:
        # A shallow contact can move along the edge with tiny differences
        # between the predicted grip and the final blended sleeve.
        var contact := Props.edge_panel(m.swords[side].global_transform,guard)
        if contact.is_finite(): m.opener_guard_point = contact
    last_pose = snapshot()

# Shoulder, elbow, wrist and sword all rotate in the same space during the
# handoff. Independent local blends add their angles into an unintended loop.
static func arm_bases(pose: Array[Transform3D],side: int) -> Array[Basis]:
    var result: Array[Basis] = []
    var basis := pose[0].basis.orthonormalized()*pose[1].basis
    for index: int in [3,5,7,15]:
        basis *= pose[index+side].basis
        result.append(basis.orthonormalized())
    return result

var reseated: Dictionary = {}

# Keep the approved handle across guard, follow-ups and both crossfades. The
# existing follow-up solver supplies the shaft direction before the new grip
# is seated. A turn about the shaft is free, so the wrist takes the short arc.
func seat_equipped(m: Dictionary) -> void:
    for side in 2:
        var sword: Node3D = m.swords[side]
        if int(m.get("senku_hands",0)) & (1<<side):
            previous_tip[side] = Vector3.INF
            catching_up[side] = false
            sleeve_recovering[side] = false
            continue
        if not sword.visible:
            previous_tip[side] = Vector3.INF
            catching_up[side] = false
            sleeve_recovering[side] = false
            continue
        var fixed := socket(side==0)
        if not sword.transform.is_equal_approx(fixed):
            var wrist: Node3D = m.wrists[side]
            reseated[sword] = sword.transform
            reseated[wrist] = wrist.transform
            var tip: Vector3 = Props.cutting_edge[-1]
            # Other strokes have their own edge orientation. Preserve that roll
            # about the grip axis while keeping both ends inside the same fingers.
            var shaft := -sword.basis.z.normalized()
            var swing := Basis(Quaternion(-fixed.basis.z.normalized(),shaft))
            var roll := (swing*fixed.basis.y).signed_angle_to(sword.basis.y,shaft)
            fixed.basis *= Basis(Vector3.FORWARD,roll)
            var turn := Quaternion((fixed*tip).normalized(),(sword.transform*tip).normalized())
            wrist.basis = wrist.basis*Basis(turn)
            sword.transform = fixed
        if not link_pose.is_empty() and link_side==side:
            # A rigid grip can reach the interpolated blade bearing before
            # the forearm turns. Carry the sleeve through that change while
            # preserving the actual blade and glove orientation together.
            var upper: Node3D = m.arms[side]
            var elbow: Node3D = m.elbows[side]
            var wrist: Node3D = m.wrists[side]
            var hand_basis := wrist.global_basis
            var forearm := elbow.global_position.direction_to(wrist.global_position)
            if forearm.angle_to(-hand_basis.y.normalized())>0.67:
                for joint: Node3D in [upper,elbow,wrist]:
                    if not reseated.has(joint): reseated[joint] = joint.transform
                var carried: Array[Quaternion] = m.motion._carry_grip(upper.global_basis.orthonormalized().get_rotation_quaternion(),
                    elbow.global_basis.orthonormalized().get_rotation_quaternion(),hand_basis.orthonormalized().get_rotation_quaternion(),0.67,side,true)
                upper.global_basis = Basis(carried[0]).scaled(Vector3.ONE*m.body.scale.y)
                elbow.global_basis = Basis(carried[1]).scaled(Vector3.ONE*m.body.scale.y)
                wrist.global_basis = hand_basis
                m.kit.animate(m)
        if m.opener_side==side: catching_up[side] = false
        if (linking[side] or catching_up[side]) and previous_tip[side].is_finite():
            _carry_transition(m,sword,side)
        var sleeve: Node3D = m.elbows[side]
        var actor: Dictionary = m.motion.subject
        var role := Hands.role_at(side,m.main_on_left)
        if actor[role]!="Kogetsu": sleeve_recovering[side] = false
        var returning := not link_pose.is_empty() and link_side==side
        if actor[role]=="Kogetsu" and (returning or sleeve_recovering[side]) and previous_tip[side].is_finite():
            # During the return, first contact can swing the forearm a long
            # way while the palm stays aimed. Transport the displayed cuff
            # around the fitted forearm and keep the glove on its exact socket.
            var wrist: Node3D = m.wrists[side]
            var previous_hand := wrist.global_basis
            var settled: Basis = m.motion._arm_roll(previous_sleeve[side],sleeve.global_basis,wrist.position.normalized())
            sleeve_recovering[side] = not settled.is_equal_approx(sleeve.global_basis)
            if sleeve_recovering[side]:
                if not reseated.has(sleeve): reseated[sleeve] = sleeve.transform
                if not reseated.has(wrist): reseated[wrist] = wrist.transform
                sleeve.global_basis = settled
                wrist.global_basis = previous_hand
                m.kit.animate(m)
        previous_sleeve[side] = sleeve.global_basis.orthonormalized().get_rotation_quaternion()
        # Seating the hilt changes the world position of the curved edge.
        # Keep a scored guard contact on the finished mesh with the grip intact.
        var guard: Dictionary = actor.get(role+"_cut_guard",{})
        if not guard.is_empty():
            var age: float = float(actor.get("pose_clock",0.0))-float(actor[role+"_cut_at"])
            var strength := smoothstep(0.18,CONTACT,age)*(1.0-smoothstep(CONTACT,0.28,age))
            if strength>0.0:
                var finished := Props.edge_panel(sword.global_transform,guard)
                if not finished.is_finite():
                    var touch: Vector3 = m.opener_guard_point if m.opener_side==side else m.motion.block_contact[side]
                    if touch.is_finite():
                        var edge := Props.closest_edge_point(sword.global_transform,touch)
                        footwork.offset_pelvis(m,(touch-edge)*strength,true)
                        m.kit.animate(m)
                        finished = Props.edge_panel(sword.global_transform,guard)
                if m.opener_side==side and finished.is_finite(): m.opener_guard_point = finished
        previous_tip[side] = sword.to_global(Props.cutting_edge[-1])
        previous_axis[side] = -sword.global_basis.z.normalized()

func _carry_transition(m: Dictionary,sword: Node3D,side: int) -> void:
    var tip := sword.to_global(Props.cutting_edge[-1])
    # Catch the moving return with the whole shoulder. Interpolating each
    # joint alone compounds their turns at the far end of a long prop.
    var upper: Node3D = m.arms[side]
    var pivot := upper.global_position
    var base := upper.transform
    var floor_y: float = m.root.global_position.y+0.035
    if tip.y<floor_y:
        var reach := tip-pivot
        var lift_axis := reach.cross(Vector3.UP).normalized()
        var minimum := asin(clampf((floor_y-pivot.y)/reach.length(),-1.0,1.0))
        var lift := minimum-asin(clampf(reach.normalized().y,-1.0,1.0))
        upper.global_basis = Basis(lift_axis,lift)*upper.global_basis
        tip = sword.to_global(Props.cutting_edge[-1])
    var axis := -sword.global_basis.z.normalized()
    var distance := tip.distance_to(previous_tip[side])
    var angle := axis.angle_to(previous_axis[side])
    var dt: float = m.motion.grip_dt
    var fraction := minf(1.0,minf(31.0*dt/maxf(distance,0.0001),deg_to_rad(1560)*dt/maxf(angle,0.0001)))
    var role := Hands.role_at(side,m.main_on_left)
    var actor: Dictionary = m.motion.subject
    var has_contact: bool = actor.get(role+"_cut_target",-1)>=0 or not actor.get(role+"_cut_guard",{}).is_empty()
    if m.motion.cut_stage[side]==1 and has_contact:
        # Give the contact fit its full authority by the scored frame at
        # every refresh rate, including a target that dodges during windup.
        fraction = lerpf(fraction,1.0,smoothstep(0.14,0.205,m.motion.ages[side]))
    catching_up[side] = fraction<1.0
    if fraction<1.0:
        var reach := tip-pivot
        var before := Vector3(previous_tip[side])-pivot
        var vertical := lerpf(before.normalized().y,reach.normalized().y,fraction)
        vertical = maxf(vertical,clampf((floor_y-pivot.y)/reach.length(),-1.0,1.0))
        var heading := lerp_angle(atan2(before.x,before.z),atan2(reach.x,reach.z),fraction)
        var flat := sqrt(maxf(0.0,1.0-vertical*vertical))
        var direction := Vector3(sin(heading)*flat,vertical,cos(heading)*flat)
        var turn := Quaternion(reach.normalized(),direction)
        upper.global_basis = Basis(turn)*upper.global_basis
    if upper.transform!=base:
        if not reseated.has(upper): reseated[upper] = base
        m.kit.animate(m)

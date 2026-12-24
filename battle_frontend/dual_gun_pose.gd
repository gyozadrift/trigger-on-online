# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const TAKES: AnimationLibrary = preload("res://battle_frontend/art/dual_guns.res")
const Opener = preload("res://battle_frontend/kogetsu_opener.gd")
const Gunner = preload("res://battle_frontend/gunner.gd")
const Hands = preload("res://battle_frontend/trigger_hands.gd")
const Catalog = preload("res://battle_frontend/trigger_catalog.gd")
const RifleReady: AnimationLibrary = preload("res://battle_frontend/art/athlete_motion.res")
const RifleFire: AnimationLibrary = preload("res://battle_frontend/art/agent_performances.res")
const HIP := Vector3(0,0.855,0.010)
const GROUPS := ["arms","elbows","wrists","legs","knees","feet"]

static func form(a: Dictionary,bank: String) -> String:
    if a.has(bank+"_held_gun"): return a[bank+"_held_gun"]
    return Gunner.active_form(a,bank)

static func active(a: Dictionary) -> bool:
    return a.get("main_gun","")!="" and a.get("sub_gun","")!="" and form(a,"main")!="" and form(a,"sub")!=""

static func begin_transition(m: Dictionary,both: bool) -> void:
    if m.get("was_dual_gunner",both)!=both:
        var from: Array[Transform3D]=m.opener.snapshot()
        for prop: MeshInstance3D in m.rifles: from.append(prop.transform)
        m.dual_gun_transition={"from":from,"time":0.0}
    m.was_dual_gunner=both
    if m.has("dual_gun_underneath"):
        var saved: Array=m.dual_gun_underneath
        for i in m.opener.joints.size(): m.opener.joints[i].transform=saved[i]
        m.rifles[0].transform=saved[-2]
        m.rifles[1].transform=saved[-1]
        m.erase("dual_gun_underneath")

static func blend_transition(m: Dictionary,dt: float) -> void:
    if not m.has("dual_gun_transition"): return
    var change: Dictionary=m.dual_gun_transition
    change.time+=dt
    if change.time>=0.18 or m.opener_side>=0 or m.paired_cut or m.senku_hands!=0:
        m.erase("dual_gun_transition")
        return
    var joints: Array=m.opener.joints.duplicate()
    joints.append_array(m.rifles)
    var under: Array[Transform3D]=[]
    var weight:=smoothstep(0.0,0.18,change.time)
    for i in joints.size():
        var joint: Node3D=joints[i]
        under.append(joint.transform)
        joint.transform=Transform3D(change.from[i]).interpolate_with(joint.transform,weight)
    m.dual_gun_underneath=under

# The axis through the curled fingers was fitted on the closed dressed glove.
# The gun grip slopes toward the slide. Seat its middle on the finger axis.
static func socket(side: int) -> Transform3D:
    var sign_side := -1.0 if side==0 else 1.0
    var axis := Vector3(-sign_side*0.05042,0.023001,-0.998463).normalized()
    var mount := Basis(Vector3.RIGHT,-PI/2.0)
    var grip := Vector3(0,0.154,-0.0285).normalized()
    mount = Basis(Quaternion(mount*grip,axis))*mount
    var center := Vector3(-sign_side*0.00939,-0.054515,0.001565)
    return Transform3D(mount,center-mount*Vector3(0,-0.010,0.006))

static func _rotation(take: Animation,track: int,t: float) -> Basis:
    return Basis(take.rotation_track_interpolate(track,t))

static func _joints(take: Animation,t: float) -> Array[Transform3D]:
    var joints: Array[Transform3D] = []
    for i in 15:
        var origin := Vector3.ZERO
        if i<5: origin=take.position_track_interpolate(15+i,t)
        elif i<7: origin=Opener.ELBOW_OFFSET
        elif i<9: origin=Opener.WRIST_OFFSET
        elif i<11: origin=HIP+Vector3.RIGHT*(-0.093 if i==9 else 0.093)
        elif i<13: origin=Vector3(0,-0.415,-0.013)
        else: origin=Vector3(0,-0.34,0)
        joints.append(Transform3D(_rotation(take,i,t),origin))
    return joints

static func _world_arms(joints: Array[Transform3D],side: int) -> Array[Transform3D]:
    var shoulder := joints[0]*joints[1]*joints[3+side]
    var elbow := shoulder*joints[5+side]
    return [shoulder,elbow,elbow*joints[7+side]]

static func _arm_rotations(take: Animation,t: float,side: int) -> Array[Basis]:
    var shoulder:=_rotation(take,0,t)*_rotation(take,1,t)*_rotation(take,3+side,t)
    var elbow:=shoulder*_rotation(take,5+side,t)
    return [shoulder,elbow,elbow*_rotation(take,7+side,t)]

static func _place_wrist(chain: Array[Transform3D],offset: Vector3) -> void:
    var shoulder := chain[0]
    var elbow := chain[1]
    var wrist := chain[2]
    var axis := offset.normalized()
    var first := Opener.ELBOW_OFFSET.length()
    var second := Opener.WRIST_OFFSET.length()
    var reach := clampf(offset.length(),absf(first-second)+0.001,first+second-0.001)
    var along := (first*first+reach*reach-second*second)/(2.0*reach)
    var pole := (elbow.origin-shoulder.origin).slide(axis)
    if pole.length_squared()<0.000001: pole=elbow.basis.x.slide(axis)
    var bent := shoulder.origin+axis*along+pole.normalized()*sqrt(maxf(0.0,first*first-along*along))
    var target := shoulder.origin+axis*reach
    chain[0].basis=Basis(Quaternion(shoulder.origin.direction_to(elbow.origin),shoulder.origin.direction_to(bent)))*shoulder.basis
    chain[1].basis=Basis(Quaternion(elbow.origin.direction_to(wrist.origin),bent.direction_to(target)))*elbow.basis
    chain[1].origin=bent
    chain[2].origin=target

static func _fit_arm(joints: Array[Transform3D],a: Dictionary,side: int,clock: float,aim: Basis) -> void:
    var bank := Hands.role_at(side,a.get("main_on_left",false))
    var pistol := form(a,bank)=="Handgun"
    var chest := joints[0]*joints[1]
    var chain := _world_arms(joints,side)
    var sign_side := -1.0 if side==0 else 1.0
    # The purchased ready places each palm beyond its own elbow. A stocked
    # prop shortens that reach without changing the performer's elbow plane.
    if not pistol:
        _place_wrist(chain,Vector3(sign_side*0.046,-0.084,-0.275))
    var shoulder := chain[0]
    var elbow := chain[1]
    var wrist := chain[2]
    shoulder.basis=aim*shoulder.basis
    elbow.basis=aim*elbow.basis
    var mount:=socket(side)
    # Start each shot on the aim line. Keep the wrist and prop rigid through
    # the recoil from that side's native one-hand take.
    wrist.basis=aim*mount.basis.inverse()
    var age:=clock-float(a.get(bank+"_rifle_at",-INF))
    if age>=0.0 and age<0.24 and a.get(bank+"_trigger","")==a.get(bank,""):
        var take:=TAKES.get_animation("PistolAttackL1" if side==0 else "PistolAttackR1")
        var discharge:=0.200 if side==0 else 0.33333333
        var start:=_arm_rotations(take,discharge,side)
        var next:=_arm_rotations(take,discharge+age,side)
        var weight:=(0.23 if pistol else 0.13)*(1.0-smoothstep(0.085,0.24,age))
        shoulder.basis=aim*Basis.IDENTITY.slerp(next[0]*start[0].inverse(),weight)*aim.inverse()*shoulder.basis
        elbow.basis=aim*Basis.IDENTITY.slerp(next[1]*start[1].inverse(),weight)*aim.inverse()*elbow.basis
        wrist.basis=aim*Basis.IDENTITY.slerp(next[2]*start[2].inverse(),weight)*mount.basis.inverse()
    joints[3+side].basis=chest.basis.inverse()*shoulder.basis
    joints[5+side].basis=shoulder.basis.inverse()*elbow.basis
    joints[7+side].basis=elbow.basis.inverse()*wrist.basis

static func leg_carry(a: Dictionary) -> float:
    # The performer's broad action stance suits a committed shot. Grounded
    # agents keep the game's narrower standing base and its planted boots.
    return lerpf(0.78,1.0,preload("res://battle_frontend/limb_pose.gd").fitted_travel(a))

static func frame(a: Dictionary) -> Array[Transform3D]:
    var idle:=TAKES.get_animation("ArmedIdlePistolDual")
    var clock:=float(a.get("pose_clock",0.0))
    var joints:=_joints(idle,fposmod(clock,idle.length))
    var pose:=preload("res://battle_frontend/limb_pose.gd")
    var legs:=pose.stride_legs(a)
    var hips:=PackedVector3Array()
    hips.resize(5)
    hips[0]=joints[0]*joints[9].origin
    hips[4]=joints[0]*joints[10].origin
    joints[0]=Transform3D.IDENTITY.interpolate_with(pose.hip_frame(hips,legs),leg_carry(a))*joints[0]
    var aim := Basis(Vector3.RIGHT,float(a.get("aim_pitch",0.0)))
    for side in 2: _fit_arm(joints,a,side,clock,aim)
    return joints

static func water_shot_weight(a: Dictionary,bank: String) -> float:
    var shot: Dictionary = a.get(bank+"_water_shot",{})
    if shot.is_empty() or shot.time!=a.get(bank+"_rifle_at",-INF): return 0.0
    var age := float(a.get("pose_clock",0.0))-float(shot.time)
    var gun := form(a,bank)
    if gun.is_empty(): gun = a.get(bank,"")
    if age<0.0 or age>=0.38 or a.get(bank,"")!=a.get(bank+"_trigger","") or gun!=shot.gun: return 0.0
    return 1.0-smoothstep(0.22,0.38,age)

# When swimming across the shot, the stock can cross the head even with the
# barrel on target. Move the grip around the swimmer while retaining its aim.
static func _clear_swimmer_head(chain: Array[Transform3D],side: int,gun: String,head: Vector3) -> void:
    var prop := chain[2]*socket(side)
    var forward := -prop.basis.z.normalized()
    var receiver := prop.origin-chain[0].origin+prop.basis.y*0.09
    var along := clampf((head-receiver).dot(forward),-0.32,1.0) if gun in Catalog.SNIPERS else clampf((head-receiver).dot(forward),-0.26,0.62)
    var separation := receiver+forward*along-head
    var clearance := 0.33 if gun in ["Gatling Cannon","Grenade Gun"] else 0.27
    if separation.length()>=clearance: return
    var outward := separation.normalized()
    if separation.length()<0.035:
        outward=(-head).slide(forward).normalized()
    _place_wrist(chain,chain[2].origin-chain[0].origin+outward*(clearance-separation.length()))

# Rifle library tracks are absolute anatomical rotations. Mirror the original
# two-handed performance when the stock is carried on the left.
static func _rifle_chain(take: Animation,t: float,side: int,stock: int,aim: Basis) -> Array[Transform3D]:
    var result: Array[Transform3D] = []
    var origin := Vector3.ZERO
    for group in 3:
        var track := 3+group*2+(side if stock==1 else 1-side)
        var q := take.rotation_track_interpolate(track,t)
        if stock==0: q=Quaternion(q.x,-q.y,-q.z,q.w)
        var joint := Transform3D(aim*Basis(q),origin)
        result.append(joint)
        origin = joint*(Opener.ELBOW_OFFSET if group==0 else Opener.WRIST_OFFSET)
    return result

static func _stroke_blend(stroke: Array[Transform3D],fitted: Array[Transform3D],weight: float) -> Array[Basis]:
    var arm: Array[Basis] = []
    for i in stroke.size():
        arm.append(stroke[i].basis.orthonormalized().slerp(fitted[i].basis.orthonormalized(),weight))
    return arm

# The same fitted arm is attached to the swimmer's pictured shoulder and to
# its collision pose. World-space aim stays independent of the stroke heading.
static func water_arms(a: Dictionary,swim_joints: Array[Transform3D]) -> Dictionary:
    var rotations := {}
    for side in 2:
        var bank := Hands.role_at(side,a.get("main_on_left",false))
        var weight := water_shot_weight(a,bank)
        var rifle: bool = a.get(bank,"") in Catalog.SNIPERS and form(a,bank)==""
        var scoped: bool = rifle and a.get("scoped",false) and not a.get("lost_limbs",{}).has("left_arm" if side==0 else "right_arm")
        if weight<=0.0 and not scoped: continue
        var pitch: float = a.get("aim_pitch",0.0)
        var facing: Vector2 = a.facing
        var axis := Vector3(facing.x*cos(pitch),sin(pitch),facing.y*cos(pitch))
        if scoped:
            var marked_axis := preload("res://battle_frontend/twin_sniper.gd").aim_axis(a,bank)
            if not marked_axis.is_zero_approx(): axis=marked_axis
        if weight>0.0: axis=a[bank+"_water_shot"].axis
        if scoped: weight=1.0
        var clock: float = a.pose_clock
        var aim := Basis(Vector3.UP,atan2(-axis.x,-axis.z))*Basis(Vector3.RIGHT,asin(clampf(axis.y,-1.0,1.0)))
        var firing: Array[Transform3D]
        var rifle_take: Animation
        var sample_time := 0.0
        var gun: String = a[bank] if rifle else form(a,bank)
        if rifle:
            var age := clock-float(a.get(bank+"_rifle_at",-INF))
            var firing_rifle: bool = age>=0.0 and age<0.38 and a.get(bank+"_trigger","")==gun
            rifle_take = RifleFire.get_animation("rifle") if firing_rifle else RifleReady.get_animation("rifle_ready")
            sample_time = age/0.38*rifle_take.length if firing_rifle else fposmod(clock,rifle_take.length)
            firing = _rifle_chain(rifle_take,sample_time,side,side,aim)
            # The take provides the elbow and the rearward recoil. Seat the
            # fitted glove on the stock with the bore on the accepted aim.
            var side_sign := -1.0 if side==0 else 1.0
            var offset := aim.inverse()*firing[2].origin
            _place_wrist(firing,aim*Vector3(side_sign*0.035,-0.069,clampf(offset.z,-0.29,-0.18)))
            firing[2].basis=aim*socket(side).basis.inverse()
        else:
            var idle := TAKES.get_animation("ArmedIdlePistolDual")
            var joints := _joints(idle,fposmod(clock,idle.length))
            _fit_arm(joints,a,side,clock,aim)
            firing = _world_arms(joints,side)
        var stroke := _world_arms(swim_joints,side)
        var height := swim_joints[0].basis.get_scale().y
        if gun!="Handgun":
            var head := swim_joints[0]*swim_joints[1]*swim_joints[2]*(Vector3.UP*0.115)
            _clear_swimmer_head(firing,side,gun,(head-stroke[0].origin)/height)
        rotations[side] = _stroke_blend(stroke,firing,weight)
        if rifle:
            var other := Hands.role_at(1-side,a.get("main_on_left",false))
            var free: bool = a.get(other,"") not in Catalog.SNIPERS and a.get(other,"") not in Catalog.BLADES and form(a,other)=="" and not a.get("lost_limbs",{}).has("right_arm" if side==0 else "left_arm")
            if not free: continue
            var projected := preload("res://battle_frontend/sniper_field_gear.gd").projected_offhand(a,side)
            if not projected and (Hands.cube_hold(a,other)>0.0 or clock-float(a.get(other+"_cast_at",-INF))<0.38 or clock-float(a.get(other+"_guard_seen",-INF))<0.15): continue
            var supporting := _rifle_chain(rifle_take,sample_time,1-side,side,aim)
            var free_stroke := _world_arms(swim_joints,1-side)
            var fore_end := firing[2]*socket(side)
            var flank := 1.0 if side==0 else -1.0
            var palm_axis := fore_end.basis*Vector3(-flank*0.20,0.47,-0.86).normalized()
            var grip := fore_end*Vector3(flank*0.024,0.034,-0.23)-palm_axis*0.071+(stroke[0].origin-free_stroke[0].origin)/height
            if projected and grip.length()>0.45:
                # A sideways swim can put the support shoulder behind the stock.
                # Bring the entire rifle back on its existing line of sight.
                var back := fore_end.basis.z.normalized()
                var reach_along := sqrt(maxf(0.0,0.45*0.45-grip.slide(back).length_squared()))
                var shift := clampf(-grip.dot(back)-reach_along,0.0,0.27)
                var old_wrist := firing[2].origin
                _place_wrist(firing,old_wrist+back*shift)
                grip += firing[2].origin-old_wrist
                rotations[side] = _stroke_blend(stroke,firing,weight)
            # Slide the supporting glove back along the stock at wide angles.
            grip += fore_end.basis.z*clampf((grip.length()-0.47)*1.65,0.0,0.21)
            _place_wrist(supporting,grip)
            supporting[2].basis=Basis(Quaternion(-supporting[2].basis.y,palm_axis))*supporting[2].basis
            rotations[1-side] = _stroke_blend(free_stroke,supporting,weight)
    return rotations

static func aim_water_guns(m: Dictionary,rotations: Dictionary) -> void:
    for side: int in rotations:
        var arm: Array = rotations[side]
        var bones: Array[Node3D] = [m.arms[side],m.elbows[side],m.wrists[side]]
        for i in bones.size():
            bones[i].global_basis = Basis(arm[i]).scaled(bones[i].global_basis.get_scale())

static func volumes(a: Dictionary,body: bool) -> PackedVector3Array:
    var joints:=frame(a)
    var points:=PackedVector3Array()
    for side in 2:
        if not body:
            var chain:=_world_arms(joints,side)
            var palm:=Vector3(0.017801 if side==0 else -0.017801,-0.057353,-0.016431)
            for point: Vector3 in [chain[0].origin,chain[1].origin,chain[2].origin,chain[2]*palm]: points.append(point)
        else:
            var thigh:=joints[0]*joints[9+side]
            var knee:=thigh*joints[11+side]
            var foot:=knee*joints[13+side]
            for point: Vector3 in [thigh.origin,knee.origin,foot.origin,foot*Vector3(0,-0.05,-0.072)]: points.append(point)
    if body:
        var pose:=preload("res://battle_frontend/limb_pose.gd")
        var travel:=leg_carry(a)
        if travel>0.0:
            var stride:=pose.stride_legs(a)
            for i in 8: points[i]=points[i].lerp(stride[i],travel)
        var torso:=joints[0]*joints[1]
        points.append(torso*joints[2]*(Vector3.UP*0.115))
        points.append((joints[0]*(Vector3.UP*1.158)).lerp(torso*(Vector3.UP*1.158),0.72))
        points.append(joints[0]*Vector3(0,0.91,0.006))
    return points

static func apply(m: Dictionary,a: Dictionary) -> void:
    var travel:=leg_carry(a)
    var joints:=frame(a)
    var facing: Vector2=a.get("facing",Vector2.UP)
    var heading:=Basis(Vector3.UP,atan2(-facing.x,-facing.y)).scaled(Vector3.ONE*m.body.scale.y)
    m.opener.underneath=m.opener.snapshot()
    var live_legs: Array[Transform3D]=[m.legs[0].global_transform,m.legs[1].global_transform]
    m.body.transform=Transform3D(heading,Vector3.ZERO)*joints[0]
    m.chest.transform=joints[1]
    m.head.transform=joints[2]
    for side in 2:
        for group in GROUPS.size():
            var joint: Node3D=m[GROUPS[group]][side]
            if group<3: joint.transform=joints[3+group*2+side]
            elif group==3:
                joint.transform=joints[9+side]
                if travel>0.0: joint.global_transform=joint.global_transform.interpolate_with(live_legs[side],travel)
            else: joint.transform=joint.transform.interpolate_with(joints[3+group*2+side],1.0-travel)
        m.rifles[side].transform=socket(side)
        m.motion.update_foot_shadow(m.feet[side],m.motion.feet[side],m.feet[side].global_rotation.y)

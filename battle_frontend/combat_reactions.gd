# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const TAKES: AnimationLibrary = preload("res://battle_frontend/art/combat_reactions.res")
const Hands = preload("res://battle_frontend/trigger_hands.gd")
const Catalog = preload("res://battle_frontend/trigger_catalog.gd")
const MIRROR := Basis(Vector3.LEFT,Vector3.UP,Vector3.BACK)
const WAIST := Vector3(0,0.95,0)
var underneath := {}
var playing := {}

func restore() -> void:
    for joint: Node3D in underneath:
        joint.transform = underneath[joint]
    underneath.clear()
    playing.clear()

static func _active(event: Dictionary, clock: float) -> Animation:
    if event.is_empty(): return null
    var take := TAKES.get_animation(event.clip)
    var age := clock-float(event.at)
    return take if age>=0.0 and age<take.length else null

static func _change(take: Animation, track: int, t: float, mirror: bool) -> Basis:
    var start := take.rotation_track_interpolate(track,0.0)
    var now := take.rotation_track_interpolate(track,t)
    var change := Basis((now*start.inverse()).normalized())
    return MIRROR*change*MIRROR if mirror else change

func _rotate(joint: Node3D, change: Basis, weight: float) -> void:
    var before := joint.transform
    underneath[joint] = before
    var turn := Basis.IDENTITY.slerp(change,weight)
    joint.basis = turn*before.basis

func apply(m: Dictionary, actor: Dictionary, rifle_support: int) -> void:
    if not actor.has("body_reaction") and not actor.has("shield_reactions"): return
    var clock: float = actor.get("pose_clock",0.0)
    var body: Dictionary = actor.get("body_reaction",{})
    var body_take := _active(body,clock)
    var shields: Dictionary = actor.get("shield_reactions",{})
    var hands: Array[Dictionary] = [{},{}]
    var trunk: Dictionary = body if body_take else {}
    var trunk_mirror := false
    var busy := [false,false]
    if body_take: playing.body = body.clip
    for i in 2:
        var role := Hands.role_at(i,actor.get("main_on_left",false))
        var guard: Dictionary = shields.get(role,{})
        var guarding: bool = actor.get(role,"")=="Shield"
        var showing: bool = guarding and _active(guard,clock)!=null
        if showing:
            hands[i] = guard
            playing[role] = guard.clip
            if trunk.is_empty() or guard.clip=="ShieldBlockBreak":
                trunk = guard
                trunk_mirror = i==1
        var cutting: bool = actor.get(role,"")=="Kogetsu" and clock-float(actor.get(role+"_cut_at",-INF))<0.9
        var casting: bool = not guarding and clock-float(actor.get(role+"_cast_at",-INF))<0.60
        busy[i] = m.get("paired_cut",false) or cutting or casting or i==rifle_support or actor.get(role,"") in Catalog.SNIPERS
        if body_take and not showing and not (guarding and clock-float(actor.get(role+"_guard_seen",-INF))<0.15):
            hands[i] = body
    if trunk.is_empty(): return
    var take := TAKES.get_animation(trunk.clip)
    var t := clock-float(trunk.at)
    var fade := 1.0-smoothstep(take.length-0.10,take.length,t)
    # Keep the pelvis on its movement/landing support. Carry the purchased
    # hip and chest turn about the waist unless its motion would displace a cast.
    if not (busy[0] or busy[1]):
        var first := take.rotation_track_interpolate(0,0.0)*take.rotation_track_interpolate(1,0.0)
        var current := take.rotation_track_interpolate(0,t)*take.rotation_track_interpolate(1,t)
        var twist := Basis((current*first.inverse()).normalized())
        if trunk_mirror: twist = MIRROR*twist*MIRROR
        var pivot: Vector3 = m.chest.transform*WAIST
        _rotate(m.chest,twist,fade*0.72)
        m.chest.position = pivot-m.chest.basis*WAIST
    _rotate(m.head,_change(take,2,t,trunk_mirror),fade*0.72)
    for side in 2:
        if busy[side] or hands[side].is_empty(): continue
        var event: Dictionary = hands[side]
        take = TAKES.get_animation(event.clip)
        t = clock-float(event.at)
        var guard: bool = event.clip.begins_with("Shield")
        var original := 0 if guard else side
        var mirror := guard and side==1
        fade = 1.0-smoothstep(take.length-0.10,take.length,t)
        for j in 3:
            var joint: Node3D = m[["arms","elbows","wrists"][j]][side]
            _rotate(joint,_change(take,3+j*2+original,t,mirror),fade*0.84)

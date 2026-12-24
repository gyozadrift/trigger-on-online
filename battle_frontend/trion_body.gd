# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const Parameters = preload("res://battle_frontend/agent_parameters.gd")
const Hands = preload("res://battle_frontend/trigger_hands.gd")
const Gunner = preload("res://battle_frontend/gunner.gd")
const Pose = preload("res://battle_frontend/limb_pose.gd")
const Support := preload("res://battle_frontend/scorpion_support.gd")
const HEIGHTS := [1.0,0.96,1.03,0.98,0.97,1.04]
const LIMBS := ["left_arm","right_arm","left_leg","right_leg"]
const MAX_LEAD_FILM_MASS := 0.35
# Volumes are in the uniform's neutral pose, facing local -Z. Paired upper/lower
# volumes leave gaps between the legs and beside the torso that a shot can miss.
static func height_scale(actor: Dictionary) -> float:
    # Recruits use the design preview's scale regardless of their temporary field slot.
    if actor.has("branch_id"): return HEIGHTS[0]
    return HEIGHTS[int(actor.get("id",0))%HEIGHTS.size()]

static func posture_drop(actor: Dictionary) -> float:
    return 0.64*height_scale(actor) if Support.lost_legs(actor)==2 and not Support.walking_on_blades(actor) else 0.0

static func crouch_drop(actor: Dictionary) -> float:
    var amount: float = actor.get("crouch_amount",0.0)
    if amount<=0.0: return 0.0
    var speed := Vector2(actor.get("gait_velocity",Vector2.ZERO)).length()
    return amount*lerpf(0.80,0.54,smoothstep(0.12,1.10,speed))*height_scale(actor)

static func can_use(actor: Dictionary, hand: String, trigger: String, slot := -1) -> bool:
    # Shooter cubes and projections operate without a physical gun or grip.
    if trigger not in ["Kogetsu","Raygust","Ibis","Lightning","Egret"] and Gunner.form_for(actor,hand,trigger,slot).is_empty():
        return true
    var limb := "left_arm" if Hands.index_for(hand,actor.get("main_on_left",false))==0 else "right_arm"
    return not actor.get("lost_limbs",{}).has(limb)

static func occupies_grip(actor: Dictionary, hand: String, chip: String, slot := -1) -> bool:
    return chip in Parameters.RIFLES or chip in ["Raygust","Kogetsu"] or Gunner.form_for(actor,hand,chip,slot)!=""

static func rifle_grip_hint(actor: Dictionary, hand: String, chip: String, offhand_stowed := false) -> String:
    if not can_use(actor,hand,chip): return "Grip unavailable on this side"
    if chip=="Lightning": return ""
    var other := "sub" if hand=="main" else "main"
    var limb := "left_arm" if Hands.index_for(other,actor.get("main_on_left",false))==0 else "right_arm"
    var lost: bool = actor.get("lost_limbs",{}).has(limb)
    if not lost and (offhand_stowed or not occupies_grip(actor,other,actor.get(other,""),actor.get(other+"_slot_index",-1))):
        return ""
    if chip=="Ibis":
        return "Ibis needs both arms" if lost else "Free the other hand for Ibis"
    return "One-handed Egret needs Skill 9" if chip=="Egret" and Parameters.level(actor,"skill")<9 else ""


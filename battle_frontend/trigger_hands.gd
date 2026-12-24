# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const INACTIVE_KEYS := [[KEY_T,KEY_G,KEY_B],[KEY_Y,KEY_H,KEY_N]]

# Reserve shortcuts skip only the equipped slot. Empty slots keep their keys.
static func inactive_slot(active: int, shortcut: int) -> int:
	return shortcut+int(shortcut>=active)

# Rig and screen columns are physical left (0) and right (1). Saved slots and
# combat events use "main" and "sub", regardless of which arm carries them.
static func index_for(role: String, main_on_left: bool) -> int:
	var main_index := 0 if main_on_left else 1
	return main_index if role=="main" else 1-main_index

static func resting_support(_id: int) -> float:
	return -1.0

static func role_at(index: int, main_on_left: bool) -> String:
	return "main" if index==index_for("main",main_on_left) else "sub"

# A short raise and recovery follow actual formation on the combat clock.
static func cube_hold(actor: Dictionary, role: String) -> float:
	var window: Vector2 = actor.get(role+"_cube_pose",Vector2(INF,INF))
	var clock: float = actor.get("pose_clock",0.0)
	if clock<window.x or clock>=window.y+0.16: return 0.0
	return smoothstep(0.0,0.16,minf(clock,window.y)-window.x)*(1.0-smoothstep(0.0,0.16,clock-window.y))

# Share the stance between overlapping cuts. At contact the loaded side
# carries the hips; both arms still follow their individual action clocks.
static func cut_load(age: float) -> float:
	var commitment := smoothstep(0.0,0.09,age)*(1.0-smoothstep(0.36,0.72,age))
	var near_contact := smoothstep(0.08,0.20,age)*(1.0-smoothstep(0.24,0.36,age))
	return commitment*(0.12+near_contact)

# A standing cut can step into reach. A running stride or airborne body
# already carries its own momentum, leaving only a small additional lean.
static func cut_transfer_weight(effort: float, flight: float) -> float:
	return (1.0-0.90*effort)*(1.0-0.78*flight)

static func cut_share(age: float, other_age: float) -> float:
	var own := cut_load(age)
	return own/maxf(0.0001,own+cut_load(other_age))

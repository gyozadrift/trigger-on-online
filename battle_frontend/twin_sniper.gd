# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

# A mark remembers a place in the field. Looking away keeps it in the readout,
# but a rifle can only discharge into the agent's forward arc.
const FORWARD_DOT := 0.5

static func can_bear(camera: Camera3D, muzzle: Vector3, point: Vector3) -> bool:
	return muzzle.direction_to(point).dot(-camera.global_basis.z)>=FORWARD_DOT

static func aim_axis(actor: Dictionary, hand: String) -> Vector3:
	var marks: Dictionary = actor.get("twin_scope_axes",{})
	if marks.has(hand): return marks[hand]
	var release: Dictionary = actor.get(hand+"_twin_release",{})
	if release.is_empty() or release.time!=actor.get(hand+"_rifle_at",-INF) or release.rifle!=actor.get(hand,""):
		return Vector3.ZERO
	var age: float = actor.get("pose_clock",0.0)-float(release.time)
	return release.axis if age>=-0.04 and age<0.23 else Vector3.ZERO

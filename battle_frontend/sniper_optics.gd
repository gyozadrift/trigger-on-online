# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const LEVELS := {"Egret":[4,6,10,16],"Ibis":[4,6,8],"Lightning":[3]}
const FACTORY := {"Egret":6,"Ibis":4,"Lightning":3}
const FIELD_FOV := 66.0
const SHOULDER_PIVOT_HEIGHT := 1.49

static func scoped_fov(zoom: int) -> float:
	return rad_to_deg(2.0*atan(tan(deg_to_rad(FIELD_FOV)*0.5)/zoom))

static func scoped_eye(feet: Vector3, forward: Vector2, shoulder_side: float) -> Vector3:
	var right := Vector3(-forward.y,0,forward.x)
	return feet+Vector3.UP*SHOULDER_PIVOT_HEIGHT+right*0.12*shoulder_side+Vector3(forward.x,-0.08,forward.y)*0.16

# Physical left and right keep their settings when the player changes dominant hand.
static func read(raw: Variant) -> Array[Dictionary]:
	var hands: Array[Dictionary] = [FACTORY.duplicate(),FACTORY.duplicate()]
	if not raw is Array: return hands
	for arm in mini(2,raw.size()):
		if not raw[arm] is Dictionary: continue
		for rifle: String in LEVELS:
			var power: Variant = raw[arm].get(rifle)
			if not (power is int or power is float): continue
			for step: int in LEVELS[rifle]:
				if power==step:
					hands[arm][rifle] = step
					break
	return hands

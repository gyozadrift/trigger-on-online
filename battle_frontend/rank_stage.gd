# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

static func cable_curve(a: Vector3,b: Vector3,sag: float) -> PackedVector3Array:
	var points := PackedVector3Array([a])
	for i in range(1,4):
		var t := float(i)*0.25
		var point := a.lerp(b,t)
		point.y = maxf(0.055,point.y-4.0*sag*t*(1.0-t))
		points.append(point)
	points.append(b)
	return points


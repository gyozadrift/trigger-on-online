# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

# Frozen's Viper course preview on the ordinary route. viper_guide.gd (frozen, from
# the field pack) draws whatever combat.gd::viper_guide returns. This stands in for
# that one method: the course from frozen's own three functions (viper_course.gd,
# sliced from combat.gd), cut at the first scenery this seat's copy of the field
# puts in its way. It is a picture only: the worker lays the round's real course.

var course
var geometry
var muzzle := Vector3.ZERO
var reach := 29.0

func viper_guide(actor: Dictionary, aim: Vector3, mirror: bool, route: Array, vertical_route: Variant = null, _hand := "") -> Dictionary:
	var planned: Array[Vector3] = course.viper_flight(actor,aim,mirror,route,false,vertical_route,reach,muzzle)
	var points := PackedVector3Array([muzzle])
	var clipped := false
	for next: Vector3 in planned:
		var from := points[-1]
		var free: float = geometry.clear_length(from,next)
		if free<from.distance_to(next)-0.0005:
			points.append(from.move_toward(next,free))
			clipped = true
			break
		points.append(next)
	return {"origin":muzzle,"points":points,"blocked":clipped}

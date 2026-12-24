# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const TrionBody = preload("res://battle_frontend/trion_body.gd")
const Parameters = preload("res://battle_frontend/agent_parameters.gd")
const VIPER_RANGE := 29.0
const MUZZLE_HEIGHT := 1.16
const VIPER_PRESET := [Vector2(0.28, 0.25), Vector2(1.00, 0.25), Vector2.RIGHT]
static func muzzle_position(actor: Dictionary) -> Vector3:
	return Vector3(actor.pos.x, float(actor.get("elevation",0.0)) + MUZZLE_HEIGHT-TrionBody.posture_drop(actor)-TrionBody.crouch_drop(actor), actor.pos.y)

func viper_path(origin: Vector2, forward: Vector2, aim_distance: float, mirror: bool, route: Array, extend_flight: bool, reach := VIPER_RANGE) -> Array:
	var pattern := route
	if pattern.is_empty():
		pattern = VIPER_PRESET
	var side := Vector2(-forward.y, forward.x)
	if mirror:
		side = -side
	var scale := clampf(aim_distance, 1.0, 23.0)
	var last := origin
	var last_dir := forward
	var remaining := reach
	var points: Array = []
	for index in mini(10, pattern.size()):
		var point: Vector2 = pattern[index]
		var waypoint := origin + (forward * point.x + side * point.y) * scale
		var length := last.distance_to(waypoint)
		if length < 0.01:
			continue
		last_dir = last.direction_to(waypoint)
		last += last_dir * minf(length, remaining)
		points.append(last)
		remaining -= length
		if remaining <= 0.01:
			return points
	if extend_flight:
		points.append(last + last_dir * remaining)
	return points

func _flight_points(muzzle: Vector3, path: Array, forward: Vector2, slope: float, budget: float) -> Array[Vector3]:
	var p := Vector2(muzzle.x,muzzle.z)
	var points: Array[Vector3] = []
	var last := muzzle
	var range_left := budget
	for point: Vector2 in path:
		var target := Vector3(point.x, muzzle.y + (point - p).dot(forward) * slope, point.y)
		var end := last.move_toward(target, range_left)
		points.append(end)
		range_left -= last.distance_to(end)
		last = end
		if range_left < 0.001:
			break
	return points

func viper_flight(actor: Dictionary, aim: Vector3, mirror: bool, route: Array, extend: bool, vertical_route: Variant = null, reach := VIPER_RANGE, emitter := Vector3.INF) -> Array[Vector3]:
	var muzzle := muzzle_position(actor) if emitter==Vector3.INF else emitter
	var origin := Vector2(muzzle.x,muzzle.z)
	var offset := Vector2(aim.x,aim.z)-origin
	var forward := offset.normalized()
	if forward.is_zero_approx():
		forward = Vector2(actor.facing).normalized()
		if forward.is_zero_approx(): forward = Vector2.RIGHT
	var authored := Parameters.flight_path(route,Parameters.level(actor,"skill"))
	var slope := (aim.y-muzzle.y)/maxf(0.01,offset.length())
	var heights: Array = actor.get("viper_vertical",[]) if vertical_route==null else vertical_route
	if heights.is_empty():
		return _flight_points(muzzle,viper_path(origin,forward,offset.length(),mirror,authored,extend,reach),forward,slope,reach)
	# Both editors share flight depth. Split the overhead course wherever the
	# side view changes slope, including on a returning horizontal segment.
	var knots: Array[Vector2] = [Vector2.ZERO]
	for pt: Vector2 in Parameters.flight_path(heights,Parameters.level(actor,"skill")):
		if pt.x>0 and pt.x<1:
			var index:=knots.size()
			while index>0 and knots[index-1].x>pt.x: index-=1
			knots.insert(index,pt)
	knots.append(Vector2.RIGHT)
	var scale := clampf(offset.length(),1.0,23.0)
	var path := viper_path(origin,forward,offset.length(),mirror,authored,false,reach)
	var last := muzzle
	var points: Array[Vector3] = []
	var left := reach
	for flat: Vector2 in path:
		var start := Vector2(last.x,last.z)
		var from_depth := (start-origin).dot(forward)/scale
		var to_depth := (flat-origin).dot(forward)/scale
		var stations: Array[Vector2] = []
		var forward_order := to_depth>=from_depth
		for j in knots.size():
			var knot:=knots[j if forward_order else knots.size()-1-j]
			if (forward_order and knot.x>from_depth+0.00001 and knot.x<=to_depth+0.00001) or (not forward_order and knot.x<from_depth-0.00001 and knot.x>=to_depth-0.00001):
				stations.append(knot)
		if stations.is_empty() or absf(stations[-1].x-to_depth)>0.00001:
			var height:=(muzzle.y-last.y)/scale+slope*from_depth
			if absf(to_depth-from_depth)>0.00001:
				for i in range(1,knots.size()):
					if to_depth<=knots[i].x and knots[i].x>knots[i-1].x:
						height=lerpf(knots[i-1].y,knots[i].y,clampf(inverse_lerp(knots[i-1].x,knots[i].x,to_depth),0,1))
						break
			stations.append(Vector2(to_depth,height))
		for station in stations:
			var t:=1.0 if absf(to_depth-from_depth)<=0.00001 else clampf(inverse_lerp(from_depth,to_depth,station.x),0,1)
			var p := start.lerp(flat,t)
			var waypoint := Vector3(p.x,muzzle.y+(slope*station.x-station.y)*scale,p.y)
			var next := last.move_toward(waypoint,left)
			var traveled := last.distance_to(next)
			if traveled>0.00001:
				points.append(next)
				left -= traveled
				last = next
			if left<=0.0001:
				return points
	if extend and left>0 and not points.is_empty():
		var before := points[-2] if points.size()>1 else muzzle
		points.append(last+before.direction_to(last)*left)
	return points

# Both the live projectile and aim ribbon consume the same 3D corners.

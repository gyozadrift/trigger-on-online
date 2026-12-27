# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted
# Which struck cover shows what it has left: poles, trees, cars and Escudo, the things that keep damage. The
# worker tells a mark on the field also long after the hit, once its place comes into sight, so a bar needs the hit
# too: an impact this seat was told of, at that thing.
const Arms := preload("res://shell/city_arms.gd")
const KEPT := ["pole","tree","vehicle","car","delivery","tanker","forklift"]
const PANEL := 95.0        # escudo.rs: every panel starts with this.
const PANEL_SIZE := Vector3(2.4,2.0,0.54)
const FRESH := 30          # Ticks a view repeats an event.
const WAIT := 0.3          # Seconds a mark waits for its hit: they can come in different packets.
const AWAY := 12           # Ticks after which a panel counts as seen anew.
var told: Array[Dictionary] = []   # {key, pose, box, left, since}
var panels: Array[Dictionary] = []  # {key, born, foot, left, tick}
var met := {}              # Key -> [the tick of the last hit its bar was told by, when that was].
var made := 0

# A change to one thing of the field (city_rupture.gd), by its authored body.
func changed(body: AABB, op: String, unit: Dictionary) -> void:
	if unit.kind not in KEPT: return
	var key := str(body)
	told = told.filter(func(one: Dictionary) -> bool: return one.key!=key)
	told.append({"key":key,"pose":Transform3D.IDENTITY,"box":unit.body,"since":-1.0,
		"left":1.0-unit.wear/unit.integrity if op=="wear" else -1.0})

func clear() -> void:
	told.clear()
	panels.clear()
	met.clear()

# `spot`: where on the screen a place shows, or INF out of sight. `eye`: the camera.
func read(latest: Variant, now: float, eye: Vector3, spot: Callable, bars: Control) -> void:
	if latest==null or not latest.get("fx") is Array: return
	_panels(latest,bars)
	for one in told.duplicate():
		if one.since<0.0: one.since = now
		if one.left<0.0: bars.gone(one.key)  # Down, or thrown somewhere else.
		else:
			# A hit tells of one change. A panel's row is as old as the events beside it, but the marks of one
			# volley on the field can come one after the other.
			var last: Array = met.get(one.key,[-1,-INF])
			var at: Variant = _struck(latest,one,last[0] if one.has("panel") or now-last[1]>WAIT else -1)
			if at==null and now-one.since<WAIT: continue
			if at!=null:
				met[one.key] = [at[1],now]
				at = at[0]
				var inside: Transform3D = one.pose.affine_inverse()
				at = one.pose*_within(one.box,inside*at)
				# A blast can meet its far side: then the side toward the eye shows it.
				if not spot.call(at).is_finite():
					var near := inside*eye
					near.y = (inside*at).y
					at = one.pose*_within(one.box,near)
				if spot.call(at).is_finite(): bars.struck(one.key,at,one.left,now)
		told.erase(one)
	bars.follow(now,spot)

static func _within(box: AABB, at: Vector3) -> Vector3:
	return at.clamp(box.position,box.end)

# Where this seat saw the thing struck after this tick, and when, or null.
static func _struck(latest: Dictionary, one: Dictionary, after: int) -> Variant:
	var found: Variant = null
	var last := maxi(int(latest.tick)-FRESH-1,after)
	for item: Array in latest.fx:
		if item[0]!="event" or item[1] not in ["impact","meteor_blast"] or int(item[6])<=last: continue
		var at := Arms.point(item[5])
		var inside: Vector3 = one.pose.affine_inverse()*at
		var reach := 0.5 if item[1]=="impact" else float(item[10])/1000.0+0.1
		if inside.distance_to(_within(one.box,inside))>reach: continue
		last = int(item[6])
		found = [at,last]
	return found

func _panels(latest: Dictionary, bars: Control) -> void:
	var tick := int(latest.tick)
	for item: Array in latest.fx:
		if item[0]!="escudo": continue
		var pose := Arms._escudo_pose(item)
		var tall := Arms._escudo_height(item)
		var foot := pose.origin-pose.basis.y*tall*0.5
		var left := float(item[7])/1000.0/PANEL
		var known: Variant = null
		# Not by its maker: a roster's view names one only while that fighter is in sight.
		for one in panels:
			if one.born==int(item[6]) and one.foot.distance_to(foot)<0.4: known = one
		if known==null:
			made += 1
			known = {"key":"panel %d" % made,"born":int(item[6]),"left":left,"tick":tick}
			panels.append(known)
		elif left<known.left-0.0005 and tick-known.tick<=AWAY:
			told = told.filter(func(one: Dictionary) -> bool: return one.key!=known.key)
			var size := Vector3(PANEL_SIZE.x,tall,PANEL_SIZE.z)
			told.append({"key":known.key,"pose":pose,"box":AABB(-size*0.5,size),"left":left,"since":-1.0,"panel":true})
		known.foot = foot
		known.left = left
		known.tick = tick
	for one in panels.duplicate():
		# A view's effects can come in parts, so one view without it means nothing yet.
		if tick-one.tick>3 or tick<one.tick: bars.gone(one.key)
		if tick-one.tick>AWAY or tick<one.tick:
			panels.erase(one)
			met.erase(one.key)

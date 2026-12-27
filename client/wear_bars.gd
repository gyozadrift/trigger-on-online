# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Control
# What struck cover has left: a thin bar at the struck place. Which cover, and whether it is in sight, is
# shell/cover_marks.gd's to say.
const LASTS := 2.5
const MOST := 4
const FADES := 0.3
const JOLT := 0.22
const LONG := 52.0
const HIGH := 4.0
var bars: Array[Dictionary] = []  # {key, at, left, hit}, the last one struck last.
var screens := {}  # Key -> where it shows.
var clock := 0.0

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)

func struck(key: String, at: Vector3, left: float, now: float) -> void:
	gone(key)
	bars.append({"key":key,"at":at,"left":clampf(left,0.0,1.0),"hit":now})
	if bars.size()>MOST: bars.pop_front()

func gone(key: String) -> void:
	bars = bars.filter(func(one: Dictionary) -> bool: return one.key!=key)

func clear() -> void:
	bars.clear()
	queue_redraw()

# `spot`: where on the screen a place shows, or INF. A bar out of sight is over: it does not come back by itself.
func follow(now: float, spot: Callable) -> void:
	if bars.is_empty() and screens.is_empty(): return
	clock = now
	screens.clear()
	var into := get_global_transform_with_canvas().affine_inverse()
	for one in bars.duplicate():
		var at: Vector2 = spot.call(one.at) if now-one.hit<LASTS else Vector2.INF
		if at.is_finite(): at = into*at
		if at.is_finite() and Rect2(Vector2.ZERO,size).has_point(at): screens[one.key] = at
		else: bars.erase(one)
	queue_redraw()

# One box for each bar, the newest at its own place and the others moved up clear of it.
func boxes() -> Array[Rect2]:
	var unit := maxf(1.0,size.y/720.0)
	var out: Array[Rect2] = []
	for i in range(bars.size()-1,-1,-1):
		var box := Rect2(screens[bars[i].key]-Vector2(LONG,HIGH)*unit*0.5,Vector2(LONG,HIGH)*unit)
		while out.any(func(other: Rect2) -> bool: return other.grow(3.0*unit).intersects(box)): box.position.y -= unit
		out.push_front(box)
	return out

static func jolt(age: float) -> float:
	return sin(age*70.0)*5.0*maxf(0.0,1.0-age/JOLT)

func _draw() -> void:
	if screens.is_empty(): return
	var unit := maxf(1.0,size.y/720.0)
	var places := boxes()
	for i in bars.size():
		var age: float = clock-bars[i].hit
		var ink := clampf((LASTS-age)/FADES,0.0,1.0)
		var box := places[i]
		box.position.x += jolt(age)*unit
		draw_rect(box.grow(1.0*unit),Color(0.05,0.08,0.11,0.72*ink))
		draw_rect(Rect2(box.position,Vector2(box.size.x*bars[i].left,box.size.y)),Color(0.93,0.96,0.97,0.95*ink))

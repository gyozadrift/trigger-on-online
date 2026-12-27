# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Control
# Where hits came from: a thin arc for each side, far enough out to leave the aim free. It keeps pointing at
# the place while the player turns and walks. It knows no more than the hit itself told: an attacker this seat sees
# at that moment, or only the side.
const RADIUS := 70.0
const HALF := 0.30
const CLEAR := 0.25
const GONE := 0.70
const MOST := 3
const SAME_SIDE := PI/4.0
var arcs: Array[Dictionary] = []  # {at, age}, the newest last.
var stood := Vector2.ZERO
var front := Vector2.UP

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	set_process(false)

# `relative`: in metres to the right of the fighter and behind it.
func struck(relative: Vector2) -> void:
	var one := {"at":stood+Vector2(-front.y,front.x)*relative.x-front*relative.y,"age":0.0}
	arcs = arcs.filter(func(old: Dictionary) -> bool: return absf(angle_difference(bearing(old),bearing(one)))>SAME_SIDE)
	arcs.append(one)
	if arcs.size()>MOST: arcs.pop_front()
	set_process(true)
	queue_redraw()

func stand(at: Vector2, facing: Vector2) -> void:
	stood = at
	front = facing

# On the screen, clockwise from the right: ahead is up.
func bearing(one: Dictionary) -> float:
	var toward: Vector2 = one.at-stood
	return Vector2(toward.dot(Vector2(-front.y,front.x)),-toward.dot(front)).angle()

static func ink(age: float) -> float:
	return 1.0-smoothstep(CLEAR,GONE,age)

func clear() -> void:
	arcs.clear()
	queue_redraw()

func _process(dt: float) -> void:
	for one in arcs: one.age += dt
	arcs = arcs.filter(func(one: Dictionary) -> bool: return one.age<GONE)
	if arcs.is_empty(): set_process(false)
	queue_redraw()

func _draw() -> void:
	var hud := get_parent()
	var unit := maxf(1.0,size.y/hud.BASE.y)
	for one in arcs:
		var at := bearing(one)
		draw_arc(hud.crosshair_at(),RADIUS*unit,at-HALF,at+HALF,16,Color(0.12,0.09,0.10,0.8*ink(one.age)),4.2*unit,true)
		draw_arc(hud.crosshair_at(),RADIUS*unit,at-HALF,at+HALF,16,Color(1.0,0.52,0.36,ink(one.age)),2.2*unit,true)

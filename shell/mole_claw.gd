# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Node3D
# The Mole Claw: a Scorpion that runs under the floor from its user's foot, as the worker states it:
# ["claw", id, maker, hand, phase, tip, cracks, blade tick, lean x, lean z(, blade height)].
# Everything is drawn from those rows and the view's tick, so a late row, a gap or a sought replay shows the same
# picture as an unbroken run. The floor breaks where it goes in and where it comes out; nobody is told of the way
# between. Its nodes are made once, with the other effects, and wait hidden.

const Forms := preload("res://shell/scorpion_forms.gd")
const TICK := 1.0/60.0
const RUNNING := 0
const FIXED := 1
const OUT := 2
const DELAY := 22.0          # From the press to the blade.
const RING := 11.0           # The exit is fixed 0.18 s before the blade.
const LATE := 24.0           # A ring whose blade is not told of fades by then.
const FADE := 72.0           # A crack is gone after 1.2 s.
const HEIGHT := 1.1
const RISE := 0.12
const FALL := 0.32
const GONE := 0.57
const LOOSE := 0.15          # A dash or a jump gives the claw up from here on.
const RECOVERY := 0.9
const CANCELLED := 0.25
const CLAWS := 32
const CRACKS := 12*CLAWS     # A star of three at either end, and what is left of the claws before.
const ANSWER := 0.6          # A key the worker has not answered by then started nothing.
const SNOW := 0.095          # Snow is drawn this far above the ground it lies on (frozen snow_trail.gd).
const NONE := {}

var support := Callable()    # What a point stands on (city_walk_controls.gd::support).
var snowed := Callable()     # Whether a point lies under snow.
var claws := {}              # Claw -> {"first", "at": when it was first and last told, "in" and "out": its stars are laid, "exit": its ring's place}.
var marks: Array[Dictionary] = []  # The cracks not yet faded: {pose, born}.
var cracks: MultiMesh
var rings: MultiMesh
var spikes: MultiMesh
var hoops: Array[Transform3D] = []  # Where this frame's rings and blades are. Its test reads them: with no
var blades: Array[Transform3D] = [] # window a MultiMesh gives nothing back.
# This seat's own claws, for its movement: hand -> {"since", "seen"}, on the clock its inputs are stamped with.
var own := {}
var asked := [[],[]]          # When each hand's key was sent, on that clock: no row says when its claw began.
var kept := 0                # The dash or jump that waits for the youngest claw: its button's bit,
var kept_way := Vector2.ZERO # and the way of a dash as it was pressed.

static func _place(value: Variant) -> bool:
	return value is Array and value.size()==3 and value.all(func(n: Variant) -> bool: return n is int or n is float)

# A row this game can read. The tip is null where this seat may not see it.
static func readable(item: Array) -> bool:
	if item.size()<10 or not item[6] is Array or not (item[5]==null or _place(item[5])): return false
	for i in [2,3,4,7,8,9]:
		if not (item[i] is int or item[i] is float): return false
	if item.size()>10 and not (item[10] is int or item[10] is float): return false
	return int(item[4]) in range(4) and item[6].all(_place)

static func at_place(p: Array) -> Vector3:
	return Vector3(p[0],p[2],p[1])/1000.0

# Whether a claw still holds its user in place.
static func holds(item: Array, tick: int) -> bool:
	return int(item[4])<OUT if int(item[7])==0 else int(item[7])>tick

# Whether another's user is still down for it. One that names neither a place nor a tick, because it runs or its
# exit is out of sight, has its blade out by the time that takes.
func kneels(row: Array, tick: int) -> bool:
	return holds(row,tick) and (row[5]!=null or int(row[7])>0 or tick-int(claws.get(row[1],{}).get("first",tick))<DELAY)

func rewind() -> void:
	claws.clear()
	marks.clear()
	own.clear()
	asked = [[],[]]
	kept = 0
	kept_way = Vector2.ZERO
	hide()

# `rows`: the readable claws of the view at `told`; `at`: the tick shown now, with its fraction.
func draw(rows: Array, told: int, at: float) -> void:
	if rows.is_empty() and marks.is_empty():
		if visible: hide()
		if not claws.is_empty(): claws.clear()
		return
	if not cracks: _make()
	show()
	hoops.clear()
	blades.clear()
	for row: Array in rows: _follow(row,told)
	for id: Variant in claws.keys():
		if int(claws[id].at)<told-60: claws.erase(id)
	var n := 0
	for i in range(marks.size()-1,-1,-1):
		if at-float(marks[i].born)>=FADE: marks.remove_at(i)
	for i in range(maxi(0,marks.size()-CRACKS),marks.size()):
		var mark := marks[i]
		var age := at-float(mark.born)
		if age<0.0: continue
		var spread := lerpf(0.35,1.0,clampf(age/5.0,0.0,1.0))
		cracks.set_instance_transform(n,mark.pose.scaled_local(Vector3(spread,1,spread)))
		cracks.set_instance_color(n,Color(1,1,1,1.0-smoothstep(FADE*0.55,FADE,age)))
		n += 1
	cracks.visible_instance_count = n
	for row: Array in rows:
		if row[5]==null: continue
		var left := float(row[7])-at
		if int(row[4])==FIXED and int(row[7])>0 and left>-LATE and hoops.size()<CLAWS:
			var wide := lerpf(0.15,0.72,clampf(left/RING,0.0,1.0))
			rings.set_instance_color(hoops.size(),Color(1,1,1,1.0-smoothstep(LATE*0.5,LATE,-left)))
			hoops.append(_exit(row).scaled_local(Vector3(wide,1,wide)))
		elif int(row[4])==OUT and blades.size()<CLAWS:
			var from := at_place(row[5])
			var tall := float(row[10])/1000.0 if row.size()>10 else HEIGHT
			var to := from+axis(row)*tall
			var pose: Variant = Forms.pose_of(from,to,risen(-left*TICK))
			if pose!=null: blades.append(pose)
	for i in hoops.size(): rings.set_instance_transform(i,hoops[i])
	for i in blades.size(): spikes.set_instance_transform(i,blades[i])
	rings.visible_instance_count = hoops.size()
	spikes.visible_instance_count = blades.size()

# The way the blade leans, as a unit vector: the row's two numbers are its level part, in thousandths.
static func axis(row: Array) -> Vector3:
	var level := Vector2(float(row[8]),float(row[9]))/1000.0
	level = level.limit_length(0.9)
	return Vector3(level.x,sqrt(1.0-level.length_squared()),level.y)

# How much of the blade is out, by the seconds since its tick.
static func risen(age: float) -> float:
	return smoothstep(0.0,RISE,age)*(1.0-smoothstep(FALL,GONE,age))

# The two places where a claw breaks the floor. The first one's time follows from the blade's once that is told.
func _follow(row: Array, told: int) -> void:
	if not claws.has(row[1]): claws[row[1]] = {"first":told,"at":told,"in":false,"out":false}
	var claw: Dictionary = claws[row[1]]
	claw.at = told
	if not claw.in and not row[6].is_empty():
		claw.in = true
		_star(row[6][0],float(row[7])-DELAY if int(row[7])>0 else float(told))
	if not claw.out and int(row[4])==OUT and row[5]!=null:
		claw.out = true
		_star(row[5],float(row[7]))

func _star(place: Array, born: float) -> void:
	var p := at_place(place)
	var key := Vector3i(place[0],place[1],place[2])
	var size := 0.8+float(hash(key)%7)*0.03
	for arm in 3:
		var pose := _lay(p,float(hash(key)%628)/100.0+arm*PI/3.0)
		var long := size*_room(pose,p.y,size)
		marks.append({"pose":pose.scaled_local(Vector3(long if hash(key)%2==0 else -long,1,long)),"born":born})

func _exit(row: Array) -> Transform3D:
	var claw: Dictionary = claws[row[1]]
	var p := at_place(row[5])
	if not claw.has("exit") or claw.spot!=p:
		claw.exit = _lay(p,float(hash(row[5])%628)/100.0)
		claw.spot = p
	return claw.exit

# Flat on what the point stands on: tilted on a slope, level on a stair's tread.
func _lay(p: Vector3, yaw: float) -> Transform3D:
	var turn := Basis(Vector3.UP,yaw)
	var up := Vector3.UP
	if support.is_valid():
		var rise := []
		for way: Vector3 in [-turn.z,turn.x]:
			var far := _height(p+way*0.16)-p.y
			var near := _height(p+way*0.08)-p.y
			var back := _height(p-way*0.16)-p.y
			rise.append(far/0.16 if absf(far)<0.16 and absf(far+back)<0.02 and absf(far-near*2.0)<0.02 else 0.0)
		up = (Vector3.UP+turn.z*rise[0]-turn.x*rise[1]).normalized()
	var ahead := (-turn.z).slide(up).normalized()
	return Transform3D(Basis(ahead.cross(up),up,-ahead),p+up*(SNOW if snowed.is_valid() and snowed.call(p) else 0.018))

# How much of a crack's length lies on the floor: it is shorter where it would stand out over a step or a kerb.
func _room(pose: Transform3D, floor_y: float, size: float) -> float:
	if not support.is_valid(): return 1.0
	for room: float in [1.0,0.7]:
		if [-1,1].all(func(end: int) -> bool:
			var tip := pose*Vector3(0,0,0.34*size*room*end)
			return absf(_height(tip)-tip.y+pose.origin.y-floor_y)<0.05): return room
	return 0.4

func _height(p: Vector3) -> float:
	return support.call(p,0.2)

func _make() -> void:
	cracks = _layer(_crack(),CRACKS,true)
	rings = _layer(_ring(),CLAWS,true)
	spikes = _layer(load("res://battle_frontend/scorpion.gd").mesh,CLAWS,false)

func _layer(mesh: Mesh, most: int, tinted: bool) -> MultiMesh:
	var many := MultiMesh.new()
	many.transform_format = MultiMesh.TRANSFORM_3D
	many.use_colors = tinted
	many.mesh = mesh
	many.instance_count = most
	many.visible_instance_count = 0
	# Never culled by a box that would be worked out anew at every change.
	many.custom_aabb = AABB(Vector3.ONE*-1000.0,Vector3.ONE*2000.0)
	var node := MultiMeshInstance3D.new()
	node.multimesh = many
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	return many

static func _ink() -> StandardMaterial3D:
	var ink := StandardMaterial3D.new()
	ink.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ink.vertex_color_use_as_albedo = true
	ink.vertex_color_is_srgb = true
	ink.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ink.cull_mode = BaseMaterial3D.CULL_DISABLED
	return ink

# One crack, along -Z: a jagged line with four side cracks, dark, with a pale chipped lip that shows on asphalt.
static func _crack() -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_material(_ink())
	var lines := [
		[Vector2(-0.02,0.34),Vector2(0.03,0.17),Vector2(-0.035,0.03),Vector2(0.025,-0.12),Vector2(-0.01,-0.34)],
		[Vector2(0.03,0.17),Vector2(0.11,0.10),Vector2(0.19,0.11)],[Vector2(-0.035,0.03),Vector2(-0.13,-0.02),Vector2(-0.17,-0.10)],
		[Vector2(0.025,-0.12),Vector2(0.10,-0.19),Vector2(0.12,-0.27)],[Vector2(0.03,0.17),Vector2(-0.08,0.22),Vector2(-0.12,0.29)]]
	for layer in 2:
		var tint := Color(0.80,0.77,0.70,0.45) if layer==0 else Color(0.035,0.03,0.03,0.95)
		var widen := 1.9 if layer==0 else 1.0
		for line: Array in lines:
			for i in line.size()-1:
				var a: Vector2 = line[i]
				var b: Vector2 = line[i+1]
				var across := (b-a).orthogonal().normalized()
				# Thickest in the middle of the main line, thin at every end.
				var from := 0.021*widen*(1.0-pow(absf(i/float(line.size()-1)*2.0-1.0),2.0) if line.size()>3 else 0.6*(1.0-i*0.5))
				var to := 0.021*widen*(1.0-pow(absf((i+1)/float(line.size()-1)*2.0-1.0),2.0) if line.size()>3 else 0.6*(0.5-i*0.5))
				var shift := Vector2(0.006,0.004)*(1-layer)
				var corners := [a-across*from+shift,a+across*from+shift,b+across*to+shift,b-across*to+shift]
				for k: int in [0,1,2,0,2,3]:
					surface.set_color(tint)
					surface.add_vertex(Vector3(corners[k].x,0.002*layer,corners[k].y))
	return surface.commit()

# The exit's ring, one unit in radius: five bright arcs of different lengths with gaps between them.
static func _ring() -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_material(_ink())
	for arc in 5:
		var from := arc*TAU/5.0
		var length: float = TAU/5.0*[0.80,0.62,0.86,0.70,0.76][arc]
		for step in 6:
			var ring := []
			for end in 2:
				var turn: float = (step+end)/6.0
				var thick := 0.075*sqrt(maxf(0.0,1.0-pow(absf(turn*2.0-1.0),4.0)))
				var way := Vector3(cos(from+length*turn),0,sin(from+length*turn))
				ring.append([way*(1.0-thick),way*(1.0+thick)])
			for corner: Array in [[0,0],[0,1],[1,1],[0,0],[1,1],[1,0]]:
				surface.set_color(Color("fffbc4"))
				surface.add_vertex(ring[corner[0]][corner[1]])
	return surface.commit()

# One of each, at a place in front of the eye: this renderer builds a program at its first draw.
func warm(at: Vector3) -> void:
	if not cracks: _make()
	show()
	for layer: MultiMesh in [cracks,rings,spikes]:
		layer.set_instance_transform(0,Transform3D(Basis(Vector3.RIGHT,PI*0.5),at))
		if layer.use_colors: layer.set_instance_color(0,Color.WHITE)
		layer.visible_instance_count = 1

# This seat's key for a claw went out. `stands`: as far as this game can tell it starts one, which then holds
# this seat until the worker's views answer.
func pressed(h: int, at: float, stands := true) -> void:
	asked[h] = asked[h].filter(func(before: float) -> bool: return at-before<2.0)+[at]
	if stands and not own.has(h): own[h] = {"since":at,"seen":-1}

# When a claw first told by a view of `at` began: at the last key before that, if one is near enough.
func _began(h: int, at: float) -> float:
	var began := at-TICK
	for key: float in asked[h]:
		if key<=at+0.05 and at-key<0.9: began = key
	return began

# A key that no view answers, as when the views stop, holds nobody for long.
func overdue(now: float) -> void:
	for h: int in own.keys():
		if int(own[h].seen)<0 and now-float(own[h].since)>ANSWER: own.erase(h)
	if own.is_empty():
		kept = 0
		kept_way = Vector2.ZERO

# The worker's word on this seat's claws: `at`, the input clock of the view's tick (negative: unknown).
func heed(rows: Array, seat: int, tick: int, at: float, now: float) -> void:
	for row: Array in rows:
		var h := int(row[3])
		if int(row[2])!=seat or h not in [0,1] or not holds(row,tick): continue
		# One that was expected to start runs from that press: a hand that has sent one refuses the next.
		if not own.has(h): own[h] = {"since":_began(h,at if at>=0.0 else now)}
		own[h].seen = tick
	for h: int in own.keys():
		var mine: Dictionary = own[h]
		# A view can come in parts: a claw is over when a second one doesn't hold it either. One only
		# pressed was refused when a view of a later moment shows none.
		if int(mine.seen)>=0:
			if tick-int(mine.seen)>3 or rows.any(func(row: Array) -> bool: return int(row[2])==seat and int(row[3])==h and not holds(row,tick)): own.erase(h)
		elif at>=0.0 and at>float(mine.since)+0.1: own.erase(h)
	overdue(now)

# From when, from when a dash or jump gives it up, and until when this seat is held, on the input clock,
# where `origin` is the clock of the view at `tick`. Empty while no claw of its own runs.
func hold(rows: Array, seat: int, tick: int, origin: float) -> Dictionary:
	if own.is_empty(): return NONE
	var from := INF
	var loose := -INF
	var until := -INF
	for h: int in own:
		var mine: Dictionary = own[h]
		from = minf(from,-INF if int(mine.seen)>=0 else float(mine.since))
		loose = maxf(loose,float(mine.since)+LOOSE)
		# The blade's own tick is told late. Until then it is known from the press.
		var ends: float = mine.since+DELAY*TICK
		for row: Array in rows:
			if int(row[2])==seat and int(row[3])==h and int(row[7])>0: ends = origin+(int(row[7])-tick)*TICK
		until = maxf(until,ends)
	return {"from":from,"loose":loose,"until":until,"kept":kept,"way":kept_way}

# The inputs as the worker takes them while a claw holds this seat: no step, dash or jump. A dash or a jump pressed
# meanwhile waits until the youngest claw is 0.15 s old, gives the claws up there and is then done, a dash the way
# it was pressed (mole_claw.rs::claw_leap).
# `first` is the input in force at `origin`; the result opens with what is made of it, and a leap due by then is
# a change after that: only a newly pressed button is one.
static func held(first: Dictionary, pending: Array, origin: float, root: Dictionary) -> Array:
	var edges := [root.from,root.loose,root.until].filter(func(edge: float) -> bool: return edge>origin and is_finite(edge))
	edges.sort()
	var moments := [[origin,null]]
	for command: Dictionary in pending:
		while not edges.is_empty() and edges[0]<command.at: moments.append([edges.pop_front(),null])
		moments.append([maxf(origin,command.at),command])
	for edge: float in edges: moments.append([edge,null])
	var raw := first
	var waiting: int = root.kept
	var way: Vector2 = root.way
	var free := false
	var out := []
	for moment: Array in moments:
		var at: float = moment[0]
		var command: Variant = moment[1]
		var holding: bool = not free and at>=root.from and at<root.until
		if command!=null:
			if holding:
				waiting |= leaps(raw,command)
				if leaps(raw,command)&1: way = command.move
			raw = command
		if holding and waiting and at>=root.loose:
			free = true
			holding = false
			if out.is_empty(): out.append({"at":at,"move":Vector2.ZERO,"buttons":int(raw.buttons)&4})
			out.append({"at":at,"move":raw.move if way.is_zero_approx() else way,"buttons":int(raw.buttons)|waiting})
		out.append({"at":at,"move":Vector2.ZERO if holding else raw.move,"buttons":int(raw.buttons)&4 if holding else int(raw.buttons)})
	return out

# A dash or jump asked for before the claws give way: it waits, also once the worker has acknowledged its input.
func keep(before: Dictionary, after: Dictionary) -> void:
	kept |= leaps(before,after)
	if leaps(before,after)&1: kept_way = after.move

# The dash and jump that an input newly asks for, as button bits.
static func leaps(before: Dictionary, after: Dictionary) -> int:
	return int(after.buttons) & ~int(before.buttons) & 3

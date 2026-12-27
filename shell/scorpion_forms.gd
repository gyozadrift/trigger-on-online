# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted
# What one fighter's Scorpions add to frozen's drawing: a blade out of a foot, the branches of a
# Branch Blade, and the bands that cover a wound. Everything is made at its first use and hangs on the rig.

# The worker's own blades (rig.rs::branch), so that what is drawn is what cuts: how far each shape's tip gets from
# where it leaves, with the casting arm and without it, and when it grows and goes back.
const REACH := {0:1.51,10:1.91,11:1.80,12:1.70}
const ARMLESS := {0:1.36,10:1.36,11:1.25,12:1.13}
const LEAVES := 0.06
const OUT := 0.217
const HOLDS := 0.345
const ENDS := 0.45
const HAND := 0
const SHOULDER := 1
const LEFT_FOOT := 2
# Bits of a cut row's `branches`: the blade of the ordinary origin, the shoulder's and the knee's.
const ORDINARY := 1
const FROM_SHOULDER := 2
const FROM_KNEE := 4

const BANDS := 4
const CLOSING := 15.0  # Ticks from the first band to the last one shut.
# Where the bands lie on each part (head, torso, left arm, right arm, left leg, right leg): the rig's joint, its
# index, the middle on it, the half widths, and the way from one band to the next. A limb's lie on its stump too.
const PARTS := [
	["head",-1,Vector3(0,0.135,0),Vector2(0.122,0.135),0.027],
	["chest",-1,Vector3(0,1.16,0),Vector2(0.205,0.150),0.050],
	["arms",0,Vector3(0,-0.110,0),Vector2(0.064,0.068),0.030],["arms",1,Vector3(0,-0.110,0),Vector2(0.064,0.068),0.030],
	["legs",0,Vector3(0,-0.165,0),Vector2(0.092,0.102),0.036],["legs",1,Vector3(0,-0.165,0),Vector2(0.092,0.102),0.036]]
static var band: ArrayMesh

var model: Dictionary
var blades := {}  # Hand and place -> its blade.
var levels := [null,null] # The start of a hand's cut and how far away level its aim was then.
var out := [false,false] # Whether a hand's cut has been drawn here since it was last put away.
var dressings := {}  # Part -> its bands.

func _init(rig: Dictionary) -> void: model = rig

# Whether a cut row tells where its blade leaves. One from before 0.2.0 ends with its option.
static func told(cut: Array) -> bool:
	return cut.size()>=10 and int(cut[6])==3

static func branched(cut: Array) -> bool:
	return told(cut) and int(cut[7])>10

# Lay a Scorpion blade so that its base is at `from` and its drawn tip exactly at `to`.
static func lay(blade: MeshInstance3D, from: Vector3, to: Vector3, growth: float) -> void:
	var pose: Variant = pose_of(from,to,growth)
	blade.visible = pose!=null
	if pose!=null: blade.global_transform = pose

static func pose_of(from: Vector3, to: Vector3, growth: float) -> Variant:
	var length := from.distance_to(to)
	if length<0.01 or growth<=0.001: return null
	var Scorpion: GDScript = load("res://battle_frontend/scorpion.gd")
	var tip: Vector3 = Scorpion.cutting_edge[-1]
	var width := minf(1.0,1.0/sqrt(length/Scorpion.COMPACT_LENGTH))
	var side := tip.y*width
	var size := Vector3(width,width,sqrt(maxf(0.0001,length*length-side*side))/Scorpion.COMPACT_LENGTH)
	var axis := from.direction_to(to)
	var up := Vector3.UP if absf(axis.y)<0.99 else Vector3.BACK
	var turn := Basis.looking_at(axis,up)*Basis(Quaternion((tip*size).normalized(),Vector3.FORWARD))
	return Transform3D(turn.scaled_local(size*growth),from)

static func growth(age: float) -> float:
	return smoothstep(LEAVES,OUT,age)*(1.0-smoothstep(HOLDS,ENDS,age))

# Where a blade from `from` ends: toward the committed aim point, or along the sight once it starts past that point.
# A branch beside the ordinary blade reaches no farther from the fighter's `chest` than that blade does.
static func tip(from: Vector3, chest: Vector3, aim: Vector3, reach: float, beside: bool) -> Vector3:
	var line := chest.direction_to(aim)
	var way := from.direction_to(aim) if (aim-from).dot(line)>=0.3 else line
	if beside:
		var off := from-chest
		var along := off.dot(way)
		reach = minf(reach,sqrt(maxf(0.0,along*along-off.length_squared()+reach*reach))-along)
	return from+way*reach

# The blades of one hand's cut that frozen doesn't draw, `age` seconds after its start, and those it draws
# and the row doesn't have: the forks of the old shapes, and the hand's own when the blade left elsewhere.
# The worker's aim goes along with the fighter's `chest`, and a row's range is from its feet now to where that
# aim was at the press: so the range counts as it was first told.
func cut(h: int, row: Array, chest: Vector3, age: float) -> void:
	out[h] = true
	if levels[h]==null or levels[h][0]!=int(row[0]): levels[h] = [int(row[0]),float(row[5])/1000.0]
	var origin := int(row[8])
	var left := int(row[9])
	var option := int(row[7])
	var many := branched(row)
	for blade: MeshInstance3D in [model.scorpions[h],model.body_scorpions[h]]:
		if many:
			for i in blade.get_child_count(): blade.get_child(i).hide()
		if origin>=LEFT_FOOT or (many and not left & ORDINARY): blade.hide()
	var heading := Vector3(float(row[2]),0,float(row[3])).normalized()
	var pitch := float(row[4])/1000.0
	var armless: bool = model.wound_art.seals[h].visible
	var reach := float((ARMLESS if armless else REACH).get(option,REACH[0]))
	var far := maxf(0.1,float(levels[h][1])/maxf(0.05,cos(pitch)))
	var sight := Vector3(heading.x*cos(pitch),sin(pitch),heading.z*cos(pitch))
	var aim := chest+sight*far
	var size := growth(age)
	# A blade ends with the leg it came from.
	if origin>=LEFT_FOOT and (not many or left & ORDINARY) and not legless(origin-LEFT_FOOT):
		var ankle: Vector3 = model.feet[origin-LEFT_FOOT].global_position
		# A foot's one blade goes to a point no nearer than it is long, and never above the foot.
		if not many: aim = chest+sight*maxf(maxf(far,reach),(ankle.y-chest.y)/minf(sight.y,-0.01))
		lay(_blade(h,"foot"),ankle,tip(ankle,chest,aim,reach,false),size)
	else: _put_away(h,"foot")
	if many and left & FROM_SHOULDER:
		var shoulder: Vector3 = model.arms[h].global_position
		lay(_blade(h,"shoulder"),shoulder,tip(shoulder,chest,aim,reach,true),size)
	else: _put_away(h,"shoulder")
	if many and left & FROM_KNEE and not legless(h):
		var knee: Vector3 = model.knees[h].global_position
		lay(_blade(h,"knee"),knee,tip(knee,chest,aim,reach,true),size)
	else: _put_away(h,"knee")

func legless(side: int) -> bool:
	return model.wound_art.seals[2+side].visible

func still(h: int) -> void:
	if not out[h]: return
	out[h] = false
	levels[h] = null
	for place: String in ["foot","shoulder","knee"]: _put_away(h,place)

func _put_away(h: int, place: String) -> void:
	var blade: MeshInstance3D = blades.get(place+str(h))
	if blade: blade.hide()

func _blade(h: int, place: String) -> MeshInstance3D:
	var key := place+str(h)
	if not blades.has(key): blades[key] = load("res://battle_frontend/scorpion.gd").make(model.body)
	return blades[key]

# The parts covered now: part -> the tick at which its bands began to close.
func dress(covered: Dictionary, at: float) -> void:
	for part: int in dressings:
		if not covered.has(part):
			for one: MeshInstance3D in dressings[part]: one.hide()
	for part: int in covered:
		if not dressings.has(part): dressings[part] = _bands(part)
		for i in BANDS:
			var one: MeshInstance3D = dressings[part][i]
			var shut := clampf((at-float(covered[part])-i*CLOSING*0.2)/(CLOSING*0.4),0.0,1.0)
			one.visible = shut>0.0
			if one.visible: one.transform = _lie(part,i,shut)

static func _lie(part: int, i: int, shut: float) -> Transform3D:
	var spot: Array = PARTS[part]
	var wide := lerpf(1.8,1.0+0.03*(i%2),smoothstep(0.0,1.0,shut))
	var tilt := Basis.from_euler(Vector3(deg_to_rad(13.0 if i%2==0 else -11.0),0,deg_to_rad(-9.0 if i%2==0 else 12.0)))
	var oval := Basis.from_scale(Vector3(spot[3].x*wide,float(spot[4]),spot[3].y*wide))
	# The bands lie across each other, each with its opening elsewhere.
	return Transform3D(tilt*oval*Basis(Vector3.UP,i*2.1),spot[2]+Vector3.UP*(i-(BANDS-1)*0.5)*float(spot[4]))

func _bands(part: int) -> Array:
	var spot: Array = PARTS[part]
	var holder: Node3D = model[spot[0]] if int(spot[1])<0 else model[spot[0]][spot[1]]
	var made := []
	for i in BANDS:
		var one := MeshInstance3D.new()
		one.mesh = _band()
		one.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		one.hide()
		holder.add_child(one)
		made.append(one)
	return made

# An open ring one unit in radius: the pale face with the Scorpion's darker rim above and below it.
static func _band() -> ArrayMesh:
	if band: return band
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_material(load("res://battle_frontend/scorpion.gd").mesh.surface_get_material(0))
	var rows := [Vector2(-0.85,0.97),Vector2(-0.45,1.05),Vector2(0.45,1.05),Vector2(0.85,0.97)] # Height, radius.
	var tints := [Color("b8b859"),Color("fffbc4"),Color("e9ec89")]
	var steps := 22
	for step in steps:
		var ring := []
		for end in 2:
			var turn := (step+end)/float(steps)
			# Both ends run out to a point, as a blade's do.
			var full := sqrt(maxf(0.0,1.0-pow(absf(turn*2.0-1.0),6.0)))
			ring.append(rows.map(func(row: Vector2) -> Vector3:
				return Vector3(cos(turn*TAU*0.86)*row.y,row.x*full,sin(turn*TAU*0.86)*row.y)))
		for strip in 3:
			surface.set_color(tints[strip])
			for corner: Vector3 in [ring[0][strip],ring[1][strip],ring[1][strip+1],ring[0][strip],ring[1][strip+1],ring[0][strip+1]]: surface.add_vertex(corner)
	band = surface.commit()
	return band

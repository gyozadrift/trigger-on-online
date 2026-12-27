# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Node3D

# Kogetsu, Asteroid and Shield in the ordinary Cityscape A field. The worker
# decides every use, cost, contact and guard; it sends this seat a filtered
# projection. This presenter turns it into the fields and visuals frozen
# 0.65.53 reads: actor hand fields for the rig, combat.get_visuals() style
# effects for canon_effects.gd, formation banks, sound.gd cues and the HUD.
# A press may start the owner's own pose and cue at once; the worker's next
# projection replaces it.

# Rust SLOT round codes (rank_field_play.SPECIALIST_CHIPS).
const CHIPS := ["","Asteroid","Viper","Hound","Meteor","Lead Bullet","Starmaker","Egret","Lightning","Ibis",
	"Kogetsu","Scorpion","Raygust","Senku","Genyo","Thruster","Shield","Bagworm","Bagworm Tag","Grasshopper","Spider","Chameleon","Escudo"]
const GRASSHOPPER := 19
const SPIDER := 20
const SPIDER_ATTACH_SECONDS := 0.215 # Frozen combat.gd: the cast reaches its pin.
const FORMS := ["","Handgun","Assault Rifle","Shotgun","Gatling Cannon","Grenade Gun"]
const KOGETSU := 10
const SCORPION := 11
const RAYGUST := 12
const BLADES := [10,11,12]
const RIFLES := [7,8,9]
const LIMBS := ["left_arm","right_arm","left_leg","right_leg"]
# Where a Lead weight is drawn on each part (right, up, forward of the feet): head,
# torso, left arm, right arm, left leg, right leg.
const WEIGHT_SPOTS := [Vector3(0,1.62,0.08),Vector3(0,1.18,0.12),Vector3(-0.27,1.15,0.05),Vector3(0.27,1.15,0.05),Vector3(-0.12,0.55,0.06),Vector3(0.12,0.55,0.06)]
const SHIELD := 16
const ESCUDO := 22
const ESCUDO_HEIGHT := 2.0
const ESCUDO_TICKS := 10  # The worker grows a panel evenly over these.
const ESCUDO_PACE := ESCUDO_HEIGHT/(ESCUDO_TICKS*TICK)
const ASTEROID := 1
const VIPER := 2
const HOUND := 3
const METEOR := 4
const SHOOTER_ROUNDS := [1,2,3,4]
# Frozen gunner.gd REPORTS, and its firing intervals (PROFILES, METEOR; Viper 1.07
# and Hound 1.30 times a gun's own). The field pack carries gunner.gd without its
# rules tables, so the cue names and the owner's prediction window are stated here.
const GUN_REPORTS := {"Handgun":"handgun","Assault Rifle":"assault_rifle","Shotgun":"shotgun",
	"Gatling Cannon":"gatling_cannon","Grenade Gun":"grenade_gun"}
const GUN_INTERVAL := {"Handgun":0.29,"Assault Rifle":0.18,"Shotgun":0.84,"Gatling Cannon":0.115}
const GUN_METEOR_INTERVAL := {"Handgun":1.20,"Assault Rifle":0.90,"Grenade Gun":1.70}
const IBIS := 9
const RIFLE_CUES := {7:"egret",8:"lightning",9:"ibis"}
const IBIS_COOLDOWN := 1.85  # sniper.rs::rifle; frozen Armory.
const TICK := 1.0/60.0
const GUN_KICK := {"Handgun":0.78,"Assault Rifle":0.55,"Shotgun":1.45,"Gatling Cannon":0.34,"Grenade Gun":1.65}
# Seconds before a hand may act again, for its ring: weapon_rules.rs, melee.rs, sniper.rs.
const CUBE_RECOVERY := {1:0.36,2:0.54,3:0.49,4:1.55}
const RIFLE_RECOVERY := {7:1.15,8:0.72,9:IBIS_COOLDOWN}
const CUT_RECOVERY := {1:1.12,3:0.39,4:1.0,5:0.56,6:0.44,7:1.05}
const RIFLE_KICK := {7:0.70,8:0.42,9:1.35}
# Frozen combat.gd constants used for presentation timing.
const SLASH_SECONDS := 0.31
const DISCHARGE_SECONDS := 0.14
const BLADE_REACH := 1.55
const JACKET_HALF_WIDTH := 0.29
const JACKET_TICK := 14  # First 60 Hz tick at or after melee.rs CONTACT.
const BLADE_RECOVERY := [0.44,0.40,0.54]
const BLADE_LINK_GRACE := 0.24
const GUARD_SECONDS := 0.33
const SWEEP_SECONDS := 0.217-0.09 # combat.gd BLADE_SWEEP_START: the "kogetsu" cue.

const Forms := preload("res://shell/scorpion_forms.gd")
const MoleClaw := preload("res://shell/mole_claw.gd")
const WeaponLight := preload("res://shell/weapon_light.gd")
const Bounds := preload("res://shell/replay_bounds.gd")
var Hands
var effects: Node3D
var claws := MoleClaw.new() # The Mole Claws in view, and this seat's own for its movement.
var claw_rows: Array = []   # latest.fx's claws and covers, once read.
var claws_before: Array = [] # Those of the view before, while this one's rest can still be on its way.
var seal_rows: Array = []
var light := WeaponLight.new() # Which weapons and arms are without light.
var covers := {}            # Fighter in view -> {"hands": bits of the hands that cover, "parts": part -> its first tick, "told"}.
var forms := {}             # Fighter -> its scorpion_forms.gd, which hangs on its rig.
var readies := [0,0]        # The tick each own Scorpion hand is ready at, as the worker told it; 0: not told,
var readies_told := -1      # and the view that told it.
var claw_ends := [-1,-1]    # Each own hand's claw as last told: its blade's tick, 0 before it is fixed, -1 none.
var steady_forms := [0,0]   # Each hand's Scorpion shape as shown, and the tick of the first view that had another.
var _forms_left := [-1,-1]
var mole_claw := false      # This server has 0.2.0's Scorpion: Ctrl+Z and Ctrl+C start a claw, the aim picks the shape.
var guide: Node3D # Frozen viper_guide.gd: the course a held Viper cube would fly.
var course_hand := -1 # The hand whose Viper cube the guide shows, while it is shown.
var viper # shell/city_viper.gd: the course it draws.
var sound: Node
var seat := -1
var fitting := {}
var owner_rig
var hand_held: Array[bool] = [false,false]
var hand_alt: Array[bool] = [false,false] # Ctrl at the press: the hand's alternate use until release.
var _released_panels := {} # Hand -> opening tick, release sequence and last displayed bearing.
var _peer_panels := {} # Each cast keeps its own bearing after release.
var rigs := {}  # The other fighters in view, by seat.
var snapshots := {} # Authoritative transform for the same tick as latest.fx.
var teams: Array = []  # Each fighter's squad, by seat (the setup line).
var hud
var japanese := false
var latest: Variant = null
var received_at := 0.0
# Rounds in flight. A view states where each is at its tick; between views they fly on along their
# own line, as frozen's do every frame, at the pace measured from the view before.
var rounds_at := 0.0       # When latest.tick was, on the clock draw() is given.
var clear_flight := Callable() # (from, to) -> how far a round can go before the field stops it.
var _rounds: Array[Dictionary] = []   # Those of latest.fx, in its order: {item, owner, round, head, along, pace, reach}
var _rounds_before: Array[Dictionary] = []
var _rounds_tick := -1     # The tick _rounds_before was at.
var _rounds_place := -1    # Where in _rounds_before the last one was found.
var _launches: Array[Dictionary] = []  # The guns and rifles heard firing lately: {launch, tick, round, rounds}
var _rounds_read := 0      # How much of latest.fx has been read: a large view comes in parts.
var _paces := {}           # Owner and round -> the last pace measured, for a round first seen now.
var flashes: Array[Dictionary] = []
var applied := {} # Event content key -> tick, pruned with the projection's repeat window.
var cuts := {}    # "seat:hand" -> [start tick, start on this machine's clock] of the last presented cut.
# Witnessed actions by fighter: the worker sends a use count only to its owner.
var seen_uses := {}  # Seat -> each hand's uses witnessed since its rig was made.
# Replay: both fighters come from the audience view, so neither has owner-only
# counts, predictions or a HUD.
var audience := false
var support := Callable() # What a point stands on (city_walk_controls.gd::support).
var cube_since := {}
var _hover := {} # Seat and hand -> last drawn height above the feet and frame time.
var predicted := {} # Physical hand -> {"kind","at","uses","cue"} for the owner's press.
var shown_uses := {} # "seat:hand" -> use count last given to the rig.
var cues: Array[Dictionary] = [] # Owner cues due at a later frame.
var recovering := [Vector2.ZERO,Vector2.ZERO] # Each hand's last use on this clock, and the seconds before its next.
var _uses_shown := [-1,-1]
var _mixed := 0.0 # The wait both hands take when the composite in them flies: its slower round's.
var presets := preload("res://client/shooter_presets.gd").new()
var agent := "" # Whose presets the slots take.
var send_tune: Callable
var takes_tune := false # The server offered the whole tuning in one line; the 0.1.1 one never does.
var tunings := [null,null,null,null,null,null,null,null] # Each Shooter slot's [power, speed, range, pieces, tracking] as last told.
var _loadout := [null,null,null,null,null,null,null,null] # The same as the loadout set them: preset 1.
var _asked := {} # Slot -> {"values","at"}: sent, and not seen in a view yet.
var _chosen := {} # Slot -> the preset last taken, 0 to 2.
var _formed := {} # Hand -> the tuning its held cube was formed with.
var switching := {} # Physical hand -> {"pick","at"} for the owner's slot switches.
var rifle_ready := {} # Physical hand -> when the owner's rifle can be predicted to fire again.
var _bursts := {}
var _rifle_reports := [[],[]]
var _kicks: Array[Dictionary] = []
var peer_damage := 0.0
var owner_damage := 0.0
var call_sign := "" # This fighter's name, for the line over its Trion.
var _broke := []  # The hand and tick of this seat's last shot through a guard.

func _init() -> void:
	add_child(claws)
	claws.hide()

func bind(world: SubViewport, own_seat: int, own_fitting: Dictionary, rig, field_hud, language: String) -> void:
	Hands = load("res://battle_frontend/trigger_hands.gd")
	seat = own_seat
	# An audience witnesses this seat's own fighter as it does the others (_fighter).
	seen_uses[seat] = [0,0]
	fitting = own_fitting
	owner_rig = rig
	hud = field_hud
	japanese = language=="ja"
	effects = load("res://shell/canon_effects.gd").new()
	world.add_child(effects)
	guide = load("res://battle_frontend/viper_guide.gd").new()
	world.add_child(guide)
	viper = preload("res://shell/city_viper.gd").new()
	viper.course = load("res://battle_frontend/viper_course.gd").new()
	sound = load("res://battle_frontend/sound.gd").new()
	world.add_child(sound)
	sound.set_arena_active(true)
	# An audience's bodies are dressed by the first picture. Until then this one holds the blades
	# that the warm-up draws its strokes on.
	if audience: _dress(owner_rig,[[KOGETSU,0,0,0,null],[KOGETSU,0,0,0,null]],false)
	else: _dress(owner_rig,_own_hands(0,0),fitting.main_on_left)

func _exit_tree() -> void:
	if sound: sound.set_arena_active(false)

static func point(p: Array) -> Vector3:
	return Vector3(p[0],p[2],p[1])/1000.0

func _role(h: int, main_on_left: bool) -> String:
	return Hands.role_at(h,main_on_left)

# Frozen gunner.gd `interval`: how long a gun needs before its next round.
static func _gun_interval(gun: String, chip: int) -> float:
	if chip==METEOR: return float(GUN_METEOR_INTERVAL.get(gun,1.70))
	return float(GUN_INTERVAL.get(gun,0.29))*(1.07 if chip==VIPER else (1.30 if chip==HOUND else 1.0))

func _gun_recovery(gun: String, chip: int, recipe: Array) -> float:
	if recipe.is_empty():
		# Until the next confirmation a cold Gatling can still be spinning up.
		return _gun_interval(gun,chip)+(0.17 if gun=="Gatling Cannon" else 0.0)
	return maxf(_gun_interval(gun,CHIPS.find(recipe[0])),_gun_interval(gun,CHIPS.find(recipe[1])))

# This seat's two-hand composite as the worker states it: ["fusion", seat, first,
# second, ready, ticks until ready], or null.
func _fusion() -> Variant:
	if latest == null: return null
	for item: Array in latest.fx:
		if item[0]=="fusion" and int(item[1])==seat: return item
	return null

# Frozen main.gd: with a loose Shooter in each free hand, or a composite formed, an
# unmodified press waits for its release or for the other hand (the worker times it).
func _tap_waits(alternate: bool) -> bool:
	if alternate: return false
	if _fusion() != null: return true
	for h in 2:
		if int(latest.hands[h][0]) not in SHOOTER_ROUNDS or _own_form(h,int(latest.hands[h][1]))>0: return false
	for item: Array in latest.fx:
		if _held_bank(item) and int(item[1])==seat: return false
	return true

# The gun form this seat's fitting binds to a slot of a physical hand (0: none).
func _own_form(h: int, pick: int) -> int:
	var forms: Array = fitting.get(_role(h,fitting.main_on_left)+"_forms",[])
	return maxi(0,FORMS.find(str(forms[pick]))) if pick in range(forms.size()) and str(forms[pick])!="" else 0

func _own_hands(left: int, right: int) -> Array:
	var picks := [left,right]
	var out := []
	for h in 2:
		var bank: Array = fitting[_role(h,fitting.main_on_left)]
		out.append([CHIPS.find(bank[picks[h]]),picks[h],0,0,null])
	return out

# The rig and HUD read chips by role; the projection is by physical hand.
func _dress(rig, hands: Array, main_on_left: bool) -> void:
	var actor: Dictionary = rig.actor
	actor.main_on_left = main_on_left
	rig.rig.main_on_left = main_on_left
	for h in 2:
		var role := _role(h,main_on_left)
		var chip := int(hands[h][0])
		actor[role] = CHIPS[chip] if chip in range(CHIPS.size()) else ""
		actor[role+"_slot_index"] = int(hands[h][1])
		actor[role+"_drew_blade"] = int(hands[h][3])==1
		# Old snapshots also contain paid forms from earlier selections.
		actor[role+"_rifle"] = actor[role] if chip in RIFLES else ""
		var held := int(hands[h][6]) if hands[h].size()>7 else 0
		var formed := int(hands[h][7]) if hands[h].size()>7 else 0
		if held not in range(1,FORMS.size()): held = 0
		actor[role+"_gun"] = FORMS[held]
		var slot := clampi(int(hands[h][1]),0,3)
		var chips := ["","","",""]
		var forms := [null,null,null,null]
		chips[slot] = actor[role]
		if held>0: forms[slot] = [4,4,4]
		actor[role+"_slots"] = chips
		actor[role+"_gun_slots"] = forms
		if formed==held and held>0: actor[role+"_gun_formed"] = FORMS[held]
		else: actor.erase(role+"_gun_formed")
		if not actor.has(role+"_cut_stage"): actor[role+"_cut_stage"] = 0

# Rebuild only the visible equipment and wounds for a sought departure.
# The earlier key must not replay sounds, cues or other fighters' effects.
func dress_departing(rig, id: int, frame: Dictionary) -> void:
	var saved = latest
	latest = frame
	var left: bool = _own(id) and fitting.get("main_on_left",false)
	_dress(rig,frame.hands[id],left)
	_body(rig.actor,id,left)
	latest = saved

func receive(arms: Variant, at := -1.0) -> void:
	if not arms is Dictionary: return
	if not _peer_panels.is_empty():
		var present := {}
		for item: Array in arms.fx:
			if item[0]=="guard" and int(item[5])<2 and item.size()<=10:
				present[Vector2i(int(item[1]),int(item[2]))] = true
		for key: Vector2i in _peer_panels.keys():
			if not present.has(key): _peer_panels.erase(key)
	if latest is Dictionary and latest.has("tick"):
		_read_rounds()
		_rounds_before = _rounds
		_rounds_tick = int(latest.tick)
	_rounds = []
	_rounds_read = 0
	_rounds_place = -1
	# A large view comes in parts: a claw is gone once a second view doesn't have it (mole_claw.gd::heed). A
	# recording's views are whole.
	claws_before = claw_rows.duplicate() if not audience and latest is Dictionary and int(arms.get("tick",0))-int(latest.get("tick",0))<=3 else []
	latest = arms
	claw_rows.clear()
	seal_rows.clear()
	_read_scorpions(arms.fx)
	snapshots.clear()
	received_at = at if at >= 0.0 else Time.get_ticks_usec()/1000000.0
	rounds_at = received_at

# Every Escudo panel this seat is shown, as the walking geometry needs it: where
# it stands (frozen escudo_panel.gd `world`).
func escudos() -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	if latest == null: return out
	for item: Array in latest.fx:
		if item[0]=="escudo": out.append(_escudo_pose(item))
	return out

# How far each of those has grown, in metres.
func escudo_heights() -> Array[float]:
	var out: Array[float] = []
	if latest == null: return out
	for item: Array in latest.fx:
		if item[0]=="escudo": out.append(_escudo_height(item))
	return out

# A recording from before panels could be stopped states no height: they were always whole.
static func _escudo_height(item: Array) -> float:
	return float(item[8])/1000.0 if item.size()>8 else ESCUDO_HEIGHT

# How many ticks a panel has still to grow: none if it is behind its pace, for then it was stopped.
func _escudo_ticks(item: Array) -> int:
	var ticks := int(latest.tick)-int(item[6])
	if item.size()<9 or _escudo_height(item)<ESCUDO_HEIGHT*ticks/ESCUDO_TICKS-0.005: return 0
	return maxi(0,ESCUDO_TICKS-ticks)

# The growing panel that pushes a fighter at `feet` with this velocity: the way it grows and the
# ticks it has left. Empty if none does, as under a Grasshopper pad.
func piston_under(feet: Vector3, velocity: Vector3) -> Dictionary:
	if latest == null: return {}
	for item: Array in latest.fx:
		if item[0]!="escudo" or _escudo_ticks(item)==0: continue
		var pose := _escudo_pose(item)
		var growth := pose.basis.y
		if velocity.dot(growth)<ESCUDO_PACE*0.9: continue
		var off := feet-pose.origin-growth*_escudo_height(item)*0.5
		var ahead := off.dot(growth)
		var upright := growth.y>0.9
		if ahead<-0.1 or ahead>(0.1 if upright else 0.6) or absf(off.dot(pose.basis.x))>1.6 or upright and absf(off.dot(pose.basis.z))>0.65: continue
		return {"growth":growth,"ticks":_escudo_ticks(item)}
	return {}

# The height a panel is drawn at: what the worker stated, and for one still growing what it
# has added since, as far as the field leaves it room. One behind its pace has been stopped.
func _escudo_drawn(item: Array, pose: Transform3D, now: float) -> float:
	if item.size()<9: return ESCUDO_HEIGHT*smoothstep(0.0,0.16,now-clock_of(int(item[6])))
	var stated := _escudo_height(item)
	if _escudo_ticks(item)==0: return stated
	var more := minf(ESCUDO_HEIGHT-stated,maxf(0.0,now-rounds_at)*ESCUDO_PACE)
	if more<=0.0 or not clear_flight.is_valid(): return stated+more
	var top := pose.origin+pose.basis.y*(stated*0.5+0.002)
	for side: float in [-1.1,0.0,1.1]:
		var from := top+pose.basis.x*side
		more = minf(more,clear_flight.call(from,from+pose.basis.y*more))
	return stated+more

# ["escudo", owner, id, centre, the way it grew, its width's axis, born, what is left, height].
static func _escudo_pose(item: Array) -> Transform3D:
	var growth := (Vector3(item[4][0],item[4][2],item[4][1])/1000000.0).normalized()
	var width := (Vector3(item[5][0],item[5][2],item[5][1])/1000000.0).normalized()
	return Transform3D(Basis(width,growth,width.cross(growth)),point(item[3]))

# The Meteor cubes the reticle can rest on (frozen combat.gd::exposed_meteors and its
# rounds in flight): the other fighter's, and this seat's own once placed. A cube still
# carried at this seat's hand is the one a press releases, and is never in its way.
# The seat's own radar as the worker states it (weapons.rs::radar_item): whether it
# runs, and its returns for the radar widget.
func radar() -> Dictionary:
	var out := {"on":false,"grants":[],"mark":Vector2.INF,"notice":[]}
	if latest == null: return out
	for item: Array in latest.fx:
		if item[0]=="radar" and int(item[1])==seat:
			out.on = int(item[2])==1
			if item.size()>4 and item[4]!=null: out.mark = Vector2(item[4][0],item[4][1])/1000.0
			if item.size()>5: out.notice = item[5]
			for echo: Array in item[3]:
				# The fifth value marks a squad mate (frozen radar_contact `ally`): returned where it stands.
				out.grants.append({"ally":echo.size()>4 and int(echo[4])==1,"pos_mm":[echo[0],echo[1]],"marked":int(echo[2])==1,"band":["FLAT","HIGH","LOW",""][clampi(int(echo[3]),0,3)]})
	return out

func _held_bank(item: Array) -> bool:
	return item[0]=="bank" and (item.size()<=7 or int(item[7])==0)

func snapshot(id: int, feet: Vector3, facing: Vector2) -> void:
	snapshots[id] = Transform3D(Basis(Vector3.UP,-facing.angle()),feet)

# Carry the server's offsets (including any cover clipping) into the pose being
# drawn. A hidden carrier has no pose, so its effects stay at their reported points.
func _carry(id: int, turn := true) -> Transform3D:
	var rig = _rig_of(id)
	if not snapshots.has(id) or not rig or not rig.actor.alive: return Transform3D.IDENTITY
	var pose: Transform3D = snapshots[id]
	if not turn: return Transform3D(Basis.IDENTITY,rig.pictured-pose.origin)
	var facing: Vector2 = rig.actor.facing
	return Transform3D(Basis(Vector3.UP,-facing.angle()),rig.pictured)*pose.inverse()

func _bank_first(item: Array, draw_time := -1.0) -> Vector3:
	var first := point(item[5])
	# Planted, scattered, fusing and queued pieces already have world positions.
	if item.size()<=9 or int(item[9])!=1: return first
	# Only the center follows aim. piece_position keeps the grid in world axes.
	var mean := Vector3.ZERO
	for offset: Array in item[6]: mean += point(offset)
	mean /= item[6].size()
	var owner := int(item[1])
	var carried := _carry(owner)*(first+mean)-mean
	# The worker samples the 26 mm hover at 20 Hz. Only blend small changes
	# above the feet in the drawing, leaving the Meteor sight on the wire pose.
	var rig = _rig_of(owner)
	if draw_time>=0.0 and not audience and rig and rig.actor.alive and snapshots.has(owner):
		var h := Vector2i(owner,int(item[2]))
		var height: float = carried.y-rig.pictured.y
		if _hover.has(h):
			var prior: Vector2 = _hover[h]
			var elapsed := draw_time-prior.x
			if elapsed>0 and elapsed<0.1 and absf(height-prior.y)<0.01:
				height = lerpf(prior.y,height,1.0-exp(-24.0*elapsed))
				carried.y = rig.pictured.y+height
		_hover[h] = Vector2(draw_time,height)
	return carried

# The panel outlives its button. Older views can still arrive with bearings
# from the turn leading up to the release. Keep the last pose until the
# release reaches play, then reconcile to the direction that actually stuck.
func release_panels(mask: int, sequence: int) -> void:
	if latest == null: return
	# A short hold may end before even the first panel arrives.
	for h in 2:
		if mask & (1<<h) and predicted.get(h,{}).get("kind")=="Shield":
			_released_panels[h] = {"opened":-1,"seq":sequence,"bearing":owner_rig.actor.facing}
	for item: Array in latest.fx:
		if item[0]!="guard" or not _own(int(item[1])) or item.size()>10 or int(item[5])>=2: continue
		var h := int(item[2])
		if mask & (1<<h):
			_released_panels[h] = {"opened":item[6],"seq":sequence,"bearing":owner_rig.actor.facing}

func settle_panels(ack: int, dt: float) -> void:
	if _released_panels.is_empty() or latest == null: return
	for h: int in _released_panels.keys():
		var release: Dictionary = _released_panels[h]
		if not hand_held[h] and ack<int(release.seq): continue
		_released_panels.erase(h)
		if hand_held[h]: continue
		for item: Array in latest.fx:
			if item[0]!="guard" or not _own(int(item[1])) or int(item[2])!=h: continue
			if release.opened!=-1 and item[6]!=release.opened: continue
			release.opened = item[6]
			var target := Vector2(item[4][0],item[4][1]).normalized()
			var current: Vector2 = release.bearing
			var delta := current.angle_to(target)
			if absf(delta)>3.5*dt:
				release.bearing = current.rotated(signf(delta)*3.5*dt)
				_released_panels[h] = release
			break

# A remote Shield can stop turning while its owner keeps moving. Blend the
# reported bearings on the same timeline as the body, independently of aim.
func _panel_bearing(item: Array, target: Vector2) -> Vector2:
	var key := Vector2i(int(item[1]),int(item[2]))
	var cast: Dictionary = _peer_panels.get(key,{})
	if cast.get("opened")!=item[6]:
		cast = {"opened":item[6],"bearing":target}
		_peer_panels[key] = cast
	if cast.get("tick")!=latest.tick:
		cast.tick = latest.tick
		cast.start = cast.bearing
	cast.bearing = cast.start.slerp(target,rigs[key.x].pose_blend)
	return cast.bearing

func _guard_frame(item: Array) -> Transform3D:
	# Only a held panel follows the owner's turn. A tap keeps its last bearing,
	# a projection follows its recipient and a brace stays on the ground.
	var projected := item.size()>10
	var host := int(item[10]) if projected else int(item[1])
	var shape := int(item[5])
	var motion := _carry(host,projected or shape==2) if shape<4 else Transform3D.IDENTITY
	var normal := Vector3(item[4][0],0,item[4][1]).normalized()
	if not projected and shape<2 and snapshots.has(host):
		var source := Vector2(normal.x,normal.z)
		var bearing := source
		var rig = _rig_of(host)
		if _own(host) and rig.actor.alive:
			var h := int(item[2])
			var release: Dictionary = _released_panels.get(h,{})
			if hand_held[h] or release.get("opened") in [-1,item[6]]:
				bearing = rig.actor.facing if hand_held[h] else release.bearing
		elif not audience and rig and rig.actor.alive:
			bearing = _panel_bearing(item,source)
		if bearing!=source:
			motion.basis = Basis(Vector3.UP,-source.angle_to(bearing))
			motion.origin = rig.pictured-motion.basis*snapshots[host].origin
	return motion*Transform3D(Basis(Vector3.UP,atan2(-normal.x,-normal.z)),point(item[3]))

func sight_cubes() -> Array:
	var out := []
	if latest == null: return out
	for item: Array in latest.fx:
		if item[0]=="bank" and int(item[3])==METEOR:
			if item.size()>8 and int(item[8])==1: continue
			var own := int(item[1])==seat and _held_bank(item)
			var tuning: Array = latest.hands[int(item[2])][8] if own and latest.hands[int(item[2])].size()>8 and latest.hands[int(item[2])][8] is Array else []
			if own and (tuning.size()<10 or int(tuning[8])!=1): continue
			var first := _bank_first(item)
			for offset: Array in item[6]:
				out.append({"pos":first+point(offset),"edge":float(item[4])/1000.0})
		elif item[0]=="shot" and int(item[2])==METEOR:
			if int(item[1])==seat and (item.size()<=7 or int(item[7])!=0): continue
			var radius := float(item[5])/1000.0 if item.size()>5 else 0.37
			if radius>0.0: out.append({"pos":point(item[3]),"radius":radius})
	return out

# Frozen main.gd::_update_sight_feedback: while this seat holds a loose Viper cube, the
# dashed course from the cube to the bank mark along the route in use, cut where
# scenery stops it. Ctrl mirrors it, as it would the round.
func show_course(camera: Camera3D, geometry, feet: Vector3, bodies: Array, mirror: bool, dt: float) -> void:
	course_hand = -1
	if latest == null or audience:
		guide.hide()
		return
	var hand := -1
	var first := Vector3.ZERO
	for item: Array in latest.fx:
		if item[0]=="bank" and int(item[1])==seat and int(item[3])==VIPER:
			if switching.has(int(item[2])): continue
			hand = int(item[2])
			first = _bank_first(item)
	var tuning: Array = latest.hands[hand][8] if hand>=0 and latest.hands[hand].size()>8 and latest.hands[hand][8] is Array else []
	if tuning.size()<11:
		guide.hide()
		return
	course_hand = hand
	var plan := {"horizontal":[],"vertical":[]}
	var saved: Array = fitting.get("viper_paths",[])
	var slot := hand*4+int(latest.hands[hand][1])
	if slot<saved.size() and saved[slot] is Array and not saved[slot].is_empty():
		var entries: Array = saved[slot]
		var start := 0
		for i in entries.size():
			if entries[i] is Dictionary and entries[i].get("default",false): start = i
		var entry: Dictionary = entries[(int(tuning[6])+start)%entries.size()]
		for plane in ["horizontal","vertical"]:
			for pair: Array in entry.get(plane,[]): plan[plane].append(Vector2(pair[0],pair[1]))
	viper.geometry = geometry
	viper.muzzle = first
	viper.reach = float(tuning[10])/1000.0
	var actor: Dictionary = owner_rig.actor.duplicate()
	actor["stats"] = fitting.get("stats",{})
	guide.show_course(viper,actor,geometry.viper_mark(camera,feet,bodies,sight_cubes()),mirror,plan,camera,dt,"")

func extend(items: Array) -> void:
	if latest is Dictionary and latest.get("fx") is Array:
		latest.fx.append_array(items)
		_read_scorpions(items)

# The view's Mole Claws and covers. One this game can't read is left out.
func _read_scorpions(items: Array) -> void:
	for item: Variant in items:
		if not item is Array or item.is_empty(): continue
		if item[0]=="claw":
			if MoleClaw.readable(item):
				claw_rows.append(item)
				claws_before = claws_before.filter(func(row: Array) -> bool: return row[1]!=item[1])
		elif item[0]=="seal":
			if item.size()>=4 and item.slice(1,4).all(func(n: Variant) -> bool: return n is int or n is float) \
				and int(item[2]) in [0,1] and int(item[3]) in range(Forms.PARTS.size()): seal_rows.append(item)
		elif item[0]=="broken": light.told(item,int(latest.tick))
		elif item[0]=="ready" and not audience and item.size()>=4 and Bounds.number(item[1],0,15) and _own(int(item[1])) \
			and Bounds.number(item[2],0,108002) and Bounds.number(item[3],0,108002):
			readies = [int(item[2]),int(item[3])]
			readies_told = int(latest.tick)

# The claws of this view, and of the one before while this one's parts can still bring them.
func claws_told() -> Array:
	return claw_rows if claws_before.is_empty() else claw_rows+claws_before

const ROUND_PACES := [4.0,260.0] # Metres a second: slower than any round flies, and faster.
const ROUND_LEAD := 0.15  # A late view holds a round here rather than letting it fly on unseen.

# Rounds carry no name on the wire. One is the round of the view before that lies behind it on its
# line; of several (a rifle's stream), the one whose pace is nearest to the pace already measured.
func _read_rounds() -> void:
	if not latest.get("fx") is Array: return
	while _rounds_read<latest.fx.size():
		var item: Array = latest.fx[_rounds_read]
		_rounds_read += 1
		if item[0]!="shot": continue
		var head := point(item[3])
		var tail := point(item[4])
		var one := {"item":item,"owner":int(item[1]),"round":int(item[2]),"head":head,"pace":0.0,"reach":0.0,
			"along":tail.direction_to(head) if not tail.is_equal_approx(head) else Vector3.ZERO}
		_rounds.append(one)
		if one.along==Vector3.ZERO: continue
		var kind := Vector2i(one.owner,one.round)
		var span := (int(latest.tick)-_rounds_tick)*TICK
		var known: float = _paces.get(kind,0.0)
		var best := INF
		if span>0.0 and span<=0.25:
			for i in _rounds_before.size():
				# A volley keeps its order: look first where the round before this one was found.
				var place := (_rounds_place+1+i)%_rounds_before.size()
				var old: Dictionary = _rounds_before[place]
				if old.owner!=one.owner or old.round!=one.round: continue
				var moved: Vector3 = head-old.head
				if moved.dot(one.along)<=0.0: continue
				var pace := moved.length()/span
				if pace<ROUND_PACES[0] or pace>ROUND_PACES[1]: continue
				# A Hound or Viper turns on the way: its line is between its two headings.
				var bend := 1.0-moved.normalized().dot((one.along+old.along).normalized())
				if bend>0.02: continue
				var usual: float = old.pace if old.pace>0.0 else known
				var odd: float = bend*50.0+(absf(pace-usual)/usual if usual>0.0 else pace/1000.0)
				if odd<best:
					best = odd
					one.pace = pace
					_rounds_place = place
					if usual>0.0 and odd<0.02: break
		if one.pace>0.0:
			_paces[kind] = one.pace
			if _rounds_before[_rounds_place].has("flight"): one.flight = _rounds_before[_rounds_place].flight
		else: one.pace = known
		var far: float = one.pace*ROUND_LEAD
		one.reach = minf(far,clear_flight.call(head,head+one.along*far)) if far>0.0 and clear_flight.is_valid() else far

# A replay knows the next key: a round flies to its place there, or to what stopped it before.
func lead_rounds(next: Dictionary) -> void:
	if latest==null or not next.get("fx") is Array: return
	_read_rounds()
	var span := (int(next.tick)-int(latest.tick))*TICK
	if span<=0.0: return
	for one: Dictionary in _rounds:
		if one.along==Vector3.ZERO: continue
		var best := INF
		var ended := INF
		for item: Array in next.fx:
			if item[0]=="shot" and int(item[1])==one.owner and int(item[2])==one.round:
				var moved := point(item[3])-Vector3(one.head)
				var pace := moved.length()/span
				if pace<ROUND_PACES[0] or pace>ROUND_PACES[1]: continue
				var along := point(item[4]).direction_to(point(item[3]))
				var bend := 1.0-moved.normalized().dot((one.along+along).normalized())
				if bend>0.02: continue
				var odd: float = bend*50.0+(absf(pace-one.pace)/one.pace if one.pace>0.0 else pace/1000.0)
				if odd<best:
					best = odd
					one.course = moved/span
					one.stop = moved.length()
			elif item[0]=="event" and item[1] in ["hit","body_hit","impact","guard","guard_break","meteor_blast"] and int(item[2])==one.owner \
					and int(item[4])==one.round and int(item[6])>int(latest.tick):
				var to := point(item[5])-Vector3(one.head)
				if to.dot(one.along)>=0.0 and to.cross(one.along).length()<0.6: ended = minf(ended,to.dot(one.along))
		if best==INF: one.reach = minf(one.reach,ended)

# How far a round has flown since its view.
func _flown(one: Dictionary, now: float) -> Vector3:
	var age := maxf(0.0,now-rounds_at)
	if one.has("course"): return (one.course*age).limit_length(one.stop)
	return one.along*minf(one.pace*minf(age,ROUND_LEAD),one.reach)

const LAUNCH_TICKS := 9    # A view states a new round within this many ticks of its report.
const LAUNCH_CATCH_UP := 0.1

# Frozen combat.gd gives every round of a gun or rifle its `launch`, and the effects draw it leaving that
# barrel. The worker starts it at the chest and names no gun, so a round is matched to a report it can have
# flown from. Two guns fired at once start at one place: their rounds are shared out in turn.
func _launch_of(one: Dictionary) -> Dictionary:
	if one.has("flight"): return one.flight
	if one.owner<0 or one.along==Vector3.ZERO: return {}
	var best: Dictionary = {}
	var least := INF
	for shot: Dictionary in _launches:
		var age := int(latest.tick)-int(shot.tick)
		if shot.launch.owner!=one.owner or shot.round!=one.round or age<0 or age>LAUNCH_TICKS: continue
		var from: Vector3 = one.head-shot.launch.origin
		if from.dot(one.along)<=0.0 or from.cross(one.along).length()>0.35: continue
		var pace: float = one.pace if one.pace>0.0 else from.length()/maxf(age*TICK,TICK)
		if pace>ROUND_PACES[1]: continue
		var odd := absf(from.length()-pace*age*TICK)
		if odd>pace*2.0*TICK+0.3: continue
		odd += 0.01*shot.rounds
		if odd<least:
			least = odd
			best = shot
	if best.is_empty(): return {}
	best.rounds += 1
	one.flight = {"launch":best.launch}
	return one.flight

# Replay seeks: forget what was presented so the new position starts clean.
func silence_replay() -> void:
	latest = null
	light.clear()
	claw_rows.clear()
	claws_before.clear()
	seal_rows.clear()
	covers.clear()
	claws.rewind()
	_veiled.clear()
	_unveiling.clear()
	for veil in _veils: veil.node.queue_free()
	_veils.clear()
	_launches.clear()
	_rounds.clear()
	_rounds_before.clear()
	_rounds_tick = -1
	_paces.clear()
	snapshots.clear()
	sound.set_arena_active(false)
	for rig in [owner_rig]+rigs.values(): rig.voice.stop()

func rewind() -> void:
	# The old interval can still have cues in transit when a seek commits.
	silence_replay()
	sound.set_arena_active(true)
	guide.hide()
	flashes.clear()
	applied.clear()
	cuts.clear()
	cube_since.clear()
	_hover.clear()
	_peer_panels.clear()
	predicted.clear()
	rifle_ready.clear()
	_bursts.clear()
	for reports: Array in _rifle_reports: reports.clear()
	_released_panels.clear()
	shown_uses.clear()
	cues.clear()
	switching.clear()
	for id in seen_uses: seen_uses[id] = [0,0]
	for rig in [owner_rig]+rigs.values():
		for role in ["main","sub"]: rig.actor[role+"_cut_target"] = -1
	clear()

# The worker's tick on this machine's presentation clock.
func clock_of(tick: int) -> float:
	return received_at+(tick-int(latest.tick))*TICK

# Match Seat::raised_aim. Only the owner's confirmed events move this camera.
func recoil_pitch(now: float) -> float:
	var rise := 0.0
	for i in range(_kicks.size()-1,-1,-1):
		var kick := _kicks[i]
		var age := (now-float(kick.born))/TICK
		if age>=24.0 or (latest!=null and int(latest.tick)-int(kick.tick)>=24):
			_kicks.remove_at(i)
			continue
		var x := age/2.0 if age<2.0 else (24.0-age)/22.0
		rise += float(kick.degrees)*smoothstep(0.0,1.0,x)
	return deg_to_rad(minf(2.2,rise))

# Another fighter came into view (its rig) or left it (null).
func set_rig(id: int, rig) -> void:
	if rig: rigs[id] = rig
	else: rigs.erase(id)
	for h in 2:
		_peer_panels.erase(Vector2i(id,h))
		_hover.erase(Vector2i(id,h))
	cuts.erase(str(id)+":0")
	cuts.erase(str(id)+":1")
	covers.erase(id)
	if rig!=null and forms.has(id) and not is_same(forms[id].model,rig.rig): forms.erase(id)
	# A new rig starts at use 0; count only what this seat sees from now on.
	seen_uses[id] = [0,0]
	stood.erase(id)
	shown_uses.erase(str(id)+":0")
	shown_uses.erase(str(id)+":1")
	# A cube it held when last seen is not shown being let go at the next sighting.
	cube_since.erase(str(id)+":0")
	cube_since.erase(str(id)+":1")

# Before the rigs are posed: hand fields, cuts, cube poses and hit reactions.
func apply(now: float) -> void:
	if latest == null: return
	if not audience:
		for h: int in _bursts.keys():
			if hand_held[h]: _repeat_rifle(h,now)
			else: _bursts.erase(h)
	_fighter(owner_rig,seat,latest.hands,not audience and fitting.get("main_on_left",false),now)
	for peer: Array in latest.peers:
		if rigs.has(int(peer[0])): _fighter(rigs[int(peer[0])],int(peer[0]),peer[1],false,now)
	for item: Array in latest.fx:
		if item[0]!="event": continue
		var key := JSON.stringify(item)
		if not applied.has(key):
			applied[key] = int(item[6])
			_event(item,now)
	for key: String in applied.keys():
		if int(latest.tick)-int(applied[key])>40: applied.erase(key)
	if not audience: _read_hud()

func _own(id: int) -> bool:
	return id==seat and not audience

func _fighter(rig, id: int, hands: Array, main_on_left: bool, now: float) -> void:
	if _own(id):
		hands = hands.duplicate(true)
		for h: int in switching.keys():
			var turn: Dictionary = switching[h]
			# Two rapid switches can arrive in separate worker ticks. The
			# intermediate slot must not close the new slot's Shooter panel.
			if (received_at>=float(turn.at) and int(hands[h][1])==int(turn.pick)) or now-float(turn.at)>0.5:
				switching.erase(h)
			else:
				if int(hands[h][0])==KOGETSU: hands[h][3] = 1
				hands[h][1] = int(turn.pick)
				hands[h][0] = CHIPS.find(fitting[_role(h,main_on_left)][int(turn.pick)])
				hands[h][4] = null
				if hands[h].size()>7:
					hands[h][5] = 0
					hands[h][6] = _own_form(h,int(turn.pick))
					hands[h][7] = 0
	_dress(rig,hands,main_on_left)
	var actor: Dictionary = rig.actor
	_body(actor,id,main_on_left)
	_covered(actor,id)
	actor.rooted = _own(id) and not claws.own.is_empty()
	for row: Array in claws_told():
		if int(row[2])==id and (MoleClaw.holds(row,int(latest.tick)) if _own(id) else claws.kneels(row,int(latest.tick))): actor.rooted = true
	var paired := false
	for h in 2:
		var role := _role(h,main_on_left)
		var hand: Array = hands[h]
		var chip: String = CHIPS[int(hand[0])] if int(hand[0]) in range(CHIPS.size()) else ""
		var guess: Dictionary = predicted.get(h,{}) if _own(id) else {}
		var uses := int(hand[2]) if _own(id) else int(seen_uses[id][h])
		if not guess.is_empty() and now-float(guess.at)<0.5 and uses<int(guess.uses):
			uses = int(guess.uses)  # Keep the owner's started pose until the worker confirms or drops it.
		var key := "%d:%d"%[id,h]
		# A dropped prediction lowers the count. Hide that change from the rig so
		# it does not start another stroke. A rig seen for the first time (after
		# a rejoin its count is already above zero) adopts the count the same way:
		# frozen agent_motion.gd starts a stroke on any change and then reads
		# the cut's stage, which only an active cut supplies.
		var adopted := not shown_uses.has(key)
		# A Mole Claw is a use without a stroke.
		var sent_off := _own(id) and _clawing(h) and uses>int(shown_uses.get(key,0))
		actor[role+"_trigger"] = chip if uses>=int(shown_uses.get(key,0)) and not adopted and not sent_off else ""
		actor[role+"_use"] = uses
		shown_uses[key] = uses
		var cut: Variant = hand[4]
		if cut is Array and Forms.told(cut): actor.get_or_add("scorpion_casts",[null,null])[h] = cut
		elif actor.has("scorpion_casts"): actor.scorpion_casts[h] = null
		if cut is Array:
			# [start tick, stage, forward x, forward z, pitch, range]
			var born := clock_of(int(cut[0]))
			if not guess.is_empty() and guess.kind=="Kogetsu" and int(guess.uses)==int(hand[2]):
				born = minf(born,float(guess.at))
			# One start for a stroke, from the first view that shows it: each later view
			# places the same tick a little earlier or later with its own arrival, and
			# frozen's rig keeps an opener's reach from the beat on only while the stroke's
			# start is the same number (agent_motion.gd:1320). A view that places the start
			# 0.1 s or more away is the clock itself having moved (a replay paused or held
			# at a chunk's edge), and the stroke follows it.
			var fresh: bool = not cuts.has(key) or int(cuts[key][0])!=int(cut[0])
			if not fresh:
				if absf(born-float(cuts[key][1])) < 0.1: born = cuts[key][1]
				else: cuts[key][1] = born
			actor[role+"_cut_at"] = born
			actor[role+"_cut_stage"] = int(cut[1])
			var forward := Vector2(cut[2],cut[3])/1000.0
			if not forward.is_zero_approx(): actor[role+"_cut_direction"] = forward.normalized()
			actor[role+"_cut_pitch"] = float(cut[4])/1000.0
			actor[role+"_cut_range"] = float(cut[5])/1000.0
			# The stroke's kind and option (melee.rs Move::code), as the fields
			# frozen combat.gd::fire sets for the rig.
			var move := int(cut[6])
			var option := int(cut[7])
			# Frozen combat.gd:681-684: a boosted Raygust stroke pushes its wielder for 0.23 s from
			# its start (melee.rs::blade_travel). The rig's stride leaves that push out (city_walk_actor.gd).
			# The boost's own event marks it too (_event), where the worker sends that event.
			if move==5 and option==1: actor.boost_until = born+0.23
			actor[role+"_senku"] = move==1
			if move==1: _senku(actor,id,role,cut,born)
			else:
				actor.erase(role+"_senku_tip")
				actor.erase(role+"_senku_release")
			if move==2: actor[role+"_genyo_side"] = option
			else: actor.erase(role+"_genyo_side")
			actor[role+"_scorpion_long"] = move==3 and option>=10
			actor[role+"_scorpion_cut_form"] = option%10 if move==3 else 0
			var heading: Vector2 = actor.get(role+"_cut_direction",actor.facing)
			var reach := Vector3(heading.x,tan(float(cut[4])/1000.0),heading.y)*float(cut[5])/1000.0
			var blade_point := Vector3(actor.pos.x,float(actor.elevation)+1.16,actor.pos.y)+reach
			if move==3: actor[role+"_scorpion_aim"] = blade_point
			if move==4: actor.scorpion_kick = {"hand":role,"leg":LIMBS[2+clampi(option,0,1)],"born":born,"aim":blade_point}
			elif actor.get("scorpion_kick",{}).get("hand","")==role: actor.erase("scorpion_kick")
			if move==6:
				paired = true
				actor.paired_cut_at = born
				actor.paired_cut_direction = heading
			rig.rig.swing_ages[role] = maxf(0.0,now-born)
			if fresh:
				cuts[key] = [int(cut[0]),born]
				if not _own(id):
					# A stroke started in view: the rig starts it with a new use.
					seen_uses[id][h] += 1
					actor[role+"_use"] = int(seen_uses[id][h])
					light.stroke(id,h,_light_time(born),_cut_wait(cut),move)
				# The worker has named this stroke's kind (local_press).
				actor.erase(role+"_cut_unnamed")
				if guess.get("kind","")!="Kogetsu" or int(guess.uses)!=int(hand[2]):
					# Frozen combat.gd::slash (1165-1166): a new stroke has met nobody yet. One
					# this seat started at its press was reset there, and keeps what the game
					# has worked out since (city_walk.gd::_closing_on).
					actor[role+"_cut_target"] = -1
					actor[role+"_cut_part"] = "torso"
					actor.erase(role+"_cut_settled")
				# combat.gd slash(): the sweep picture of an ordinary cut and of Raygust's.
				if move in [0,5] and (guess.get("kind","")!="Kogetsu" or int(guess.uses)!=int(hand[2]) or guess.get("alternate",false)):
					_slash(actor,id,role,born)
		elif not (_own(id) and not guess.is_empty() and guess.kind=="Kogetsu" and now-float(guess.at)<0.5):
			actor.erase(role+"_senku_tip")
			actor.erase(role+"_senku_release")
			actor.erase(role+"_genyo_side")
			actor[role+"_senku"] = false
			rig.rig.swing_ages.erase(role)
			if actor.get("scorpion_kick",{}).get("hand","")==role: actor.erase("scorpion_kick")
		var holding := false
		for item: Array in latest.fx:
			if _own(id) and switching.has(h): break
			if _held_bank(item) and int(item[1])==id and int(item[2])==h: holding = true
			if item[0]=="guard" and int(item[1])==id and int(item[2])==h:
				actor[role+"_guard_seen"] = now
				actor[role+"_guard_opened"] = clock_of(int(item[6]))
		if holding and not cube_since.has(key):
			# A hand first shown already holding its cube raised it before this sighting (trigger_hands.gd::cube_hold, 0.16 s).
			cube_since[key] = now-0.16 if adopted else now
		# The owner's own form press raises the cube hand until the worker answers.
		var forming: bool = guess.get("cue","")=="cube_form" and now-float(guess.get("at",-INF))<0.5
		if holding or forming:
			actor[role+"_cube_pose"] = Vector2(cube_since[key],INF)
		elif cube_since.has(key):
			actor[role+"_cube_pose"] = Vector2(cube_since[key],now)
			cube_since.erase(key)
			_hover.erase(Vector2i(id,h))
	if not paired: actor.erase("paired_cut_at")
	rig.rig.swing_fraction = 1.0

# A fighter's body as the worker states it (weapons.rs "body"): lost limbs, the rifle
# at its eye, a leaking wound, Scorpions standing in for legs, Raygust's shield mode.
func _body_item(id: int) -> Variant:
	if latest == null: return null
	for item: Array in latest.fx:
		if item[0]=="body" and int(item[1])==id: return item
	return null

func _body(actor: Dictionary, id: int, main_on_left: bool) -> void:
	var body: Variant = _body_item(id)
	if body == null: return
	var lost := {}
	for limb in 4:
		if int(body[2]) & (1<<limb): lost[LIMBS[limb]] = true
	actor.lost_limbs = lost
	var optic := int(body[3])
	actor.scoped = optic>=0
	if optic>=0: actor.optic_hand = _role(optic,main_on_left)
	else: actor.erase("optic_hand")
	actor.leaking = int(body[4])==1
	var supports := {}
	var rolls := false
	for h in 2:
		var leg := int(body[5][h])
		if _own(id) and switching.has(h):
			actor[_role(h,main_on_left)+"_ray_guard"] = false
			continue
		if leg>=0: supports[_role(h,main_on_left)] = LIMBS[2+(leg&1)]
		if leg>=2: rolls = true
		actor[_role(h,main_on_left)+"_ray_guard"] = int(body[6][h])==1
	_support_changed(actor,id,actor.get("scorpion_supports",{}) if stood.has(id) else supports,supports,rolls)
	stood[id] = true
	if supports.is_empty(): actor.erase("scorpion_supports")
	else: actor.scorpion_supports = supports
	# Frozen's rig rolls a fighter on blades alone from Skill 8. Only the worker knows another's Skill.
	if rolls: actor.stats = {"skill":9}
	else: actor.stats = {}
	actor.scorpion_rolls = rolls
	# The hand a Bagworm is worn from, and whether this seat's Starmaker marks the fighter.
	var worn: Variant = _worn_item(id)
	if worn != null and int(worn[2])>=0 and not (_own(id) and switching.has(int(worn[2]))): actor.bagworm_hand = _role(int(worn[2]),main_on_left)
	else: actor.erase("bagworm_hand")
	# Chameleon (frozen `chameleon_hand`): the rig draws its wearer cloaked. No other
	# seat is sent a cloaked fighter, so this is the seat's own rig or the replay's.
	if worn != null and worn.size()>7 and int(worn[7])>=0: actor.chameleon_hand = _role(int(worn[7]),main_on_left)
	else: actor.erase("chameleon_hand")

# Frozen scorpion_support.gd::toggle and release: a blade set under a lost leg, or taken away.
var stood := {} # Fighter -> whether its supports were seen since its rig was made.
func _support_changed(actor: Dictionary, id: int, before: Dictionary, after: Dictionary, rolls: bool) -> void:
	if before==after or not actor.alive: return
	sound.play_at("scorpion_brace",Vector3(actor.pos.x,float(actor.elevation)+0.25,actor.pos.y))
	if not _own(id): return
	for role: String in after:
		if before.has(role): continue
		var skill := int(fitting.get("stats",{}).get("skill",6))
		if rolls: hud.notice(tr("Scorpion roll ready") if skill>=9 else tr("Roll at %.0f%% speed · Full at Skill %d")%[80.0,9],1.6)
		elif actor.lost_limbs.has("left_leg") and actor.lost_limbs.has("right_leg"): hud.notice(tr("Leg supported · Roll at Skill %d")%8,1.6)
		else: hud.notice(tr("Left leg supported" if after[role]=="left_leg" else "Right leg supported"),1.6)
		return
	for role: String in before:
		if after.has(role): continue
		# Switching the Trigger takes the blade away too, and frozen then names the leg.
		if actor.get(role)=="Scorpion": hud.notice(tr("Scorpion support released"),1.6)
		else: hud.notice(tr("Left leg support released" if before[role]=="left_leg" else "Right leg support released"),1.6)
		return

# The wounds a fighter's Scorpions cover: ["seal", fighter, hand, part]. New bands close with a sound; those it
# had when it was first seen are shut already.
func _covered(actor: Dictionary, id: int) -> void:
	var before: Variant = covers.get(id)
	var hands := 0
	var parts := {}
	for row: Array in seal_rows:
		if int(row[1])!=id: continue
		hands |= 1<<int(row[2])
		var part := int(row[3])
		parts[part] = before.get("parts",MoleClaw.NONE).get(part,float(latest.tick)) if before!=null else -INF
	if hands==0:
		# The rest of a large view comes on its own: a cover is off once a second view doesn't have it.
		if before==null or (not before.is_empty() and int(latest.tick)-int(before.told)>3): covers[id] = MoleClaw.NONE
		return
	covers[id] = {"hands":hands,"parts":parts,"told":int(latest.tick)}
	if before!=null and hands & ~int(before.get("hands",0)): sound.play_at("scorpion_brace",Vector3(actor.pos.x,float(actor.elevation)+1.16,actor.pos.y))

func covering(h: int) -> bool:
	return bool(int(covers.get(seat,MoleClaw.NONE).get("hands",0)) & (1<<h))

func _own_claw(h: int) -> Variant:
	for row: Array in claws_told():
		if int(row[2])==seat and int(row[3])==h: return row
	return null

# Its price of 0.60 as a view tells Trion: 1000 to a point, and a point is 36.
const CLAW_COST := 17.0

# Whether a claw asked for now can start, as far as this seat can tell: then it stands at once. The worker
# still decides, and a claw it refuses holds this seat no longer than its answer takes (mole_claw.gd::heed).
func can_claw(h: int) -> bool:
	if latest==null or audience or not mole_claw or own_chip(h)!=SCORPION or cloaked() or covering(h): return false
	var body: Variant = _body_item(seat)
	if body!=null and ((int(body[2])&12)==12 or int(body[5][h])>=0): return false
	return latest.hands[h][4]==null and _own_claw(h)==null and _recovered(h)>=1.0 and float(latest.trion[0])>=CLAW_COST and not _inside_fixed()

func _worn_item(id: int) -> Variant:
	if latest == null: return null
	for item: Array in latest.fx:
		if item[0]=="worn" and int(item[1])==id: return item
	return null

# The hand whose rifle this seat is scoped on (-1: not scoped), as the worker has it.
func scope_hand() -> int:
	var body: Variant = _body_item(seat)
	return int(body[3]) if body != null and not audience else -1

# The start's item names every Shooter slot's tuning, and that the server takes a new one whole.
func offer_tuning(slots: Array) -> void:
	takes_tune = true
	for slot in 8:
		if not slots[slot] is Array or slots[slot].size()!=5: continue
		_loadout[slot] = slots[slot].map(func(n) -> int: return int(n))
		if tunings[slot]==null: tunings[slot] = _loadout[slot].duplicate()

# What this seat's view says of its selected Shooter slots and held cubes.
func _note_tunings(now: float) -> void:
	for h in 2:
		var hand: Array = latest.hands[h]
		var slot := h*4+int(hand[1])
		if int(hand[0]) in SHOOTER_ROUNDS and _own_form(h,int(hand[1]))==0 and hand.size()>8 and hand[8] is Array:
			tunings[slot] = hand[8].slice(0,5).map(func(n) -> int: return int(n))
			if _loadout[slot]==null: _loadout[slot] = tunings[slot].duplicate()
		var holding := false
		for item: Array in latest.fx:
			if _held_bank(item) and int(item[1])==seat and int(item[2])==h: holding = true
		if not holding: _formed.erase(h)
		elif not _formed.has(h) and tunings[slot]!=null: _formed[h] = tunings[slot]
	for slot: int in _asked.keys():
		if tunings[slot]==_asked[slot].values or now-float(_asked[slot].at)>1.0: _asked.erase(slot)

# The tuning a slot's next cube takes: the one just asked for until a view answers.
func next_tuning(slot: int) -> Variant:
	return _asked[slot].values if _asked.has(slot) else tunings[slot]

# Preset 1 is the loadout's setting; 2 and 3 are this PC's. Only a Hound's tracking is its own.
func _presets(slot: int, round_id: int) -> Array:
	var own: Array = _loadout[slot]
	var options := [own]
	for entry: Dictionary in presets.pair(agent,slot,own[4]):
		options.append(entry.allocation+[entry.pieces,entry.tracking if round_id==HOUND else own[4]])
	return options

# Which preset the slot stands on, 0 to 2, or -1 when it was set by hand.
func _preset(slot: int, round_id: int) -> int:
	var options := _presets(slot,round_id)
	var values: Array = next_tuning(slot)
	var last := int(_chosen.get(slot,-1))
	return last if last>=0 and options[last]==values else options.find(values)

func next_preset(h: int) -> void:
	if audience or _fusion()!=null: return
	var slot := h*4+_own_pick(h)
	if next_tuning(slot)==null: return
	var next := (_preset(slot,own_chip(h))+1)%3
	if _tune(slot,_presets(slot,own_chip(h))[next]): _chosen[slot] = next

func _tune(slot: int, values: Array) -> bool:
	if values!=next_tuning(slot):
		if not takes_tune:
			hud.notice(tr("This server keeps your loadout's bullets"),1.6)
			return false
		if not send_tune.is_valid() or not send_tune.call(slot,values): return false
		_asked[slot] = {"values":values.duplicate(),"at":Time.get_ticks_usec()/1000000.0}
	sound.play_cue("swap",0.5)
	return true

# This seat's own blade and scope selections: each hand's Kogetsu option (0 Senku or
# an ordinary cut, -1 and 1 Genyo's bends), Scorpion form and pinned mark.
func own_choices() -> Dictionary:
	var body: Variant = _body_item(seat)
	if body == null or body.size()<10: return {"bend":[0,0],"form":[0,0],"mark":[0,0],"pins":[]}
	return {"bend":body[7],"form":body[8],"mark":body[9],"pins":body[11] if body.size()>11 else []}

# The chip a physical hand of this seat has selected (the Rust round code).
func own_chip(h: int) -> int:
	if latest == null: return 0
	if switching.has(h): return CHIPS.find(fitting[_role(h,fitting.main_on_left)][int(switching[h].pick)])
	return int(latest.hands[h][0])

# Frozen `chameleon_hand` on this seat (main.gd:1398-1405): the crosshair keeps no marks.
func cloaked() -> bool:
	if latest == null or audience: return false
	var worn: Variant = _worn_item(seat)
	return worn != null and worn.size()>7 and int(worn[7])>=0

func _own_pick(h: int) -> int:
	return int(switching[h].pick) if switching.has(h) else int(latest.hands[h][1])

# Frozen main.gd::_can_tune: the hand holds a loose Shooter round.
func can_tune(h: int) -> bool:
	return latest != null and own_chip(h) in SHOOTER_ROUNDS and _own_form(h,_own_pick(h))==0

func usable_rifle(h: int) -> bool:
	var chip := own_chip(h)
	if chip not in RIFLES: return false
	var body: Variant = _body_item(seat)
	var lost := int(body[2]) if body!=null else 0
	if lost & (1<<h): return false
	if chip==8: return true
	var other := own_chip(1-h)
	var free := not (lost & (1<<(1-h))) and other not in [7,8,9,10,12] and _own_form(1-h,_own_pick(1-h))==0
	return free or (chip==7 and int(fitting.get("stats",{}).get("skill",6))>=9)

func holds_rifle() -> bool:
	return usable_rifle(0) or usable_rifle(1)

# Frozen main.gd::_has_hound_lock: whether a Hound in hand would lock on now, by the
# worker's own test (weapons.rs fire, composite.rs; frozen rank_armory.gd::seeking_contact).
# `chests`: the fighters this seat sees, by seat. The view carries no other: a fighter out of
# sight that frozen's signature seeking would find gives no mark here. Nor does it carry
# whether a Bagworm Tag's wearer is above its reserve, so a Tag counts as masking.
# A composite gun's recipe slots carry no settings to this seat, so it shows no mark.
# `eye`: the fighter under the crosshair (frozen main.gd:1456 `sight.target_id`), else -1.
func hound_lock(origin: Vector3, axis: Vector3, ctrl: bool, chests: Dictionary, geometry, eye := -1) -> bool:
	if latest == null or audience: return false
	# Frozen shoulder_camera.gd::_sight_hit: an ally under the crosshair is no target.
	if eye>=0 and _squad(eye)==_squad(seat): eye = -1
	var skill := float(fitting.get("stats",{}).get("skill",6))-6.0
	var spread := 1.0+0.60*skill/(absf(skill)+9.0)
	var fusion: Variant = _fusion()
	if fusion != null:
		# composite.rs: the main hand's round first; the Hound's settings decide.
		var main := 0 if fitting.main_on_left else 1
		var pair := [int(fusion[2]),int(fusion[3])]
		if HOUND not in pair: return false
		var tuning := _tuning(main if pair[0]==HOUND else 1-main)
		return tuning.size()>5 and int(tuning[4])!=0 and int(tuning[5])!=2 and _seeks(origin,axis,int(tuning[2]),false,spread,chests,geometry)
	var recipes: Array = fitting.get("gun_recipes",[[],[]])
	for h in 2:
		var tuning := _tuning(h)
		if own_chip(h)!=HOUND or tuning.size()<6: continue
		var gun := _own_form(h,_own_pick(h))!=0
		if gun and h<recipes.size() and recipes[h] is Array and recipes[h].size()==2: continue
		if not gun and (int(tuning[4])==0 or int(tuning[5])==2): continue
		# A loose Hound pressed with Ctrl locks by sight (frozen main.gd:1455-1456).
		if _seeks(origin,axis,int(tuning[2]),ctrl and not gun,spread,chests,geometry,eye): return true
	return false

func _tuning(h: int) -> Array:
	var hand: Array = latest.hands[h]
	var row: Array = hand[8] if hand.size()>8 and hand[8] is Array else []
	# A held cube keeps what it was formed with, and the row names the next one's.
	return _formed[h]+row.slice(5) if takes_tune and _formed.has(h) and row.size()>5 else row

# weapons.rs fire: a fighter of another squad within the Hound's sense and cone; by
# signature not one in Bagworm, by sight only one in the clear and, with an enemy under the
# crosshair (`eye`), only that one (frozen rank_armory.gd::seeking_contact 93-94).
func _seeks(origin: Vector3, axis: Vector3, sense: int, gaze: bool, spread: float, chests: Dictionary, geometry, eye := -1) -> bool:
	var reach := 34.0*(1.0+(sense-4)*0.125)
	var cone := cos(minf(deg_to_rad(24.0 if gaze else 46.0)*spread,PI))
	for id: int in chests:
		if _squad(id)==_squad(seat): continue
		if gaze and eye>=0 and id!=eye: continue
		var worn: Variant = _worn_item(id)
		if not gaze and worn != null and (int(worn[2])>=0 or int(worn[3])==1): continue
		var target: Vector3 = chests[id]
		var distance := origin.distance_to(target)
		if distance>reach or distance<0.001 or axis.dot(origin.direction_to(target))<cone: continue
		# Through window glass, as the worker's sight_clear and projectile_contact.
		if gaze and geometry.clear_length(origin,target,true)<distance-0.0005: continue
		return true
	return false

func _senku(actor: Dictionary, id: int, role: String, cut: Array, born: float) -> void:
	var heading: Vector2 = actor.get(role+"_cut_direction",actor.facing)
	var pitch: float = actor[role+"_cut_pitch"]
	var axis := Vector3(heading.x*cos(pitch),sin(pitch),heading.y*cos(pitch))
	var base := Vector3(actor.pos.x,float(actor.elevation)+1.16,actor.pos.y)
	var reach := float(cut[8])/1000.0
	actor[role+"_senku_tip"] = base+axis*reach
	var release := born+14.0*TICK
	if cut.size()==9: return # The worker has not released the extension yet.
	var tips := PackedVector3Array()
	base = point(cut.slice(9,12))
	for i in range(12,27,3): tips.append(point(cut.slice(i,i+3)))
	var tip := tips[2]
	actor[role+"_senku_tip"] = tip
	if actor.get(role+"_senku_release")==cut[0]: return
	actor[role+"_senku_release"] = cut[0]
	flashes.append({"kind":"senku","owner":id,"hand":role,"team":_squad(id),"edges":tips,
		"a":Vector2(base.x,base.z),"ay":base.y,"b":Vector2(tip.x,tip.z),"by":tip.y,
		"born":release,"until":release+0.19})

func _slash(actor: Dictionary, id: int, role: String, born: float) -> void:
	# combat.gd slash(): the sweep effect lasts 0.31 s from the cut's start.
	var direction: Vector2 = actor.get(role+"_cut_direction",actor.facing)
	var pitch: float = actor.get(role+"_cut_pitch",0.0)
	var base := Vector3(actor.pos.x,float(actor.elevation)+1.16,actor.pos.y)
	var tip := base+Vector3(direction.x*cos(pitch),sin(pitch),direction.y*cos(pitch))*BLADE_REACH
	flashes.append({"kind":"kogetsu","a":actor.pos,"b":Vector2(tip.x,tip.z),"ay":base.y,"by":tip.y,
		"team":id,"owner":id,"hand":role,"born":born,"until":born+SLASH_SECONDS})

# Whether a hand's stroke is an ordinary Kogetsu cut, the only one whose edge frozen carries
# to a jacket (arena_view.gd:530-541): its Senku, Genyo, paired cut and a swimmer's stroke
# never look for one (combat.gd:1753-1761). A stroke this seat started with Ctrl is none
# until the worker's cut row names its kind.
static func plain_cut(actor: Dictionary, role: String) -> bool:
	return actor.get(role,"")=="Kogetsu" and not actor.get(role+"_senku",false) and not actor.has(role+"_genyo_side") and not actor.has("paired_cut_at") and not actor.get("swimming",false) and not actor.has(role+"_cut_unnamed")

# Whether a blade's event at a time is of the stroke its hand shows now. The worker repeats
# an event for half a second (weapons.rs) and it is applied when it first arrives: one that
# arrives late may be of the stroke before.
static func _of_stroke(actor: Dictionary, role: String, at: float) -> bool:
	return at>=float(actor.get(role+"_cut_at",INF))

# Frozen combat.gd::shield_radius, by the worker's shape code (weapons.rs "guard").
static func _guard_radius(shape: int, scale: float) -> float:
	if shape==2: return 0.64
	if shape>=4: return 1.70 if shape==5 else 0.88*scale
	if shape==3: return 1.85
	return 1.55 if shape==1 else 0.72

# Whether a guard this seat is shown, the attacker's own aside, stands between a blade's
# start and the jacket it would reach, as frozen combat.gd::_guard_on_segment tests it
# (2744-2766): a panel whose width the line crosses, a sphere the line enters from outside
# (the engine's test finds an entry only). Left out: a panel's height, and a braced panel's
# own shape, taken as a sphere of its radius.
func guard_between(attacker: int, from: Vector3, to: Vector3) -> bool:
	if latest == null: return false
	for item: Array in latest.fx:
		if item[0]!="guard" or int(item[1])==attacker: continue
		var frame := _guard_frame(item)
		var center := frame.origin
		var shape := int(item[5])
		var radius := _guard_radius(shape,float(item[9])/1000.0 if item.size()>9 and shape>=4 else 1.0)
		if shape>=3:
			if not Geometry3D.segment_intersects_sphere(from,to,center,radius).is_empty(): return true
			continue
		var across := Vector2(frame.basis.x.x,frame.basis.x.z)*radius
		var middle := Vector2(center.x,center.z)
		if Geometry2D.segment_intersects_segment(Vector2(from.x,from.z),Vector2(to.x,to.z),middle-across,middle+across) != null: return true
	return false

func _rig_of(id: int):
	return owner_rig if id==seat else rigs.get(id)

# What made a round, a flash or a spark, whose color it takes (canon_effects.gd).
static func source(round_id: int, gun: bool) -> String:
	if gun: return "gun"
	if round_id in BLADES: return "blade"
	return RIFLE_CUES.get(round_id,"shooter")

# Whether an unseen or seen maker is of this seat's squad. An audience has none.
func _ours(maker: int) -> bool:
	return not audience and maker!=-1 and _squad(maker)==_squad(seat)

# The squad an effect belongs to. The worker names a maker this seat does not
# have in view by its squad alone, as -2 - squad, or by nothing at all (-1).
func _squad(owner: int) -> int:
	if owner < -1: return -2-owner
	return int(teams[owner]) if owner >= 0 and owner < teams.size() else owner

# This game's own: frozen shows a cloaked fighter one frame and not the next. A copy of its drawn
# body lights up for a moment instead, and goes from the feet up. The copy is a picture only: the
# body itself is hidden, and out of the views, exactly when it was before.
const VEIL_SECONDS := 0.36
const VEIL := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled, fog_disabled;
#include "res://battle_frontend/trion_cut.gdshaderinc"
uniform float through = 0.0;
uniform int kit_piece = -1;
uniform vec4 lost_limbs = vec4(0.0);
uniform sampler2D cutout : hint_default_white, repeat_disable, filter_linear_mipmap;
uniform float going = 1.0;
uniform float floor_y = 0.0;
varying vec3 place;
varying vec3 kit_vertex;
float grain(vec3 p) { return fract(sin(dot(floor(p*38.0),vec3(12.9898,78.233,37.719)))*43758.5453); }
void vertex() {
	VERTEX += NORMAL*0.006;
	place = (MODEL_MATRIX*vec4(VERTEX,1.0)).xyz;
	kit_vertex = vec3(UV2,COLOR.g);
}
void fragment() {
	if (texture(cutout,UV).a<0.18 || trion_edge(kit_vertex.xy,kit_vertex.z,kit_piece,lost_limbs)<0.0) { discard; }
	float edge = clamp(1.0-abs(dot(normalize(NORMAL),normalize(VIEW))),0.0,1.0);
	float height = (place.y-floor_y)/1.9;
	float front = through*1.35-0.15;
	float band = exp(-pow((height-front)/0.09,2.0));
	float left = smoothstep(front-0.12,front+0.12,height+0.10*(grain(place)-0.5));
	float body = mix(0.02,0.62,edge*edge*edge)*left*mix(0.6,1.0,going);
	ALBEDO = vec3(0.62,1.0,0.86)*(body+0.30*band*(0.4+0.6*edge))*(1.0-through*through);
}
"""
static var _veil_shader: Shader
var _veils: Array[Dictionary] = []  # {node, finishes, since, rig, from}
var _veiled := {}  # Fighter -> whether the view before drew it cloaked.
var _unveiling: Array[int] = []  # Rivals whose cloak came off: drawn once their rigs are posed.

func _veil(rig, going: bool, now: float) -> void:
	if not rig.actor.alive: return
	var node := Node3D.new()
	node.top_level = true
	add_child(node)
	if _veil_shader == null:
		_veil_shader = Shader.new()
		_veil_shader.code = VEIL
	var material := ShaderMaterial.new()
	material.shader = _veil_shader
	material.set_shader_parameter("going",1.0 if going else 0.0)
	material.set_shader_parameter("floor_y",float(rig.actor.elevation))
	var finishes: Array[ShaderMaterial] = [material]
	var lost: Vector4 = rig.rig.root.get_meta("lost_limbs",Vector4.ZERO)
	var parts: Array[Node] = [rig.rig.body]
	while not parts.is_empty():
		var part: Node = parts.pop_back()
		if part is Node3D and not part.visible: continue
		if part is MeshInstance3D and part.mesh and not part.is_in_group("contact_shadows"):
			var copy := MeshInstance3D.new()
			copy.mesh = part.mesh
			copy.skin = part.skin
			copy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			copy.layers = part.layers
			node.add_child(copy)
			copy.global_transform = part.global_transform
			var bones: Node = part.get_node_or_null(part.skeleton)
			if bones is Skeleton3D: copy.skeleton = copy.get_path_to(bones)
			for shape in part.get_blend_shape_count(): copy.set_blend_shape_value(shape,part.get_blend_shape_value(shape))
			# What is cut from the body is cut from the copy, by the surface it is cut on (bailout.gd).
			for index in part.mesh.get_surface_count():
				var painted: Material = part.get_active_material(index)
				var piece: Variant = painted.get_shader_parameter("piece") if painted is ShaderMaterial else null
				var card: Variant = painted.get_shader_parameter("illustration") if painted is ShaderMaterial else null
				var finish := material
				if card is Texture2D or (piece is int and lost!=Vector4.ZERO):
					finish = material.duplicate()
					finishes.append(finish)
					if card is Texture2D: finish.set_shader_parameter("cutout",card)
					if piece is int:
						finish.set_shader_parameter("kit_piece",piece)
						finish.set_shader_parameter("lost_limbs",lost)
				copy.set_surface_override_material(index,finish)
		parts.append_array(part.get_children())
	_veils.append({"node":node,"finishes":finishes,"since":now,"rig":rig,"from":rig.pictured})

# The seat's own cloak, and everyone's in a recording, show in `worn`; a rival's is told by its event.
func _draw_veils(now: float) -> void:
	for id: int in range(teams.size()):
		var rig = _rig_of(id)
		if rig == null: continue
		var cloaked: bool = rig.actor.has("chameleon_hand")
		if _veiled.has(id) and _veiled[id]!=cloaked:
			_veil(rig,cloaked,now)
			_unveiling.erase(id)
		_veiled[id] = cloaked
	for id in _unveiling:
		var rig = _rig_of(id)
		if rig: _veil(rig,false,now)
	_unveiling.clear()
	for veil: Dictionary in _veils.duplicate():
		var through: float = (now-float(veil.since))/VEIL_SECONDS
		if through>=1.0 or through<0.0:
			veil.node.queue_free()
			_veils.erase(veil)
			continue
		for finish: ShaderMaterial in veil.finishes: finish.set_shader_parameter("through",through)
		# A fighter still drawn, or this seat's own, carries it along; one gone from view leaves it.
		if is_instance_valid(veil.rig) and veil.rig.visible: veil.node.position = veil.rig.pictured-veil.from

func _event(item: Array, now: float) -> void:
	# ["event", kind, owner, hand, round, pos, tick, target, part, damage]
	var kind: String = item[1]
	var owner := int(item[2])
	var h := int(item[3])
	var round_id := int(item[4])
	var at := point(item[5])
	var born := clock_of(int(item[6]))
	var rig = _rig_of(owner)
	var role := _role(h,fitting.get("main_on_left",false) if _own(owner) else false)
	var guess: Dictionary = predicted.get(h,{}) if _own(owner) else {}
	var gun: String = FORMS[int(item[11])] if item.size()>11 and int(item[11]) in range(1,FORMS.size()) else ""
	var cue := ""
	match kind:
		# Frozen combat.gd::_mark_hit: the worker's notice of this seat's first mark on a
		# fighter, seen or not; it carries no place. The personal sound, as main.gd plays it to the living.
		"starmaker_mark":
			if _own(owner) and _mark_of(item)==2 and owner_rig.actor.alive: sound.play_cue("starmaker",PERSONAL)
		"discharge":
			if owner>=0 and (not gun.is_empty() or RIFLE_CUES.has(round_id)):
				var launch := {"owner":owner,"hand":role,"origin":at,"cube":false}
				if not gun.is_empty(): launch.gun = gun
				_launches = _launches.filter(func(shot: Dictionary) -> bool: return int(shot.tick)>int(item[6])-60)
				_launches.append({"launch":launch,"tick":int(item[6]),"round":round_id,"rounds":0})
			var confirmed := false
			if _own(owner) and (not gun.is_empty() or RIFLE_CUES.has(round_id)):
				var degrees: float = RIFLE_KICK[round_id] if gun.is_empty() else GUN_KICK[gun]
				_kicks.append({"born":born,"tick":int(item[6]),"degrees":degrees})
				if gun.is_empty():
					confirmed = guess.get("cue","")==RIFLE_CUES[round_id] and not guess.get("heard",false)
			var pair: Array = [int(item[12]),int(item[13])] if item.size()>13 else [0,0]
			var layer := ""
			if pair[0] in SHOOTER_ROUNDS and pair[1] in SHOOTER_ROUNDS:
				layer = "fusion_%s_%s"%[CHIPS[pair[0]].to_lower(),CHIPS[pair[1]].to_lower()]
			elif round_id in SHOOTER_ROUNDS:
				layer = CHIPS[round_id].to_lower()
			if _own(owner) and not gun.is_empty():
				var recipe: Array = fitting.get("gun_recipes",[[],[]])[h]
				if gun=="Assault Rifle" and _confirm_rifle(h,int(item[6]),layer,now): return
				var recovery := _gun_recovery(gun,round_id,recipe)
				rifle_ready[h] = maxf(rifle_ready.get(h,-INF),born+recovery)
				confirmed = guess.get("cue","")==GUN_REPORTS[gun] and not guess.get("heard",false)
			if round_id not in BLADES and rig and not confirmed:
				var facing: Vector2 = rig.actor.facing
				# Frozen combat.gd: Ibis's flash lasts 0.18 s, the others 0.14.
				flashes.append({"kind":"discharge","owner":owner,"hand":role,"team":_squad(owner),"a":Vector2(at.x,at.z),
					"b":Vector2(at.x,at.z)+facing,"ay":at.y,"by":at.y,"born":born,"until":born+(0.18 if round_id==IBIS else DISCHARGE_SECONDS),
					"source":source(round_id,not gun.is_empty())})
				if not gun.is_empty(): flashes.back().gun = gun
				# The hand fields frozen combat.gd sets at a use: a gun or rifle recoils
				# from `_rifle_at`; a loose round's arm follows its cast.
				if not gun.is_empty() or RIFLE_CUES.has(round_id): rig.actor[role+"_rifle_at"] = born
				elif round_id in SHOOTER_ROUNDS:
					rig.actor[role+"_cast_at"] = born
					rig.actor[role+"_cast_direction"] = Vector3(facing.x,0,facing.y)
			if item.size()>14 and int(item[14])==1: sound.play_at("lead_fire",at)
			if not gun.is_empty():
				cue = GUN_REPORTS[gun]
				if layer!="" and layer!="asteroid": sound.play_at("gun_"+layer,at)
			elif not layer.is_empty(): cue = layer
			elif RIFLE_CUES.has(round_id): cue = RIFLE_CUES[round_id]
			if not _own(owner) and round_id not in BLADES and rig:
				# A witnessed cast drives the arm, as the owner's use count would.
				seen_uses[owner][h] += 1
				_witness_wait(owner,h,round_id,gun,pair,_light_time(born))
		"form": cue = "cube_form"
		"composite_ready": cue = "composite_ready"
		# Frozen shooter_formation.gd::scatter: the pieces placed at the reticle.
		"scatter": cue = "cube_scatter"
		# The stroke's own report, named as frozen's cue (combat.gd, scorpion_mantis.gd).
		"kogetsu","senku","genyo","scorpion","raygust","mantis": cue = kind
		# A Mole Claw, where it runs, where its exit is fixed and where the blade comes out.
		"claw_run": cue = "scorpion_step"
		"claw_ring": cue = "scorpion_brace"
		"claw_out": cue = "scorpion"
		# A boost of either form, the shield's too, which shows no cut (melee.rs: a guard's stroke
		# keeps none): its push is left out of the rig's stride as the blade's is (_fighter).
		"thruster":
			if rig: rig.actor.boost_until = born+0.23
			cue = kind
		# Frozen combat.gd::toggle_ray_guard, at the muzzle for everyone in earshot. The owner heard its press already.
		"raygust_mode":
			if not _own(owner): cue = kind
		"hit","body_hit":
			var blade := round_id in BLADES
			# Only the worker can identify a witnessed victim. A concealed
			# contact has no target and must not give the shooter feedback.
			var target := int(item[7])
			if owner_rig.actor.alive and int(item[9])>0:
				if _own(owner) and target>=0 and target!=seat: _hit_landed(target,[h,int(item[6])],_mark_of(item))
				# A contact this seat saw on a fighter it cannot name gets no hit feedback, but frozen shows "MARKED"
				# where the impact shows; the mark already shows that fighter to the squad (its radar), so it tells no more.
				elif _own(owner) and target<0: _mark_attached(_mark_of(item))
				elif _own(target): _hit_taken(rig.actor.pos if rig else Vector2(at.x,at.z),rig!=null)
			cue = "blade_hit" if blade else "body"
			_impact(item,at,born,"body",blade,role,owner)
			var victim = _rig_of(int(item[7]))
			if victim:
				victim.actor.impact_damage = float(victim.actor.get("impact_damage",0.0))+float(item[9])/100.0
				if rig: victim.actor.hit_from = rig.actor.pos
				victim.actor.hit_cut_stage = int(rig.actor.get(role+"_cut_stage",-1)) if blade and rig else -1
				# Frozen battle.gd:1606: the hand that cut, which the struck rig reads with the stage.
				victim.actor.hit_cut_left = h==0
			if round_id==KOGETSU and rig and plain_cut(rig.actor,role) and _of_stroke(rig.actor,role,born):
				# Even at the contact beat a moving edge can hit outside the
				# assist lane. Fitting it there would snap the hand sideways.
				var cut: Array = cuts.get("%d:%d"%[owner,h],[])
				var centered := not cut.is_empty() and int(item[6])-int(cut[0])==JACKET_TICK
				if centered and victim:
					var heading: Vector2 = rig.actor.get(role+"_cut_direction",rig.actor.facing)
					var lane := Vector2(victim.actor.pos)-Vector2(rig.actor.pos)
					centered = absf(heading.cross(lane))<=JACKET_HALF_WIDTH
				if centered and int(rig.actor.get(role+"_cut_stage",0))>0:
					rig.actor[role+"_cut_hit_at"] = rig.actor[role+"_cut_at"]
				rig.actor[role+"_cut_target"] = target if centered else -1
				rig.actor[role+"_cut_part"] = "torso" if str(item[8]).is_empty() else str(item[8])
				rig.actor[role+"_cut_settled"] = true
		"impact":
			cue = "contact_wood" if str(item[8])=="wood" else "cover"
			_impact(item,at,born,"cover",round_id in BLADES,role,owner)
		"parry":
			# Frozen combat.gd::_raygust_block: Raygust's own edge stops it whole.
			cue = "guard"
			_impact(item,at,born,"guard",round_id in BLADES,role,owner)
			if _own(owner) and owner_rig.actor.alive: hud.show_result("BLOCKED")
		"pad_break","wire_snag": cue = kind
		"guard","guard_break":
			cue = kind
			if _own(owner) and owner_rig.actor.alive:
				hud.show_result("GUARD BROKEN" if kind=="guard_break" else "BLOCKED")
				if kind=="guard_break": _broke = [h,int(item[6])]
			_impact(item,at,born,"guard",round_id in BLADES,role,owner,kind=="guard_break")
			# The edge stopped on the panel: it met no jacket.
			if round_id in BLADES and rig and _of_stroke(rig.actor,role,born):
				rig.actor[role+"_cut_target"] = -1
				rig.actor[role+"_cut_settled"] = true
		"meteor_blast":
			# Frozen combat.gd::_explode: the blast's picture and its report.
			cue = "meteor_blast"
			# A Meteor's direct Starmaker hit marks too; its caster is told (frozen combat.gd::_mark_hit).
			if _own(owner): _mark_attached(_mark_of(item))
			if item.size()>10 and float(item[10])>0.0:
				# What it stands on, so its fire ends softly there and not in a straight cut.
				var ground: float = support.call(at,0.5) if support.is_valid() else -1000.0
				flashes.append({"kind":"meteor_blast","a":Vector2(at.x,at.z),"b":Vector2(at.x,at.z),"ay":at.y,"by":at.y,
					"team":_squad(owner),"radius":float(item[10])/1000.0,"ground":ground,"born":born,"until":born+effects.BLAST_SECONDS})
		"shield_raise":
			cue = "shield"
			for guard: Array in latest.fx:
				if guard[0]=="guard" and int(guard[1])==owner and int(guard[2])==h and int(guard[5])>=4: cue = "shield_fixed"
		# Frozen combat.gd: the cloth going on or off; a weight sticking.
		"cloth_toggle": cue = kind
		"lead_attach":
			cue = kind
			if _own(owner) and owner_rig.actor.alive: hud.show_result("WEIGHT ATTACHED" if int(item[7])>=0 else "WEIGHT ON COVER")
		# Frozen's personal sound for the cloak going on or off.
		"chameleon":
			if _own(owner): sound.play_cue("chameleon",PERSONAL)
			elif rig and not _veiled.get(owner,false) and not rig.actor.has("chameleon_hand"):
				if int(item[11])==1: _veil(rig,true,now)
				elif int(item[11])==2 and not _unveiling.has(owner): _unveiling.append(owner)
		# A pad thrown from, or set (the worker names both "grasshopper"; a set pad's
		# own sound is the one frozen calls pad_set, heard where the pad stands).
		"grasshopper":
			cue = "grasshopper"
			for pad: Array in latest.fx:
				if pad[0]=="spad" and point(pad[2]).distance_to(at)<0.3: cue = "pad_set"
		# Spider: the cast's own sound at the hand, and its pin 0.215 s later where it lands.
		"web_cast":
			if rig: sound.play_at("spider",Vector3(rig.actor.pos.x,float(rig.actor.elevation)+1.16,rig.actor.pos.y))
			cues.append({"kind":"pin","at":born+SPIDER_ATTACH_SECONDS,"pos":at})
			if _own(owner):
				var waiting: bool = latest.fx.any(func(pin: Array) -> bool: return pin[0]=="anchor" and int(pin[1])==seat)
				hud.notice(tr("First anchor set  /  Place the other end" if waiting else "Wire linked"),1.6)
		# The second point did not hold and the first is given up: shown, not said.
		"web_snap":
			if _own(owner):
				if hud.message.text==tr("First anchor set  /  Place the other end"): hud.notice("",0.0)
				hud.wire_snapped()
		"shield_lower": cue = "shield_lower"
		# Escudo raised, broken, or gone with what it stood on (frozen combat.gd).
		"escudo","escudo_break","escudo_drop":
			cue = kind
			if kind=="escudo" and _own(owner): hud.notice(tr("Escudo raised"),1.6)
		# A fighter falls or leaves while play goes on (frozen battle.gd::_bail_out): its
		# body departs and the cue plays there. Named only to seats that saw it go.
		"bailout","withdrew":
			cue = "bailout"
			# The owner's current view supersedes a repeated effect from before a return.
			if rig and (owner!=seat or audience or teams.size()==2): rig.depart(kind=="withdrew")
		# Practice: this seat's own fighter has landed again.
		"transfer":
			if owner==seat and audience: owner_rig.restore()
		# Frozen battle.voluntary_bail_out shows this notice for 2.4 seconds.
		"bailout_refused":
			if owner==seat: hud.notice(tr("Bailout blocked: enemy within 60 m"),2.4)
		# Frozen main.gd's notices for Ctrl+J, 1.5 seconds each.
		"radar_on":
			if owner==seat: hud.notice(tr("Personal radar on"),1.5)
		"radar_off":
			if owner==seat: hud.notice(tr("Personal radar off · Receive only"),1.5)
		"radar_refused":
			if owner==seat: hud.notice(tr("Insufficient trion for radar scan"),1.5)
		"radar_scan":
			if owner==seat: hud.notice(tr("Radar · Fine scan shared"),1.5)
		"radar_scan_off":
			if owner==seat: hud.notice(tr("Personal radar off · Ctrl+J to enable"),1.5)
	# The owner already heard a predicted press for this hand.
	if not guess.is_empty() and guess.get("cue","")==cue and not guess.get("heard",false):
		guess.heard = true
		return
	if not cue.is_empty(): sound.play_at(cue,at)

# Frozen main.gd::_on_hit and reticle.gd: what the shooter is told of a contact, over a pierced guard too.
# `mark` is what the worker says this hit did with Starmaker (`_mark_of`).
func _hit_landed(target: int, shot: Array, mark := 0) -> void:
	if _squad(target)==_squad(seat):
		hud.show_result("FRIENDLY FIRE")
		return
	hud.show_result("HIT")
	sound.play_cue("confirm",0.59)
	# Frozen combat.gd: the hit, then its mark, then a pierced guard's notice, which the reticle keeps.
	_mark_attached(mark)
	if shot==_broke: hud.show_result("GUARD BROKEN + HIT")

# The worker sends a Starmaker hit's mark to its caster alone, as the event's last
# field: 1 a mark attached, 2 it was the squad's first on the fighter (its sound comes as its own notice).
static func _mark_of(item: Array) -> int:
	return int(item[14]) if item.size()>14 else 0

# Frozen combat.gd::_mark_hit and main.gd::_on_shot_result: "MARKED" on each mark whose impact this seat sees.
func _mark_attached(mark: int) -> void:
	if mark > 0: hud.show_result("MARKED")

# The side it came from: the attacker, if this seat sees one, or the side of the body it met.
func _hit_taken(from: Vector2, seen: bool) -> void:
	sound.play_cue("incoming",0.91)
	# Of one it doesn't see it knows the side alone, whatever way it walks: a place far off on that side.
	var toward := from-Vector2(owner_rig.actor.pos) if seen else Vector2(owner_rig.actor.pos).direction_to(from)*500.0
	var front: Vector2 = owner_rig.actor.facing
	hud.struck(Vector2(toward.dot(Vector2(-front.y,front.x)),-toward.dot(front)))

func _impact(item: Array, at: Vector3, born: float, contact: String, blade: bool, role: String, owner: int, broken := false) -> void:
	var rig = _rig_of(owner)
	var from := at
	if rig: from = Vector3(rig.actor.pos.x,float(rig.actor.elevation)+1.16,rig.actor.pos.y)
	var flash := {"kind":"impact","contact":contact,"a":Vector2(at.x,at.z),"b":Vector2(at.x,at.z),"ay":at.y,"by":at.y,
		"direction":from.direction_to(at) if not from.is_equal_approx(at) else Vector3.FORWARD,"team":_squad(owner),
		"born":born,"until":born+(0.14 if blade else (0.42 if broken else 0.24)),"guard_broken":broken,
		"source":source(int(item[4]),item.size()>11 and int(item[11])>0)}
	if blade and rig:
		flash.blade_hand = role
		flash.attacker = owner
	flashes.append(flash)

# After the rigs are posed: frozen arena_view.sync() -> draw_effects().
func draw(now: float) -> void:
	if latest == null or not effects: return
	_draw_veils(now)
	var fx: Array = []
	var keep: Array[Dictionary] = []
	for flash in flashes:
		if now>float(flash.until): continue
		keep.append(flash)
		if now<float(flash.born): continue
		var item := flash.duplicate()
		item.t = clampf((now-float(flash.born))/(float(flash.until)-float(flash.born)),0.0,1.0)
		fx.append(item)
	flashes = keep
	var banks := {}
	var planted: Array = []
	_read_rounds()
	var place := 0
	for item: Array in latest.fx:
		if (item[0]=="guard" or _held_bank(item)) and _own(int(item[1])) and switching.has(int(item[2])): continue
		match item[0]:
			"shot":
				# Meteor adds the interception radius, edge (both mm) and launch form.
				var one: Dictionary = _rounds[place]
				var flown := _flown(one,now)
				place += 1
				var head := point(item[3])+flown
				var tail := point(item[4])+flown
				var flight := _launch_of(one)
				if not flight.is_empty():
					# A view can first state a round metres out. It is still drawn from the barrel on,
					# and is where the worker has it a tenth of a second later.
					var gone: float = head.distance_to(flight.launch.origin)
					if not flight.has("since"):
						flight.since = now
						flight.behind = maxf(0.0,gone-maxf(0.3,one.pace*TICK))
					var behind: float = flight.behind*clampf(1.0-(now-flight.since)/LAUNCH_CATCH_UP,0.0,1.0)
					# The tail stays at the muzzle until the streak has its length.
					var stated := point(item[3]).distance_to(point(item[4]))
					var whole := stated>=point(item[3]).distance_to(flight.launch.origin)-0.05
					head -= one.along*behind
					tail = head-one.along*minf(1.55 if whole else stated,gone-behind)
				var direction := tail.direction_to(head) if not tail.is_equal_approx(head) else Vector3.FORWARD
				var a := head-direction*0.48
				var trail := {"kind":CHIPS[int(item[2])].to_lower(),"a":Vector2(a.x,a.z),"b":Vector2(head.x,head.z),
					"ay":a.y,"by":head.y,"team":_squad(int(item[1])),"trail":PackedVector3Array([head,tail]),"locked":false,
					"source":source(int(item[2]),item.size()>7 and int(item[7])>0)}
				if int(item[2])==METEOR:
					trail.cube_edge = float(item[6])/1000.0 if item.size()>6 else 0.31
					trail.weighted = item.size()>5 and int(item[5])==0
					# A trail from the worker is already in the world: without that word the original asks
					# the launch for its muzzle, and the round is not drawn at all.
					if item.size()>7 and int(item[7])==5: trail.launch = {"gun":"Grenade Gun","world_origin":true}
				else: trail.weighted = item.size()>6 and int(item[6])==1  # Lead Bullet (weapons.rs)
				if not flight.is_empty(): trail.launch = flight.launch
				fx.append(trail)
			"bank":
				# ["bank", owner, hand, round, edge, first piece, offsets, planted, weighted, carried]
				var first := _bank_first(item,now)
				var pieces := []
				for offset: Array in item[6]:
					pieces.append({"pos":first+point(offset),"edge":float(item[4])/1000.0,"spent":false})
				var cube := {"pieces":pieces,"basis":Basis.from_euler(Vector3(0.23,0.44,-0.12)),"weighted":item.size()>8 and int(item[8])==1}
				# A cube placed and left stands on its own, whoever made it (frozen planted_meteors).
				if not _held_bank(item): planted.append(cube)
				else: banks[Vector2i(int(item[1]),int(item[2]))] = cube
			"guard":
				var frame := _guard_frame(item)
				var center := frame.origin
				var normal := -Vector2(frame.basis.z.x,frame.basis.z.z)
				# The panel's shape (weapons.rs): 0 a panel, 1 wide, 2 a Raygust, 3 the sphere,
				# 4 braced, 5 braced and wide; a braced panel also states its vertical scale.
				var shape := int(item[5])
				var wide := shape in [1,3,5]
				var fixed := shape>=4
				var scale := float(item[9])/1000.0 if item.size()>9 and fixed else 1.0
				var radius := _guard_radius(shape,scale)
				if shape==2:
					var carrier = _rig_of(int(item[1]))
					if carrier and carrier.actor.alive:
						var direction := Vector3(normal.x,0,normal.y).normalized()
						load("res://battle_frontend/trigger_props.gd").seat_raygust(carrier.rig,int(item[2]),center,direction)
				fx.append({"kind":"shield","a":Vector2(center.x,center.z),"b":Vector2(center.x,center.z)+normal,
					"ay":center.y,"by":center.y,"team":_squad(int(item[1])),"radius":radius,"wide":wide,
					"fixed":fixed,"fixed_scale":scale,"sphere":shape==3,"raygust":shape==2,"age":maxf(0.0,now-clock_of(int(item[6]))),
					# The opponent's guard reserve is private (-1); draw its panel as charged.
					"charge":float(item[8])/1000.0 if int(item[8])>=0 else 1.0,"remaining":clock_of(int(item[7]))-now})
			"pad":
				# A Grasshopper launch (frozen combat.gd::get_visuals): ["pad", fighter, origin,
				# through, brace, direction], drawn from where it was pressed to the fighter.
				var rider = _rig_of(int(item[1]))
				if rider:
					var origin := point(item[2])
					var through := float(item[3])/1000.0
					fx.append({"kind":"grasshopper","a":Vector2(origin.x,origin.z),"b":Vector2(rider.actor.pos),"owner":int(item[1]),
						"lift":4.0*through*(1.0-through),"brace":float(item[4])/1000.0,"t":through,"direction":Vector2(item[5][0],item[5][1])/1000.0,
						"ay":origin.y+0.11,"by":float(rider.actor.elevation)+0.11,"team":_squad(int(item[1]))})
			"spad":
				# A placed pad (frozen shared_pad.gd): ["spad", owner, centre, normal, expiry].
				var middle := point(item[2])
				var normal := (Vector3(item[3][0],item[3][2],item[3][1])/1000.0).normalized()
				var right := Vector3.UP.cross(normal).normalized()
				fx.append({"kind":"shared_pad","owner":int(item[1]),"team":_squad(int(item[1])),"frame":Transform3D(Basis(right,normal.cross(right),normal),middle),
					"normal":normal,"a":Vector2(middle.x,middle.z),"ay":middle.y,"b":Vector2(middle.x,middle.z),"by":middle.y,"t":0.22})
			"escudo":
				# Frozen combat.gd::get_visuals: the panel itself, at the height it has grown to.
				# The effects draw one older than 0.16 s as 2 m along the pose's Y axis.
				var pose := _escudo_pose(item)
				var drawn := maxf(0.03,_escudo_drawn(item,pose,now))
				pose.origin += pose.basis.y*(drawn-_escudo_height(item))*0.5
				pose.basis.y *= drawn/ESCUDO_HEIGHT
				fx.append({"kind":"escudo","world":pose,"rise":drawn/ESCUDO_HEIGHT,"team":_squad(int(item[1])),"a":Vector2(pose.origin.x,pose.origin.z),"b":Vector2(pose.origin.x,pose.origin.z),
					"ay":pose.origin.y,"by":pose.origin.y,"age":maxf(0.16,now-clock_of(int(item[6])))})
			"anchor":
				# Spider (frozen combat.gd `anchors`, `wires`): a pending anchor's pin, and a wire
				# drawn out from its second pin.
				var pin := point(item[2])
				fx.append({"kind":"anchor","a":Vector2(pin.x,pin.z),"b":Vector2(pin.x,pin.z),"ay":pin.y,"by":pin.y,"team":_squad(int(item[1])),
					"own":_ours(int(item[1])),"age":maxf(0.0,now-clock_of(int(item[3])))})
			"wire":
				var from := point(item[2])
				var to := point(item[3])
				fx.append({"kind":"spider","a":Vector2(from.x,from.z),"ay":from.y,"b":Vector2(to.x,to.z),"by":to.y,"owner":int(item[1]),
					"team":_squad(int(item[1])),"own":_ours(int(item[1])),"age":maxf(0.0,now-clock_of(int(item[4])))})
			"worn":
				# Lead's weights on a fighter (frozen combat.gd::get_visuals `lead_weight`), at
				# the part each sticks to.
				var rig = _rig_of(int(item[1]))
				if rig:
					for weight: Array in item[5]:
						var spot: Vector3 = WEIGHT_SPOTS[clampi(int(weight[0]),0,5)]
						var facing: Vector2 = rig.actor.facing
						var side := Vector2(-facing.y,facing.x)*spot.x+facing*spot.z
						var at := Vector2(rig.actor.pos)+side
						fx.append({"kind":"lead_weight","a":at,"b":at,"ay":float(rig.actor.elevation)+spot.y,"by":float(rig.actor.elevation)+spot.y,
							"team":1-int(item[1]),"mass":float(weight[1])/1000.0})
	_predicted_guard(now,fx)
	for i in range(cues.size()-1,-1,-1):
		if now>=float(cues[i].at):
			sound.play_at(cues[i].kind,cues[i].get("pos",owner_rig.rig.root.global_position+Vector3.UP*1.16))
			cues.remove_at(i)
	var at := float(latest.tick)+(now-rounds_at)/TICK
	var models := {seat:owner_rig.rig}
	_draw_forms(seat,owner_rig,at)
	for id in rigs:
		models[id] = rigs[id].rig
		_draw_forms(id,rigs[id],at)
	_draw_light(now)
	claws.draw(claws_told(),int(latest.tick),at)
	effects.draw_effects(fx,models,banks,planted)

# A rival's claw keeps its hand from its blade on, once that is out or stopped: before, it can still be given up
# and its hand is ready sooner. This seat's own hands follow its ring (_recovered).
func _draw_light(now: float) -> void:
	for row: Array in claw_rows:
		if int(row[4])>=MoleClaw.OUT and int(row[7])<=int(latest.tick) and not _own(int(row[2])): light.rest(int(row[2]),int(row[3]),_light_time(clock_of(int(row[7]))),MoleClaw.RECOVERY)
	if audience: now = int(latest.tick)*TICK+now-rounds_at
	light.show(seat,owner_rig,now,int(latest.tick))
	for id: int in rigs: light.show(id,rigs[id],now,int(latest.tick))

# A recording can be held, so its openings run on its own ticks and not on this machine's clock.
func _light_time(at: float) -> float:
	return int(latest.tick)*TICK+at-received_at if audience else at

# What a witnessed shot tells of the hand that fired it: its weapon's own wait, as anyone can know it.
func _witness_wait(id: int, h: int, round_id: int, gun: String, pair: Array, born: float) -> void:
	var recipe := pair.filter(func(chip: int) -> bool: return chip>0).map(func(chip: int) -> String: return CHIPS[chip])
	if gun!="":
		light.rest(id,h,born,_gun_recovery(gun,round_id,recipe if recipe.size()==2 else []))
		return
	var wait := float(RIFLE_RECOVERY.get(round_id,CUBE_RECOVERY.get(round_id,0.0)))
	for chip: int in pair: wait = maxf(wait,float(CUBE_RECOVERY.get(chip,0.0)))
	# A composite takes both hands.
	for hand: int in ([0,1] if recipe.size()==2 else [h]): light.rest(id,hand,born,wait)

# What 0.2.0's Scorpion adds to a posed rig: its other blades and the covers. A Scorpion that covers a wound or
# runs as a claw is not in the hand.
func _draw_forms(id: int, rig, at: float) -> void:
	var casts: Variant = rig.actor.get("scorpion_casts")
	var cover: Dictionary = covers.get(id,MoleClaw.NONE)
	var hands := int(cover.get("hands",0))
	for row: Array in claws_told():
		if int(row[2])==id and int(row[3]) in [0,1]: hands |= 1<<int(row[3])
	for h in 2:
		if hands & (1<<h): rig.rig.scorpions[h].hide()
	if not forms.has(id):
		if (casts==null or (casts[0]==null and casts[1]==null)) and cover.is_empty(): return
		forms[id] = Forms.new(rig.rig)
	for h in 2:
		var cut: Variant = casts[h] if casts!=null else null
		if cut==null: forms[id].still(h)
		else: forms[id].cut(h,cut,Vector3(rig.actor.pos.x,float(rig.actor.elevation)+1.16-rig.muzzle_drop(),rig.actor.pos.y),(at-float(cut[0]))*TICK)
	forms[id].dress(cover.get("parts",MoleClaw.NONE),at)

# One frame of every effect any Trigger can draw, in front of the owner and behind the
# transfer panel: this renderer builds a program at its first draw, which stalls both seats
# that see it. An effect with a shader of its own (trigger_effects.gd) belongs in this list.
# Built all in one frame they hold a new PC's window for seconds, so each call adds the next
# few, and returns whether more are left. The earlier ones stay until clear(): one frame was not
# enough for the driver, and the first Kogetsu ribbon then took 38 ms to draw in play.
const WARM_EACH := 3
var warmed := 0

func warm(now: float) -> bool:
	var actor: Dictionary = owner_rig.actor
	var forward := Vector2(actor.facing).normalized()
	var at := Vector3(actor.pos.x,float(actor.elevation)+1.16,actor.pos.y)+Vector3(forward.x,0,forward.y)*3.0
	var flat := Vector2(at.x,at.z)
	var fx: Array = []
	for wide in [false,true]:
		fx.append({"kind":"shield","a":flat,"b":flat-forward,"ay":at.y,"by":at.y,"team":seat,"radius":1.55 if wide else 0.72,
			"wide":wide,"fixed":false,"sphere":false,"raygust":false,"age":0.05,"charge":1.0,"remaining":0.3})
	fx.append({"kind":"shield","a":flat,"b":flat-forward,"ay":at.y,"by":at.y,"team":seat,"radius":0.88,
		"wide":false,"fixed":true,"fixed_scale":1.0,"sphere":false,"raygust":false,"age":0.05,"charge":1.0,"remaining":0.3})
	var tail := at-Vector3(forward.x,0,forward.y)*1.5
	for round_kind in ["asteroid","meteor","ibis"]:
		# cube_edge: frozen draws a Meteor round in flight as its cube (trigger_effects.gd::
		# _projectile), at the edge combat.gd:485 gives it: trigger_catalog.gd CUBE_EDGE, for trion 6.
		fx.append({"kind":round_kind,"a":Vector2(tail.x,tail.z),"b":flat,"ay":at.y,"by":at.y,"team":seat,
			"trail":PackedVector3Array([at,tail]),"locked":false,"cube_edge":0.31})
	fx.append({"kind":"meteor_blast","a":flat,"b":flat,"ay":at.y,"by":at.y,"team":seat,"radius":3.0,"born":now,"until":now+0.48,"t":0.5})
	for role in ["main","sub"]:
		fx.append({"kind":"discharge","owner":seat,"hand":role,"team":seat,"a":actor.pos,"b":actor.pos+forward,
			"ay":at.y,"by":at.y,"born":now,"until":now+DISCHARGE_SECONDS,"t":0.5})
		fx.append({"kind":"kogetsu","a":actor.pos,"b":flat,"ay":at.y,"by":at.y,"team":seat,"owner":seat,"hand":role,
			"born":now,"until":now+SLASH_SECONDS,"t":0.5})
	for contact in ["body","cover","guard"]:
		for broken in [false,true]:
			fx.append({"kind":"impact","contact":contact,"a":flat,"b":flat,"ay":at.y,"by":at.y,"direction":Vector3.FORWARD,
				"team":seat,"born":now,"until":now+0.24,"t":0.5,"guard_broken":broken})
	fx.append({"kind":"impact","contact":"body","a":flat,"b":flat,"ay":at.y,"by":at.y,"direction":Vector3.FORWARD,
		"team":seat,"born":now,"until":now+0.14,"t":0.5,"guard_broken":false,"blade_hand":"main","attacker":seat})
	fx.append({"kind":"shield","a":flat,"b":flat-forward,"ay":at.y,"by":at.y,"team":seat,"radius":0.88,
		"wide":false,"fixed":false,"sphere":true,"raygust":false,"age":0.05,"charge":1.0,"remaining":0.3})
	fx.append({"kind":"shield","a":flat,"b":flat-forward,"ay":at.y,"by":at.y,"team":seat,"radius":0.72,
		"wide":false,"fixed":false,"sphere":false,"raygust":true,"age":0.05,"charge":1.0,"remaining":0.3})
	fx.append({"kind":"lead_weight","a":flat,"b":flat,"ay":at.y,"by":at.y,"team":seat,"mass":1.0})
	fx.append({"kind":"lead_film","a":flat,"b":flat,"ay":at.y,"by":at.y,"team":seat,"radius":0.4,"normal":-Vector3(forward.x,0,forward.y)})
	fx.append({"kind":"escudo","world":Transform3D(Basis.IDENTITY,at),"a":flat,"b":flat,"ay":at.y,"by":at.y,"team":seat,"age":0.2})
	fx.append({"kind":"shared_pad","owner":seat,"team":seat,"frame":Transform3D(Basis.IDENTITY,at),"normal":Vector3.BACK,
		"a":flat,"b":flat,"ay":at.y,"by":at.y,"t":0.22})
	fx.append({"kind":"mantis","owner":seat,"team":seat,"a":flat,"b":flat,"ay":at.y,"by":at.y,
		"points":PackedVector3Array([tail,tail.lerp(at,0.5)+Vector3.UP*0.1,at])})
	var banks := {}
	for weighted in [false,true]:
		banks[Vector2i(seat,int(weighted))] = {"pieces":[{"pos":at,"edge":0.27,"spent":false}],
			"basis":Basis.from_euler(Vector3(0.23,0.44,-0.12)),"weighted":weighted}
	warmed += WARM_EACH
	var share := fx.slice(0,warmed)
	var more := warmed<fx.size()
	effects.draw_effects(share,{seat:owner_rig.rig},{} if more else banks)
	if more: return true
	warmed = 0
	_veil(owner_rig,true,now)
	for finish: ShaderMaterial in _veils.back().finishes: finish.set_shader_parameter("through",0.3)
	guide.course.clear_surfaces()
	guide.course.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for corner: Vector3 in [Vector3.ZERO,Vector3.UP*0.1,Vector3.RIGHT*0.1]:
		guide.course.surface_set_color(Color.WHITE)
		guide.course.surface_add_vertex(at+corner)
	guide.course.surface_end()
	guide.show()
	claws.warm(at)
	return false

func clear() -> void:
	effects.draw_effects([],{seat:owner_rig.rig},{})
	for veil in _veils: veil.node.queue_free()
	_veils.clear()
	guide.hide()
	claws.rewind()

func _fixed_selected(h: int) -> bool:
	if own_chip(h)!=SHIELD: return false
	var body: Variant = _body_item(seat)
	return body!=null and body.size()>10 and int(body[10][h])==2

func _inside_fixed() -> bool:
	for item: Array in latest.fx:
		if item[0]!="guard" or int(item[5])<4: continue
		if int(item[1])==seat:
			var h := int(item[2])
			if hand_held[h] and own_chip(h)==SHIELD: return true
			continue
		var vertical := float(item[9])/1000.0
		var radius := _guard_radius(int(item[5]),vertical)
		var middle: Vector3 = owner_rig.contact_joints()[9]
		var local := (middle-point(item[3]))/Vector3(radius,vertical,radius)
		var inside := true
		for plane: Plane in effects.FixedShape.planes:
			if plane.distance_to(local)>0.00001:
				inside = false
				break
		if inside: return true
	return false

# A release or slot change ends prediction. Keep already played reports for
# the worker's 30-tick event window, including two in flight on a 160 ms link.
func _pending_reports(h: int, now: float) -> Array:
	var reports: Array = _rifle_reports[h]
	while not reports.is_empty() and now-float(reports.front().at)>30*TICK:
		reports.pop_front()
	return reports

func _confirm_rifle(h: int, tick: int, layer: String, now: float) -> bool:
	var reports := _pending_reports(h,now)
	for pending: Dictionary in reports:
		if tick>=int(pending.tick) and int(latest.hands[h][2])>=int(pending.uses) and layer==pending.layer:
			reports.erase(pending)
			return true
	return false

# weapon_rules::profile and composite_profile. The other hand can change
# options during a hold. The HUD gives usable points in thousandths.
func _rifle_cost(h: int, chip: int, recipe: Array) -> float:
	const CAST := [0.0,1.1,1.65,1.5,4.8]
	if not recipe.is_empty():
		return (CAST[CHIPS.find(recipe[0])]+CAST[CHIPS.find(recipe[1])])*0.65
	var option := own_chip(1-h)
	return CAST[chip]*0.65+(1.5 if option==5 else (0.75 if option==6 else 0.0))

func _repeat_rifle(h: int, now: float, press := false) -> void:
	var burst: Dictionary = _bursts[h]
	if not owner_rig.actor.alive or _own_pick(h)!=burst.pick or own_chip(h)!=burst.chip:
		_bursts.erase(h)
		return
	var hand: Array = latest.hands[h]
	var ahead := int(burst.uses)-int(hand[2])
	# If the worker already fired, the event carries the pose and report.
	# If the hold is interrupted, resume only after another confirmed use.
	if ahead<0:
		burst.uses = int(hand[2])
		burst.due = now+float(burst.step)
		return
	if now+0.000001<float(burst.due): return
	var body: Variant = _body_item(seat)
	var worn: Variant = _worn_item(seat)
	var chip := int(burst.chip)
	var recipe: Array = burst.recipe
	var cost := _rifle_cost(h,chip,recipe)*(ahead+1)
	if hand.size()>7 and int(hand[7])!=2: cost += 0.85
	if ahead>1 or (not press and now-received_at>15*TICK) or float(latest.trion[0])*0.036<cost \
			or (body!=null and int(body[2]) & (1<<h)) or (worn!=null and worn.size()>7 and int(worn[7])>=0) \
			or _inside_fixed() or (hand_held[1-h] and _fixed_selected(1-h)):
		if press and _inside_fixed(): hud.notice(tr("Can't attack inside Fixed Shield"),1.2)
		burst.due = INF
		return
	# Advance the original clock, never the arrival clock. Skip missed
	# frames rather than playing a backlog of shots after a stall.
	burst.due = float(burst.due)+float(burst.step)
	if burst.due<=now: burst.due = now+float(burst.step)
	burst.uses += 1
	var role := _role(h,fitting.main_on_left)
	var actor: Dictionary = owner_rig.actor
	var layer: String = CHIPS[chip].to_lower() if recipe.is_empty() else "fusion_%s_%s"%[recipe[0].to_lower(),recipe[1].to_lower()]
	predicted[h] = {"kind":CHIPS[chip],"at":now,"uses":burst.uses,"cue":""}
	_pending_reports(h,now).append({"uses":burst.uses,"layer":layer,"at":now,"tick":int(latest.tick)})
	actor[role+"_rifle_at"] = now
	flashes.append({"kind":"discharge","owner":seat,"hand":role,"team":_squad(seat),"a":actor.pos,"b":actor.pos+actor.facing,
		"ay":float(actor.elevation)+1.16,"by":float(actor.elevation)+1.16,"born":now,"until":now+DISCHARGE_SECONDS,"gun":"Assault Rifle","source":"gun"})
	var at := Vector3(actor.pos.x,float(actor.elevation)+1.16,actor.pos.y)
	if layer!="asteroid": sound.play_at("gun_"+layer,at)
	sound.play_at(GUN_REPORTS["Assault Rifle"],at)
	rifle_ready[h] = now+float(burst.step)+2*TICK

# The owner's press: start its own pose and cue on this frame.
func local_press(h: int, alternate: bool, aim: Vector3, now: float) -> void:
	if latest == null: return
	_bursts.erase(h)
	# Frozen combat.gd::fire: cloaked, only the cloak's own hand acts.
	var wearing: Variant = _worn_item(seat)
	if wearing != null and wearing.size()>7 and int(wearing[7])>=0:
		if int(wearing[7])!=h: hud.notice(tr("Turn off Chameleon to use another Trigger"),1.6)
		return
	var hand: Array = latest.hands[h]
	var role := _role(h,fitting.main_on_left)
	var chip := int(hand[0])
	var pick := int(hand[1])
	if switching.has(h):
		pick = int(switching[h].pick)
		chip = CHIPS.find(fitting[role][pick])
	if chip in SHOOTER_ROUNDS and FORMS[_own_form(h,pick)]=="Assault Rifle":
		var recipe: Array = fitting.get("gun_recipes",[[],[]])[h]
		if alternate and not recipe.is_empty(): return
		var step := ceilf(_gun_recovery("Assault Rifle",chip,recipe)/TICK)*TICK
		_bursts[h] = {"chip":chip,"pick":pick,"step":step,"due":maxf(now,rifle_ready.get(h,-INF)),
			"uses":int(hand[2]),"recipe":recipe}
		_repeat_rifle(h,now,true)
		return
	if chip in SHOOTER_ROUNDS or RIFLE_CUES.has(chip) or chip in BLADES:
		if _inside_fixed():
			hud.notice(tr("Can't attack inside Fixed Shield"),1.2)
			return
		# While the other hand is trying to brace, wait for an actual discharge.
		# A failed raise (airborne, broken) still lets the worker accept a shot.
		if hand_held[1-h] and _fixed_selected(1-h): return
	var actor: Dictionary = owner_rig.actor
	match chip:
		KOGETSU:
			var cut: Variant = hand[4]
			var last_at: float = actor.get(role+"_cut_at",-INF)
			var stage := int(actor.get(role+"_cut_stage",0))
			var ready_at: float = last_at+float(BLADE_RECOVERY[stage]) if not is_inf(last_at) else -INF
			if cut is Array and cut.size()>=8 and int(cut[6])==1: ready_at = last_at+1.12
			if now<ready_at: return
			predicted[h] = {"kind":"Kogetsu","at":now,"uses":int(hand[2])+1,"cue":"" if alternate else "kogetsu","alternate":alternate}
			actor[role+"_use"] = int(hand[2])+1
			actor[role+"_trigger"] = "Kogetsu"
			actor[role+"_cut_at"] = now
			actor[role+"_cut_stage"] = (stage+1)%3 if now<=ready_at+BLADE_LINK_GRACE else 0
			# Frozen combat.gd::slash (1165-1166): a new stroke has met nobody yet.
			actor[role+"_cut_target"] = -1
			actor[role+"_cut_part"] = "torso"
			actor.erase(role+"_cut_settled")
			# The worker names the stroke's kind in its cut row. A plain press is an ordinary
			# cut (melee.rs::blade_act), so the kind of the stroke before no longer holds;
			# with Ctrl it may be Senku or Genyo, and plain_cut waits for the row.
			actor[role+"_senku"] = false
			actor.erase(role+"_senku_tip")
			actor.erase(role+"_genyo_side")
			if alternate: actor[role+"_cut_unnamed"] = true
			else: actor.erase(role+"_cut_unnamed")
			var flat := Vector2(aim.x,aim.z)
			if not flat.is_zero_approx(): actor[role+"_cut_direction"] = flat.normalized()
			actor[role+"_cut_pitch"] = atan2(aim.y,flat.length())
			owner_rig.rig.swing_ages[role] = 0.0
			shown_uses["%d:%d"%[seat,h]] = int(hand[2])+1
			if not alternate:
				_slash(actor,seat,role,now)
				cues.append({"kind":"kogetsu","at":now+SWEEP_SECONDS,"hand":h})
		ASTEROID, VIPER, HOUND, METEOR:
			if _own_form(h,pick)>0:
				var gun: String = FORMS[_own_form(h,pick)]
				var recipe: Array = fitting.get("gun_recipes",[[],[]])[h]
				if alternate and not recipe.is_empty(): return
				if now<float(rifle_ready.get(h,-INF)): return
				rifle_ready[h] = now+_gun_recovery(gun,chip,recipe)+2.0*TICK
				var report: String = GUN_REPORTS[gun]
				predicted[h] = {"kind":CHIPS[chip],"at":now,"uses":int(hand[2])+1,"cue":report}
				actor[role+"_rifle_at"] = now
				flashes.append({"kind":"discharge","owner":seat,"hand":role,"team":seat,"a":actor.pos,"b":actor.pos+actor.facing,
					"ay":float(actor.elevation)+1.16,"by":float(actor.elevation)+1.16,"born":now,"until":now+DISCHARGE_SECONDS,"gun":gun,"source":"gun"})
				sound.play_at(report,owner_rig.rig.root.global_position+Vector3.UP*1.16)
			elif _tap_waits(alternate):
				# Nothing happens at this press in frozen either: the tap forms, releases
				# or joins a composite when the worker has timed it.
				return
			else:
				# A loose Shooter round: the first press forms its cube, the next discharges it.
				var cube := false
				for item: Array in latest.fx:
					if _held_bank(item) and int(item[1])==seat and int(item[2])==h: cube = true
				if cube:
					var report: String = CHIPS[chip].to_lower()
					predicted[h] = {"kind":CHIPS[chip],"at":now,"uses":int(hand[2])+1,"cue":report}
					flashes.append({"kind":"discharge","owner":seat,"hand":role,"team":seat,"a":actor.pos,"b":actor.pos+actor.facing,
						"ay":float(actor.elevation)+1.16,"by":float(actor.elevation)+1.16,"born":now,"until":now+DISCHARGE_SECONDS,"source":"shooter"})
					sound.play_at(report,owner_rig.rig.root.global_position+Vector3.UP*1.16)
				else:
					predicted[h] = {"kind":CHIPS[chip],"at":now,"uses":int(hand[2]),"cue":"cube_form"}
					actor[role+"_cube_pose"] = Vector2(now,INF)
					cube_since["%d:%d"%[seat,h]] = now
					sound.play_at("cube_form",owner_rig.rig.root.global_position+Vector3.UP*1.16)
		IBIS:
			# One round a press, then the rifle's recovery. The worker decides whether it flew.
			if now<float(rifle_ready.get(h,-INF)): return
			rifle_ready[h] = now+IBIS_COOLDOWN+2.0*TICK  # Two ticks spare: never a report for a round the worker is not yet ready to fire.
			predicted[h] = {"kind":"Ibis","at":now,"uses":int(hand[2])+1,"cue":"ibis"}
			actor[role+"_rifle_at"] = now
			flashes.append({"kind":"discharge","owner":seat,"hand":role,"team":seat,"a":actor.pos,"b":actor.pos+actor.facing,
				"ay":float(actor.elevation)+1.16,"by":float(actor.elevation)+1.16,"born":now,"until":now+0.18,"source":"ibis"})
			sound.play_at("ibis",owner_rig.rig.root.global_position+Vector3.UP*1.16)
		SHIELD:
			predicted[h] = {"kind":"Shield","at":now,"uses":int(hand[2])+1,"cue":"shield","wide":alternate,"aim":aim}
			sound.play_at("shield",owner_rig.rig.root.global_position+Vector3.UP*1.16)

# Selection is free. The worker checks formation cost on use.
func local_cycle(h: int, now: float, row := -1) -> void:
	if latest == null: return
	var wearing: Variant = _worn_item(seat)
	if wearing != null and wearing.size()>7 and int(wearing[7])>=0 and int(wearing[7])!=h: return
	var body: Variant = _body_item(seat)
	var lost: bool = body != null and (int(body[2]) & (1<<h))!=0
	var bank: Array = fitting[_role(h,fitting.main_on_left)]
	var current := _own_pick(h)
	# A shortcut addresses one row, including gaps. Only Q/E skip unusable rows.
	for offset in range(1,4 if row<0 else 2):
		var pick := (current+offset)%4 if row<0 else row+int(row>=current)
		var chip: String = bank[pick]
		if chip.is_empty() or chip in ["Senku","Genyo","Thruster"]: continue
		if lost and (CHIPS.find(chip) in [7,8,9,10,12] or _own_form(h,pick)!=0): continue
		if hud.tuning_hand==h: hud.close_tuning()
		predicted.erase(h)
		_bursts.erase(h)
		var role := _role(h,fitting.main_on_left)
		flashes = flashes.filter(func(f): return f.get("owner")!=seat or f.get("hand")!=role or f.kind not in ["kogetsu","senku"])
		cues = cues.filter(func(c): return c.get("hand",-1)!=h)
		switching[h] = {"pick":pick,"at":now}
		sound.play_cue("swap",0.75)
		return

# Until the worker's panel arrives, show the guard the press is raising.
func _predicted_guard(now: float, fx: Array) -> void:
	for h: int in predicted.keys():
		var guess: Dictionary = predicted[h]
		if guess.kind!="Shield" or now-float(guess.at)>GUARD_SECONDS or _fixed_selected(h): continue
		var role := _role(h,fitting.main_on_left)
		var confirmed := false
		for item: Array in latest.fx:
			if item[0]=="guard" and int(item[1])==seat and int(item[2])==h: confirmed = true
		if confirmed: continue
		var actor: Dictionary = owner_rig.actor
		var aim: Vector3 = guess.aim
		var normal := Vector2(aim.x,aim.z).normalized()
		if hand_held[h] or normal.is_zero_approx(): normal = actor.facing
		elif _released_panels.has(h): normal = _released_panels[h].bearing
		var other: String = actor.get("sub" if role=="main" else "main","")
		var side := (0.40 if h==1 else -0.40) if other=="Kogetsu" else 0.0
		var center: Vector2 = actor.pos+normal*0.92+Vector2(-normal.y,normal.x)*side
		var y := float(actor.elevation)+1.16
		fx.append({"kind":"shield","a":center,"b":center+normal,"ay":y,"by":y,"team":seat,
			"radius":1.55 if guess.wide else 0.72,"wide":guess.wide,"fixed":false,"sphere":false,"raygust":false,
			"age":now-float(guess.at),"charge":float(latest.trion[2])/1000.0,"remaining":GUARD_SECONDS-(now-float(guess.at))})

# What the HUD reads, as the worker's own view states it. A hand's panel values
# (hands[h][8]: shares, pieces, tracking, pattern, route, waves, placed, course)
# belong to its selected slot.
func _hud_state() -> Dictionary:
	var slots := []
	var picks := []
	var prepared := [false,false]
	var waves := [false,false]
	var formations := []
	var held := [0,0]
	for h in 2:
		var bank: Array = fitting[_role(h,fitting.main_on_left)]
		var selected := int(latest.hands[h][1])
		var tuning: Array = latest.hands[h][8] if latest.hands[h].size()>8 and latest.hands[h][8] is Array else []
		# The held cube's pieces still to fire (frozen main.gd:1539-1540 `_pending`).
		if tuning.size()>11: held[h] = int(tuning[11])
		for pick in bank.size():
			var slot := {"round":CHIPS.find(bank[pick]),"form":_own_form(h,pick)}
			if pick==selected and tuning.size()>=10:
				slot.merge({"shares":tuning.slice(0,3),"pieces":tuning[3],"tracking":tuning[4],"pattern":tuning[5],"path":tuning[6]})
				slot.path_name = _route_name(h*4+pick,int(tuning[6]))
				var place := _route_place(h*4+pick,int(tuning[6]))
				slot.merge({"path_place":place.x,"path_count":place.y})
				waves[h] = int(tuning[7])==1
			slots.append(slot)
		# A passive Tag occupies its whole bank even in a later slot.
		picks.append(bank.find("Bagworm Tag") if "Bagworm Tag" in bank else selected)
		for item: Array in latest.fx:
			if _held_bank(item) and int(item[1])==seat and int(item[2])==h:
				prepared[h] = true
				formations.append({"hand":h,"scattered":tuning.size()>=10 and int(tuning[8])==1})
	var body: Variant = _body_item(seat)
	var worn: Variant = _worn_item(seat)
	var coat := int(worn[2]) if worn != null else -1
	var cloak := int(worn[7]) if worn != null and worn.size()>7 else -1
	var masked: bool = worn != null and (int(worn[8])==1 if worn.size()>8 else cloak<0 and (coat>=0 or int(worn[3])==1))
	# This seat's Shield panels (weapons.rs shapes 1 and 5 are wide; an eleventh value
	# names the ally it is cast onto). A Raygust's (shape 2) is not a Shield's.
	var wide := [false,false]
	var ally := [false,false]
	for item: Array in latest.fx:
		if item[0]=="guard" and int(item[1])==seat and int(item[2]) in [0,1] and int(item[5])!=2:
			wide[int(item[2])] = int(item[5]) in [1,5]
			ally[int(item[2])] = item.size()>10
	var actor: Dictionary = owner_rig.actor
	var wounds: Array = latest.trion.slice(4) if latest.trion.size()>6 else [0,0,0]
	# The ticks before the Shield may rise again (frozen main.gd:1556 `guard_delay`), at 60 Hz.
	var guard_delay := float(latest.trion[7])/60.0 if latest.trion.size()>7 else 0.0
	var recovery := [0,1].map(_recovered)
	var fusion: Variant = _fusion_state()
	_mixed = maxf(CUBE_RECOVERY[fusion.first],CUBE_RECOVERY[fusion.second]) if fusion!=null else 0.0
	for h in 2:
		# Lead Bullet and Starmaker wait with the hand whose rounds they join.
		if CHIPS[own_chip(h)] in ["Lead Bullet","Starmaker"] and own_chip(1-h) in SHOOTER_ROUNDS: recovery[h] = recovery[1-h]
	return {"display_name":call_sign,"tuned":[0,1].map(_tuned),"recovery":recovery,"pending":float(wounds[0])/1000.0,"wounded":float(wounds[1])/1000.0,"wound_total":float(wounds[2])/1000.0,
		"lost":actor.lost_limbs,"supports":actor.get("scorpion_supports",{}),"rolls":actor.get("scorpion_rolls",false),
		"standing":actor.get("alive",true),"alt":[0,1].map(func(h: int) -> bool: return hand_held[h] and hand_alt[h]),
		"swimming":actor.get("swimming",false),"skill":int(fitting.get("stats",{}).get("skill",6)),
		"genyo":[0,1].map(func(h: int) -> bool: return "Genyo" in fitting[_role(h,fitting.main_on_left)]),
		"senku":[0,1].map(func(h: int) -> bool: return "Senku" in fitting[_role(h,fitting.main_on_left)]),
		"bends":body[7] if body != null and body.size()>8 else [0,0],
		"blade_forms":_shown_forms(body[8] if body != null and body.size()>8 else [0,0]),
		"mole_claw":mole_claw,"claw_ready":[0,1].map(func(h: int) -> bool: return actor.get("grounded",true) and not actor.get("swimming",false) and can_claw(h)),"covers":[covering(0),covering(1)],"claws":[_clawing(0),_clawing(1)],"leaking":actor.get("leaking",false),
		"guard_wide":wide,"guard_ally":ally,
		"holding_guard":[0,1].any(func(h: int) -> bool: return hand_held[h] and own_chip(h)==SHIELD),
		"trion_points":float(latest.trion[0])/1000.0,"trion_available":float(latest.trion[1])/1000.0,
		"coat_hand":coat,"cloak_hand":cloak,"masked":masked,
		"shields":body[10] if body != null and body.size()>10 else [0,0],
		"ray":body[6] if body != null and body.size()>6 else [0,0],
		"guard_charge":float(latest.trion[2])/1000.0,"guard_broken":int(latest.trion[3])==1,
		"guard_delay":guard_delay,"held_pieces":held,
		"main_on_left":fitting.main_on_left,"selected":picks,"slots":slots,"fusion":fusion,
		"prepared":prepared,"waves":waves,"formations":formations,"scope_hand":scope_hand()}

# With the aim picking the shape, one that a single view tells would only flicker beside the crosshair.
func _shown_forms(told: Array) -> Array:
	if not mole_claw: return told
	for h in 2:
		if int(told[h])==int(steady_forms[h]): _forms_left[h] = -1
		elif _forms_left[h]<0: _forms_left[h] = int(latest.tick)
		elif int(latest.tick)!=_forms_left[h]:
			steady_forms[h] = int(told[h])
			_forms_left[h] = -1
	return steady_forms

# A Shooter hand's next cube for its picture: its values, and which preset they are.
func _tuned(h: int) -> Variant:
	if not can_tune(h): return null
	var slot := h*4+_own_pick(h)
	var values: Variant = next_tuning(slot)
	if values==null: return null
	return {"shares":Vector3i(values[0],values[1],values[2]),"pieces":values[3],"tracking":values[4],"preset":_preset(slot,own_chip(h))+1}

# How far a hand is through the wait of its last use, 1 when it may act. The server alone knows
# the exact tick; this repeats its times from the uses it confirms, and from a press until then.
func _recovered(h: int) -> float:
	var now := Time.get_ticks_usec()/1000000.0
	var uses := int(latest.hands[h][2])
	var guess: Dictionary = predicted.get(h,{})
	var ahead: bool = not guess.is_empty() and int(guess.uses)>uses and now-float(guess.at)<0.5
	if ahead: uses = int(guess.uses)
	var cut: Variant = latest.hands[h][4]
	if not ahead and own_chip(h) in BLADES and cut is Array and cut.size()>7:
		# The stroke's own row names its start and its kind.
		recovering[h] = Vector2(clock_of(int(cut[0])),_recovery(h,cut))
	elif _uses_shown[h]>=0 and uses>_uses_shown[h]:
		var wait := maxf(_recovery(h,null),_mixed)
		# A gun's stream would only make the ring flicker.
		recovering[h] = Vector2(float(guess.at) if ahead else received_at,wait) if wait>=0.25 else Vector2.ZERO
	elif uses<_uses_shown[h]: recovering[h] = Vector2.ZERO # The worker took no such use.
	_uses_shown[h] = uses
	# A claw's hand waits from its blade on, or a moment after one that was given up.
	var claw: Variant = _own_claw(h)
	if claw!=null:
		claw_ends[h] = int(claw[7])
		recovering[h] = Vector2(clock_of(int(claw[7])) if int(claw[7])>0 else now,MoleClaw.RECOVERY)
	elif claw_ends[h]>=0:
		if claw_ends[h]==0 or claw_ends[h]>int(latest.tick): recovering[h] = Vector2(clock_of(int(latest.tick)-3),MoleClaw.CANCELLED)
		claw_ends[h] = -1
	if own_chip(h)==SCORPION and not ahead: _heed_ready(h,now)
	var last: Vector2 = recovering[h]
	if own_chip(h) in BLADES: light.stroke(seat,h,last.x,last.y,int(cut[6]) if cut is Array and cut.size()>7 else 0)
	else: light.rest(seat,h,last.x,last.y)
	return clampf((now-last.x)/last.y,0.0,1.0) if last.y>0.0 else 1.0

# The worker's own word on when a Scorpion hand is ready, over what its uses let expect: a claw given up, or a blade
# broken on a guard. A view's effects can come in parts, so one that lies ahead holds a little longer.
func _heed_ready(h: int, now: float) -> void:
	var ready: int = readies[h]
	if ready==0: return
	var age := int(latest.tick)-readies_told
	if age<0 or age>3 or (age>0 and ready<=int(latest.tick)): return
	var ends := clock_of(ready)
	var last: Vector2 = recovering[h]
	if ends<=now: recovering[h] = Vector2.ZERO
	elif last.x>=ends or last.x+last.y<=now: recovering[h] = Vector2(now,ends-now)
	else: recovering[h].y = ends-last.x

func _clawing(h: int) -> bool:
	return claws.own.has(h) or _own_claw(h)!=null

func _recovery(h: int, cut: Variant) -> float:
	var chip := own_chip(h)
	var gun := _own_form(h,_own_pick(h))
	if gun>0:
		var recipes: Array = fitting.get("gun_recipes",[[],[]])
		return _gun_recovery(FORMS[gun],chip,recipes[h] if h<recipes.size() else [])
	if cut is Array: return _cut_wait(cut)
	if chip==KOGETSU: return BLADE_RECOVERY[0]
	return float(CUBE_RECOVERY.get(chip,RIFLE_RECOVERY.get(chip,0.0)))

static func _cut_wait(cut: Array) -> float:
	var move := int(cut[6])
	if move==3 and int(cut[7])>=10: return 0.49
	return float(CUT_RECOVERY.get(move,BLADE_RECOVERY[clampi(int(cut[1]),0,2)]))

func _fusion_state() -> Variant:
	var item: Variant = _fusion()
	if item == null: return null
	return {"first":int(item[2]),"second":int(item[3]),"ready":int(item[4])==1,"remaining_ticks":int(item[5])}

# Frozen main.gd::_composite_hud: the composite's name, progress and time left; or
# a composite gun's line; or, with a loose Shooter free in each hand, how to compose.
func _composite_hud(state: Dictionary) -> void:
	var Composite := preload("res://client/fitting_composite.gd")
	var role := [_role(0,fitting.main_on_left),_role(1,fitting.main_on_left)]
	var chip := [CHIPS[int(latest.hands[0][0])],CHIPS[int(latest.hands[1][0])]]
	var main := role.find("main")
	var item: Variant = _fusion()
	if item != null:
		var total := maxf(1.0,float(item[6])) if item.size()>6 else 1.0
		state.composite_label = Composite.label(CHIPS[int(item[2])],CHIPS[int(item[3])])
		state.composite_progress = 1.0-float(item[5])/total
		state.composite_remaining = float(item[5])*TICK
		return
	var hints := PackedStringArray()
	var recipes: Array = fitting.get("gun_recipes",[[],[]])
	for h in 2:
		var recipe: Array = recipes[h] if h<recipes.size() else []
		if recipe.size()!=2 or _own_form(h,int(latest.hands[h][1]))==0: continue
		var button := "LMB" if h==0 else "RMB"
		hints.append("%s  %s"%[button,Composite.label(recipe[0],recipe[1])])
	if not hints.is_empty():
		state.composite_hint = "\n".join(hints)
	elif _tap_waits(false):
		state.composite_label = Composite.label(chip[main],chip[1-main])
		state.composite_hint = "Hold LMB + RMB to compose"
		# composite_bullets.gd::seconds.
		var skill := int(fitting.get("stats",{}).get("skill",6))
		state.composite_remaining = 1.25+0.75*pow(0.66,skill-9) if skill>9 else 2.0*pow(30.0,(9.0-maxi(1,skill))/4.0)

# The worker lists a slot's routes with its default first; the HUD names the one in use.
func _route_name(slot: int, index: int) -> String:
	var saved: Array = fitting.get("viper_paths",[])
	if slot>=saved.size() or not saved[slot] is Array or saved[slot].is_empty(): return str(index+1)
	var entry: Variant = saved[slot][_route_place(slot,index).x]
	return str(entry.get("name",index+1)) if entry is Dictionary else str(index+1)

# The worker's route `index` as frozen ui.viper_paths counts it: its place in the slot's
# saved list, and the list's length. With none saved frozen has its one default route.
func _route_place(slot: int, index: int) -> Vector2i:
	var saved: Array = fitting.get("viper_paths",[])
	if slot>=saved.size() or not saved[slot] is Array or saved[slot].is_empty(): return Vector2i(0,1)
	var entries: Array = saved[slot]
	var first := 0
	for i in entries.size():
		if entries[i] is Dictionary and entries[i].get("default",false): first = i
	return Vector2i((index+first)%entries.size(),entries.size())

# Frozen main.gd's notices when Z, C (or with Ctrl) turn a blade: the Kogetsu option,
# the Scorpion form, Raygust's blade or shield. The worker's state is what is named.
var shown_choices := {}
const PERSONAL := 0.60 # Frozen main.gd::_on_personal_sound.
func _choice_notices() -> void:
	var body: Variant = _body_item(seat)
	if body == null or body.size()<10: return
	var now := {"bend":body[7],"form":body[8],"ray":body[6],"shield":body[10] if body.size()>10 else [0,0]}
	if not shown_choices.is_empty():
		for h in 2:
			var side := tr("Left" if h==0 else "Right")
			if int(now.bend[h])!=int(shown_choices.bend[h]) and own_chip(h)==KOGETSU:
				hud.notice(tr("%s Kogetsu · %s")%[side,tr(["Genyo L","Senku","Genyo R"][clampi(int(now.bend[h]),-1,1)+1])],1.6)
				sound.play_cue("swap",0.5)
			# With 0.2.0's Scorpion the aim picks the shape, and the crosshair tells it.
			if not mole_claw and int(now.form[h])!=int(shown_choices.form[h]) and own_chip(h)==SCORPION:
				# Frozen main.gd:730: the Scorpion's Straight has its own word in Japanese.
				var form := clampi(int(now.form[h]),0,2)
				hud.notice(tr("%s Scorpion · %s")%[side,tr("Straight","scorpion") if form==0 else tr(["Straight","Split","Fan"][form])],1.6)
				sound.play_cue("swap",0.5)
			if int(now.shield[h])!=int(shown_choices.shield[h]) and own_chip(h)==SHIELD:
				# Frozen main.gd and combat.gd::toggle_fixed.
				var setting := int(now.shield[h])
				var was := int(shown_choices.shield[h])
				hud.notice(tr(["Shield follows aim" if was==2 else "Panel · Hold Ctrl to widen","Sphere · Widest coverage, weakest guard","Fixed Shield · release to move or attack"][clampi(setting,0,2)]),1.6)
				sound.play_cue("swap",PERSONAL if setting==2 or was==2 else 0.5)
			if int(now.ray[h])!=int(shown_choices.ray[h]) and own_chip(h)==RAYGUST:
				hud.notice(tr("Raygust · Shield") if int(now.ray[h])==1 else tr("Raygust · Blade"),1.6)
				# Frozen combat.gd::toggle_ray_guard: heard where the blade is, not beside the ear.
				var feet: Vector2 = owner_rig.actor.pos
				sound.play_at("raygust_mode",Vector3(feet.x,float(owner_rig.actor.elevation)+1.16,feet.y))
	shown_choices = now

# Populate the initial readouts and visible gear without applying events,
# playing cues or advancing the live view under the transfer screen.
func stage_owner(frame: Dictionary) -> void:
	var saved = latest
	latest = frame
	_note_tunings(received_at)
	_dress(owner_rig,frame.hands,fitting.main_on_left)
	var state := _hud_state()
	_composite_hud(state)
	hud.read_state(state,0,japanese,FORMS,CHIPS)
	latest = saved

func _read_hud() -> void:
	_choice_notices()
	_note_tunings(Time.get_ticks_usec()/1000000.0)
	var state := _hud_state()
	_composite_hud(state)
	if not switching.has(hud.tuning_hand): hud.check_tuning(state,state.selected)
	hud.read_state(state,0,japanese,FORMS,CHIPS)

# Ctrl+Z or Ctrl+C held on a loose Shooter hand: its triangle.
func open_panel(h: int) -> void:
	if latest == null or audience: return
	var state := _hud_state()
	state.selected[h] = _own_pick(h)
	if state.tuned[h]!=null and hud.open_tuning(state,state.selected,h): sound.play_cue("swap",0.5)

func close_panel(apply: bool) -> void:
	var h := panel_hand()
	if h<0: return
	hud.close_tuning()
	if not apply: return
	var slot := h*4+_own_pick(h)
	var values := [hud.editor.shares.x,hud.editor.shares.y,hud.editor.shares.z,hud.editor.pieces,next_tuning(slot)[4]]
	if values==next_tuning(slot): return
	if _tune(slot,values): _chosen.erase(slot)

func panel_hand() -> int:
	return int(hud.tuning_hand) if latest != null and not audience else -1

# The key was sent: frozen's "swap" cue, but not for a scatter, which needs a formed cube.
func panel_pressed(index: int) -> void:
	if index!=4: sound.play_cue("swap",0.42)

# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

# What changed from one desk page to the next, for the map to show and the desk to sound, and when a call on a
# contact still counts. It reads the squad's own page and nothing else, so it can tell no more than the page does.

const EARLY := 2.5        # A call this many seconds before they meet is on the beat.
const REPORT := 4.0       # Seconds a report stays on a fighter's radar.
const FIGHT := 3.0        # Seconds a hit, given or taken, keeps a teammate in a fight.
const LOOK := 3.0         # Seconds after turning to a report in which a sight of it would have come.
const FACING := PI/6
const CLOSE := 24.0
const TREND := 2.5        # The stretch of a track that its approach is read from.
const PASSING := 1.0      # Metres a second below which they aren't closing in on each other.
const SHOT_EVERY := 1.85  # Ibis, the slowest rifle to be ready again.
const RIFLE_SHOT := 45.0  # A shot from farther than this is a Sniper's.
const PATH_GAP := 3.0     # Metres between two marks of a contact's path.
const PATH_FOR := 12.0    # Seconds that a mark stays.
const CROSSFIRE := 2.0    # Two teammates' hits on one rival this close together.
const CROSS_AGAIN := 4.0  # Seconds without another before it is a new crossfire.
const SAME := 8.1         # Metres between 2 readings of one rival at one time: a radar cell and its corner.
const RUN := 6.0          # Metres a second.
const REACH := {"Blade":5.0,"Sidearm":25.0,"Rifle":30.0,"Long gun":30.0,"Heavy gun":30.0}

var allies: Array = []
var contacts: Array = []
var born := {}      # Contact -> when this desk first had it, or -1 for one that came with the first page.
var reported := {}  # Ally -> the latest report it was sent: {id, pos, at}.
var paths := {}     # Contact -> [[time, place], ...]: where it was observed, and nothing between.
var fallen := {}    # Contact -> when the squad's own hit made its rival bail out.
var _met := {}      # Ally -> the contact its latest hit met, or -1.
var rivals: Array = []  # The contacts, one for each rival that they can be. Those observed now come first.
var _crossings: Array = []  # [when, where] of the latest crossfires.
var _last := {}     # Ally -> the ticks of its latest signs.
var _looking := {}  # Ally -> [where, since] while it looks for what was reported.
var _in_sight := {} # Contact -> its place, while somebody sees it.
var _trails := {}   # [is contact, id] -> [[time, place], ...]
var _score := 0
var _seq := -1

func fighting(ally: Dictionary, now: float) -> bool:
	for key: String in ["hit","struck"]:
		if ally.has(key) and now-ally[key][0]<FIGHT: return true
	return false

func read(ops) -> Array[Dictionary]:
	var told: Array[Dictionary] = []
	var now: float = ops.elapsed
	var first := _last.is_empty()
	allies = ops.allies
	contacts = ops.contacts
	_calls(ops,told,first)
	for ally: Dictionary in allies:
		if ally.has("hit") and ally.hit[0]>_last.get(ally.id,{"hit":-1.0}).hit: _met[ally.id] = _contact_at(ally.hit[1],4.0)
	for ally: Dictionary in allies:
		var was: Dictionary = _last.get(ally.id,{"alive":ally.alive,"turn":-1.0,"visual":-1.0,"hit":-1.0,"struck":-1.0,"covered":-1.0,"assist":-1.0,"crowd":false})
		var latest := was.duplicate()
		latest.alive = ally.alive
		if not ally.response.is_empty(): latest[ally.response.kind] = float(ally.response.at)
		for key: String in ["hit","struck","covered"]:
			if ally.has(key): latest[key] = ally[key][0]
		if ally.has("assist"): latest.assist = ally.assist
		latest.crowd = _near(ally,ally.pos)>1
		_last[ally.id] = latest
		if ally.alive: _trail([false,ally.id],now,ally.pos)
		else: _looking.erase(ally.id)
		if first: continue
		if was.alive and not ally.alive: told.append({"kind":"out","ally":ally.id,"pos":ally.pos})
		if latest.turn>was.turn:
			told.append({"kind":"turned","ally":ally.id})
			_looking[ally.id] = [ally.response.pos,now]
		if latest.visual>was.visual:
			told.append({"kind":"seen","ally":ally.id,"pos":ally.response.pos})
			_looking.erase(ally.id)
		if latest.hit>was.hit:
			told.append({"kind":"hit","ally":ally.id,"pos":ally.hit[1]})
			var together := _together(ally)
			if together.size()>1:
				var before: Array = _crossings.filter(func(c): return now-c[0]<=CROSS_AGAIN and c[1].distance_to(ally.hit[1])<=SAME+RUN*(now-c[0]))
				if before.is_empty():
					told.append({"kind":"crossfire","pos":ally.hit[1],"allies":together})
					_crossings.append([now,ally.hit[1]])
				else: before[0].assign([now,ally.hit[1]])
		# That hit answered a report of this desk.
		if latest.assist>was.assist: told.append({"kind":"assist","ally":ally.id})
		for key: String in ["struck","covered"]:
			if latest[key]>was[key]: told.append({"kind":key,"ally":ally.id,"toward":ally[key][1]})
		if latest.crowd and not was.crowd: told.append({"kind":"crowd","ally":ally.id})
	var sighted := {}
	var kept := {}
	for contact: Dictionary in contacts:
		kept[contact.id] = born.get(contact.id,-1.0 if first else now)
		if not born.has(contact.id) and not first: told.append({"kind":"contact","pos":contact.pos})
		if contact.current:
			_trail([true,contact.id],contact.observed_at,contact.pos)
			var path: Array = paths.get_or_add(contact.id,[])
			if path.is_empty() or path[-1][1].distance_to(contact.pos)>=PATH_GAP: path.append([contact.observed_at,contact.pos])
		if contact.source=="visual": sighted[contact.id] = contact.pos
	born = kept
	# Out of everyone's sight, and nobody is fighting it.
	for id: int in _in_sight:
		if not sighted.has(id) and not allies.any(func(a): return a.alive and fighting(a,now)): told.append({"kind":"lost","pos":_in_sight[id]})
	_in_sight = sighted
	for id: int in _looking.keys():
		if now-_looking[id][1]<LOOK: continue
		var ally := _ally(id)
		if not ally.is_empty() and not fighting(ally,now) and _near(ally,_looking[id][0])==0:
			told.append({"kind":"nothing","ally":id,"pos":_looking[id][0]})
		_looking.erase(id)
	# The squad's own point: a rival it hit a moment ago has bailed out.
	var score: int = ops.scores[ops.team] if ops.team<ops.scores.size() else 0
	if score>_score and not first:
		var latest: Array = []
		for ally: Dictionary in allies:
			if ally.has("hit") and now-ally.hit[0]<2.0 and (latest.is_empty() or ally.hit[0]>latest[0]): latest = ally.hit
		if not latest.is_empty():
			told.append({"kind":"fallen","pos":latest[1]})
			var rival := _contact_at(latest[1],8.0)
			if rival>=0: fallen[rival] = now
	_score = score
	for key: Array in _trails.keys():
		if key[0] and not born.has(key[1]): _trails.erase(key)
	for id: int in paths.keys():
		if not born.has(id): paths.erase(id)
		else: paths[id] = paths[id].filter(func(mark): return now-mark[0]<PATH_FOR)
	for id: int in fallen.keys():
		if not born.has(id): fallen.erase(id)
	_crossings = _crossings.filter(func(c): return now-c[0]<=CROSS_AGAIN)
	_count_rivals()
	return told

# The radio's new lines. A report's first answer is what the page already shows of the teammate it reached.
func _calls(ops, told: Array[Dictionary], first: bool) -> void:
	for event: Dictionary in ops.comms:
		var seq := int(event.get("seq",-1))
		if seq<=_seq: continue
		_seq = seq
		if event.kind=="scan" and not first: told.append({"kind":"scan","ally":event.recipient})
		if event.kind!="warning": continue
		var fresh := []
		for id: Variant in event.recipients:
			var ally := _ally(int(id))
			if ally.is_empty(): continue
			reported[ally.id] = {"id":event.id,"pos":event.pos,"at":event.time}
			if first: continue
			if not id in event.uninformed:
				told.append({"kind":"known","ally":ally.id})
				continue
			fresh.append(ally.id)
			var way: Vector2 = event.pos-ally.pos
			if fighting(ally,ops.elapsed): told.append({"kind":"busy","ally":ally.id})
			elif absf(ally.facing.angle_to(way))<FACING:
				told.append({"kind":"facing","ally":ally.id})
				_looking[ally.id] = [event.pos,ops.elapsed]
			else: told.append({"kind":"sent","ally":ally.id})
		if not first: told.append({"kind":"call","id":event.id,"to":fresh,"pos":event.pos})

func _ally(id: int) -> Dictionary:
	for ally: Dictionary in allies:
		if ally.id==id and ally.alive: return ally
	return {}

func _contact_at(place: Vector2, reach: float) -> int:
	var nearest := -1
	for contact: Dictionary in contacts:
		var gap: float = contact.pos.distance_to(place)
		if gap<=reach:
			nearest = contact.id
			reach = gap
	return nearest

# This teammate and those who hit the same rival just before: the same contact, or a place it can have come from.
func _together(ally: Dictionary) -> Array:
	return allies.filter(func(other: Dictionary) -> bool:
		if other.id==ally.id: return true
		if not other.has("hit"): return false
		var apart: float = absf(other.hit[0]-ally.hit[0])
		if apart>CROSSFIRE: return false
		if _met[ally.id]==_met[other.id] and _met[ally.id]>=0: return true
		var met := contacts.filter(func(c): return c.id in [_met[ally.id],_met[other.id]])
		if met.size()==2: return _same(met[0],met[1])
		return other.hit[1].distance_to(ally.hit[1])<=3.0+RUN*apart).map(func(other): return other.id)

# One rival can be several contacts: seen and on radar, on the radars of 2 teammates, or lost and found again.
func _count_rivals() -> void:
	var order := ["visual","mark","radar"]
	var sorted := contacts.filter(func(c): return not gone(c))
	var rank := func(c: Dictionary) -> int: return (0 if c.current else 10)+(order.find(c.last_source) if c.last_source in order else 5)
	sorted.sort_custom(func(a,b): return rank.call(a)<rank.call(b) if rank.call(a)!=rank.call(b) else a.id<b.id)
	var groups := []
	for contact: Dictionary in sorted:
		var own := groups.filter(func(group): return group.all(func(other): return _same(contact,other)))
		if own.is_empty(): groups.append([contact])
		else: own[0].append(contact)
	rivals = groups.map(func(group): return group[0])

# Whom the page names it as, or -1.
func _name(contact: Dictionary) -> int:
	if contact.agent_id>=0: return contact.agent_id
	return int(contact.evidence_ids[0]) if contact.evidence_ids.size()==1 else -1

# Whether these can be one rival. Observed at one time, they must be close, and one pair of eyes or one radar has
# each rival once. Otherwise the later one must be where the earlier one can have run to.
func _same(a: Dictionary, b: Dictionary) -> bool:
	if _name(a)>=0 and _name(b)>=0: return _name(a)==_name(b)
	var early := a if a.observed_at<b.observed_at else b
	var late := b if early.id==a.id else a
	if born.get(late.id,-1.0)<=early.observed_at and a.last_source==b.last_source and a.last_source in ["visual","mark","radar"]:
		if a.last_source=="visual" or _observers(a).any(func(i): return i in _observers(b)): return false
	var place := [late.observed_at,late.pos]
	var path: Array = paths.get(late.id,[])
	for i in range(path.size()-1,-1,-1):
		if path[i][0]<=early.observed_at and place[0]<=early.observed_at: break
		place = path[i]
	return place[1].distance_to(early.pos)<=SAME+RUN*maxf(0.0,place[0]-early.observed_at)

func _observers(contact: Dictionary) -> Array:
	return (contact.observers if contact.current else contact.get("last_observers",[])).map(func(i): return int(i))

# Its rival has bailed out, and nobody has observed it since.
func gone(contact: Dictionary) -> bool:
	return fallen.has(contact.id) and contact.observed_at<=fallen[contact.id]

# How far a lost contact can have got, in metres: a radar cell, and a run since. It is where the server, too,
# takes one to be. Grasshoppers go farther.
func strayed(contact: Dictionary, now: float) -> float:
	return 0.0 if contact.current or gone(contact) else 6.0+RUN*maxf(0.0,now-contact.observed_at)

# Rivals this teammate has in sight near a place.
func _near(ally: Dictionary, place: Vector2) -> int:
	return contacts.filter(func(c: Dictionary) -> bool:
		return c.source=="visual" and c.pos.distance_to(place)<CLOSE and c.observers.any(func(i): return int(i)==ally.id)).size()

func _trail(key: Array, at: float, pos: Vector2) -> void:
	var trail: Array = _trails.get(key,[])
	if trail.is_empty() or at>trail[-1][0]: trail.append([at,pos])
	while at-trail[0][0]>TREND: trail.pop_front()
	_trails[key] = trail

# The report that a teammate still has on its radar, or {}.
func watching(ally: Dictionary, now: float) -> Dictionary:
	var latest: Dictionary = reported.get(ally.id,{})
	return latest if not latest.is_empty() and now-latest.at<REPORT else {}

# How a teammate stands to a contact: it "knows", has a "closer" one reported, is in a "fight", or is "free".
func state(ally: Dictionary, contact: Dictionary, now: float) -> String:
	if contact.knows.any(func(i): return int(i)==ally.id): return "knows"
	var other := watching(ally,now)
	if not other.is_empty() and other.id!=contact.id and ally.pos.distance_to(other.pos)<ally.pos.distance_to(contact.pos): return "closer"
	return "fight" if fighting(ally,now) else "free"

func sniper(contact: Dictionary) -> bool:
	if contact.assessment=="sniper": return true
	return contact.last_source=="shot" and allies.all(func(a): return not a.alive or a.pos.distance_to(contact.pos)>RIFLE_SHOT)

# Seconds until this contact reaches somebody, or until a Sniper that was seen to fire is ready again. INF when
# nothing the squad has seen says that it will.
func due(contact: Dictionary, now: float) -> float:
	if sniper(contact):
		return maxf(0.0,contact.observed_at+SHOT_EVERY-now) if contact.last_source=="shot" else INF
	var trail: Array = _trails.get([true,contact.id],[])
	if trail.size()<2 or now-trail[-1][0]>1.0: return INF
	var from: Array = trail[0]
	var span: float = trail[-1][0]-from[0]
	var soonest := INF
	for ally: Dictionary in allies:
		if not ally.alive: continue
		var gap: float = ally.pos.distance_to(trail[-1][1])-REACH.get(contact.weapon,12.0)
		if gap<=0.0: return 0.0
		if span<0.6: continue
		# Where the teammate was then.
		var steps: Array = _trails[[false,ally.id]]
		var stood: Vector2 = steps[0][1]
		for step: Array in steps:
			if step[0]<=from[0]: stood = step[1]
		var closing: float = (stood.distance_to(from[1])-ally.pos.distance_to(trail[-1][1]))/span
		if closing>PASSING: soonest = minf(soonest,gap/closing)
	return maxf(0.0,soonest-(now-trail[-1][0]))

# A call now would still be on the fighter's radar as they meet.
func ready(contact: Dictionary, now: float) -> bool:
	var left := due(contact,now)
	return left>0.0 and left<=EARLY

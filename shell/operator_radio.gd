# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

# Display only the squad page or addressed message that the server sent.
# Coordinates are horizontal millimetres, timestamps are simulation ticks.
const DESCRIPTIONS := {"sniper":"Possible Sniper","attacker":"Possible Attacker","rifle":"Rifle spotted","blade":"Blade spotted"}
const LIMBS := ["left_arm","right_arm","left_leg","right_leg"]
var names := {}
var seats := {}
var known := {}
const Names := preload("res://shell/agent_names.gd")
const GUIDE := Color("#7de1ff")

static func draw_guide(canvas: Control, start: Vector2, tip: Vector2, scale: float) -> void:
	var axis := start.direction_to(tip)
	var length := start.distance_to(tip)
	if length < 1.0: return
	var head := minf(14.0*scale,length*0.6)
	var back := tip-axis*head
	var wing := axis.orthogonal()*head*0.5
	var shade := Color("#081823")
	var triangle := PackedVector2Array([tip,back+wing,back+axis*head*0.24,back-wing])
	canvas.draw_line(start,back,shade,6.0*scale,true)
	canvas.draw_line(start,back+axis*head*0.32,GUIDE,2.8*scale,true)
	canvas.draw_circle(start,4.5*scale,shade)
	canvas.draw_arc(start,3.5*scale,0,TAU,16,GUIDE,1.7*scale,true)
	canvas.draw_colored_polygon(triangle,GUIDE)
	triangle.append(tip)
	canvas.draw_polyline(triangle,shade,1.2*scale,true)

var operator_name := ""
var team := -1
var squad := ""
var captain := -1
var can_command := false
var elapsed := 0.0
var remaining := 900.0
var walk_bounds := Rect2()
var allies: Array = []
var contacts: Array = []
var comms: Array = []
var traversed: Array = []

static func vector(pair: Array) -> Vector2:
	return Vector2(pair[0],pair[1])/1000.0

static func local_name(pair: Array) -> String:
	return pair[1 if TranslationServer.get_locale().begins_with("ja") else 0]

const NAME := 24
# The letters left of a longer name. A line that is still too wide leaves fewer, a tooltip has them all.
var room := NAME

# A name opens most messages, and the message has one line for both.
func _short(text: String) -> String:
	if text.length()<=room or (room<NAME and _columns(text)<=NAME): return text
	return text.left(room-1)+"…"

# Japanese letters are two columns wide.
static func _columns(text: String) -> int:
	var count := text.length()
	for i in text.length():
		if text.unicode_at(i)>=0x1100: count += 1
	return count

# What `say` returns, with its long names cut further until it fits. An ordinary name stays whole.
func fitted(say: Callable, font: Font, px: int, width: float) -> String:
	var line: String = say.call()
	while room>4 and font.get_string_size(line,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x>width:
		room -= 1
		line = say.call()
	room = NAME
	return line

# What `say` returns, with every name whole.
func in_full(say: Callable) -> String:
	room = 1000
	var line: String = say.call()
	room = NAME
	return line

func agent_name(id: int, _viewer := -1) -> String:
	var label := _short(names.get(id,tr("contact")))
	if not seats.has(id): return label
	var seat: Array = seats[id]
	var same := false
	for other: int in known:
		if other==id or _short(names.get(other,""))!=label or not seats.has(other): continue
		if seats[other][0]!=seat[0]:
			var squad_name: String = Names.squad_tags([seat[2],seats[other][2]])[0]
			return "%s (%s %d)"%[label,_short(squad_name),seat[1]]
		same = true
	return "%s (%d)"%[label,seat[1]] if same else label

func captain_name() -> String:
	return agent_name(captain) if captain>=0 else operator_name

func order_sender(event: Dictionary) -> String:
	if event.has("sender_name"): return _short(local_name(event.sender_name))
	return _short(operator_name) if not operator_name.is_empty() else tr("Captain")

func _contact(row: Dictionary) -> Dictionary:
	var c := row.duplicate()
	c.id = int(row.id)
	c.team = team
	c.pos = vector(row.pos)
	c.agent_id = int(row.agent_id)
	c.assessed_agent = int(row.assessed_agent)
	for id: int in [c.agent_id,c.assessed_agent]:
		if id>=0: known[id] = true
	c.observed_at = float(row.observed_at)/60.0
	c.altitude_bands = {}
	for pair: Array in row.bands:
		c.altitude_bands[int(pair[0])] = pair[1]
	return c

func event(row: Dictionary) -> Dictionary:
	var e := row.duplicate()
	e.time = float(row.time)/60.0
	e.recipient = int(row.recipient)
	if row.has("contact"):
		e.merge(_contact(row.contact))
	elif row.has("pos"):
		e.pos = vector(row.pos)
	return e

func read(page: Dictionary) -> void:
	elapsed = float(page.tick)/60.0
	remaining = maxf(900.0-elapsed,0.0)
	team = int(page.team)
	can_command = page.can_command
	captain = int(page.get("captain",-1))
	if page.has("squad"): squad = local_name(page.squad)
	if page.get("operator_name") is Array: operator_name = local_name(page.operator_name)
	for key: String in page.get("names",{}):
		names[int(key)] = local_name(page.names[key])
		known[int(key)] = true
	for key: String in page.get("seats",{}):
		var slot: Array = page.seats[key]
		seats[int(key)] = [int(slot[0]),int(slot[1]),local_name(slot[2])]
	allies.clear()
	for row: Dictionary in page.allies:
		var a := row.duplicate()
		a.id = int(row.id)
		a.member = allies.size()
		a.name = agent_name(a.id)
		a.pos = vector(row.pos)
		a.facing = vector(row.facing)
		a.trion = float(row.trion)/1000.0
		a.max_trion = float(row.max_trion)/1000.0
		a.lost_limbs = {}
		for i in LIMBS.size():
			if row.lost[i]: a.lost_limbs[LIMBS[i]] = true
		a.response = {}
		if row.response is Dictionary:
			a.response = row.response.duplicate()
			a.response.pos = vector(row.response.pos)
			if row.response.has("direction"): a.response.direction = vector(row.response.direction)
		if row.has("guide"):
			a.guide = PackedVector2Array([vector(row.guide[1]),vector(row.guide[2])])
		if not row.order.is_empty():
			a.order = row.order.duplicate()
			a.order.pos = vector(row.order.pos)
			a.order.leg = int(row.order.leg)
			a.order.route = row.order.route.map(vector)
		allies.append(a)
	contacts = page.contacts.map(_contact)
	comms = page.history.map(event)
	traversed = page.traversed.map(func(p: Array) -> Vector2i: return Vector2i(p[0],p[1]))

func assessments(c: Dictionary) -> Array:
	var items := []
	for key: String in DESCRIPTIONS:
		if key == "rifle" and c.weapon != "Rifle": continue
		if key == "blade" and c.weapon != "Blade": continue
		items.append({"key":key,"label":DESCRIPTIONS[key]})
	var evidence: Array = c.evidence_ids
	if c.agent_id >= 0 and c.current: evidence = [c.agent_id]
	if evidence.size() == 1:
		var id := int(evidence[0])
		items.append({"key":"id:"+str(id),"label":agent_name(id)})
	items.append({"key":"clear","label":"Clear assessment"})
	return items

static func bearing(delta:Vector2) -> String:
	return ["east","southeast","south","southwest","west","northwest","north","northeast"][posmod(roundi(delta.angle()/(PI*0.25)),8)]

func _sector(pos:Vector2) -> String:
	var uv:Vector2=(pos-walk_bounds.position)/walk_bounds.size
	var x:=clampi(int(uv.x*3.0),0,2)
	var y:=clampi(int(uv.y*3.0),0,2)
	return ["northwest","north","northeast","west","central","east","southwest","south","southeast"][y*3+x]+" sector"

func contact_label(c:Dictionary, spoken:=false) -> String:
	var id:int=c.get("assessed_agent",-1)
	if id<0: id=c.get("agent_id",-1)
	var label:=agent_name(id,c.team) if id>=0 else ""
	var assessment:String=c.get("assessment","")
	if assessment in ["sniper","attacker"]:
		var guess:String=tr(DESCRIPTIONS[assessment])
		label=guess if label.is_empty() else "%s (%s)"%[label,guess]
	var weapon:String=c.get("weapon","")
	if not weapon.is_empty():
		if label.is_empty(): return tr("%s spotted")%tr(weapon)
		return label+" with a "+weapon.to_lower() if spoken and not TranslationServer.get_locale().begins_with("ja") else label+" · "+tr(weapon)
	if not label.is_empty(): return label
	if DESCRIPTIONS.has(assessment): return tr(DESCRIPTIONS[assessment])
	match c.get("last_source",c.get("source","")):
		"visual": return tr("Visual contact")
		"mark": return tr("Starmaker signal")
		"activity": return tr("Trion activity")
		"shot": return tr("Possible firing lane")
	return tr("Radar contact")

func altitude_label(c:Dictionary, preferred_witness:=-1) -> String:
	if c.get("last_source",c.get("source",""))!="visual": return ""
	var bands:Dictionary=c.get("altitude_bands",{})
	if bands.is_empty(): return ""
	var witness:int=preferred_witness if bands.has(preferred_witness) else bands.keys().min()
	var who:=agent_name(witness,c.team)
	match bands[witness]:
		"HIGH": return tr("HIGH · seen above %s")%who
		"LOW": return tr("LOW · seen below %s")%who
	return tr("FLAT · seen level with %s")%who

func caption(e:Dictionary) -> String:
	if TranslationServer.get_locale().begins_with("ja"):
		return preload("res://shell/operator_ja.gd").radio_caption(self,e)
	var id:int=e.get("recipient",-1)
	var who:=agent_name(id,e.get("team",-1)) if id>=0 else ""
	match e.kind:
		"warning":
			var label:=contact_label(e,true)
			var where:String=e.direction
			if id>=0:
				where=where+" of you" if where!="nearby" else where
			else: where="in the "+where
			var prefix:=who+", " if id>=0 else ""
			if e.get("assessed_agent",-1)>=0 or e.get("agent_id",-1)>=0:
				label+=" is"
			elif id>=0 and not label.begins_with("Starmaker"):
				label=label.left(1).to_lower()+label.substr(1)
			var age:=roundi(maxf(0,e.time-e.observed_at))
			var suffix:=" Last seen %d s ago."%age if age>=1 and e.source=="last_seen" else ""
			var band:=altitude_label(e,id)
			if not band.is_empty(): where+=" ("+band+")"
			return "%s%s %s.%s"%[prefix,label,where,suffix]
		"assessment","correction":
			var prefix:="Correction. " if e.kind=="correction" else ""
			if e.assessment=="": return prefix+"Assessment cleared."
			if e.assessment=="identity": return prefix+"Contact identified as "+agent_name(e.assessed_agent,e.team)+"."
			return prefix+contact_label(e)+" in the "+_sector(e.pos)+"."
		"scan": return who+" is refining the squad radar."
		"visual_support":
			if e.get("underwater",false): return "%s · %s"%[who,"Water optics on" if e.enabled else "Water optics off"]
			return "%s · %s"%[who,"Night vision on" if e.enabled else "Night vision off"]
		"order","order_status":
			var command:String={"regroup":"Regroup","withdraw":"Withdraw","avoid":"Avoid contact","cover":"Cover ally","investigate":"Investigate"}.get(e.get("order_kind",""),"Order")
			if e.get("order_kind","")=="cover" and e.get("ally_id",-1)>=0: command="Cover "+agent_name(e.ally_id)
			var prefix:=who+", " if id>=0 else ""
			if e.kind=="order":
				return "%s: %s%s in the %s."%[order_sender(e),prefix,command,_sector(e.pos)]
			match e.status:
				"acknowledged": return prefix+"acknowledged."
				"completed":
					match e.order_kind:
						"cover": return who+" is in position with "+agent_name(e.ally_id,e.team)+"."
						"regroup": return who+" reached the rendezvous."
						"withdraw": return who+" reached the fallback point."
						"avoid": return who+" is clear of the marked area."
						"investigate": return who+" reached the search area."
				"unable":
					var reason:String={"route_blocked":"Route blocked. Unable to follow.","ally_unavailable":"Cover target unavailable.",
						"recipient_unavailable":"Recipient bailed out.","no_order":"No active order.","no_recipient":"No eligible recipient."}.get(e.get("reason",""),"Unable to comply.")
					return (who+". " if id>=0 else "")+reason
			return prefix+command.to_lower()+" "+str(e.status)+"."
	return ""

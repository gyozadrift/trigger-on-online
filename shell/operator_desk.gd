# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Control

signal pause_requested

const Map = preload("res://shell/operator_map.gd")
const Names = preload("res://shell/agent_names.gd")
const Views = preload("res://shell/watch_views.gd")
const Radio = preload("res://shell/operator_radio.gd")
const Emblem = preload("res://shell/emblem.gd")
const NAVY := Color("#101c28")
const STRIP := Color("#0c1922d8")
const PANEL := Color("#172b39")
const BORDER := Color("#34515f")
const CELL := Color("#203744")
const DROP := Color("#2f7a61")
const MINT := Color("#85e8be")
const TEXT := Color("#eff4ee")
const INK := Color("#e6f0eb")
const MUTED := Color("#adc0c5")
const AMBER := Color("#f3cf92")
const EVERYONE := 4  # Instead of a seat: the button of them all.
const PROFILE_KEYS := ["trion","mechanical","analysis","parallel","tactics","command"]
const PROFILE_NAMES := ["Trion","Mechanical Operation","Data Analysis","Parallel Processing","Tactics","Command"]
var ops := preload("res://shell/operator_radio.gd").new()
var signs := preload("res://shell/operator_signs.gd").new()
var sound: Node = preload("res://shell/operator_sound.gd").new()
var team := 0
var read_only := false
var recipient := -1
var map=Map.new()
var allies:Array=[]
var contacts:Array=[]
var ally_rows:Array=[]
var comms:Array=[]
var history_rows:Array=[]
var overlay:Control
var popover:Panel
var menu_kind := ""
var feedback_until := -1.0
var now := 0.0  # The field's time, which runs on between two pages.
var clock_label:Label
var team_label:Label
var passage_key:Label
var detail_label:Label
var awareness_label:Label
var tally:Control
var help:Button
var help_panel:Panel
var card_press := Vector2.INF  # Where the left button went down on a teammate's card.
var feed_label:Label
var warn_all:Button
var scan:Button
var vision:Button
var body_font:=SystemFont.new()
var bold_font:=SystemFont.new()
var mono_font:=SystemFont.new()
var stage_name := ""
var conditions := {}
var send: Callable
var pending := {}
var last_reply := 0
var calls := {}     # Contact -> the desk's latest report of it: whether it was on the beat, how many answers are left, whether one was told.
var beat_run := 0
var beat_at := -100.0
var emblems: Node   # emblems.gd, which fetches the drawings.
var crests := {}    # [squad, whether its drawing has come] -> its emblem in the desk's color for it.
var last_words := {}  # Ally -> [the words of its latest sign, when], for a screen reader.

func setup(field_names: Array, page: Dictionary, view_only: bool, command: Callable, fonts: Array) -> void:
	stage_name = field_names[0]
	conditions = {"weather":field_names[1],"time":field_names[2]}
	team = int(page.team)
	read_only = view_only
	send = command
	map.inspect_only = view_only
	map.signs = signs
	name = "OperatorDesk"
	size = Vector2(1280,720)
	mouse_filter = Control.MOUSE_FILTER_STOP
	body_font.font_names = PackedStringArray(["Segoe UI","Meiryo","Arial"])
	bold_font.font_names = body_font.font_names
	bold_font.font_weight = 700
	mono_font.font_names = PackedStringArray(["Consolas","Meiryo","Courier New"])
	if fonts.size() == 3:
		body_font.fallbacks = [fonts[1]]
		mono_font.fallbacks = [fonts[2]]
		bold_font.fallbacks = [fonts[0]]
	_build()
	var charts := preload("res://client/studio/operator_charts.res")
	map.configure(charts.get_meta(stage_name.to_lower().replace(" ","_")),mono_font)
	ops.walk_bounds = map.bounds
	receive(page)

func receive(page: Dictionary) -> void:
	if int(page.team) != team: return
	ops.read(page)
	now = ops.elapsed
	var refusal := ""
	var reached := []  # Whom a contact dragged to several got to.
	for reply: Array in page.get("replies",[]):
		if int(reply[0]) <= last_reply: continue
		last_reply = int(reply[0])
		if pending.has(last_reply):
			var request: Dictionary = pending[last_reply]
			var code: String = reply[1]
			if code == "OK":
				if request.has("to"): reached.append(request.to)
				else: _feedback(request.message)
			else:
				refusal = tr(ERRORS.get(code,"Unable to comply."))
		for seq: int in pending.keys():
			if seq <= last_reply: pending.erase(seq)
	if not reached.is_empty(): _feedback(tr("Report sent to %s.")%_member_list(reached,false))
	if not refusal.is_empty(): _refuse(refusal if reached.is_empty() else detail_label.text+"  "+refusal)
	var told: Array[Dictionary] = signs.read(ops)
	refresh()
	for sign_: Dictionary in told: _show(sign_)

const ERRORS := {
	"expired":"Contact expired.",
	"invalid_guide":"Draw inside the map.", "informed":"No one needs this report now.",
	"needs_sighting":"That assessment needs a sighting.", "no_recipient":"No living recipient.",
	"route_blocked":"Route blocked. Unable to follow.", "ally_unavailable":"Cover target unavailable.",
	"no_order":"No active order.", "scan_unavailable":"Scan unavailable. Check trion or the active scan.",
	"select_diver":"Select a diver.", "use_water":"Use underwater visual support.",
	"no_power":"Insufficient trion", "daylight":"Daylight.", "unchanged":"Setting unchanged."
}

const SIGN_WORDS := {"sent":"Report received","facing":"Already facing it","busy":"In a fight","known":"Already informed",
	"nothing":"Nobody in sight","crowd":"Rivals close by","covered":"Shielded","hit":"Hit a rival","assist":"Assist"}

# One thing that the page shows has happened: its sign on the map, its sound, and its words for a screen reader.
func _show(sign_: Dictionary) -> void:
	map.show_sign(sign_)
	var ally := _ally(sign_.get("ally",-1))
	var at: Vector2 = map.get_global_transform()*map.plot(sign_.pos if sign_.has("pos") else ally.pos)
	match sign_.kind:
		"call":
			# A contact dragged to several teammates is one call with an answer from each.
			var call_: Dictionary = calls.get(sign_.id,{"good":false,"left":1,"told":false})
			if not sign_.to.is_empty():
				if call_.good:
					if not call_.told: beat_run = beat_run+1 if now-beat_at<9.0 else 1
					beat_at = now
					for id: int in sign_.to: map.show_sign({"kind":"beat","ally":id})
				if not call_.told: sound.play("beat" if call_.good else "report",_ally(sign_.to[0]).member,map.get_global_transform()*map.marker("ally",sign_.to[0]))
				call_.told = true
			call_.left -= 1
			if call_.left<=0:
				if not call_.told: sound.play("dull",0,at)
				calls.erase(sign_.id)
		"contact","seen","struck","covered","hit","assist","out","fallen","scan": sound.play(sign_.kind,0,at)
	if sign_.kind=="out": beat_run = 0
	if ally.is_empty(): return
	if SIGN_WORDS.has(sign_.kind): last_words[ally.id] = [tr(SIGN_WORDS[sign_.kind]),now]
	elif sign_.kind=="struck": last_words[ally.id] = [tr("Hit from the %s")%tr(ops.bearing(sign_.toward)),now]
	_name_seat(ally.member)

func _process(dt: float) -> void:
	# Pages come 3 times a second; the clock doesn't wait for a late one.
	now = minf(now+dt,ops.elapsed+1.0)
	map.observed_now = now
	map.beat = clampf(beat_run/8.0,0.0,1.0) if now-beat_at<9.0 else 0.0
	if tally.visible: tally.queue_redraw()

func _request(command: Dictionary, message: String, one_of_several := false) -> void:
	if read_only: return
	var seq: int = send.call(command)
	if seq <= 0:
		_refuse(tr("No Operator link."))
		return
	if pending.size() >= 8: pending.erase(pending.keys()[0])
	pending[seq] = {"to":command.recipient} if one_of_several else {"message":message}

func _refuse(message: String) -> void:
	_feedback(message)
	sound.play("dull")

func _box(bg:Color, edge:Color, radius:=4) -> StyleBoxFlat:
	var style:=StyleBoxFlat.new()
	style.bg_color=bg
	style.border_color=edge
	style.set_border_width_all(1)
	style.set_corner_radius_all(radius)
	return style

func _rect(host:Control, box:Rect2, tint:Color) -> ColorRect:
	var element:=ColorRect.new()
	element.color=tint
	element.mouse_filter=Control.MOUSE_FILTER_IGNORE
	host.add_child(element)
	element.position=box.position
	element.size=box.size
	return element

func _label(host:Control, caption:String, box:Rect2, px:int, ink:Color, font:Font=null) -> Label:
	var node:=Label.new()
	host.add_child(node)
	node.mouse_filter=Control.MOUSE_FILTER_IGNORE
	node.position=box.position
	node.size=box.size
	node.text=caption
	node.add_theme_font_size_override("font_size",px)
	node.add_theme_font_override("font",font if font else body_font)
	node.add_theme_color_override("font_color",ink)
	node.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
	node.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	return node

# A line with names in it. Long ones give way to the words around them, and the tooltip has the whole line.
# It lies on the map, which still gets the pointer.
func _say(node:Label, say:Callable) -> void:
	node.text=ops.fitted(say,node.get_theme_font("font"),node.get_theme_font_size("font_size"),node.size.x)
	node.tooltip_text=ops.in_full(say)
	node.mouse_filter=Control.MOUSE_FILTER_PASS

func _button(host:Control, caption:String, box:Rect2, callback:Callable) -> Button:
	var node:=Button.new()
	host.add_child(node)
	node.position=box.position
	node.size=box.size
	node.text=caption
	node.clip_text=true
	node.add_theme_font_size_override("font_size",15)
	node.add_theme_font_override("font",bold_font)
	node.add_theme_stylebox_override("normal",_box(CELL,BORDER))
	node.add_theme_stylebox_override("hover",_box(Color("#2e4954"),MINT))
	node.add_theme_stylebox_override("pressed",_box(Color("#375649"),MINT))
	node.add_theme_stylebox_override("focus",_box(Color.TRANSPARENT,MINT))
	node.add_theme_color_override("font_color",TEXT)
	if callback.is_valid(): node.pressed.connect(callback)
	return node

func _build() -> void:
	add_child(sound)
	map.name="TacticalMap"
	add_child(map)
	map.size=size
	map.clicked.connect(_map_click)
	map.landed.connect(_land)
	map.crest=_crest
	map.guided.connect(_guide)
	map.rerouted.connect(_reroute)
	map.preview_changed.connect(_preview)
	map.context.connect(_map_context)
	map.hover_changed.connect(_hover)
	# The panels lie on the map's edges.
	_rect(map,Rect2(0,0,1280,Map.AREA.position.y),STRIP)
	_rect(map,Rect2(0,Map.AREA.end.y,1280,720-Map.AREA.end.y),STRIP)
	clock_label=_label(map,"",Rect2(18,3,112,42),30,TEXT,mono_font)
	team_label=_label(map,"",Rect2(18,43,446,18),14,MUTED)
	detail_label=_label(map,"",Rect2(146,0,850,22),16,TEXT)
	detail_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	awareness_label=_label(map,"",Rect2(146,20,850,22),16,MINT)
	awareness_label.name="ContactAwareness"
	awareness_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	tally=Control.new()
	tally.name="Contacts"
	map.add_child(tally)
	tally.position=Vector2(146,2)
	tally.size=Vector2(850,40)
	tally.mouse_filter=Control.MOUSE_FILTER_PASS
	tally.draw.connect(_draw_tally)
	passage_key=_label(map,"■  Traversed passage",Rect2(18,66,200,22),14,Map.PASSAGE)
	if read_only:
		var status:=_label(map,"View only",Rect2(1044,12,131,34),18,MINT,bold_font)
		status.name="ViewOnly"
		status.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	else:
		_button(map,"Operator profile",Rect2(1044,12,131,34),_open_profile).name="Profile"
	help=_button(map,"?",Rect2(1004,12,34,34),Callable())
	help.name="Help"
	help.focus_mode=Control.FOCUS_NONE
	help.mouse_entered.connect(_open_help)
	help.mouse_exited.connect(_close_help)
	_button(map,"Menu",Rect2(1181,12,81,34),func(): pause_requested.emit()).name="Menu"
	for i in 3:
		var tm:=_label(map,"",Rect2(18,650+i*21,46,21),14,MINT,mono_font)
		var msg:=_label(map,"",Rect2(66,650+i*21,510,21),14,TEXT)
		history_rows.append([tm,msg])
	feed_label=_label(map,"Channel clear",Rect2(18,650,300,21),14,MUTED)
	for i in 4:
		var seat:=_button(map,"",Rect2(588+i*105,652,100,60),func(): _call_seat(i,_pinned()))
		seat.name="Seat"+str(i+1)
		seat.gui_input.connect(_card_input.bind(i))
		var num:=_label(seat,str(i+1),Rect2(8,3,16,25),19,MINT,mono_font)
		var who:=_label(seat,"",Rect2(8,27,88,21),14,TEXT,bold_font)
		var status:=_label(seat,"",Rect2(38,4,58,22),13,AMBER)
		_mark(seat,Vector2(28,15),func(on:Control):
			var row:=_seat(i)
			if row.is_empty(): return
			Radio.draw_role(on,row.get("role",""),Vector2.ZERO,0.65,INK if row.alive else Color("#79838c")))
		# A badge on the card's upper edge, clear of the words.
		var order:=_mark(seat,Vector2(86,-4),func(on:Control):
			on.draw_circle(Vector2.ZERO,12.5,NAVY)
			on.draw_arc(Vector2.ZERO,12.5,0,TAU,32,BORDER,1.5,true)
			var held:Dictionary=_seat(i).get("order",{})
			# What it does now: it may see to itself first, or go to the captain.
			var first:String=held.get("aside","")
			Radio.draw_icon(on,first if first!="" else str(held.get("order_kind","")),Vector2.ZERO,0.65,{"danger":AMBER,"rally":Map.GOLD}.get(first,MINT)))
		var meter:=_rect(seat,Rect2(8,51,84,4),MINT)
		ally_rows.append({"button":seat,"number":num,"name":who,"status":status,"meter":meter,"order":order})
	warn_all=_button(map,"",Rect2(1014,652,78,60),func(): _warn_all(_pinned()))
	warn_all.name="WarnAll"
	warn_all.gui_input.connect(_card_input.bind(EVERYONE))
	scan=_button(map,"",Rect2(1097,652,78,60),func(): _scan({"kind":"","id":-1}))
	scan.name="RequestScan"
	vision=_button(map,"",Rect2(1180,652,82,60),func(): _toggle_vision(_ally(recipient)))
	vision.name="VisualSupport"
	vision.toggle_mode=true
	for key:Array in [[warn_all,"Space","Everyone"],[scan,"V","Scan"],[vision,"F","Vision off"]]:
		key[0].visible=not read_only
		_label(key[0],key[1],Rect2(2,4,key[0].size.x-4,26),17,MINT,mono_font).horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
		var word:=_label(key[0],key[2],Rect2(2,31,key[0].size.x-4,22),13,TEXT)
		word.name="Word"
		word.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	overlay=Control.new()
	overlay.name="DeskMenu"
	add_child(overlay)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter=Control.MOUSE_FILTER_STOP
	overlay.gui_input.connect(_outside_menu)
	overlay.hide()

func refresh() -> void:
	allies=ops.allies
	contacts=ops.contacts
	_say(team_label,func() -> String:
		var line:="%s   /   %s   /   %s, %s"%[ops._short(ops.squad),tr(stage_name),tr(conditions.weather),tr(conditions.time)]
		return line+"   /   "+tr("Bailed out") if read_only else line)
	var seconds:=maxi(0,ceili(ops.remaining))
	clock_label.text="%02d:%02d"%[seconds/60,seconds%60]
	clock_label.accessibility_name=tr("%02d:%02d remaining")%[seconds/60,seconds%60]
	for i in 4:
		var slot:Dictionary=ally_rows[i]
		var ally:=_seat(i)
		var button:Button=slot.button
		button.disabled=ally.is_empty() or not ally.alive
		slot.get("name").auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED if not ally.is_empty() else Node.AUTO_TRANSLATE_MODE_INHERIT
		slot.get("name").text=ally.name if not ally.is_empty() else "No agent"
		slot.number.modulate=Color.WHITE if not button.disabled else Color("#79838c")
		var condition:=_ally_status(ally)
		slot.status.text="" if condition=="Stable" or ally.is_empty() else tr(condition)
		slot.order.visible=not ally.is_empty() and not ally.get("order",{}).is_empty()
		slot.order.queue_redraw()
		slot.meter.visible=not button.disabled
		if not button.disabled:
			var fraction:=clampf(float(ally.trion)/maxf(0.0001,ally.max_trion),0,1)
			slot.meter.size.x=84*fraction
			slot.meter.color=AMBER if ally.leaking else MINT
		_name_seat(i)
	vision.visible=not read_only and (conditions.time=="Night" or allies.any(func(a): return a.alive and a.submerged))
	var selected:=_ally(recipient)
	var submerged:bool=selected.get("submerged",false)
	var enabled:bool=selected.get("water_optics" if submerged else "visual_support",false)
	vision.set_pressed_no_signal(enabled)
	vision.get_node("Word").text="Vision on" if enabled else "Vision off"
	vision.tooltip_text=tr("Water optics on" if enabled else "Water optics off") if submerged else tr("Night vision on" if enabled else "Night vision off")
	if selected.is_empty(): vision.tooltip_text=tr("Select a living ally.")
	elif submerged: vision.tooltip_text+=" · "+tr("Improve underwater visibility for this dive.")
	elif not selected.get("vision_power",true): vision.tooltip_text+=" · "+tr("Insufficient trion")
	else: vision.tooltip_text+=" · "+tr("Dark area" if selected.dark else "Lit area")+" · "+tr("Uses trion while active.")
	warn_all.tooltip_text=tr("Only members who need the selected report will receive it.")
	warn_all.accessibility_name=tr("Everyone")
	scan.tooltip_text=tr("Request radar scan")
	comms=ops.comms
	var count:=mini(history_rows.size(),comms.size())
	feed_label.visible=count==0
	for i in history_rows.size():
		var row:Array=history_rows[i]
		row[0].visible=i<count
		row[1].visible=i<count
		if i>=count: continue
		var event:Dictionary=comms[comms.size()-count+i]
		var t:=maxi(0,int(event.get("time",ops.elapsed)))
		row[0].text="%02d:%02d"%[t/60,t%60]
		_say(row[1],ops.caption.bind(event))
	map.allies=allies
	map.contacts=contacts
	passage_key.visible=not ops.traversed.is_empty()
	if map.traversed_cells != ops.traversed:
		map.traversed_cells=ops.traversed
		map.terrain.queue_redraw()
	map.assessed_labels.clear()
	for contact:Dictionary in contacts:
		if not contact.assessment.is_empty(): map.assessed_labels[contact.id]=ops.contact_label(contact)
	map.recipient=recipient
	map.observed_now=now
	map.rally=ops.rally
	map.squads.clear()
	for contact:Dictionary in contacts:
		var other:=ops.squad_of(contact)
		if other>=0: map.squads[contact.id]=_squad_color(other)
	if _contact(map.pinned).is_empty(): map.pinned=-1
	map.docks=[{"kind":"all","id":-1,"rect":warn_all.get_rect()}]
	for i in 4:
		if not ally_rows[i].button.disabled: map.docks.append({"kind":"ally","id":_seat(i).id,"rect":ally_rows[i].button.get_rect()})
	help.accessibility_name=" · ".join(_help_rows().map(func(row): return ("%s: %s" if row[0]!="" else "%s%s")%[tr(row[0]),tr(row[1])]))
	map.project_markers()
	_preview()

# Its words, for the pointer and a screen reader. The pointer's leave out what the map shows by a sign.
func _name_seat(index:int) -> void:
	var button:Button=ally_rows[index].button
	var ally:=_seat(index)
	if ally.is_empty():
		button.tooltip_text=""
		button.accessibility_name=tr("Seat %d, %s")%[index+1,tr("unavailable")]
		return
	button.tooltip_text=ops.in_full(ops.agent_name.bind(ally.id))+" · "+_condition(ally)
	var said:=PackedStringArray([button.tooltip_text])
	if ally.alive:
		var response:Dictionary=ally.response
		if not response.is_empty():
			var detail:String=tr("Visual confirmed") if response.kind=="visual" else tr("Turned %s")%tr(ops.bearing(response.direction))
			said.append("%s · %s"%[detail,map.grid_reference(response.pos)])
		var words:Array=last_words.get(ally.id,[])
		if not words.is_empty() and now-words[1]<4.0: said.append(words[0])
	button.accessibility_name=tr("Seat %d, %s")%[index+1," · ".join(said)]

func _condition(ally:Dictionary) -> String:
	var line:=tr(_ally_status(ally))
	if not ally.alive: return line
	line+="  ·  "+("%.3f / %.3f TR" if ally.max_trion<0.10 else "%.2f / %.2f TR")%[ally.trion,ally.max_trion]
	if ally.submerged: line+=" · "+tr("Water optics on" if ally.water_optics else "Underwater")
	elif conditions.time=="Night":
		line+=" · "+tr("Dark area" if ally.dark else "Lit area")
		if ally.visual_support: line+=" · "+tr("Night vision on" if ally.dark else "High gain")
	if ally.get("role","")!="": line+="  ·  "+tr(ally.role)
	var order:String=ally.get("order",{}).get("order_kind","")
	if order.is_empty(): return line
	line+="  ·  "+tr({"cover":"Cover ally"}.get(order,order.capitalize()))
	var first:String=ally.order.get("aside","")
	return line if first.is_empty() else line+" ("+tr("in danger" if first=="danger" else "captain's rally first")+")"

# The keys light up for whom the pointed contact would be news and who is free to act on it.
func _light_keys() -> void:
	var aim:Dictionary=_aim()
	var contact:=_contact(aim.id) if aim.kind=="contact" else {}
	# Whom letting go of the contact would warn.
	var held:Array=map.targets().filter(func(end): return end.kind!="contact").map(func(end): return end.id)
	if warn_all.get_meta("held",false)!=(-1 in held):
		warn_all.set_meta("held",-1 in held)
		warn_all.add_theme_stylebox_override("normal",_box(DROP if -1 in held else CELL,INK if -1 in held else BORDER))
		_hover_look(warn_all,-1 in held)
	for i in 4:
		var ally:=_seat(i)
		var button:Button=ally_rows[i].button
		var chosen:bool=not ally.is_empty() and ally.id==recipient
		var ready:bool=not button.disabled and not contact.is_empty() and signs.state(ally,contact,now)=="free"
		var dropping:bool=not ally.is_empty() and ally.id in held
		var look:=[chosen,button.disabled,ready,dropping]
		if button.get_meta("look",[])==look: continue
		button.set_meta("look",look)
		var skin:=_box(DROP if dropping else (Color("#26493f") if chosen else (Color("#172733") if button.disabled else CELL)),INK if ready or dropping else (MINT if chosen else BORDER))
		button.add_theme_stylebox_override("normal",skin)
		button.add_theme_stylebox_override("disabled",skin)
		_hover_look(button,dropping)

# The pointer is on the button that a contact is held over.
func _hover_look(button:Button, dropping:bool) -> void:
	button.add_theme_stylebox_override("hover",_box(DROP,INK) if dropping else _box(Color("#2e4954"),MINT))

func _ally_status(ally:Dictionary) -> String:
	if ally.is_empty(): return "Seat unavailable"
	if not ally.alive: return "Bailed out"
	var injuries:=injuries(ally.get("lost_limbs",{}))
	if ally.get("leaking",false): return "Trion leak" if injuries.is_empty() else tr("Trion leak")+" · "+injuries
	return "Stable" if injuries.is_empty() else injuries

func _seat(index:int) -> Dictionary:
	for ally:Dictionary in allies:
		if ally.member==index: return ally
	return {}

func _ally(id:int) -> Dictionary:
	for ally:Dictionary in allies:
		if ally.id==id: return ally
	return {}

func _contact(id:int) -> Dictionary:
	for contact:Dictionary in contacts:
		if contact.id==id: return contact
	return {}

func _select_seat(index:int) -> void:
	var ally:=_seat(index)
	if ally.is_empty() or not ally.alive: _refuse(tr("Seat %d is unavailable.")%(index+1))
	else: select_member(ally.id)

func select_member(id:int, announce:=true) -> void:
	map.reset_gesture()
	map.pinned=-1
	recipient=id
	if announce: feedback_until=-1
	refresh()

# A button leaves the pointer nowhere on the map, so it acts on the contact that was clicked.
func _pinned() -> Dictionary:
	return {"kind":"contact" if map.pinned>=0 else "","id":map.pinned}

func _aim() -> Dictionary:
	return _pinned() if map.hover.kind=="" else map.hover

# 1 to 4: warn this teammate of the contact, or send them to the place, the teammate or after the flag pointed at,
# as a drag does. With nothing pointed at, it picks the teammate.
func _call_seat(index:int, aim:Dictionary) -> void:
	var ally:=_seat(index)
	if read_only or aim.kind=="" or ally.is_empty() or not ally.alive or aim=={"kind":"ally","id":ally.id}:
		_select_seat(index)
		return
	map.reset_gesture()
	if aim.kind=="contact":
		_report(aim.id,ally.id)
		return
	match aim.kind:
		"ally": _land({"act":"cover","id":aim.id,"to":ally.id})
		"flag": _land({"act":"join","id":aim.id,"to":ally.id})
		_: _land({"act":"go","kind":"move","to":ally.id,"place":map.world_at(map.pointer)})

# What was dragged has been let go.
func _land(act:Dictionary) -> void:
	if read_only or overlay.visible: return
	match act.act:
		"warn": _join(act.id,act.to)
		"cover": _send_order("cover",_ally(act.id).pos,act.id,PackedVector2Array(),act.to)
		"go": _send_order(act.kind,act.place,-1,PackedVector2Array(),act.to)
		"join":
			var held:=_flag_order(act.id)
			if held.is_empty(): return
			# Those who have it go on as they are.
			var others:=allies.filter(func(a): return a.alive and (act.to<0 or a.id==act.to) and not map.has_order(held,a.id))
			if others.is_empty(): sound.play("dull")
			for ally:Dictionary in others: _send_order(held.kind,held.way[-1],-1,PackedVector2Array(held.way),ally.id)
		"guess":
			var from:Vector2=_contact(act.id).pos
			_request({"action":"guide","rival":true,"start":_marks(from),"end":_marks(act.place),"recipient":-1},tr("Squad told where to expect it."))

func _report(track:int, to:int) -> void:
	var c:=_contact(track)
	if read_only or c.is_empty(): return
	calls[track]={"good":signs.ready(c,now),"left":1,"told":false}
	_request({"action":"report","track":track,"recipient":to},tr("Report sent to %s.")%(tr("the squad") if to<0 else ops.agent_name(to)))

# A contact was dragged to one teammate, to several, or to Everyone.
func _join(track:int, to:Array) -> void:
	if to==[-1]:
		_warn_all({"kind":"contact","id":track})
		return
	if to.size()<2 or to.size()==allies.filter(func(a): return a.alive).size():
		_report(track,to[0] if to.size()==1 else -1)
		return
	var c:=_contact(track)
	if read_only or c.is_empty(): return
	calls[track]={"good":signs.ready(c,now),"left":to.size(),"told":false}
	for id:int in to: _request({"action":"report","track":track,"recipient":id},"",true)

# A teammate's card can be dragged too, and so can Everyone. A press that stays on it is still its button's.
func _card_input(event:InputEvent, index:int) -> void:
	if not event is InputEventMouse: return
	var card:Button=warn_all if index==EVERYONE else ally_rows[index].button
	if map.drag.get("card",-1)==index:
		# Its release would not come here, so a middle button or the wheel lets go and does no more.
		if event is InputEventMouseButton and event.button_index not in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_RIGHT]:
			map.reset_gesture()
			return
		var moved:InputEventMouse=event.duplicate()
		moved.position+=card.position
		map._gui_input(moved)
		return
	if event is InputEventMouseButton:
		if event.button_index==MOUSE_BUTTON_LEFT: card_press=event.position if event.pressed else Vector2.INF
		elif index!=EVERYONE and event.button_index==MOUSE_BUTTON_RIGHT and not event.pressed and Rect2(Vector2.ZERO,card.size).has_point(event.position):
			_map_context("ally",_seat(index).get("id",-1),Vector2.ZERO,event.position+card.position)
		return
	var ally:=_seat(index)
	if read_only or overlay.visible: return
	if index==EVERYONE:
		if not allies.any(func(a): return a.alive): return
	elif ally.is_empty() or not ally.alive: return
	if not card_press.is_finite() or not event.button_mask&MOUSE_BUTTON_MASK_LEFT or card_press.distance_to(event.position)<Map.DRAG_PIXELS: return
	card_press=Vector2.INF
	# This makes the button forget its press.
	card.disabled=true
	card.disabled=false
	map.hold_card(ally.get("id",-1),index,event.position+card.position)

# Space. The server's relay skips whom the report wouldn't help, so a far one goes to everybody as a report.
func _warn_all(aim:Dictionary) -> void:
	if read_only: return
	var c:=_contact(aim.id) if aim.kind=="contact" else {}
	if c.is_empty(): _refuse(tr("Point at a contact."))
	elif not c.useful.is_empty():
		calls[c.id]={"good":signs.ready(c,now),"left":1,"told":false}
		_request({"action":"relay","track":c.id,"recipient":-1},tr("Report relayed."))
	elif allies.any(func(a): return a.alive and not _knows(a.id,c)): _report(c.id,-1)
	else: _refuse(tr("Squad already informed" if allies.any(func(a): return a.alive) else "No living recipients"))
	map.reset_gesture()

func _knows(id:int, contact:Dictionary) -> bool:
	return contact.knows.any(func(i): return int(i)==id)

func handle_key(event:InputEventKey) -> bool:
	if not event.pressed or event.echo: return false
	var code:=event.physical_keycode if event.physical_keycode else event.keycode
	if code==KEY_ESCAPE:
		if overlay.visible:
			_close()
			return true
		if not map.drag.is_empty():
			map.reset_gesture()
			return true
		if recipient>=0 or map.pinned>=0:
			select_member(-1)
			return true
		return false
	if event.ctrl_pressed or event.alt_pressed or event.meta_pressed: return false
	if code>=KEY_1 and code<=KEY_4:
		if overlay.visible or map.guiding() or map.rerouting():
			_close()
			_select_seat(code-KEY_1)
		else: _call_seat(code-KEY_1,_aim())
		return true
	# Space would press the button that was clicked last.
	if map.guiding() or map.rerouting(): return code==KEY_SPACE
	if overlay.visible: return code==KEY_SPACE and menu_kind!="profile"
	if read_only: return false
	var aim:=_aim()
	match code:
		KEY_SPACE: _warn_all(aim)
		KEY_V: _scan(aim)
		KEY_F:
			if vision.visible: _toggle_vision(_ally(aim.id if aim.kind=="ally" else recipient))
		_: return false
	return true

func _hover(kind:String,_id:int) -> void:
	if kind in ["contact","flag"]: feedback_until=-1
	_preview()

func _member_list(ids:Array,seats:bool) -> String:
	var names:=PackedStringArray()
	for id:int in ids:
		var ally:=_ally(id)
		if not ally.is_empty(): names.append(str(ally.member+1) if seats else ops.agent_name(id))
	if TranslationServer.get_locale().begins_with("ja"):
		return ("隊員" if seats else "")+"・".join(names)
	var prefix:=""
	if seats: prefix="seat " if names.size()==1 else "seats "
	if names.size()<2: return prefix+", ".join(names)
	var last:=names[-1]
	names.resize(names.size()-1)
	return prefix+", ".join(names)+" and "+last

func _awareness_text(c:Dictionary,witnesses:Array,needs:Array,uninformed:bool,seats:bool) -> String:
	var observer := _member_list(witnesses,seats) if not witnesses.is_empty() else tr("unknown observer")
	var evidence: String
	if c.last_source=="visual":
		evidence=tr("Seen by %s" if c.current else "Last seen by %s")%observer
	else:
		var source:=map.source_name(c.last_source)
		evidence=tr("%s from %s" if c.current else "Last %s from %s")%[source if c.current else source.to_lower(),observer]
	var awareness:String
	if recipient>=0:
		var selected:=_ally(recipient)
		var who:String=tr("Seat %d")%(selected.member+1) if seats else ops.agent_name(recipient)
		if not selected.alive: awareness=tr("%s has bailed out")%who
		elif not needs.is_empty(): awareness=tr("%s needs this report")%who
		elif uninformed: awareness=tr("%s has no report yet")%who
		else: awareness=tr("%s is already informed")%who
	elif needs.is_empty():
		if uninformed: awareness="No priority relay"
		else: awareness="Squad already informed" if allies.any(func(a): return a.alive) else "No living recipients"
	else:
		awareness=tr("%s needs this report" if needs.size()==1 else "%s need this report")%_member_list(needs,seats)
		if seats: awareness=awareness.substr(0,1).to_upper()+tr(awareness).substr(1)
	return evidence+"   ·   "+tr(awareness)

func _show_awareness() -> void:
	awareness_label.visible=true
	map.tooltip_text=""
	var contact:=_contact(_aim().id) if _aim().kind=="contact" else {}
	if contact.is_empty():
		awareness_label.text=_control_hint()
		awareness_label.add_theme_color_override("font_color",MUTED)
		return
	var witnesses:Array=contact.observers if contact.current else contact.get("last_observers",[])
	var needs:Array=contact.useful.filter(func(id): return recipient<0 or int(id)==recipient)
	var uninformed:=allies.any(func(a): return a.alive and (recipient<0 or recipient==a.id) and not _knows(a.id,contact))
	var full:=_awareness_text(contact,witnesses,needs,uninformed,false)
	var whole:String=ops.in_full(_awareness_text.bind(contact,witnesses,needs,uninformed,false))
	awareness_label.add_theme_color_override("font_color",MINT)
	if body_font.get_string_size(full,HORIZONTAL_ALIGNMENT_LEFT,-1,16).x<=awareness_label.size.x:
		awareness_label.text=full
		if whole!=full: map.tooltip_text=whole
	else:
		awareness_label.text=_awareness_text(contact,witnesses,needs,uninformed,true)
		map.tooltip_text=whole

func _detail() -> void:
	detail_label.tooltip_text=""
	tally.hide()
	var aim:=_aim()
	var c:=_contact(aim.id) if aim.kind=="contact" else {}
	if not c.is_empty():
		var age:=maxi(0,int(ops.elapsed-c.observed_at))
		_say(detail_label,func() -> String:
			var line:=tr("%s   ·   %s   ·   %ds ago")%[ops.contact_label(c)+_of_squad(c),map.reading_name(c),age]
			var altitude:String=ops.altitude_label(c,recipient)
			return line if altitude.is_empty() else line+"   ·   "+altitude)
		return
	var held:=_flag_order(aim.id) if aim.kind=="flag" else {}
	if not held.is_empty():
		_say(detail_label,func() -> String: return "%s  ·  %s"%[tr(held.kind.capitalize()),_for_whom(held.ids)])
		return
	var ally:=_ally(aim.id) if aim.kind=="ally" else {}
	if not ally.is_empty():
		_say(detail_label,func() -> String: return "%s  ·  %s"%[ops.agent_name(ally.id),_condition(ally)])
		return
	detail_label.text=""
	var kinds:=_contact_kinds()
	tally.tooltip_text="" if _rivals()<0 else tr("%d of %d rivals found")%[_found(),_rivals()]+"  ·  "
	tally.tooltip_text+=tr("%d in sight  ·  %d detected  ·  %d lost")%kinds.map(func(kind): return kind.size())
	tally.accessibility_name=tally.tooltip_text
	tally.show()

# Rivals still in the fight, or -1 when the server doesn't say.
func _rivals() -> int:
	if ops.standing.is_empty(): return -1
	var count:=0
	for i in ops.standing.size():
		if i!=team: count+=int(ops.standing[i])
	return count

func _found() -> int:
	return signs.rivals.size() if _rivals()<0 else mini(signs.rivals.size(),_rivals())

func _unfound() -> int:
	return _rivals()-_found() if _rivals()>=0 else 0

# The rivals found: in sight or marked, on radar or given away by a shot or Trion, lost.
func _contact_kinds() -> Array:
	var kinds:=[[],[],[]]
	for c:Dictionary in signs.rivals.slice(0,_found()): kinds[0 if c.source in ["visual","mark"] else (1 if c.current else 2)].append(c)
	return kinds

# The desk's own color is the first one, so a rival squad that has it elsewhere takes the one this squad left.
func _squad_color(other:int) -> Color:
	return Views.COLORS[(team if other==0 else other)%Views.COLORS.size()]

# The emblem of the squad of a rival, once somebody saw one of them: the standard one if it drew none. Or null.
func _crest(id:int) -> Texture2D:
	var contact:=_contact(id)
	var other:=-1 if contact.is_empty() else ops.squad_of(contact)
	if other<0 or contact.team_id<0 and not ops.emblems.has(other): return null
	var drawn:Texture2D=emblems.texture(ops.emblems.get(other)) if emblems else null
	var key:=[other,drawn!=null]
	if not crests.has(key):
		crests[key]=Emblem.crest(Marshalls.base64_to_raw(drawn.get_meta(&"text")) if drawn else Emblem.standard,_squad_color(other))
	return crests[key]

func _of_squad(contact:Dictionary) -> String:
	var other:=ops.squad_of(contact)
	return "" if other<0 or not ops.squads.has(other) else "   ·   "+ops._short(Names.squad_short(ops.squads[other]))

# How many of the rivals are found, a gem for each of them, drawn as the map draws it, and a "?" for each not found.
func _draw_tally() -> void:
	const STEP := 21.0
	var kinds:=_contact_kinds()
	var words:=("%d / %d"%[_found(),_rivals()]) if _rivals()>=0 else str(_found())
	var wide:=bold_font.get_string_size(words,HORIZONTAL_ALIGNMENT_LEFT,-1,22).x
	var unknown:=_unfound()
	var total:=wide
	for kind:Array in kinds:
		if not kind.is_empty(): total+=26.0+kind.size()*STEP
	if unknown>0: total+=26.0+unknown*STEP
	var x:=(tally.size.x-total)*0.5
	tally.draw_string(bold_font,Vector2(x,28),words,HORIZONTAL_ALIGNMENT_LEFT,-1,22,TEXT)
	x+=wide
	for i in 4:
		var count:int=unknown if i==3 else kinds[i].size()
		if count==0: continue
		tally.draw_line(Vector2(x+13,8),Vector2(x+13,32),BORDER,1.0)
		x+=26.0
		for k in count:
			if i==3: _draw_unknown(tally,Vector2(x+STEP*0.5,20))
			else:
				var tint:Color=map._contact_color(kinds[i][k])
				var fresh:=0.0 if map.still else maxf(0.0,1.0-(now-signs.born.get(kinds[i][k].id,-1.0))*3.0)
				Map.gem(tally,Vector2(x+STEP*0.5,20),7.0*(1.0+0.7*fresh),tint,tint if i==0 else NAVY,i<2,2.0)
			x+=STEP

func _draw_unknown(on:Control, at:Vector2) -> void:
	on.draw_string(bold_font,at+Vector2(-5,7),"?",HORIZONTAL_ALIGNMENT_LEFT,-1,20,MUTED)

# [what to do, what it does] or ["", what a gem means].
func _help_rows() -> Array:
	var rows:=[["Hover","Look closer"],["Click an ally","Focus on them"]] if read_only else [
		["Drag a contact","To an ally: warn them. To the ground: expect it there"],
		["Drag an ally or Everyone","To the ground: go there. To an ally: cover them"],
		["Drag an order's flag","Move the order. Right-click it to cancel"],
		["Drag its line","Add a stop"],
		["Right-drag","An arrow for the squad, or the ally it starts on"],
		["Right-click","More orders"]]
	return rows+[["","In sight or marked"],["","On radar, or a trace of Trion"],["","Lost. A Bagworm hides its wearer from radar."],["","A rival nobody has found"],
		["","Your captain's rally. It comes before your orders"]]

func _open_help() -> void:
	_close_help()
	var rows:=_help_rows()
	help_panel=Panel.new()
	help_panel.name="HelpPanel"
	map.add_child(help_panel)
	help_panel.mouse_filter=Control.MOUSE_FILTER_IGNORE
	help_panel.add_theme_stylebox_override("panel",_box(NAVY,MINT,5))
	help_panel.size=Vector2(560,20+rows.size()*27)
	help_panel.position=Vector2(help.position.x+help.size.x-help_panel.size.x,54)
	var gems:=0
	for i in rows.size():
		var y:=10.0+i*27
		if rows[i][0]!="":
			_label(help_panel,rows[i][0],Rect2(16,y,180,27),15,MINT,bold_font)
			_label(help_panel,rows[i][1],Rect2(200,y,346,27),15,TEXT)
			continue
		_mark(help_panel,Vector2(26,y+13),_draw_gem.bind(gems))
		_label(help_panel,rows[i][1],Rect2(50,y,496,27),15,TEXT)
		gems+=1

# A small drawing that lets the pointer through.
func _mark(host:Control, at:Vector2, drawing:Callable) -> Control:
	var node:=Control.new()
	host.add_child(node)
	node.mouse_filter=Control.MOUSE_FILTER_IGNORE
	node.position=at
	node.draw.connect(func(): drawing.call(node))
	return node

func _draw_gem(on:Control, kind:int) -> void:
	if kind==3:
		_draw_unknown(on,Vector2.ZERO)
		return
	if kind==4:
		Radio.draw_icon(on,"rally",Vector2.ZERO,0.9,Map.GOLD)
		return
	var tint:Color=[Map.STRANGER,Map.STRANGER,Map.LOST][kind]
	Map.gem(on,Vector2.ZERO,8.0,tint,tint if kind==0 else NAVY,kind<2,2.0)

func _close_help() -> void:
	if help_panel: help_panel.queue_free()
	help_panel=null

func _preview() -> void:
	_light_keys()
	if not map.guiding():
		_show_awareness()
		var act:Dictionary=map.landing()
		if not act.is_empty():
			feedback_until=-1
			tally.hide()
			_say(detail_label,_act_words.bind(act))
		elif now>=feedback_until: _detail()
		return
	map.tooltip_text=""
	tally.hide()
	feedback_until=-1
	detail_label.tooltip_text=""
	awareness_label.visible=true
	awareness_label.add_theme_color_override("font_color",ops.GUIDE)
	var to:String=tr("Whole squad") if map.drag.id<0 else ops.agent_name(map.drag.id)
	awareness_label.text=tr("Guide  ·  %s  ·  4 s")%to+"   ·   "+tr("Release to share  ·  Esc to cancel")
	if not map.valid_tip():
		detail_label.text=tr("Draw inside the map.")
		return
	var end:Vector2=map.world_at(map.pointer)
	detail_label.text="%s  →  %s     %s  ·  %d m"%[map.grid_reference(map.drag.from),map.grid_reference(end),
			tr(ops.bearing(end-map.drag.from)),roundi(end.distance_to(map.drag.from))]

# What letting go now does.
func _act_words(act:Dictionary) -> String:
	match act.act:
		"warn": return tr("Warn")+"  ·  "+_whom(act.to[0] if act.to.size()==1 else -1)
		"cover": return tr("Cover ally")+"  ·  "+ops.agent_name(act.id)
		"go": return tr("Regroup here" if act.kind=="regroup" else "Go here")+"  ·  "+_whom(act.to)
		"join": return tr("Same order")+"  ·  "+_whom(act.to)
	return tr("It may go here")

func _whom(to:int) -> String:
	if to==Radio.ALL_BUT_SNIPERS: return tr("All but Snipers")
	return tr("Whole squad") if to<0 else ops.agent_name(to)

func _marks(p:Vector2) -> Array:
	return [roundi(p.x*1000),roundi(p.y*1000)]

func _guide(start:Vector2, tip:Vector2, to:int) -> void:
	if read_only or overlay.visible: return
	if to>=0 and not _ally(to).get("alive",false):
		_refuse(tr(ERRORS.no_recipient))
		return
	_request({"action":"guide","start":_marks(start),"end":_marks(tip),"recipient":to},
			tr("Direction shared with %s.")%(tr("the squad") if to<0 else ops.agent_name(to)))

func _control_hint() -> String:
	match map.hover.kind:
		"flag": return "Drag to move  ·  Right-click to cancel"
		"line": return "Drag to add a stop"
	return ""

func _feedback(message:String) -> void:
	tally.hide()
	detail_label.text=message
	detail_label.tooltip_text=""
	feedback_until=now+3.0

func _map_click(kind:String,id:int) -> void:
	if overlay.visible: return
	if kind=="ally":
		var ally:=_ally(id)
		if not ally.is_empty() and ally.alive: select_member(id)
	else:
		map.pinned=id if kind=="contact" else -1
		_preview()

# The order that this teammate has, with everybody who has the same one, or {}.
func _flag_order(id:int) -> Dictionary:
	var held:Array=map.orders().filter(func(row): return id in row.ids)
	return {} if held.is_empty() else held[0]

func _for_whom(ids:Array) -> String:
	return tr("Whole squad") if ids.size()==allies.filter(func(a): return a.alive).size() else _member_list(ids,false)

# An order's flag, stop or line was dragged. One order for everybody, if everybody goes the same way.
func _reroute(kind:String, ways:Dictionary) -> void:
	var all:bool=ways.size()==allies.filter(func(a): return a.alive).size()
	var way:PackedVector2Array=ways.values()[0]
	if all and ways.values().all(func(other): return other==way):
		_send_order(kind,way[-1],-1,way,-1)
		return
	for id:int in ways: _send_order(kind,ways[id][-1],-1,ways[id],id)

func _send_order(kind:String, point:Vector2, ally:int, route:PackedVector2Array, to:int) -> void:
	if read_only: return
	var marks := []
	if route.is_empty(): route.append(point)
	for p: Vector2 in route: marks.append(_marks(p))
	_request({"action":"order","kind":kind,"recipient":to,"ally":ally,"route":marks},
			tr("Order sent to %s.")%(tr("the squad") if to==-1 else _whom(to)))

# V asks for a scan: of the teammate pointed at, or the one picked, or whoever is best placed to give one.
# The one place that sends it.
func _scan(aim:Dictionary) -> void:
	if read_only: return
	var ally:=_ally(aim.id if aim.kind=="ally" else recipient)
	if ally.is_empty():
		for other:Dictionary in allies:
			if not other.alive or not other.radar_active or signs.fighting(other,now): continue
			if ally.is_empty() or other.trion>ally.trion: ally=other
	if ally.is_empty() or not ally.alive: _refuse(tr(ERRORS.scan_unavailable))
	elif not ally.radar_active: _refuse(tr("The selected agent's radar is off."))
	else: _request({"action":"scan","recipient":ally.id},tr("Focused scan requested."))

# F: night vision, or underwater vision for a diver.
func _toggle_vision(ally:Dictionary) -> void:
	refresh()  # Its button shows what is on, not what was asked.
	if ally.is_empty() or not ally.alive:
		_refuse(tr("Select a living ally."))
		return
	var underwater:bool=ally.submerged
	var enabled:bool=not ally["water_optics" if underwater else "visual_support"]
	if enabled and not underwater and not ally.get("vision_power",true):
		_refuse(tr("Insufficient trion"))
		return
	var message:=tr("Water optics on" if enabled else "Water optics off") if underwater else tr("Night vision on" if enabled else "Night vision off")
	_request({"action":"vision","recipient":ally.id,"enabled":enabled,"underwater":underwater},message)

func _cancel_order(id:int) -> void:
	if read_only: return
	_request({"action":"cancel","recipient":id},tr("Order cancelled."))

func _outside_menu(event:InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		_close()
		overlay.accept_event()

func _close() -> void:
	overlay.hide()
	if popover:
		overlay.remove_child(popover)
		popover.queue_free()
		popover=null
	menu_kind=""

func _panel_at(kind:String, position_:Vector2, extent:Vector2) -> void:
	_close()
	get_viewport().gui_release_focus()  # A key is for the menu now, not for the button clicked last.
	menu_kind=kind
	overlay.show()
	popover=Panel.new()
	overlay.add_child(popover)
	popover.add_theme_stylebox_override("panel",_box(NAVY,MINT,5))
	popover.mouse_filter=Control.MOUSE_FILTER_STOP
	popover.position=position_.clamp(Vector2(6,6),size-extent-Vector2(6,6))
	popover.size=extent

func _map_context(kind:String,id:int,point:Vector2,screen:Vector2) -> void:
	if read_only or overlay.visible or kind=="": return
	if kind=="line": kind="map"
	var row:=_contact(id) if kind=="contact" else _ally(id)
	if kind in ["contact","ally"]:
		if row.is_empty() or not row.get("alive",true): return
		point=row.pos
	_open_wheel(kind,id,point,screen)

func _identify(id:int,screen:Vector2) -> void:
	var c:=_contact(id)
	if c.is_empty(): return
	var choices:Array=ops.assessments(c)
	var menu_height:=54.0+choices.size()*33
	_panel_at("assess",screen+Vector2(12,8),Vector2(250,menu_height))
	_say(_label(popover,"",Rect2(12,5,228,33),16,MINT,bold_font),func() -> String: return tr("Identify")+" · "+map.source_name(c.source))
	for i in choices.size():
		var choice:Dictionary=choices[i]
		var btn:=_button(popover,choice.label,Rect2(8,42+i*33,234,30),_run_choice.bind(_assess.bind(id,choice.key)))
		btn.alignment=HORIZONTAL_ALIGNMENT_LEFT
		btn.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
		if choice.key.begins_with("id:"): btn.tooltip_text=ops.in_full(ops.agent_name.bind(int(choice.key.trim_prefix("id:"))))

# One of the wheel's five parts. Near the place that was clicked it doesn't take the pointer, so a second click there
# gives no order, also when the wheel had to move away from the page's edge.
class Slice extends Button:
	const OUT := 88.0
	const IN := 30.0
	var middle := 0.0
	var drawing: Callable
	var opened := Vector2.ZERO  # The place clicked, from the wheel's corner.

	func _has_point(at:Vector2) -> bool:
		var way:=at-size*0.5
		return not disabled and at.distance_to(opened)>IN and way.length()>IN and way.length()<OUT and absf(angle_difference(middle,way.angle()))<TAU/10

	func _draw() -> void:
		var edge:=PackedVector2Array()
		for i in 13: edge.append(size*0.5+Vector2.from_angle(middle+(i/6.0-1.0)*(TAU/10-0.02))*OUT)
		for i in 13: edge.append(size*0.5+Vector2.from_angle(middle-(i/6.0-1.0)*(TAU/10-0.05))*IN)
		var lit:=not disabled and is_hovered()
		draw_colored_polygon(edge,Color(PANEL,0.3) if disabled else (DROP if lit else PANEL))
		if disabled: return
		edge.append(edge[0])
		draw_polyline(edge,INK if lit else BORDER,1.5,true)
		drawing.call(self,size*0.5+Vector2.from_angle(middle)*60.0,INK)

# The wheel of orders at the place, contact or teammate clicked, for the teammate picked or for everybody. Each has its
# own direction, always the same. The lower left one identifies a contact, cancels an order (a teammate's, or the one
# whose flag was clicked), or on the ground gathers all but the Snipers. Anywhere else lets go.
func _open_wheel(kind:String,id:int,point:Vector2,screen:Vector2) -> void:
	var to:=recipient
	var who:=_whom.bind(to)
	var none:=PackedVector2Array()
	var order_:=func(what:String) -> Callable: return _send_order.bind(what,point,id if what=="cover" else -1,none,to)
	var standing_order:String=_ally(id).get("order",{}).get("order_kind","") if kind=="ally" else ""
	# [its icon, its words, for whom, what it does]
	var parts:=[
		["investigate","Investigate",who,order_.call("investigate")],
		["regroup","Regroup here",who,order_.call("regroup")],
		["withdraw","Withdraw here",who,order_.call("withdraw")],
		[],
		["avoid","Avoid",who,order_.call("avoid")]]
	match kind:
		"map":
			var snipers:=allies.filter(func(a): return a.alive and a.get("role","")=="Sniper").size()
			if snipers>0 and allies.any(func(a): return a.alive and a.get("role","")!="Sniper"):
				parts[3]=["regroup_no_snipers","Regroup here",_whom.bind(Radio.ALL_BUT_SNIPERS),_send_order.bind("regroup",point,-1,none,Radio.ALL_BUT_SNIPERS)]
		"contact": parts[3]=["identify","Identify",Callable(),_identify.bind(id,screen)]
		"ally":
			parts[0]=["cover","Cover ally",who,order_.call("cover")] if to!=id else []
			parts[4]=[]
			if not standing_order.is_empty(): parts[3]=["cancel "+standing_order,"Cancel order",ops.agent_name.bind(id),_cancel_order.bind(id)]
		"flag":
			var held:=_flag_order(id)
			if held.is_empty(): return
			parts[3]=["cancel "+held.kind,"Cancel order",_for_whom.bind(held.ids),func(): for one:int in held.ids: _cancel_order(one)]
	var span:=Vector2.ONE*Slice.OUT*2.0
	_panel_at("order",screen-span*0.5,span)
	# Its words lie under it. Opened from a card it stays above the cards.
	popover.position.y=minf(popover.position.y,(Map.AREA.end.y if screen.y>Map.AREA.end.y else size.y)-span.y-40.0)
	popover.add_theme_stylebox_override("panel",StyleBoxEmpty.new())
	popover.mouse_filter=Control.MOUSE_FILTER_IGNORE
	var words:=_label(popover,"",Rect2(0,span.y+6,480,28),16,TEXT,bold_font)
	words.name="Words"
	words.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	words.add_theme_stylebox_override("normal",_box(NAVY,MINT))
	words.hide()
	_mark(popover,span*0.5,func(on:Control):
		on.draw_circle(Vector2.ZERO,Slice.IN-3,NAVY)
		Radio.draw_icon(on,"close",Vector2.ZERO,0.5,MUTED))
	for i in parts.size():
		var part:Array=parts[i]
		var slice:=Slice.new()
		popover.add_child(slice)
		slice.size=span
		slice.middle=-PI/2+i*TAU/5
		slice.opened=screen-popover.position
		slice.disabled=part.is_empty()
		slice.focus_mode=Control.FOCUS_NONE  # Space and Enter are never for a part.
		for state:String in ["normal","hover","pressed","hover_pressed","disabled"]: slice.add_theme_stylebox_override(state,StyleBoxEmpty.new())
		if part.is_empty(): continue
		slice.name=part[0].to_pascal_case()
		slice.drawing=func(on:Control, at:Vector2, tint:Color): Radio.draw_icon(on,part[0],at,1.3,tint)
		var say:=func() -> String:
			return tr(part[1])+("  ·  "+str(part[2].call()) if part[2].is_valid() else "")
		slice.accessibility_name=ops.in_full(say)
		slice.mouse_entered.connect(func():
			words.size.x=480
			_say(words,say)
			words.mouse_filter=Control.MOUSE_FILTER_IGNORE
			words.size.x=words.get_theme_font("font").get_string_size(words.text,HORIZONTAL_ALIGNMENT_LEFT,-1,16).x+28
			words.position.x=clampf(span.x*0.5-words.size.x*0.5,6.0-popover.position.x,size.x-6.0-words.size.x-popover.position.x)
			words.show())
		slice.mouse_exited.connect(words.hide)
		slice.gui_input.connect(func(event:InputEvent):
			if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_RIGHT and event.pressed: _close())
		slice.pressed.connect(func(): _run_choice(part[3]))

func _run_choice(callback:Callable) -> void:
	_close()
	callback.call()

func _assess(id:int,key:String) -> void:
	if read_only: return
	_request({"action":"assess","track":id,"key":key},tr("Assessment updated."))

func _open_profile() -> void:
	if read_only: return
	_panel_at("profile",Vector2(226,126),Vector2(828,464))
	_label(popover,"Operator profile",Rect2(24,17,425,42),28,TEXT,bold_font)
	var who:=_label(popover,ops.operator_name,Rect2(492,20,300,34),20,MINT,mono_font)
	who.tooltip_text=ops.operator_name
	who.mouse_filter=Control.MOUSE_FILTER_PASS
	for i in PROFILE_KEYS.size():
		var y:=70+i*52
		_rect(popover,Rect2(24,y,780,1),BORDER)
		_label(popover,PROFILE_NAMES[i],Rect2(24,y+2,212,32),18,TEXT,bold_font)
		_label(popover,"—",Rect2(235,y+2,60,32),21,MINT,mono_font)
	_label(popover,"Ratings unavailable",Rect2(24,397,490,32),16,MUTED)
	_button(popover,"Close",Rect2(687,396,113,38),_close)

static func injuries(missing: Dictionary) -> String:
	var parts := PackedStringArray()
	for limb: String in ["arm","leg"]:
		var left := missing.has("left_"+limb)
		var right := missing.has("right_"+limb)
		if left and right: parts.append("both "+limb+"s")
		elif left: parts.append("left "+limb)
		elif right: parts.append("right "+limb)
	if parts.is_empty(): return ""
	for i in parts.size(): parts[i] = str(TranslationServer.translate(parts[i]))
	return str(TranslationServer.translate("Lost %s"))%str(TranslationServer.translate(" and ")).join(parts)

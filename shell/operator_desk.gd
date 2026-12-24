# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Control

signal pause_requested

const Map = preload("res://shell/operator_map.gd")
const MAX_ROUTE_POINTS := 3
const NAVY := Color("#101c28")
const PANEL := Color("#172b39")
const BORDER := Color("#34515f")
const CELL := Color("#203744")
const MINT := Color("#85e8be")
const TEXT := Color("#eff4ee")
const MUTED := Color("#adc0c5")
const AMBER := Color("#f3cf92")
const PROFILE_KEYS := ["trion","mechanical","analysis","parallel","tactics","command"]
const PROFILE_NAMES := ["Trion","Mechanical Operation","Data Analysis","Parallel Processing","Tactics","Command"]
var ops := preload("res://shell/operator_radio.gd").new()
var team := 0
var read_only := false
var recipient := -1
var map=Map.new()
var allies:Array=[]
var contacts:Array=[]
var orders:Array=[]
var ally_rows:Array=[]
var order_rows:Array=[]
var comms:Array=[]
var history_rows:Array=[]
var overlay:Control
var popover:Panel
var menu_kind := ""
var route_kind := ""
var route_recipient := -1
var route_points:=PackedVector2Array()
var hovered := {"kind":"","id":-1}
var feedback_until := -1.0
var clock_label:Label
var team_label:Label
var passage_key:Label
var recipient_label:Label
var squad_button:Button
var detail_label:Label
var controls_label:Label
var awareness_label:Label
var review_button:Button
var relay_button:Button
var review_list:ItemList
var pending_reports:Dictionary={}
var feed_label:Label
var empty_orders:Label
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

func setup(field_names: Array, page: Dictionary, view_only: bool, command: Callable, fonts: Array) -> void:
	stage_name = field_names[0]
	conditions = {"weather":field_names[1],"time":field_names[2]}
	team = int(page.team)
	read_only = view_only
	send = command
	map.inspect_only = view_only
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
	var refusal := ""
	for reply: Array in page.get("replies",[]):
		if int(reply[0]) <= last_reply: continue
		last_reply = int(reply[0])
		if pending.has(last_reply):
			var request: Dictionary = pending[last_reply]
			var code: String = reply[1]
			if code == "OK":
				_feedback(request.message)
				if request.has("pos"): map.last_shared = {"time":ops.elapsed,"pos":request.pos}
			else:
				refusal = tr(ERRORS.get(code,"Unable to comply."))
		for seq: int in pending.keys():
			if seq <= last_reply: pending.erase(seq)
	if not refusal.is_empty(): _feedback(refusal)
	refresh()

const ERRORS := {
	"captain_only":"Only the squad captain can issue orders.", "expired":"Contact expired.",
	"invalid_guide":"Draw inside the map.", "informed":"No one needs this report now.",
	"needs_sighting":"That assessment needs a sighting.", "no_recipient":"No living recipient.",
	"route_blocked":"Route blocked. Unable to follow.", "ally_unavailable":"Cover target unavailable.",
	"no_order":"No active order.", "scan_unavailable":"Scan unavailable. Check trion or the active scan.",
	"select_diver":"Select a diver.", "use_water":"Use underwater visual support.",
	"no_power":"Insufficient trion", "daylight":"Daylight.", "unchanged":"Setting unchanged."
}

func _request(command: Dictionary, message: String, mark := Vector2.INF) -> void:
	if read_only: return
	var seq: int = send.call(command)
	if seq <= 0:
		_feedback(tr("No Operator link."))
		return
	if pending.size() >= 8: pending.erase(pending.keys()[0])
	pending[seq] = {"message":message}
	if command.action=="relay": pending[seq].relay=command.track
	if mark.is_finite(): pending[seq].pos = mark

func _box(bg:Color, edge:Color, radius:=4) -> StyleBoxFlat:
	var style:=StyleBoxFlat.new()
	style.bg_color=bg
	style.border_color=edge
	style.set_border_width_all(1)
	style.set_corner_radius_all(radius)
	return style

func _rect(host:Control, box:Rect2, tint:Color) -> void:
	var element:=ColorRect.new()
	element.color=tint
	element.mouse_filter=Control.MOUSE_FILTER_IGNORE
	host.add_child(element)
	element.position=box.position
	element.size=box.size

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
	_rect(self,Rect2(0,0,1280,720),NAVY)
	_rect(self,Rect2(0,0,1280,73),PANEL)
	_rect(self,Rect2(24,18,4,38),MINT)
	_label(self,"Operations desk",Rect2(41,9,305,45),33,TEXT,bold_font)
	# A view-only desk has no Relay: its reports button takes Relay's place, and the header line its room,
	# which then also says "Bailed out" (frozen's line is 475 px wide).
	var spare:=126 if read_only else 0
	team_label=_label(self,"",Rect2(43,48,320+spare,20),14,MUTED)
	review_button=_button(self,"No reports pending",Rect2(373+spare,17,207,38),_open_reports)
	review_button.name="ReviewReports"
	relay_button=_button(self,"E   Relay",Rect2(590,17,116,38),_relay)
	relay_button.visible=not read_only
	relay_button.tooltip_text="Only members who need the selected report will receive it."
	clock_label=_label(self,"",Rect2(720,16,280,40),21,TEXT,mono_font)
	clock_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
	if read_only:
		var status:=_label(self,"View only",Rect2(1020,20,151,34),18,MINT,bold_font)
		status.name="ViewOnly"
		status.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	else:
		_button(self,"Operator profile",Rect2(1020,20,151,34),_open_profile).name="Profile"
	_button(self,"Menu",Rect2(1181,20,76,34),func(): pause_requested.emit()).name="Menu"
	_label(self,"Tactical map",Rect2(24,77,258,31),21,TEXT,bold_font)
	passage_key=_label(self,"■  Traversed passage",Rect2(218,81,180,25),15,Map.PASSAGE)
	_label(self,"○  Ally",Rect2(403,81,70,25),15,MINT)
	_label(self,"◇  Radar",Rect2(473,81,85,25),15,AMBER)
	_label(self,"◆  Sight",Rect2(558,81,81,25),15,Map.SIGHT)
	_label(self,"◇  Last known",Rect2(639,81,124,25),15,MUTED)
	_label(self,"NORTH UP",Rect2(750,81,94,25),13,MUTED,mono_font).horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
	map.name="TacticalMap"
	add_child(map)
	map.position=Vector2(24,113)
	map.size=Vector2(822,419)
	map.clicked.connect(_map_click)
	map.needs_relay=pending_reports
	map.guided.connect(_guide)
	map.preview_changed.connect(_preview)
	map.context.connect(_map_context)
	map.hover_changed.connect(_hover)
	_rect(self,Rect2(24,532,822,54),CELL)
	detail_label=_label(self,"",Rect2(34,532,800,26),16,TEXT)
	detail_label.mouse_filter=Control.MOUSE_FILTER_PASS
	awareness_label=_label(self,"",Rect2(34,556,800,28),16,MINT)
	awareness_label.name="ContactAwareness"
	controls_label=_label(self,"",Rect2(25,588,555,25),15,MUTED)
	_label(self,"Wheel to zoom  ·  Middle-drag to pan",Rect2(580,588,266,25),15,MUTED).horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
	_label(self,"Squad comms",Rect2(25,616,330,28),20,TEXT,bold_font)
	for i in 3:
		var tm:=_label(self,"",Rect2(26,648+i*21,56,20),14,MINT,mono_font)
		var msg:=_label(self,"",Rect2(90,647+i*21,751,22),16,TEXT)
		history_rows.append([tm,msg])
	feed_label=_label(self,"Channel clear",Rect2(26,652,640,23),15,MUTED)
	_rect(self,Rect2(863,85,1,616),BORDER)
	_label(self,"Squad" if read_only else "Recipients",Rect2(882,77,200,31),21,TEXT,bold_font)
	_label(self,"Keys 1–4",Rect2(1000,77,96,31),16,MUTED)
	squad_button=_button(self,"Whole squad",Rect2(1106,82,150,30),func(): select_member(-1))
	squad_button.name="WholeSquad"
	recipient_label=_label(self,"",Rect2(883,115,371,26),16,MINT)
	for i in 4:
		var y:=148+i*67
		var seat:=_button(self,"",Rect2(882,y,374,61),_select_seat.bind(i))
		seat.name="Seat"+str(i+1)
		var num:=_label(seat,str(i+1),Rect2(11,15,24,27),21,MINT,mono_font)
		var who:=_label(seat,"",Rect2(44,3,147,29),19,TEXT,bold_font)
		var health:=_label(seat,"",Rect2(194,5,169,25),17,TEXT,mono_font)
		health.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
		var status:=_label(seat,"",Rect2(44,30,317,23),15,MUTED)
		var meter:=ColorRect.new()
		seat.add_child(meter)
		meter.mouse_filter=Control.MOUSE_FILTER_IGNORE
		meter.position=Vector2(44,55)
		meter.size=Vector2(305,2)
		meter.color=MINT
		ally_rows.append({"button":seat,"number":num,"name":who,"health":health,"status":status,"meter":meter})
	scan=_button(self,"Request radar scan",Rect2(882,421,374,32),_scan)
	scan.name="RequestScan"
	scan.visible=not read_only
	vision=_button(self,"Night vision off",Rect2(1074,421,182,32),_toggle_vision)
	vision.name="VisualSupport"
	vision.toggle_mode=true
	for control:Button in [scan,vision]:
		var shortcut:=_label(control,"J" if control==scan else "V",Rect2(7,1,17,30),14,MINT,mono_font)
		shortcut.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	var order_top:=421 if read_only else 463
	_label(self,"Orders",Rect2(882,order_top,226,32),21,TEXT,bold_font)
	empty_orders=_label(self,"No orders issued",Rect2(883,order_top+36,295,29),16,MUTED)
	for i in 4:
		var y:=order_top+34+i*49
		var caption:=_label(self,"",Rect2(884,y,294,23),16,TEXT,bold_font)
		var status:=_label(self,"",Rect2(884,y+21,294,21),14,MUTED)
		var cancel:=_button(self,"Cancel",Rect2(1186,y+4,70,29),_cancel.bind(i))
		cancel.name="CancelOrder"+str(i+1)
		order_rows.append([caption,status,cancel])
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
	clock_label.text=tr("%02d:%02d remaining")%[seconds/60,seconds%60]
	if recipient<0:
		recipient_label.text="Viewing all members" if read_only else "To all squad members"
		recipient_label.tooltip_text=""
	else: _say(recipient_label,func() -> String: return tr("Viewing %s" if read_only else "To %s")%ops.agent_name(recipient))
	squad_button.text="Whole squad" if recipient<0 else "Esc · Whole squad"
	orders.clear()
	for i in 4:
		var slot:Dictionary=ally_rows[i]
		var ally:=_seat(i)
		var button:Button=slot.button
		button.disabled=ally.is_empty() or not ally.alive
		var chosen:bool=not ally.is_empty() and ally.id==recipient
		var style_key:=str(chosen)+str(button.disabled)
		if button.get_meta("style_key","")!=style_key:
			var skin:=_box(Color("#26493f") if chosen else (Color("#172733") if button.disabled else CELL),MINT if chosen else BORDER)
			button.add_theme_stylebox_override("normal",skin)
			button.add_theme_stylebox_override("disabled",skin)
			button.set_meta("style_key",style_key)
		slot.get("name").auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED if not ally.is_empty() else Node.AUTO_TRANSLATE_MODE_INHERIT
		slot.get("name").text=ally.name if not ally.is_empty() else "No agent"
		slot.number.modulate=Color.WHITE if not button.disabled else Color("#79838c")
		slot.status.text=tr(_ally_status(ally))
		var response:Dictionary=ally.get("response",{})
		if not response.is_empty():
			var detail:String=tr("Visual confirmed") if response.kind=="visual" else tr("Turned %s")%tr(ops.bearing(response.direction))
			var readback:="%s · %s"%[detail,map.grid_reference(response.pos)]
			slot.status.text=readback if _ally_status(ally)=="Stable" else slot.status.text+" · "+readback
		slot.status.add_theme_color_override("font_color",MUTED if response.is_empty() else MINT)
		if not button.disabled and (conditions.time=="Night" or ally.submerged):
			if ally.submerged:
				slot.status.text+=" · "+tr("Water optics on" if ally.water_optics else "Underwater")
			else:
				slot.status.text+=" · "+tr("Dark area" if ally.dark else "Lit area")
				if ally.visual_support: slot.status.text+=" · "+tr("Night vision on" if ally.dark else "High gain")
		button.tooltip_text=("" if ally.is_empty() else (ops.in_full(ops.agent_name.bind(ally.id))+" · "+slot.status.text))
		button.accessibility_name=tr("Seat %d, %s")%[i+1,button.tooltip_text if not ally.is_empty() else tr("unavailable")]
		slot.health.text=""
		slot.meter.visible=not button.disabled
		if not ally.is_empty() and ally.alive:
			var fraction:=clampf(float(ally.trion)/maxf(0.0001,ally.max_trion),0,1)
			var trion_format:="%.3f / %.3f TR" if ally.max_trion<0.10 else "%.2f / %.2f TR"
			slot.health.text=trion_format%[ally.trion,ally.max_trion]
			slot.meter.size.x=306*fraction
			slot.meter.color=AMBER if ally.leaking else MINT
		if not ally.is_empty() and not ally.get("order",{}).is_empty(): orders.append(ally)
	var selected:=_ally(recipient)
	var can_support:bool=not read_only and not selected.is_empty() and selected.alive
	scan.disabled=not can_support or not selected.get("radar_active",false)
	scan.tooltip_text=tr("Select a living member to request their focused scan.")
	if can_support and not selected.radar_active: scan.tooltip_text=tr("The selected agent's radar is off.")
	var submerged:bool=selected.get("submerged",false)
	vision.visible=not read_only and (conditions.time=="Night" or submerged)
	scan.size.x=184 if vision.visible else 374
	var enabled:bool=selected.get("water_optics" if submerged else "visual_support",false)
	var has_power:bool=selected.get("vision_power",true)
	vision.disabled=not can_support or (not submerged and not enabled and not has_power)
	vision.set_pressed_no_signal(enabled)
	vision.text=tr("Night vision on" if enabled else "Night vision off")
	if submerged:
		vision.text=tr("Water optics on" if enabled else "Water optics off")
	if selected.is_empty(): vision.tooltip_text=tr("Select a living ally.")
	elif submerged: vision.tooltip_text=tr("Improve underwater visibility for this dive.")
	elif not has_power: vision.tooltip_text=tr("Insufficient trion")
	else: vision.tooltip_text=tr("Dark area" if selected.dark else "Lit area")+" · "+tr("Uses trion while active.")
	empty_orders.visible=orders.is_empty()
	for i in 4:
		var row:Array=order_rows[i]
		var exists:=i<orders.size()
		for node in row: node.visible=exists
		if not exists: continue
		var ally:Dictionary=orders[i]
		var order:Dictionary=ally.order
		_say(row[0],func() -> String: return "%s  ·  %s"%[ops.agent_name(ally.id),tr(str(order.get("order_kind","")).capitalize())])
		row[1].text=str(order.get("status","")).capitalize()
		row[2].visible=not read_only and ops.can_command and order.get("status","") in ["acknowledged","active","issued"]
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
	map.observed_now=ops.elapsed
	map.draft=route_points
	map.project_markers()
	_refresh_reports()
	_preview()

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

func _refresh_reports() -> void:
	pending_reports.clear()
	for contact:Dictionary in contacts:
		var needs:Array=contact.useful
		if recipient>=0: needs=[recipient] if recipient in needs else []
		if not needs.is_empty(): pending_reports[contact.id]=needs
	for item:Dictionary in pending.values():
		if item.has("relay"): pending_reports.erase(item.relay)
	if not pending_reports.has(map.review_id): map.review_id=-1
	var count:=pending_reports.size()
	review_button.disabled=count==0
	review_button.text=tr("Q   Reports  ·  %d")%count if count else "No reports pending"
	review_button.tooltip_text=tr("Click for list  ·  Q to cycle")
	relay_button.disabled=not _can_relay()
	relay_button.text="E   Relay" if relay_button.disabled else tr("E   Relay  %s")%map.grid_reference(_contact(map.review_id).pos)
	relay_button.tooltip_text=tr("Only members who need the selected report will receive it.") if relay_button.disabled \
			else tr("Relay to %s")%ops.in_full(_member_list.bind(pending_reports[map.review_id],false))
	if menu_kind=="reports":
		if count==0: _close()
		else: _update_report_list()

func _open_reports() -> void:
	if pending_reports.is_empty(): return
	_panel_at("reports",Vector2(420,62),Vector2(422,264))
	_label(popover,"Locate a report",Rect2(13,7,320,30),20,TEXT,bold_font)
	_button(popover,"Close",Rect2(340,7,70,29),_close)
	review_list=ItemList.new()
	popover.add_child(review_list)
	review_list.position=Vector2(10,47)
	review_list.size=Vector2(402,205)
	review_list.add_theme_font_override("font",body_font)
	review_list.add_theme_font_size_override("font_size",17)
	review_list.add_theme_color_override("font_color",TEXT)
	review_list.add_theme_stylebox_override("panel",_box(PANEL,BORDER))
	review_list.add_theme_constant_override("v_separation",8)
	review_list.item_clicked.connect(func(index:int,_point:Vector2,mouse_button:int):
		if mouse_button==MOUSE_BUTTON_LEFT: _locate_report(index))
	review_list.item_activated.connect(_locate_report)
	_update_report_list()

func _update_report_list() -> void:
	var ids:=pending_reports.keys()
	for i in ids.size():
		var id:int=ids[i]
		var c:=_contact(id)
		var text_:String=map.grid_reference(c.pos)+"   "+_member_list(pending_reports[id],true)+"   ·   "+ops.contact_label(c)
		if i==review_list.item_count: review_list.add_item(text_)
		elif review_list.get_item_text(i)!=text_: review_list.set_item_text(i,text_)
		review_list.set_item_metadata(i,id)
		review_list.set_item_tooltip(i,ops.in_full(func() -> String:
			var reading:String=map.reading_name(c)
			var altitude:String=ops.altitude_label(c,recipient)
			if not altitude.is_empty(): reading+="   ·   "+altitude
			return ops.contact_label(c)+"   ·   "+reading+"   →   "+_member_list(pending_reports[id],false)))
	while review_list.item_count>ids.size(): review_list.remove_item(review_list.item_count-1)

func _locate_report(index:int) -> void:
	if menu_kind!="reports" or index<0 or index>=review_list.item_count: return
	var id:int=review_list.get_item_metadata(index)
	_close()
	_review(id)

func _review(id:int) -> void:
	var c:=_contact(id)
	if c.is_empty() or not pending_reports.has(id): return
	map.locate(id,c.pos)
	_hover("contact",id)
	_refresh_reports()

func _can_relay() -> bool:
	return not read_only and route_kind.is_empty() and pending_reports.has(map.review_id)

func _relay() -> void:
	if not _can_relay(): return
	var c:=_contact(map.review_id)
	_request({"action":"relay","track":c.id,"recipient":recipient},tr("Report relayed."),c.pos)
	map.review_id=-1
	_refresh_reports()
	map.queue_redraw()

func _select_seat(index:int) -> void:
	var ally:=_seat(index)
	if ally.is_empty() or not ally.alive:
		_feedback(tr("Seat %d is unavailable.")%(index+1))
	else:
		select_member(ally.id)

func select_member(id:int, announce:=true) -> void:
	map.reset_gesture()
	map.review_id=-1
	recipient=id
	_clear_route()
	if announce: feedback_until=-1
	refresh()

func handle_key(event:InputEventKey) -> bool:
	if not event.pressed or event.echo: return false
	var code:=event.physical_keycode if event.physical_keycode else event.keycode
	if code==KEY_ESCAPE:
		if overlay.visible:
			_close()
			return true
		if map.guiding or map.holding:
			map.reset_gesture()
			return true
		if not route_kind.is_empty():
			_clear_route()
			feedback_until=-1
			refresh()
			return true
		if recipient>=0:
			select_member(-1)
			return true
		return false
	if code>=KEY_1 and code<=KEY_4:
		if overlay.visible: _close()
		_select_seat(code-KEY_1)
		return true
	if overlay.visible or map.guiding or map.holding or not route_kind.is_empty(): return false
	if event.ctrl_pressed or event.alt_pressed or event.meta_pressed: return false
	if code==KEY_Q and not pending_reports.is_empty():
		var ids:=pending_reports.keys()
		_review(ids[(ids.find(map.review_id)+1)%ids.size()])
		return true
	if read_only: return false
	match code:
		KEY_E: _relay()
		KEY_J: _scan()
		KEY_V:
			if vision.visible: _toggle_vision()
		_: return false
	return true

func _hover(kind:String,id:int) -> void:
	hovered={"kind":kind,"id":id}
	if kind=="contact" and route_kind.is_empty(): feedback_until=-1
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
	awareness_label.visible=route_kind.is_empty()
	if not route_kind.is_empty():
		map.tooltip_text=""
		return
	var contact:=_contact(hovered.id) if hovered.kind=="contact" else {}
	if contact.is_empty():
		map.tooltip_text=""
		if read_only: awareness_label.text="Hover a contact to see who observed it and who needs the report."
		elif not pending_reports.is_empty(): awareness_label.text="Green dot  ·  A teammate needs this report. Press Q to review."
		else: awareness_label.text="Drag on the map to share a direction for 4 seconds."
		awareness_label.add_theme_color_override("font_color",MUTED)
		return
	var witnesses:Array=contact.observers if contact.current else contact.get("last_observers",[])
	var needs:Array=pending_reports.get(contact.id,[])
	var uninformed:=false
	for ally:Dictionary in allies:
		if ally.alive and (recipient<0 or recipient==ally.id) and ally.id not in contact.knows:
			uninformed=true
			break
	var full:=_awareness_text(contact,witnesses,needs,uninformed,false)
	var whole:String=ops.in_full(_awareness_text.bind(contact,witnesses,needs,uninformed,false))
	awareness_label.add_theme_color_override("font_color",MINT)
	if body_font.get_string_size(full,HORIZONTAL_ALIGNMENT_LEFT,-1,16).x<=awareness_label.size.x:
		awareness_label.text=full
		map.tooltip_text="" if whole==full else whole
	else:
		awareness_label.text=_awareness_text(contact,witnesses,needs,uninformed,true)
		if map.tooltip_text!=whole: map.tooltip_text=whole

func _detail() -> void:
	detail_label.tooltip_text=""
	if not route_kind.is_empty():
		var via:=PackedStringArray()
		for point:Vector2 in route_points: via.append(map.grid_reference(point))
		_say(detail_label,func() -> String:
			return tr("%s  ·  To %s  ·  Via %s")%[tr(route_kind.capitalize()),tr("Whole squad") if route_recipient<0 else ops.agent_name(route_recipient)," → ".join(via)])
		return
	var c:=_contact(hovered.id) if hovered.kind=="contact" else {}
	if not c.is_empty():
		var age:=maxi(0,int(ops.elapsed-c.observed_at))
		_say(detail_label,func() -> String:
			var line:=tr("%s   ·   %s   ·   %ds ago")%[ops.contact_label(c),map.reading_name(c),age]
			var altitude:String=ops.altitude_label(c,recipient)
			return line if altitude.is_empty() else line+"   ·   "+altitude)
		return
	var ally:=_ally(hovered.id) if hovered.kind=="ally" else {}
	if not ally.is_empty():
		_say(detail_label,func() -> String: return "%s  ·  %s"%[ops.agent_name(ally.id),tr(_ally_status(ally))])
		return
	detail_label.text=tr("%d contact" if contacts.size()==1 else "%d contacts")%contacts.size()

func _preview() -> void:
	if not map.guiding:
		_control_hint()
		_show_awareness()
		if ops.elapsed>=feedback_until: _detail()
		return
	map.tooltip_text=""
	feedback_until=-1
	detail_label.tooltip_text=""
	awareness_label.visible=true
	awareness_label.add_theme_color_override("font_color",ops.GUIDE)
	var to:String=tr("Whole squad") if map.guide_to<0 else ops.agent_name(map.guide_to)
	awareness_label.text=tr("Guide  ·  %s  ·  4 s")%to
	controls_label.text="Release to share  ·  Esc to cancel"
	if not map.valid_tip():
		detail_label.text=tr("Draw inside the map.")
		return
	var end:Vector2=map.world_at(map.pointer)
	detail_label.text="%s  →  %s     %s  ·  %d m"%[map.grid_reference(map.guide_start),map.grid_reference(end),
			tr(ops.bearing(end-map.guide_start)),roundi(end.distance_to(map.guide_start))]

func _guide(start:Vector2, tip:Vector2, to:int) -> void:
	if read_only or overlay.visible or not route_kind.is_empty(): return
	if to>=0 and not _ally(to).get("alive",false):
		_feedback(tr(ERRORS.no_recipient))
		return
	_request({"action":"guide","start":[roundi(start.x*1000),roundi(start.y*1000)],
			"end":[roundi(tip.x*1000),roundi(tip.y*1000)],"recipient":to},
			tr("Direction shared with %s.")%(tr("the squad") if to<0 else ops.agent_name(to)))

func _control_hint() -> void:
	if read_only: controls_label.text="Hover to inspect  ·  Click an ally to focus"
	elif not route_kind.is_empty():
		controls_label.text="Click destination  ·  Shift-click to add a stop  ·  Esc cancels" if route_points.size()<MAX_ROUTE_POINTS-1 else "Click destination to send  ·  Esc cancels"
	elif hovered.kind=="contact":
		controls_label.text="Click to report  ·  Drag to guide  ·  Right-click to tag  ·  Hold for orders" if ops.can_command else "Click to report  ·  Drag to guide  ·  Right-click to tag"
	elif hovered.kind=="ally":
		controls_label.text="Click to select  ·  Drag to guide this ally  ·  Right-click for orders" if ops.can_command else "Click to select  ·  Drag to guide this ally"
	else:
		controls_label.text="Drag to guide  ·  Click ground for orders  ·  Click an ally to select" if ops.can_command else "Drag to guide  ·  Click an ally to select  ·  Click a contact to report"

func _feedback(message:String) -> void:
	detail_label.text=message
	detail_label.tooltip_text=""
	feedback_until=ops.elapsed+3.0

func _map_click(kind:String,id:int,add_stop:bool) -> void:
	if overlay.visible: return
	if read_only:
		if kind=="ally": select_member(id)
		_hover(kind,id)
		return
	if not route_kind.is_empty():
		var dest:Vector2=map.world_at(map.pointer)
		if not map.bounds.has_point(dest): return
		if add_stop:
			if route_points.size()<MAX_ROUTE_POINTS-1:
				route_points.append(dest)
				feedback_until=-1
				refresh()
			else:
				_feedback("Waypoint limit reached. Click the destination to send.")
			return
		var path:=route_points.duplicate()
		path.append(dest)
		var command:=route_kind
		var to:=route_recipient
		_clear_route()
		_send_order(command,dest,-1,path,to)
	elif kind=="ally":
		var ally:=_ally(id)
		if not ally.is_empty() and ally.alive: select_member(id)
	elif kind=="contact":
		var c:=_contact(id)
		if c.is_empty(): return
		_request({"action":"report","track":id,"recipient":recipient},
				tr("Report sent to %s.")%(tr("the squad") if recipient<0 else ops.agent_name(recipient)),c.pos)
	elif kind=="map" and ops.can_command:
		_map_context(kind,id,map.world_at(map.pointer),map.position+map.pointer,false)

func _clear_route() -> void:
	route_points.clear()
	route_kind=""
	route_recipient=-1

func _start_route(kind:String,point:Vector2) -> void:
	if read_only: return
	route_kind=kind
	route_recipient=recipient
	route_points=PackedVector2Array([point])
	feedback_until=-1
	refresh()

func _send_order(kind:String, point:Vector2, ally:int, route:PackedVector2Array, to:int) -> void:
	if read_only or not ops.can_command: return
	var marks := []
	if route.is_empty(): route.append(point)
	for p: Vector2 in route: marks.append([roundi(p.x*1000),roundi(p.y*1000)])
	_request({"action":"order","kind":kind,"recipient":to,"ally":ally,"route":marks},
			tr("Order sent to %s.")%(tr("the squad") if to<0 else ops.agent_name(to)))

func _scan() -> void:
	if scan.disabled: return
	_request({"action":"scan","recipient":recipient},tr("Focused scan requested."))

func _toggle_vision() -> void:
	if vision.disabled: return
	var selected:=_ally(recipient)
	var underwater:bool=selected.submerged
	var enabled:bool=not selected["water_optics" if underwater else "visual_support"]
	var message:=tr("Water optics on" if enabled else "Water optics off") if underwater else tr("Night vision on" if enabled else "Night vision off")
	vision.set_pressed_no_signal(not enabled)
	_request({"action":"vision","recipient":recipient,"enabled":enabled,"underwater":underwater},message)

func _cancel(index:int) -> void:
	if read_only or not ops.can_command or index>=orders.size(): return
	_request({"action":"cancel","recipient":orders[index].id},tr("Order cancelled."))

func _outside_menu(event:InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		_close()
		overlay.accept_event()

func _close() -> void:
	review_list=null
	overlay.hide()
	if popover:
		overlay.remove_child(popover)
		popover.queue_free()
		popover=null
	menu_kind=""

func _panel_at(kind:String, position_:Vector2, extent:Vector2) -> void:
	_close()
	menu_kind=kind
	overlay.show()
	popover=Panel.new()
	overlay.add_child(popover)
	popover.add_theme_stylebox_override("panel",_box(NAVY,MINT,5))
	popover.mouse_filter=Control.MOUSE_FILTER_STOP
	popover.position=position_.clamp(Vector2(6,6),size-extent-Vector2(6,6))
	popover.size=extent

func _map_context(kind:String,id:int,point:Vector2,screen:Vector2,identification:bool) -> void:
	if read_only or overlay.visible: return
	var choices: Array=[]
	var prompt:Callable
	if identification:
		var c:=_contact(id)
		if c.is_empty(): return
		prompt=func() -> String: return tr("Identify")+" · "+map.source_name(c.source)
		for opt:Dictionary in ops.assessments(c):
			choices.append([opt.label,_assess.bind(id,opt.key),
					ops.in_full(ops.agent_name.bind(int(opt.key.trim_prefix("id:")))) if opt.key.begins_with("id:") else ""])
	else:
		if not ops.can_command:
			_feedback(tr("Captain %s issues the squad's orders.")%ops.captain_name() if ops.captain>=0 else tr(ERRORS.captain_only))
			return
		prompt=func() -> String: return tr("Order")+" · "+(tr("Whole squad") if recipient<0 else ops.agent_name(recipient))
		if kind=="contact" and not _contact(id).is_empty(): point=_contact(id).pos
		elif kind=="ally" and not _ally(id).is_empty(): point=_ally(id).pos
		if kind=="ally":
			if recipient!=id: choices.append(["Cover ally",_send_order.bind("cover",point,id,PackedVector2Array(),recipient)])
		else:
			choices.append(["Investigate",_send_order.bind("investigate",point,-1,PackedVector2Array(),recipient)])
			choices.append(["Avoid",_send_order.bind("avoid",point,-1,PackedVector2Array(),recipient)])
		choices.append(["Regroup here",_send_order.bind("regroup",point,-1,PackedVector2Array(),recipient)])
		choices.append(["Withdraw here",_send_order.bind("withdraw",point,-1,PackedVector2Array(),recipient)])
		if kind=="map":
			choices.append(["Regroup via here…",_start_route.bind("regroup",point)])
			choices.append(["Withdraw via here…",_start_route.bind("withdraw",point)])
	if choices.is_empty(): return
	var menu_height:=minf(394,54+choices.size()*34)
	_panel_at("assess" if identification else "order",screen+Vector2(12,8),Vector2(250,menu_height))
	_say(_label(popover,"",Rect2(12,5,228,33),16,MINT,bold_font),prompt)
	var scroll:=ScrollContainer.new()
	popover.add_child(scroll)
	scroll.position=Vector2(8,42)
	scroll.size=Vector2(234,menu_height-49)
	scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	var list:=VBoxContainer.new()
	scroll.add_child(list)
	list.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation",3)
	for choice:Array in choices:
		var btn:=_button(list,choice[0],Rect2(0,0,229,30),_run_choice.bind(choice[1]))
		btn.custom_minimum_size.y=30
		btn.alignment=HORIZONTAL_ALIGNMENT_LEFT
		btn.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
		if choice.size()>2: btn.tooltip_text=choice[2]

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

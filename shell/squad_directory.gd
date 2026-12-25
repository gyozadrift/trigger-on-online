# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const Names := preload("res://shell/agent_names.gd")
const SquadMenu := preload("res://shell/squad_menu.gd")
const Consent := preload("res://shell/squad_consent.gd")
const Policy := preload("res://shell/request_policy.gd")
const Photograph := preload("res://shell/squad_photo.gd")
const Emblem := preload("res://shell/emblem.gd")
const Catalog := preload("res://shell/wardrobe_options.gd")

var session
var ui
var panel
var consent
var wardrobe
var emblem
var photo: Control
var badge: TextureRect    # The shown squad's emblem beside its name.
var data := {}
var selected := ""
var page := ""
var notice := ""
var next_focus := ""
var pending := {}

func _init(connection) -> void:
	session = connection
	ui = connection.ui
	panel = SquadMenu.new(self)
	consent = Consent.new(self)
	wardrobe = preload("res://shell/squad_wardrobe.gd").new(self)
	emblem = preload("res://shell/squad_emblem.gd").new(self)

func reset() -> void:
	data = {}
	selected = ""
	page = ""
	notice = ""
	pending = {}
	next_focus = ""
	panel.reset()
	consent.reset()
	wardrobe.reset()
	emblem.reset()
	emblem.kept.clear()
	if is_instance_valid(photo):
		photo.queue_free()
		photo = null

func active() -> Dictionary:
	for squad: Dictionary in data.get("squads",[]):
		if squad.id == selected: return squad
	return {}

func labels() -> Dictionary:
	var output: Dictionary = session.menu._agent_labels(data.get("recruits",[]))
	for squad: Dictionary in data.get("squads",[]):
		for member: Dictionary in squad.members:
			if not output.has(member.recruit_id):
				output[member.recruit_id] = Names.full_name(member)
	return output

func squad_name(squad: Dictionary) -> String:
	var town: String = squad.branch_name
	if town == squad.generated_branch_name: town = Names.town(town)
	var prefix := "%s-%d"%[town,int(squad.number)]
	if not str(squad.get("name","")).is_empty(): return "%s (%s)"%[prefix,squad.name]
	for member: Dictionary in squad.get("members",[]):
		if member.recruit_id == squad.captain_recruit_id:
			return tr("%s (%s Squad)")%[prefix,Names.component(member,"last_name")]
	return prefix

func agents() -> void:
	if session.busy: return
	page = ""
	notice = ""
	pending = {}
	session.next_focus = "Agents"
	session._fetch()

func back() -> void:
	if page == "uniform":
		wardrobe.back()
	elif page in ["emblem","emblem_import"]:
		emblem.back()
	elif page in ["squads","members","disband"]:
		panel.back()
	else:
		consent.back()

func refresh(destination: String,focus := "") -> void:
	if session.busy: return
	if destination == "squads":
		preload("res://client/studio_process.gd").for_window(ui.get_window()).open()
	page = destination
	next_focus = focus
	_read()

func _read() -> void:
	session._request("squad_read","/v1/squads",HTTPClient.METHOD_GET)

func show(destination: String,focus := "") -> void:
	if session.busy: return
	page = destination
	if page == "uniform":
		wardrobe.draw()
	elif page == "emblem":
		emblem.draw()
	elif page in ["squads","members","disband"]:
		panel.draw(focus)
	else:
		consent.draw(focus)

func request_id() -> String:
	return Crypto.new().generate_random_bytes(16).hex_encode()

func post(path: String,body: Dictionary,focus := "") -> void:
	_write(path,HTTPClient.METHOD_POST,body,focus)

func _write(path: String,method: int,body: Dictionary,focus: String) -> void:
	if session.busy: return
	notice = ""
	next_focus = focus
	pending = {"path":path,"body":body.duplicate(true),"method":method}
	session._request("squad_write",path,method,body)

func create() -> void:
	post("/v1/squads",{"request_id":request_id()},"Create squad")

func renumber() -> void:
	post("/v1/squads/renumber",{"request_id":request_id(),"registration_token":data.registration_token},"Reset Squad Numbers")

func select_squad(id: String) -> void:
	if session.busy: return
	for squad: Dictionary in data.squads:
		if squad.id == id:
			selected = id
			notice = ""
			show("squads","Squad"+id)
			return

func manage(action: String,fields := {},focus := "") -> void:
	var squad := active()
	if squad.is_empty(): return
	var body := {"revision":int(squad.revision),"request_id":request_id()}
	body.merge(fields)
	post("/v1/squads/"+selected+"/"+action,body,focus)

func rename(value: String) -> void:
	_write("/v1/branch/name",HTTPClient.METHOD_PUT,{"branch_name":value,"revision":int(session.roster.revision)},"BranchName")

func completed(action: String,result: int,code: int,reply: Variant) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code >= 500 or not reply is Dictionary:
		ui._begin("branch_squad_retry")
		ui._sheet("Squads")
		ui._text("Squad service unavailable",132,260,1016,72,24,ui.INK)
		ui._button("Back",Rect2(132,604,159,44),session.leave)
		ui._button("Retry",Rect2(924,604,221,44),_retry).grab_focus()
		return
	if action == "squad_emblem" and not Policy.daily_traffic(code,reply):
		emblem.received(reply if code == 200 else {})
		return
	if code != 200:
		pending = {}
		if Policy.daily_traffic(code,reply):
			# Past the account's day the next read is refused as well: the reason stays on screen.
			ui._begin("branch_squad_retry")
			ui._sheet("Squads")
			ui._text(tr(Policy.DAILY_TRAFFIC),132,260,1016,72,24,ui.INK)
			ui._button("Back",Rect2(132,604,159,44),session.leave).grab_focus()
			return
		if action == "squad_read":
			session.leave()
			return
		notice = tr("The squad changed. Review the current record.") if code in [404,409] else tr("Squad action declined.")
		match reply.get("error"):
			"emblem_changed_today": notice = tr("Wait 24 hours after the last emblem change.")
			"blocked_emblem": notice = tr("Choose a different drawing.")
			"invalid_emblem": notice = tr("Invalid emblem. Check the drawing.")
			"captain_required": notice = tr("Only the captain can do that.")
		# The name rule is the server's alone; show its reason.
		if code == 422 and reply.get("error") == "invalid_name": notice = tr(str(reply.get("detail","")))
		if page in ["handoff","departure","disband"]: page = "squads"
		_read()
		return
	if action == "squad_write":
		var path: String = pending.path
		if path == "/v1/squads":
			selected = reply.squad_id
		if path.ends_with("/quick_assign"):
			var n := int(reply.assigned)
			if n:
				notice = tr("Assigned %d recruit." if n==1 else "Assigned %d recruits.")%n
			else:
				notice = tr("Squad is full." if active().members.size() == 5 else "Recruit an agent or free a member from another squad.")
		if path.ends_with("/emblem"): emblem.kept.clear()
		if path == "/v1/squads/renumber":
			notice = tr("Next squad number: %d.")%int(reply.next_number)
		pending = {}
		_read()
		return
	accept_snapshot(reply)
	if page == "squads" and data.squads.all(func(s: Dictionary): return s.members.is_empty()):
		preload("res://client/studio_process.gd").for_window(ui.get_window()).close_if_unused()
	if active().is_empty():
		selected = data.active_squad_id
		if active().is_empty() and not data.squads.is_empty():
			selected = data.squads[0].id
	if page == "members" and active().is_empty(): page = "squads"
	show(page,next_focus)

func accept_snapshot(reply: Dictionary) -> void:
	session.roster = reply.branch
	reply.erase("branch")
	data = reply
	data.recruits = session.roster.recruits

func _retry() -> void:
	if pending.is_empty():
		_read()
	else:
		session._request("squad_write",pending.path,pending.method,pending.body)

func frame(section: String,title: String,_selected_tab: String,_focus := "") -> void:
	if section == "squads":
		session.menu.header(true)
		ui._button("Back",Rect2(72,628,145,39),session.leave)
		ui._button("Invitations",Rect2(986,628,219,39),refresh.bind("consent","Back")).name = "Invitations"
	else:
		session.menu._frame("branch_"+section,title)

func picker(node_name: String,caption: String,rect: Rect2) -> OptionButton:
	var control := OptionButton.new()
	control.name = node_name
	control.accessibility_name = tr(caption)
	control.fit_to_longest_item = false
	control.clip_text = true
	control.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ui._style_button(control)
	ui._style_popup(control)
	control.add_theme_font_size_override("font_size",17)
	ui._place(control,rect)
	return control

func item(control: OptionButton,caption: String,value: Variant,is_selected: bool,named := false) -> void:
	if named:
		Names.list_item(control,caption,ui.regular_font)
	else:
		control.add_item(caption)
	var index := control.item_count-1
	control.set_item_metadata(index,value)
	if is_selected:
		control.select(index)
		control.tooltip_text = caption

func caption_of(control: OptionButton,index: int) -> String:
	return Names.listed(control,index)

func preview(squad: Dictionary) -> void:
	var n: int = squad.get("members",[]).size()
	var title: String = tr("Squad") if squad.is_empty() else squad_name(squad)
	var in_branch := page == "squads"
	var heading: Label = ui._trim_label(ui._text(title,628,151 if in_branch else 130,577,32 if in_branch else 37,29,ui.INK,"display"),577 if squad.is_empty() else 508)
	heading.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	heading.tooltip_text = title
	heading.mouse_filter = Control.MOUSE_FILTER_PASS
	ui._text(tr("%d member" if n==1 else "%d members")%n if not squad.is_empty() else "",628,182 if in_branch else 170,577,22 if in_branch else 28,17,ui.MUTED)
	if not is_instance_valid(photo):
		photo = Photograph.new()
		photo.name = "SquadPortrait"
		photo.emblems.account = ui.account
		photo.emblems.arrived.connect(_emblem_arrived)
		ui._place(photo,Rect2(627,205,578,393))
	else:
		ui.stage.move_child(photo,-1)
		photo.position = Vector2(627,205)
		photo.size = Vector2(578,393)
	photo.show()
	photo.display(squad)
	if squad.is_empty(): return
	badge = TextureRect.new()
	badge.name = "SquadBadge"
	badge.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	badge.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui._place(badge,Rect2(1165,148,40,55) if in_branch else Rect2(1149,125,56,77))
	_show_badge(squad)

func _show_badge(squad: Dictionary) -> void:
	var drawn: Texture2D = photo.emblems.texture(squad.get("emblem"))
	badge.texture = Emblem.crest(Marshalls.base64_to_raw(drawn.get_meta(&"text")) if drawn else Emblem.standard,color(squad))

# Its uniform's color, which its emblem carries on every page.
func color(squad: Dictionary) -> Color:
	return Color(Catalog.DYES[int(squad.get("uniform",{}).get("dye",0))])

func _emblem_arrived(sha: String,_texture: Texture2D) -> void:
	if is_instance_valid(badge) and photo.shown.get("emblem") == sha: _show_badge(photo.shown)


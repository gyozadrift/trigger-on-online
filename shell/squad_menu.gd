# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const DISBAND_ICON := preload("res://shell/disband.svg")
const MAX_FIGHTERS: int = 4

var _directory_ref: WeakRef
var d:
	get: return _directory_ref.get_ref()
var ui:
	get: return d.ui
var menu:
	get: return d.session.menu

var member_id: String = ""
var available_id: String = ""
var _disband_id: String = ""
var _disband_focus: String = ""


func _init(directory) -> void:
	_directory_ref = weakref(directory)


func reset() -> void:
	member_id = ""
	available_id = ""
	_disband_id = ""
	_disband_focus = ""


func draw(focus: String) -> void:
	if d == null:
		return
	match d.page:
		"squads":
			_squads(focus)
		"members":
			_members(focus)
		"disband":
			_disband(focus)


func back() -> void:
	if d == null or d.session.busy:
		return
	match d.page:
		"disband":
			_cancel_disband()
		"members":
			d.show("squads","Manage members")
		"squads":
			d.session.leave()


func _records() -> Array:
	return d.data.get("squads",[])


func _record(sid: String) -> Dictionary:
	for squad: Dictionary in _records():
		if str(squad.id) == sid:
			return squad
	return {}


# `row` is a Button, or the Label under an agent's name on the Practice sheet.
func _fit_caption(row: Control, full: String, squad: Dictionary) -> void:
	var town: String = squad.branch_name
	if town == squad.generated_branch_name: town = d.Names.town(town)
	var suffix := full.trim_prefix(town)
	var font := row.get_theme_font("font")
	var px := row.get_theme_font_size("font_size")
	var padding := row.get_theme_stylebox("normal").get_minimum_size().x
	var fit := func():
		var width := row.size.x-padding
		if width <= 0: return
		var caption := full
		var keep := town.length()
		while keep > 1 and font.get_string_size(caption,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x > width:
			keep -= 1
			caption = town.left(keep)+"…"+suffix
		row.set("text",caption)
	row.resized.connect(fit)
	fit.call()


func _own_cards() -> Dictionary:
	var cards: Dictionary = {}
	for card: Dictionary in d.data.get("recruits",[]):
		cards[card.id] = card
	return cards


func _owned(member: Dictionary) -> bool:
	return not member.is_empty() and member.get("account_id") == d.session.account_id


func _member(squad: Dictionary, rid: String) -> Dictionary:
	for member: Dictionary in squad.get("members",[]):
		if member.recruit_id == rid:
			return member
	return {}


func _position(member: Dictionary, cards: Dictionary) -> String:
	if member.role == "operator":
		return "Operator"
	var position: String = member.get("field_position","")
	if position.is_empty():
		var card: Dictionary = cards.get(member.recruit_id,{})
		position = card.get("role","Field agent")
	return position


func _status() -> void:
	if d.notice != "":
		ui._text(d.notice,238,618,705,58,16,ui.MUTED,"body",HORIZONTAL_ALIGNMENT_LEFT,true)


func _squads(focus: String) -> void:
	d.frame("squads","Branch","Squads")
	var records: Array = _records()
	var squads := GridContainer.new()
	squads.columns = 2
	squads.add_theme_constant_override("v_separation",3)
	menu._list("BranchSquads",Rect2(72,164,292,108),squads)
	for squad: Dictionary in records:
		var sid: String = squad.id
		var caption: String = d.squad_name(squad)
		var node_name: String = "Squad"+sid
		var row: Button = menu._row(squads,node_name,caption,sid==d.selected,d.select_squad.bind(sid))
		row.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		_fit_caption(row,caption,squad)
		var disband: Button = ui._button("",Rect2(0,0,42,32),_open_disband.bind(sid),false,false,squads)
		disband.name = "Disband"+node_name
		disband.icon = DISBAND_ICON
		disband.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		disband.size_flags_horizontal = Control.SIZE_SHRINK_END
		disband.tooltip_text = tr("Disband squad")
		disband.accessibility_name = disband.tooltip_text+" · "+caption
		disband.disabled = not squad.get("can_manage",false)
	ui._button("Create squad",Rect2(374,164,214,38),d.create)
	ui._button("Reset Squad Numbers",Rect2(374,210,214,38),d.renumber).add_theme_font_size_override("font_size",17)

	var active: Dictionary = d.active()
	if active.is_empty():
		if records.is_empty():
			ui._text("No squads yet.",73,166,290,35,18,ui.MUTED)
			ui._text("Create a squad, then assign your recruits.",72,301,516,63,18,ui.MUTED,"body",HORIZONTAL_ALIGNMENT_LEFT,true)
		else:
			ui._text("Select a squad.",72,301,516,63,18,ui.MUTED,"body",HORIZONTAL_ALIGNMENT_LEFT,true)
		d.preview({})
		_status()
		menu._focus(focus,"Squads")
		return

	var members: Array = active.members
	var labels: Dictionary = d.labels()
	var cards: Dictionary = _own_cards()
	var operator_id: String = ""
	ui._text("Members",72,284,240,35,23,ui.INK,"display")
	var quick: Button = ui._button("Quick Assign Agents",Rect2(374,281,214,34),_quick_assign)
	quick.add_theme_font_size_override("font_size",17)
	quick.disabled = not active.get("can_manage",false)
	if members.is_empty():
		ui._text("No agents assigned.",74,327,511,35,17,ui.MUTED)
	for i in members.size():
		var member: Dictionary = members[i]
		var rid: String = member.recruit_id
		var caption: String = labels.get(rid,rid)
		var name_label: Label = ui._trim_label(ui._text(caption,74,322+i*23,335,23,17),335)
		name_label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		name_label.tooltip_text = caption
		name_label.mouse_filter = Control.MOUSE_FILTER_PASS
		if member.role == "operator":
			operator_id = rid
		ui._text(_position(member,cards),413,322+i*23,175,23,16,ui.MUTED,"body",HORIZONTAL_ALIGNMENT_RIGHT)
	_role("SquadCaptain","Captain",active,"captain",active.get("captain_recruit_id",""),444,labels)
	_role("SquadOperator","Operator",active,"operator",operator_id,479,labels)
	_role("SquadControl","Play as",active,"play_as",active.get("controlled_id",""),514,labels)
	ui._button("Manage members",Rect2(72,559,182,36),open_members).add_theme_font_size_override("font_size",17)
	ui._button("Squad Uniform",Rect2(262,559,158,36),d.show.bind("uniform")).add_theme_font_size_override("font_size",17)
	ui._button("Squad Emblem",Rect2(428,559,160,36),d.show.bind("emblem")).add_theme_font_size_override("font_size",17)
	d.preview(active)
	_status()
	menu._focus(focus,"Squads")


func _quick_assign() -> void:
	var squad: Dictionary = d.active()
	if not d.session.busy and squad.get("can_manage",false):
		d.manage("quick_assign",{},"Quick Assign Agents")


func _role(node_name: String, caption: String, squad: Dictionary, action: String, current: String, y: int, labels: Dictionary) -> void:
	ui._text(caption,72,y,109,31,17,ui.MUTED)
	var picker: OptionButton = d.picker(node_name,caption,Rect2(186,y,402,31))
	picker.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	var members: Array = squad.members
	var locked_operator: bool = false
	if action == "operator":
		d.item(picker,tr("No operator"),"",current=="")
		picker.set_item_disabled(0,members.size()>MAX_FIGHTERS)
		locked_operator = current != "" and not _owned(_member(squad,current))
	for member: Dictionary in members:
		var rid: String = member.recruit_id
		if action == "play_as" and not _owned(member):
			continue
		d.item(picker,labels.get(rid,rid),rid,current==rid,true)
		if action == "operator" and not _owned(member):
			picker.set_item_disabled(picker.item_count-1,true)
	var no_choices: bool = picker.item_count == 0
	if no_choices:
		d.item(picker,tr("No members"),"",true)
	picker.disabled = no_choices or members.is_empty() or locked_operator or (action != "play_as" and not squad.get("can_manage",false))
	picker.item_selected.connect(_role_selected.bind(weakref(picker),squad.id,action,node_name))


func _role_selected(index: int, picker_ref: WeakRef, sid: String, action: String, node_name: String) -> void:
	var picker: OptionButton = picker_ref.get_ref() as OptionButton
	if not picker or picker.disabled or picker.is_item_disabled(index):
		return
	if d == null or d.session.busy or d.page != "squads" or d.selected != sid:
		return
	var squad: Dictionary = d.active()
	var rid: String = str(picker.get_item_metadata(index))
	var target: Dictionary = _member(squad,rid)
	if target.is_empty() and not (action == "operator" and rid == ""):
		return
	if action == "play_as":
		if not _owned(target):
			return
	elif not squad.get("can_manage",false):
		return
	if action == "captain" and not _owned(target):
		d.consent.handoff(rid)
		return
	d.manage(action,{"recruit_id":rid},node_name)


func open_members() -> void:
	if d.session.busy or d.active().is_empty():
		return
	member_id = ""
	available_id = ""
	d.show("members","Back")


func _members(focus: String) -> void:
	var squad: Dictionary = d.active()
	if squad.is_empty():
		d.show("squads","Squads")
		return
	d.frame("members","Manage members","")
	var cards: Dictionary = _own_cards()
	var labels: Dictionary = d.labels()
	var seated: Dictionary = {}
	for record: Dictionary in _records():
		for m: Dictionary in record.get("members",[]):
			seated[m.recruit_id] = true
	var available: Array[String] = []
	for rid: String in cards:
		var card: Dictionary = cards[rid]
		var seat: Dictionary = card.get("squad_seat",{})
		if seat.is_empty() and not seated.has(rid):
			available.append(rid)

	var members: Array = squad.members
	var order: Array[String] = []
	var field_count: int = 0
	var has_operator: bool = false
	for member: Dictionary in members:
		order.append(member.recruit_id)
		if member.role == "operator":
			has_operator = true
		elif member.role == "field":
			field_count += 1
	if member_id not in order:
		member_id = "" if order.is_empty() else order[0]
	if available_id not in available:
		available_id = "" if available.is_empty() else available[0]

	ui._text("Squad order",72,129,516,31,23,ui.INK,"display")
	var list: VBoxContainer = menu._list("MemberList",Rect2(72,167,516,156))
	for member: Dictionary in members:
		var rid: String = member.recruit_id
		_member_row(list,rid,labels.get(rid,rid),_position(member,cards),false)
	if members.is_empty():
		ui._text("No members yet.",75,168,500,34,16,ui.MUTED)
	var index: int = order.find(member_id)
	var can_manage: bool = squad.get("can_manage",false)
	ui._button("Move up",Rect2(72,329,146,34),_move.bind(-1)).disabled = not can_manage or index<1
	ui._button("Move down",Rect2(227,329,159,34),_move.bind(1)).disabled = not can_manage or index<0 or index==order.size()-1
	ui._button("Remove",Rect2(395,329,193,34),_remove).disabled = not can_manage or index<0
	ui._text("Unassigned agents",72,378,516,32,23,ui.INK,"display")
	var unassigned: VBoxContainer = menu._list("AvailableList",Rect2(72,418,516,117))
	for rid: String in available:
		var card: Dictionary = cards[rid]
		_member_row(unassigned,rid,labels.get(rid,rid),card.get("role","Field agent"),true)
	if available.is_empty():
		ui._text("Recruit an agent in Agents.",75,419,500,34,16,ui.MUTED)
	var field: Button = ui._button("Add field agent",Rect2(72,551,252,42),_add.bind(false))
	var desk: Button = ui._button("Add Operator",Rect2(334,551,254,42),_add.bind(true))
	field.disabled = not can_manage or available_id=="" or field_count>=MAX_FIGHTERS
	desk.disabled = not can_manage or available_id=="" or has_operator
	d.preview(squad)
	ui._button("Back",Rect2(72,628,145,39),back)
	if _owned(_member(squad,member_id)):
		ui._button("Leave squad",Rect2(965,628,240,39),_leave)
	_status()
	menu._focus(focus,"Back")


func _member_row(list: VBoxContainer, rid: String, agent_name: String, role: String, available: bool) -> void:
	var position_name: String = tr(role)
	var selected: bool = rid==(available_id if available else member_id)
	var row_name: String = ("Available" if available else "Member")+rid
	var row: Button = menu._row(list,row_name,agent_name+"   ·   "+position_name,selected,_select_member.bind(rid,available),32 if available else 28)
	row.text = position_name
	row.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var name_label: Label = ui._label(agent_name,17,ui.MINT if selected else ui.INK,"display")
	name_label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(name_label)
	name_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var margins: StyleBox = row.get_theme_stylebox("normal")
	var position_width: float = row.get_theme_font("font").get_string_size(position_name,HORIZONTAL_ALIGNMENT_LEFT,-1,17).x
	name_label.offset_left = margins.get_margin(SIDE_LEFT)
	name_label.offset_right = -margins.get_margin(SIDE_RIGHT)-position_width-12
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS


func _select_member(rid: String, available: bool) -> void:
	if d.session.busy:
		return
	if available:
		available_id = rid
	else:
		member_id = rid
	d.show("members",("Available" if available else "Member")+rid)


func _add(as_operator: bool) -> void:
	var squad: Dictionary = d.active()
	if d.session.busy or available_id.is_empty() or not squad.get("can_manage",false):
		return
	member_id = available_id
	d.manage("assign",{"recruit_id":available_id,"role":"operator" if as_operator else "field"},"Member"+member_id)


func _remove() -> void:
	var squad: Dictionary = d.active()
	if d.session.busy or member_id.is_empty() or not squad.get("can_manage",false):
		return
	var owned: bool = _owned(_member(squad,member_id))
	if owned:
		available_id = member_id
	d.manage("remove",{"recruit_id":member_id},"Available"+member_id if owned else "Back")


func _move(step: int) -> void:
	var squad: Dictionary = d.active()
	if d.session.busy or member_id.is_empty() or not squad.get("can_manage",false):
		return
	d.manage("move",{"recruit_id":member_id,"step":step},"Member"+member_id)


func _leave() -> void:
	if not d.session.busy and _owned(_member(d.active(),member_id)):
		d.consent.leave(member_id)


func _open_disband(sid: String) -> void:
	var squad: Dictionary = _record(sid)
	if d.session.busy or not squad.get("can_manage",false):
		return
	_disband_id = sid
	_disband_focus = "DisbandSquad"+sid
	d.show("disband","Cancel")


func _cancel_disband() -> void:
	var focus: String = _disband_focus
	_disband_id = ""
	_disband_focus = ""
	d.show("squads",focus)


func _disband(focus: String) -> void:
	var squad: Dictionary = _record(_disband_id)
	if not squad.get("can_manage",false):
		_cancel_disband()
		return
	var subject: String = d.squad_name(squad)
	var consequence: String = "This empty squad will be removed from the branch." if squad.members.is_empty() else "All members will stay in the branch as unassigned agents."
	ui._begin("branch_disband")
	ui._sheet("Disband squad?","Branch")
	ui._text(subject,132,224,1016,112,29,ui.INK,"display",HORIZONTAL_ALIGNMENT_LEFT,true).auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	ui._text(consequence,132,356,1016,80,20,ui.MUTED,"body",HORIZONTAL_ALIGNMENT_LEFT,true)
	ui._rect(132,586,1016,1,ui.LINE)
	ui._button("Cancel",Rect2(132,604,159,44),back)
	ui._button("Disband squad",Rect2(908,604,240,44),_confirm_disband.bind(_disband_id,int(squad.revision)))
	menu._focus(focus,"Cancel")


func _confirm_disband(sid: String, revision: int) -> void:
	if d.session.busy or d.page != "disband" or sid != _disband_id:
		return
	var next_row: Dictionary = {}
	for squad: Dictionary in _records():
		if squad.id != sid:
			if next_row.is_empty() or squad.id == d.selected:
				next_row = squad
	var focus: String = "Create squad" if next_row.is_empty() else "Squad"+str(next_row.id)
	var body: Dictionary = {"revision":revision,"request_id":d.request_id()}
	_cancel_disband()
	d.post("/v1/squads/"+sid.uri_encode()+"/disband",body,focus)

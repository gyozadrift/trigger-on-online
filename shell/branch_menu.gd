# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const Names := preload("res://shell/agent_names.gd")
const Choices := preload("res://client/build_choices.gd")
const NAME_LIMIT := 32

var ui
var session

func _init(interface: Control, connection) -> void:
	ui = interface
	session = connection

func redraw(focus: String) -> void:
	var roster: Dictionary = session.roster
	var recruits: Array = roster.recruits
	var person := _find_recruit(session.selected_agent)
	if person.is_empty():
		if not recruits.is_empty(): person = recruits[0]
		session.selected_agent = person.get("id", "")

	header(false)
	_agents(recruits,person)
	ui._button("Back",Rect2(72,628,145,39),session.leave)
	_focus(focus,"Direct Recruit")

func header(squads: bool) -> void:
	var roster: Dictionary = session.roster
	_frame("branch_squads" if squads else "branch","Branch")
	ui._text("Branch name",628,49,113,38,16,ui.MUTED)
	var branch_name: String = roster.branch_name
	if branch_name == roster.generated_branch_name:
		branch_name = Names.town(branch_name)
	var field := _field("BranchName","Branch name",branch_name,Rect2(749,49,312,38))
	var save: Button = ui._button("Save name",Rect2(1071,49,134,38),func(): session.rename(field.text))
	save.disabled = true
	field.text_changed.connect(func(value: String): save.disabled = value.strip_edges().is_empty())
	field.text_submitted.connect(func(value: String):
		if not save.disabled: session.rename(value))

	var tabs := ButtonGroup.new()
	_branch_tab("Agents",56,tabs,not squads)
	_branch_tab("Squads",215,tabs,squads)

func _find_recruit(id: String) -> Dictionary:
	for record: Dictionary in session.roster.recruits:
		if record.id == id:
			return record
	return {}

func _agent_labels(recruits: Array) -> Dictionary:
	var labels := {}
	var totals := {}
	for person: Dictionary in recruits:
		var personal_name := Names.full_name(person)
		labels[person.id] = personal_name
		totals[personal_name] = int(totals.get(personal_name,0)) + 1
	for person: Dictionary in recruits:
		var personal_name: String = labels[person.id]
		if int(totals[personal_name]) > 1:
			labels[person.id] = "#%d  %s" % [int(person.number),personal_name]
	return labels

func _frame(page: String,title: String) -> void:
	ui._begin(page)
	ui._rect(0,0,1280,720,Color("#09131fbb"))
	ui._rect(40,30,1200,652,ui.NAVY)
	ui._rect(40,30,1200,3,ui.MINT)
	ui._text(title,71,45,530,66,42,ui.INK,"display")
	if page in ["branch","branch_squads"]:
		ui._rect(56,146,1168,528,ui.PANEL)
		ui._rect(56,146,1168,1,ui.LINE)
		ui._rect(607,161,1,437,ui.LINE)
	else:
		ui._rect(72,115,1133,1,ui.LINE)
		ui._rect(607,132,1,467,ui.LINE)
	ui._rect(72,614,1133,1,ui.LINE)

func _branch_tab(caption: String,x: float,group: ButtonGroup,selected: bool) -> void:
	var button: Button = ui._button(caption,Rect2(x,104,156,43),func():
		if selected or session.busy: return
		if caption == "Squads": session.squads.refresh("squads","Squads")
		else: session.squads.agents())
	button.toggle_mode = true
	button.button_group = group
	button.set_pressed_no_signal(selected)
	var idle: StyleBoxFlat = ui._style(ui.NAVY,ui.LINE)
	idle.corner_radius_bottom_left = 0
	idle.corner_radius_bottom_right = 0
	var active := idle.duplicate() as StyleBoxFlat
	active.bg_color = ui.PANEL
	active.border_width_bottom = 0
	var hover := idle.duplicate() as StyleBoxFlat
	hover.bg_color = ui.SURFACE
	var focus := idle.duplicate() as StyleBoxFlat
	focus.bg_color = Color.TRANSPARENT
	focus.border_color = ui.INK
	focus.set_border_width_all(2)
	if selected: focus.border_width_bottom = 0
	button.add_theme_stylebox_override("normal",idle)
	button.add_theme_stylebox_override("disabled",idle)
	button.add_theme_stylebox_override("hover",hover)
	button.add_theme_stylebox_override("pressed",active)
	button.add_theme_stylebox_override("hover_pressed",active)
	button.add_theme_stylebox_override("focus",focus)
	button.add_theme_color_override("font_color",ui.MUTED)
	for state in ["font_pressed_color","font_hover_pressed_color"]:
		button.add_theme_color_override(state,ui.INK)
	if selected:
		ui._rect(x+1,104,154,3,ui.MINT)

func _focus(wanted: String,fallback: String) -> void:
	if not wanted.is_empty():
		var node := ui.stage.find_child(wanted,true,false) as Control
		if node and node.focus_mode != Control.FOCUS_NONE and not (node is BaseButton and node.disabled):
			node.grab_focus()
			return
		for child in ui.stage.get_children():
			if child is Button and child.text == wanted and not child.disabled:
				child.grab_focus()
				return
	ui._focus_button(fallback)

func _list(node_name: String,box: Rect2,rows: Container = null) -> Container:
	var scroll := ScrollContainer.new()
	scroll.name = node_name
	scroll.follow_focus = true
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	ui._place(scroll,box)
	if not rows:
		rows = VBoxContainer.new()
		rows.add_theme_constant_override("separation",3)
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(rows)
	return rows

func _row(rows: Container,node_name: String,caption: String,selected: bool,callback: Callable,height := 32) -> Button:
	var row: Button = ui._button(caption,Rect2(0,0,0,height),callback,false,selected,rows)
	row.name = node_name
	row.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	row.alignment = HORIZONTAL_ALIGNMENT_LEFT
	row.clip_text = true
	row.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.tooltip_text = caption
	row.accessibility_name = caption
	row.add_theme_font_size_override("font_size",17)
	if selected:
		row.add_theme_color_override("font_color",ui.MINT)
		_reveal_selection.call_deferred(weakref(row))
	return row

# A long name gives way to the role behind it.
func _before(caption: String,ending: String,width: float) -> String:
	return Names.fit("%s"+ending,[caption],ui.regular_font,17,width)

func _reveal_selection(row_ref: WeakRef) -> void:
	var row := row_ref.get_ref() as Button
	if not row or not row.is_inside_tree(): return
	var scroll := row.get_parent().get_parent() as ScrollContainer
	var focus := row.get_viewport().gui_get_focus_owner()
	scroll.ensure_control_visible(focus if focus and scroll.is_ancestor_of(focus) else row)

func _portrait(title: String,subtitle: String,record: Dictionary) -> void:
	var heading: Label = ui._trim_label(ui._text(title,628,151,577,32,29,ui.INK,"display"),577)
	heading.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	heading.tooltip_text = title
	heading.mouse_filter = Control.MOUSE_FILTER_PASS
	var note: Label = ui._trim_label(ui._text(subtitle,628,182,577,22,17,ui.MUTED),577)
	note.tooltip_text = subtitle
	note.mouse_filter = Control.MOUSE_FILTER_PASS
	ui.place_recruit_portrait(record,"BranchPortrait",Rect2(627,205,578,393))

func _agents(recruits: Array,person: Dictionary) -> void:
	ui._button("Direct Recruit",Rect2(72,164,252,40),session.open_editor.bind(""),true)
	ui._button("Random Recruit",Rect2(334,164,254,40),session.random_recruit)
	if person.is_empty():
		ui._text("No agents in this branch.",72,248,516,36,18,ui.MUTED)
		_portrait(tr("Agent"),"",{})
		return
	var labels := _agent_labels(recruits)
	var list := _list("BranchRoster",Rect2(72,218,516,316))
	for record: Dictionary in recruits:
		var id: String = record.id
		var role: String = "   ·   "+tr("Operator" if record.get("squad_seat",{}).get("role")=="operator" else record.role)
		var row := _row(list,"Agent"+id,labels[id]+role,id==session.selected_agent,_browse.bind(id),38)
		row.text = _before(labels[id],role,470)
	var seat: String = _seat_label(person)
	var subtitle: String = tr(person.vibe)+"   ·   "+(seat if not seat.is_empty() else tr("Unassigned"))
	_portrait(labels[person.id],subtitle,person)
	ui._button("Edit agent",Rect2(72,554,252,41),session.open_editor.bind(person.id))
	ui._button("Release agent",Rect2(334,554,254,41),confirm_removal)

func _seat_label(person: Dictionary) -> String:
	var squad: Dictionary = person.get("squad_seat",{}).get("squad",{})
	if squad.is_empty(): return ""
	var town: String = squad.branch_name
	if squad.generated_branch_name == town: town = Names.town(town)
	var prefix := "%s-%d" % [town, int(squad.number)]
	if not str(squad.name).is_empty(): return "%s (%s)" % [prefix, squad.name]
	var family: String = squad.captain_last_name
	if squad.captain_generated_last_name == family: family = Names.family(family)
	# Frozen branch_menu.gd:197, branch.squad_name: Japanese 「%s（%s隊）」 (menus_ja.gd:135).
	return tr("%s (%s Squad)") % [prefix, family]

func _browse(id: String) -> void:
	if session.busy: return
	# Inspecting a row does not change the server's training/equipment target.
	session.selected_agent = id
	redraw("Agent"+id)

func _field(node_name: String,label: String,value: String,rect: Rect2) -> LineEdit:
	var field := LineEdit.new()
	field.name = node_name
	field.accessibility_name = tr(label)
	field.max_length = NAME_LIMIT
	field.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	field.text = value
	field.add_theme_font_override("font",ui.regular_font)
	field.add_theme_font_size_override("font_size",20)
	field.add_theme_stylebox_override("normal",ui._style(ui.PANEL,ui.LINE))
	ui._place(field,rect)
	return field

func confirm_removal() -> void:
	if session.busy: return
	var person := _find_recruit(session.selected_agent)
	if person.is_empty(): return
	var id: String = person.id
	var revision: int = int(person.revision)
	var labels := _agent_labels(session.roster.recruits)
	var consequence := "Their Trigger Loadout and career records will be permanently deleted."
	if not _seat_label(person).is_empty():
		consequence += " They will also leave their squad."
	ui._begin("branch_confirm")
	ui._sheet("Release agent?","Branch")
	ui._text(labels[id],132,224,1016,112,29,ui.INK,"display",HORIZONTAL_ALIGNMENT_LEFT,true).auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	ui._text(consequence,132,356,1016,80,20,ui.MUTED,"body",HORIZONTAL_ALIGNMENT_LEFT,true)
	ui._rect(132,586,1016,1,ui.LINE)
	ui._button("Cancel",Rect2(132,604,159,44),cancel_removal).grab_focus()
	ui._button("Release agent",Rect2(908,604,240,44),session.release.bind(id,revision))

func cancel_removal() -> void:
	if session.busy: return
	redraw("Release agent")

func show_design(focus := "") -> void:
	var design: Dictionary = session.design
	var recruiting: bool = session.editing_id.is_empty()
	ui._begin("character_design")
	ui._sheet("Character design","Direct Recruit" if recruiting else "Edit agent")
	ui.place_recruit_portrait(design,"DesignPortrait",Rect2(132,211,360,358))
	var parts := [["first_name","FirstName","First name"],["last_name","LastName","Last name"]]
	if Names.japanese(): parts.reverse()
	var fields: Array[LineEdit] = []
	for i in parts.size():
		var x := 525 if i==0 else 848
		var part: Array = parts[i]
		ui._text(part[2],x,215,295,25,17,ui.MUTED)
		fields.append(_field(part[1],part[2],Names.component(design,part[0]),Rect2(x,246,295,45)))
	ui._text("Field position",525,299,293,23,15,ui.MUTED)
	ui._text(design.role,525,318,620,30,21,ui.MINT,"display")
	ui._button("Appearance",Rect2(525,365,620,42),session.look.open)
	ui._button("Agent parameters",Rect2(525,417,620,42),session.parameters.open)
	ui._button("Trigger Loadout",Rect2(525,469,620,42),session.open_trigger_set)
	if Choices.reserve_hundredths(design.build,session.rules) <= 0:
		ui._text("Remove chips or raise Trion to deploy.",525,518,620,62,15,Color("#ffc1a1"),"body",HORIZONTAL_ALIGNMENT_LEFT,true)
	ui._rect(132,586,1016,1,ui.LINE)
	ui._button("Cancel",Rect2(132,604,159,44),session.cancel_design)
	var save: Button = ui._button("Recruit agent" if recruiting else "Save agent",Rect2(924,604,221,44),session.save_design,true)
	for i in fields.size():
		fields[i].text_changed.connect(_edit_design_name.bind(parts[i][0],save))
	save.disabled = not _can_save_design()
	if focus.is_empty(): fields[0].grab_focus()
	else: _focus(focus,"Cancel")

func _edit_design_name(value: String,key: String,save: Button) -> void:
	if not is_instance_valid(save) or not save.is_inside_tree(): return
	session.design[key] = value
	session.design["generated_"+key] = ""
	save.disabled = not _can_save_design()

func _can_save_design() -> bool:
	return (not session.design.first_name.strip_edges().is_empty() and not session.design.last_name.strip_edges().is_empty()
		and Choices.reserve_hundredths(session.design.build,session.rules) > 0)

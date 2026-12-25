# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const Names := preload("res://shell/agent_names.gd")
const Photograph := preload("res://shell/squad_photo.gd")
const PHOTO_BOX := Rect2(548,208,600,339)
# Frozen agent_appearance.gd BORDER_UNIFORM, as the studio takes a uniform.
const BORDER_UNIFORM := {"cut":7,"dye":0}

# Frozen's Practice sheet: the Branch agent picked on it, and its filter.
var agent_id := ""
var unassigned_only := false

var _flow_ref: WeakRef
var flow:
	get: return _flow_ref.get_ref()
var ui:
	get: return flow.ui

func _init(controller: Node) -> void:
	_flow_ref = weakref(controller)

func _record(records: Array, id: String) -> Dictionary:
	for squad: Dictionary in records:
		if squad.id == id:
			return squad
	return {}

func _controlled(squad: Dictionary, cards: Dictionary) -> Dictionary:
	var rid: String = squad.get("controlled_id", "")
	if rid.is_empty() or not cards.has(rid):
		return {}
	for member: Dictionary in squad.get("members", []):
		if member.recruit_id == rid and member.account_id == ui.account.account_id:
			return member
	return {}

func _issue(squad: Dictionary, seat: Dictionary) -> String:
	if squad.is_empty():
		return tr("Create a squad in Agents & Squads, then assign a field agent.")
	if not squad.members.any(func(member: Dictionary): return member.role == "field"):
		return tr("Assign at least one field agent in Agents & Squads.")
	if seat.is_empty():
		return tr("Choose Play as in Agents & Squads.")
	return ""

# Frozen rank_entry.gd _draw: the agents the sheet lists in Branch order, and whether its
# "Unassigned only" box is offered (some agents are without a squad, not all).
static func practice_list(recruits: Array, only_unassigned: bool) -> Dictionary:
	var ids := []
	var free := []
	for card: Dictionary in recruits:
		ids.append(card.id)
		if card.get("squad_seat", {}).is_empty(): free.append(card.id)
	var filter := not free.is_empty() and free.size() < ids.size()
	return {"ids":free if filter and only_unassigned else ids, "filter":filter}

# Frozen ui.gd practice_pick: the agent picked before, else the active squad's Play-as agent
# (frozen's loaded agent on the title), else the first.
static func practice_pick(recruits: Array, squads: Array, active_squad: String, picked: String) -> String:
	var ids := recruits.map(func(card: Dictionary) -> String: return card.id)
	if picked in ids: return picked
	for squad: Dictionary in squads:
		if squad.id == active_squad and squad.get("controlled_id", "") in ids: return squad.controlled_id
	return "" if ids.is_empty() else ids[0]

# The pick alone, as squad_photo.gd takes a squad. Frozen's solo portrait wears the field
# uniform of the agent's squad, an Operator too, and Border's without a squad. Only a squad
# that holds the agent for this account dresses it.
static func solo_sitting(card: Dictionary, squads: Array, account_id: String) -> Dictionary:
	var uniform := BORDER_UNIFORM.duplicate()
	var emblem := ""
	for squad: Dictionary in squads:
		if squad.members.any(func(member: Dictionary) -> bool: return member.recruit_id == card.id and member.account_id == account_id):
			uniform = squad.uniform.duplicate(true)
			emblem = squad.get("emblem","")
			# The studio takes the pick as the sitting's captain; the shoulder mark is the squad captain's.
			if squad.captain_recruit_id != card.id: uniform.captain_shoulder = false
	return {"members":[{"recruit_id":card.id, "role":"field", "appearance":card.appearance, "vibe":card.vibe}], "captain_recruit_id":card.id, "uniform":uniform, "emblem":emblem}

# Frozen rank_entry.gd open(true).
func open_practice() -> void:
	var d = flow.squads
	unassigned_only = false
	agent_id = practice_pick(d.data.get("recruits", []), d.data.get("squads", []), d.data.get("active_squad_id", ""), flow.practice_agent_id)
	draw()

func _pick_agent(id: String) -> void:
	agent_id = id
	draw()

func _filter_unassigned(enabled: bool) -> void:
	unassigned_only = enabled
	draw("PracticeUnassigned")

# Which of the player's own agents of the squad to play. Those without a squad are listed too, so it
# shows why they cannot be picked.
func _play_as(squad: Dictionary, cards: Dictionary) -> void:
	var d = flow.squads
	var names: Dictionary = d.labels()
	var picker: OptionButton = d.picker("ControlledAgent", "Play as", Rect2(548,550,600,32))
	picker.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	picker.add_theme_font_size_override("font_size", 19)
	var shown := ""
	for member: Dictionary in squad.members:
		var rid: String = member.recruit_id
		if member.account_id != ui.account.account_id or not cards.has(rid): continue
		var role := tr(d.panel._position(member, cards))
		picker.add_item(Names.fit("%s · "+role, [names[rid]], ui.regular_font, 19, 540))
		picker.set_item_metadata(-1, rid)
		if rid == squad.get("controlled_id", ""):
			picker.select(picker.item_count-1)
			shown = Names.fit(tr("Play as  %s · %s") % ["%s", role], [names[rid]], ui.display_font, 19, 550)
			picker.tooltip_text = tr("Play as  %s · %s") % [names[rid], role]
	for rid: String in cards:
		if not cards[rid].get("squad_seat", {}).is_empty(): continue
		picker.add_item(Names.fit("%s · "+tr("Unassigned"), [names[rid]], ui.regular_font, 19, 540))
		picker.set_item_disabled(-1, true)
	if shown.is_empty():
		picker.select(-1)
		shown = tr("Play as")
	picker.text = shown
	picker.item_selected.connect(func(index: int) -> void:
		flow.play_as(str(picker.get_item_metadata(index)))
		# A press while the pick is being saved would be dropped: the page is drawn again when it is.
		var deploy := ui.stage.get_node_or_null("RankDeploy") as Button
		if deploy and flow.busy: deploy.disabled = true)

func _deploy() -> void:
	if flow == null or ui.page != "rank_entry":
		return
	var d = flow.squads
	if flow.practice:
		# Frozen _deploy: the pick is kept for this Practice.
		if d.panel._own_cards().has(agent_id):
			flow.practice_agent_id = agent_id
			flow.start_practice()
		else:
			draw()
		return
	var squad := _record(d.data.get("squads", []), flow.squad_id)
	if _issue(squad, _controlled(squad, d.panel._own_cards())).is_empty():
		flow.open_directory()
	else:
		draw()

func _photo(squad: Dictionary, waiting := "Preparing squad portrait") -> void:
	var d = flow.squads
	if not is_instance_valid(d.photo) or d.photo.is_queued_for_deletion():
		d.photo = Photograph.new()
		d.photo.name = "SquadPortrait"
		d.photo.emblems.account = ui.account
		d.photo.emblems.arrived.connect(d._emblem_arrived)
	var photo: Photograph = d.photo
	if photo.get_parent() == null:
		ui._place(photo, PHOTO_BOX)
	elif photo.get_parent() != ui.stage:
		photo.reparent(ui.stage, false)
	ui.stage.move_child(photo, -1)
	photo.position = PHOTO_BOX.position
	photo.size = PHOTO_BOX.size
	photo.show()
	photo.display(squad, waiting)

# Frozen rank_entry.gd _practice_row: an agent's name and role, and its squad beneath. An Operator takes the
# field in Practice, so its field role stands where the others' do, after a dim "Operator".
func _practice_row(rows: VBoxContainer, card: Dictionary, display_name: String, picked: bool) -> Button:
	var seat: Dictionary = card.get("squad_seat", {})
	var affiliation: String = tr("Unassigned") if seat.is_empty() else flow.session.menu._seat_label(card)
	var operator: bool = seat.get("role") == "operator"
	var role := tr("Operator")+" · "+tr(card.role) if operator else tr(card.role)
	var row: Button = ui._button("",Rect2(0,0,0,43),_pick_agent.bind(card.id),false,picked,rows)
	row.name = "PracticeAgent" + card.id
	# Names are the player's own words: the lines below are translated by hand.
	row.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	row.custom_minimum_size.y = 54
	if picked: row.add_theme_color_override("font_color", ui.MINT)
	row.tooltip_text = "%s · %s\n%s" % [display_name, role, affiliation]
	row.accessibility_name = "%s · %s · %s" % [display_name, role, affiliation]
	var lines := VBoxContainer.new()
	row.add_child(lines)
	lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lines.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	lines.offset_left = 12
	lines.offset_right = -12
	lines.alignment = BoxContainer.ALIGNMENT_CENTER
	lines.add_theme_constant_override("separation", 0)
	var heading := HBoxContainer.new()
	heading.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lines.add_child(heading)
	var agent: Label = ui._label(display_name,18,ui.MINT if picked else ui.INK,"display")
	agent.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	agent.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	heading.add_child(agent)
	heading.add_theme_constant_override("separation", 10)
	if operator: heading.add_child(ui._label(tr("Operator"),15,ui.MUTED.darkened(0.35),"body"))
	heading.add_child(ui._label(tr(card.role),15,ui.MUTED,"body"))
	var squad: Label = ui._label(affiliation,15,ui.MUTED,"body")
	squad.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	lines.add_child(squad)
	if not seat.is_empty(): flow.squads.panel._fit_caption(squad, affiliation, seat.squad)
	return row

func draw(focus: String = "") -> void:
	if flow == null:
		return
	var d = flow.squads
	var records: Array = d.data.get("squads", [])
	var cards: Dictionary = d.panel._own_cards()
	var squad := _record(records, flow.squad_id)
	if not flow.practice and squad.is_empty() and not records.is_empty():
		var initial := _record(records, d.data.get("active_squad_id", ""))
		if initial.is_empty():
			initial = records[0]
			for candidate: Dictionary in records:
				if _issue(candidate, _controlled(candidate, cards)).is_empty():
					initial = candidate
					break
		flow.pick_squad(initial.id)
		return

	var previous := ui.stage.get_node_or_null("SelectionList") as ScrollContainer
	# A changed filter lists other agents: the list starts at its top again, as frozen's.
	var offset := previous.scroll_vertical if previous and ui.page == "rank_entry" and focus != "PracticeUnassigned" else 0
	ui._begin("rank_entry")
	var picking: bool = not flow.practice and not records.is_empty()
	# Frozen rank_entry.gd:42-43 for Enter Rank War too.
	ui._sheet(tr("Practice") if flow.practice else tr("Enter Rank War"))
	ui._text(tr("Agents") if flow.practice else tr("Squad"),132,204,185,42,27,ui.INK,"display")
	var listing := practice_list(d.data.get("recruits", []), unassigned_only) if flow.practice else {}
	var filter: CheckBox
	if listing.get("filter", false):
		filter = CheckBox.new()
		filter.name = "PracticeUnassigned"
		filter.text = tr("Unassigned only")
		ui._style_button(filter)
		filter.add_theme_font_size_override("font_size", 16)
		filter.set_pressed_no_signal(unassigned_only)
		ui._place(filter, Rect2(344,209,175,32))
		filter.pressed.connect(ui.button_activated.emit)
		filter.toggled.connect(_filter_unassigned)
		if unassigned_only and agent_id not in listing.ids: agent_id = listing.ids[0]
	var list := ScrollContainer.new()
	list.name = "SelectionList"
	list.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	list.follow_focus = true
	ui._place(list, Rect2(132,253,387,238))
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 5)
	list.add_child(rows)
	var selected: Button
	var target: Button
	if flow.practice:
		var names: Dictionary = d.labels()
		for id: String in listing.ids:
			var row := _practice_row(rows, cards[id], names[id], id == agent_id)
			if id == agent_id:
				selected = row
			if row.name == focus:
				target = row
		if listing.ids.is_empty():
			ui._text(tr("No agents."),132,254,386,37,20,ui.MUTED)
	else:
		for entry: Dictionary in records:
			var full: String = d.squad_name(entry)
			var active: bool = entry.id == flow.squad_id
			var row: Button = ui._button(full,Rect2(0,0,0,43),flow.pick_squad.bind(entry.id),false,active,rows)
			row.name = "RankSquad%d" % int(entry.number)
			row.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
			row.alignment = HORIZONTAL_ALIGNMENT_LEFT
			row.clip_text = true
			row.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			row.tooltip_text = full
			row.accessibility_name = full
			d.panel._fit_caption(row, full, entry)
			if active:
				selected = row
				row.add_theme_color_override("font_color", ui.MINT)
			if row.name == focus:
				target = row
		if records.is_empty():
			ui._text(tr("No saved squads."),132,254,386,37,20,ui.MUTED)

	var seat := {} if flow.practice else _controlled(squad, cards)
	var words := ""
	var agent := ""
	if not flow.practice:
		_photo(squad)
		if not squad.is_empty(): _play_as(squad, cards)
	elif cards.has(agent_id):
		# Frozen shows the pick alone, and its build's role even for a squad's Operator.
		_photo(solo_sitting(cards[agent_id], records, ui.account.account_id), "Preparing agent portrait")
		words = tr("%s · Field role: %s") % ["%s", tr(cards[agent_id].role)]
		agent = d.labels()[agent_id]
	else:
		_photo({})
	if not words.is_empty():
		# Frozen rank_entry.gd:97: under the portrait.
		var controlled: Label = ui._trim_label(ui._text(Names.fit(words,[agent],ui.display_font,19,600),548,550,600,32,19,ui.INK,"display"),600)
		controlled.name = "ControlledAgent"
		controlled.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		controlled.tooltip_text = words % agent
		controlled.mouse_filter = Control.MOUSE_FILTER_PASS

	var issue := _issue(squad, seat)
	# Every saved agent's Trigger Loadout has passed the server's check: frozen's kit issue has no case here.
	if flow.practice: issue = "" if cards.has(agent_id) else tr("Recruit an agent for Practice.")
	var message: String = flow.message
	var notice_text := issue
	if not message.is_empty() and message != issue:
		notice_text = message if issue.is_empty() else issue + "\n" + message
	if not notice_text.is_empty():
		var notice: Label = ui._text(notice_text,132,494,394,86,17,Color("#ffc1a1"),"body",HORIZONTAL_ALIGNMENT_LEFT,true)
		notice.name = "DeploymentIssue"
	ui._rect(132,587,1016,1,ui.LINE)
	var back: Button = ui._button(tr("Back"),Rect2(132,604,150,43),flow.exit_title)
	back.name = "RankBack"
	var manage: Button
	# Frozen rank_entry.gd:109-110: only where the squad cannot deploy.
	if not issue.is_empty():
		manage = ui._button(tr("Agents & Squads"),Rect2(305,604,207,43),flow.manage_squads)
		manage.name = "RankManage"
	# Online: the room comes next, so a squad goes to the rooms where frozen deploys.
	var next: String = flow.menu.t("Browse rooms","ルーム一覧") if picking else tr("Deploy")
	var deploy: Button = ui._button(next,Rect2(920,604,228,43),_deploy,true)
	deploy.name = "RankDeploy"
	deploy.disabled = not issue.is_empty()
	deploy.tooltip_text = issue
	match focus:
		"RankBack": target = back
		"RankManage": target = manage
		"RankDeploy":
			if not deploy.disabled: target = deploy
		"PracticeUnassigned": target = filter
	if not target:
		target = selected if selected else manage
	if target: target.grab_focus()
	list.set_deferred("scroll_vertical", offset)
	if target and target.get_parent() == rows:
		list.ensure_control_visible.call_deferred(target)
	elif selected:
		list.ensure_control_visible.call_deferred(selected)

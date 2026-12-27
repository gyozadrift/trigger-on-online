# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const Names := preload("res://shell/agent_names.gd")
const Policy := preload("res://shell/request_policy.gd")
const DIFFICULTIES := ["", "away", "a", "b-upper", "b-middle", "b-lower", "c"]
const SQUADS := preload("res://shell/watch_views.gd").COLORS

var _flow: WeakRef
var flow:
	get: return _flow.get_ref()
var ui:
	get: return flow.ui

func _init(controller: Node) -> void:
	_flow = weakref(controller)

func t(en: String, ja: String) -> String:
	return ja if ui.language == "ja" else en

func _privacy(value: String) -> String:
	return t("Listed", "募集中") if value == "listed" else t("Invite only", "招待制")

func _slug(caption: String) -> String:
	return caption.to_lower().replace(" ", "-")

func _keys(values: Array) -> Array:
	var keys := []
	for caption: String in values:
		keys.append(_slug(caption))
	return keys

func _part(value: String, options: Array) -> String:
	var i := _keys(options).find(value)
	return ui.tr(options[i]) if i >= 0 else t("Unknown", "不明")

func _field(room: Dictionary) -> String:
	var parts := str(room.get("map_id", "")).split(".")
	if parts.size() != 3: return t("Unknown field", "不明なフィールド")
	return " / ".join([_part(parts[0], ui.MAPS), _part(parts[1], ui.WEATHER), _part(parts[2], ui.TIMES)])

func _format(room: Dictionary) -> String:
	var squads := t("%d squads", "%d部隊") % int(room.get("squad_count", 2))
	return squads + t(" + bots", " + AI") if room.get("fill", false) else squads

func _capacity(room: Dictionary) -> String:
	return "%d/%d" % [int(room.human_count), int(room.human_capacity)]

func _button(key: String, caption: String, box: Rect2, callback: Callable, primary := false) -> Button:
	var button: Button = ui._button(caption, box, callback, primary)
	button.name = key
	button.disabled = flow.busy
	return button

# A changed poll rebuilds the list. Keep the player's place only within the same room.
func _page(key: String, heading: String, back: Callable, refresh := true) -> Dictionary:
	var saved := {}
	var room_id: String = flow.room.get("id", "")
	var old := ui.stage.get_node_or_null("RoomScroll") as ScrollContainer
	if old and ui.page == key and old.get_meta("room_id") == room_id:
		saved.scroll = old.scroll_vertical
		var focus := old.get_viewport().gui_get_focus_owner()
		if focus and ui.stage.is_ancestor_of(focus):
			saved.focus = focus.name
			if focus is LineEdit: saved.caret = focus.caret_column
	ui._begin(key)
	ui.rank_sheet(heading)
	_button("RoomBack", ui.tr("Back"), Rect2(132, 602, 132, 44), back)
	if refresh:
		_button("RoomRefresh", t("Refresh", "更新"), Rect2(998, 84, 150, 42), flow.refresh)
	var status: Label = ui._text(flow.message, 282, 591, 403, 65, 16, ui.MUTED, "body", HORIZONTAL_ALIGNMENT_LEFT, true)
	status.name = "RoomStatus"
	status.clip_text = true
	return saved

func _restore(saved: Dictionary) -> void:
	if saved.is_empty(): return
	var scroll := ui.stage.get_node("RoomScroll") as ScrollContainer
	scroll.set_deferred("scroll_vertical", saved.scroll)
	if saved.has("focus"):
		var target := ui.stage.find_child(saved.focus, true, false) as Control
		if target and not (target is BaseButton and target.disabled):
			target.grab_focus()
			if target is LineEdit: target.caret_column = saved.caret

func _rows(box: Rect2) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.name = "RoomScroll"
	scroll.set_meta("room_id", flow.room.get("id", ""))
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	scroll.focus_mode = Control.FOCUS_ALL
	ui._place(scroll, box)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 6)
	scroll.add_child(list)
	return list

func _row(rows: VBoxContainer, height: int) -> ColorRect:
	var row := ColorRect.new()
	row.color = ui.PANEL
	row.custom_minimum_size.y = height
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows.add_child(row)
	return row

func _cell(row: Control, caption: String, box: Rect2, px: int, tint: Color, family := "body", wrap := false) -> Label:
	var label: Label = ui._label(caption, px, tint, family)
	label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	if wrap: label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.position = box.position
	label.size = box.size
	row.add_child(label)
	return label

func draw_directory() -> void:
	var saved := _page("room_directory", t("Rank War rooms", "ランク戦ルーム"), flow.back_entry)
	var online: Label = ui._text("",472,84,148,42,16,ui.MINT)
	online.name = "RoomOnline"
	show_online()
	ui._text(t("Player ID","プレイヤーID"),622,84,96,42,16,ui.MUTED,"body",HORIZONTAL_ALIGNMENT_RIGHT)
	ui.player_id_button(ui.account.display_name,Rect2(728,88,258,34),16)
	var directory: Dictionary = flow.directory
	var seated: bool = directory.get("current") is Dictionary and not directory.current.is_empty()
	var seen := {}
	var rows := _rows(Rect2(132, 203, 1016, 366))
	var first_join: Button
	for source in ["invited", "listed"]:
		for entry: Dictionary in directory.get(source, []):
			var id := str(entry.get("id", ""))
			if entry.get("mode") not in ["ordinary","exhibition"] or id.length() != 32 or not id.is_valid_hex_number() or seen.has(id): continue
			seen[id] = true
			var invited: bool = source == "invited"
			var row := _row(rows, 68)
			_cell(row, _field(entry), Rect2(18,0,363,68), 19, ui.INK, "display")
			_cell(row, _format(entry), Rect2(391,0,144,68), 18, ui.INK)
			_cell(row, _capacity(entry), Rect2(549,0,92,68), 18, ui.INK, "mono")
			_cell(row, t("Invited","招待あり") if invited else _privacy(entry.privacy), Rect2(655,7,112,27), 16, ui.MINT if invited else ui.INK, "display")
			_cell(row, "#"+id.left(8), Rect2(655,32,112,27), 15, ui.MUTED, "mono")
			var caption := t("Join Exhibition", "エキシビションに参加") if entry.mode == "exhibition" else t("Join", "参加")
			var full := int(entry.human_count) >= int(entry.human_capacity)
			if full: caption = t("Exhibition full", "エキシビション満員") if entry.mode == "exhibition" else t("Full", "満員")
			var button := _button("RoomJoin"+id, caption, Rect2(774,13,211,42), flow.join_room.bind(id))
			if ui.language == "ja": button.add_theme_font_size_override("font_size", 17)
			button.reparent(row, false)
			button.accessibility_name = "%s  %s  %s  %s" % [caption, _field(entry), _format(entry), _capacity(entry)]
			button.disabled = flow.busy or seated or full or not entry.has("squad_count")
			if not button.disabled and not first_join: first_join = button
	var create := _button("RoomCreateForm", t("Create room", "ルームを作成"), Rect2(914, 602, 234, 44), flow.show_create, true)
	create.disabled = flow.busy or seated or directory.is_empty()
	if seen.is_empty():
		ui._text(t("No rooms available", "参加できるルームはありません"),132,300,1016,46,27,ui.INK,"display",HORIZONTAL_ALIGNMENT_CENTER)
		ui._text(t("Create a room or wait for an invitation.", "ルームを作成するか、招待をお待ちください。"),132,348,1016,32,18,ui.MUTED,"body",HORIZONTAL_ALIGNMENT_CENTER)
	else:
		ui._text(t("Field", "フィールド"), 150, 161, 335, 30, 16, ui.MUTED)
		ui._text(t("Format", "形式"), 523, 161, 136, 30, 16, ui.MUTED)
		ui._text(t("Players", "人数"), 681, 161, 96, 30, 16, ui.MUTED)
		ui._text(t("Room", "ルーム"), 787, 161, 140, 30, 16, ui.MUTED)
	if saved.is_empty():
		if first_join: first_join.grab_focus()
		elif not create.disabled: create.grab_focus()
	else: _restore(saved)

func show_online() -> void:
	var label := ui.stage.get_node_or_null("RoomOnline") as Label
	if label: label.text = t("%d online","オンライン %d人") % flow.online if flow.online > 0 else ""

func _picker(key: String, title: String, box: Rect2, captions: Array, values: Array, draft: Dictionary, prop: String, creating: bool) -> void:
	ui._text(title, box.position.x, box.position.y - 29, box.size.x, 25, 16, ui.MUTED).name = key + "Title"
	var picker := OptionButton.new()
	picker.name = key
	picker.accessibility_name = title
	ui._style_button(picker)
	ui._style_popup(picker)
	for caption: String in captions: picker.add_item(ui.tr(caption))
	picker.select(values.find(draft[prop]))
	# A change gives up the room's place in line, so the host leaves the line first.
	picker.disabled = flow.busy or (not creating and flow.room.get("line") is Dictionary)
	picker.item_selected.connect(func(i: int):
		draft[prop] = values[i]
		if creating: _store_form(draft)
		elif not flow.season_game.is_empty():
			if prop=="field": _preview(ui.MAPS[i])
		else:
			if prop == "field": _preview(ui.MAPS[i])
			_save(draft)
		ui.button_activated.emit())
	ui._place(picker, box)

func _map_id(draft: Dictionary) -> String:
	return "%s.%s.%s" % [draft.field, draft.weather, draft.period]

func _store_form(draft: Dictionary) -> void:
	flow.form_map = _map_id(draft)
	flow.form_privacy = draft.privacy
	flow.form_squad_count = draft.squad_count
	flow.form_difficulty = draft.difficulty
	_preview(ui.MAPS[ui.stage.get_node("RoomMap").selected])

# The room's one AI choice: AI in every empty place, or players alone.
func _choose_ai(with_ai: bool) -> void:
	if with_ai == (flow.form_difficulty != ""): return
	flow.form_difficulty = DIFFICULTIES[1 + ui.TIERS.find(ui.selected_difficulty)] if with_ai else ""
	# The draw of 3 or 4 squads is for rooms with AI.
	if not with_ai and flow.form_squad_count == 0: flow.form_squad_count = 4
	draw_create()
	ui.stage.get_node("RoomWithAI" if with_ai else "RoomPlayersOnly").grab_focus()

func _preview(field: String) -> void:
	var chart := ui.stage.get_node("RoomChart") as TextureRect
	if chart.get_meta("field", "") == field: return
	chart.set_meta("field",field)
	if ui.field_chart.is_valid(): chart.texture = ui.field_chart.call(field)
	ui.stage.get_node("RoomChartFallback").visible = chart.visible and chart.texture == null

func field_preview(box: Rect2, field := "") -> void:
	ui._rect(box.position.x,box.position.y,box.size.x,box.size.y,ui.PANEL)
	var chart := TextureRect.new()
	chart.name = "RoomChart"
	chart.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	chart.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	chart.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui._place(chart,box)
	ui._text(t("Map unavailable","地図を表示できません"),box.position.x,box.position.y,box.size.x,box.size.y,17,ui.MUTED,"body",HORIZONTAL_ALIGNMENT_CENTER).name = "RoomChartFallback"
	if not field.is_empty(): _preview(field)

func _config(id: String, privacy: String, creating: bool) -> Dictionary:
	var parts := id.split(".")
	var fields := _keys(ui.MAPS)
	var weather := _keys(ui.WEATHER)
	var periods := _keys(ui.TIMES)
	var draft := {"field": _slug(ui.selected_map), "weather": _slug(ui.selected_weather), "period": _slug(ui.selected_time), "privacy": privacy}
	if parts.size() == 3:
		if parts[0] in fields: draft.field = parts[0]
		if parts[1] in weather: draft.weather = parts[1]
		if parts[2] in periods: draft.period = parts[2]
	if not creating:
		draft.merge(flow.draft_config, true)
		flow.draft_config = draft
	var field_box := Rect2(132,523,489,42) if creating else Rect2(132,525,300,40)
	var weather_box := Rect2(661,195,235,42) if creating else Rect2(444,525,220,40)
	var time_box := Rect2(912,195,236,42) if creating else Rect2(676,525,190,40)
	var privacy_box := Rect2(661,283,235,42) if creating else Rect2(878,525,270,40)
	_picker("RoomMap", t("Field", "フィールド"), field_box, ui.MAPS, fields, draft, "field", creating)
	_picker("RoomWeather", ui.tr("Weather"), weather_box, ui.WEATHER, weather, draft, "weather", creating)
	_picker("RoomTime", ui.tr("Time"), time_box, ui.TIMES, periods, draft, "period", creating)
	_picker("RoomPrivacy", t("Privacy", "公開設定"), privacy_box, [_privacy("private"), _privacy("listed")], ["private", "listed"], draft, "privacy", creating)
	if creating:
		draft.squad_count = flow.form_squad_count
		draft.difficulty = flow.form_difficulty
		var choices := ["3", "4", t("Draw (3 or 4)", "抽選（3・4部隊）")]
		_picker("RoomSquads", t("Squads", "部隊数"), Rect2(912,283,236,42), choices, [3,4,0], draft, "squad_count", true)
		var with_ai: bool = draft.difficulty != ""
		(ui.stage.get_node("RoomSquads") as OptionButton).set_item_disabled(2, not with_ai)
		ui._text(t("Bots", "AI"), 661, 342, 487, 25, 16, ui.MUTED)
		for choice in [["RoomWithAI", t("With bots", "AIあり"), 661, true], ["RoomPlayersOnly", t("Players only", "プレイヤーのみ"), 912, false]]:
			var button := _button(choice[0], choice[1], Rect2(choice[2],371,236,42), _choose_ai.bind(choice[3]))
			ui._style_button(button, false, choice[3] == with_ai)
			if choice[3] == with_ai: button.add_theme_color_override("font_color", ui.MINT)
			button.set_meta("chosen", choice[3] == with_ai)
		if with_ai:
			_picker("RoomDifficulty", t("Bot level", "AIの強さ"), Rect2(661,459,487,42), ui.TIERS, DIFFICULTIES.slice(1), draft, "difficulty", true)
		else:
			ui._text(t("Every squad needs a player on the field.", "各部隊に戦闘員のプレイヤーが必要です。"),661,430,487,42,18,ui.MUTED).name = "RoomHint"
		_store_form(draft)
	return draft

func draw_create() -> void:
	_page("room_create", t("Create room", "ルームを作成"), flow.open_directory, false)
	field_preview(Rect2(132,168,489,314))
	ui._rect(661,528,487,1,ui.LINE)
	ui._text(t("Exhibition: you only watch. No career credit.", "エキシビション：観戦のみ。戦績には反映されません。"),661,540,487,36,17,ui.MUTED)
	var exhibition := _button("RoomExhibition", t("Host exhibition", "観戦者として主催"), Rect2(699,602,215,44), flow.create_room.bind(true))
	exhibition.disabled = flow.busy or flow.form_difficulty == ""
	_config(flow.form_map, flow.form_privacy, true)
	_button("RoomCreate", t("Create and play", "作成して参加"), Rect2(926,602,222,44), flow.create_room, true)
	if not flow.busy: ui.stage.get_node("RoomMap").grab_focus()

func _invite_box() -> void:
	var edit := LineEdit.new()
	edit.name = "RoomInvitee"
	edit.placeholder_text = t("Player ID", "プレイヤーID")
	edit.accessibility_name = edit.placeholder_text
	edit.max_length = 128
	edit.text = flow.invitee
	edit.editable = not flow.busy
	edit.add_theme_font_size_override("font_size", 17)
	edit.add_theme_stylebox_override("normal",ui._style(ui.PANEL,ui.LINE))
	edit.add_theme_stylebox_override("focus",ui._style(ui.PANEL,ui.MINT))
	ui._place(edit, Rect2(510, 84, 238, 42))
	var send := _button("RoomInvite", t("Invite", "招待"), Rect2(758, 84, 110, 42), func(): flow.invite(edit.text.strip_edges()))
	send.disabled = flow.busy or edit.text.strip_edges().is_empty()
	edit.text_changed.connect(func(value: String):
		flow.invitee = value
		send.disabled = flow.busy or value.strip_edges().is_empty())
	edit.text_submitted.connect(func(_value: String):
		if not send.disabled: send.pressed.emit())

# A transfer's status as the room page words it. Practice's waiting page words a failure the same way.
func transfer_labels() -> Dictionary:
	return {
		"": t("Match ready", "試合の準備ができました"),
		"connecting": t("Connecting to match", "試合に接続中"),
		"retry_grant": t("Could not confirm admission", "参加を確認できませんでした"),
		"releasing": t("Waiting for match seat release", "試合席の切断を確認中"),
		"seated": t("Seat admitted", "参加を確認しました"),
		"paired": t("All seats admitted", "全員の参加を確認しました"),
		"udp_unavailable": t("UDP connection unavailable", "UDP接続を確立できません"),
		"invalid_ticket": t("Ticket rejected", "参加チケットが拒否されました"),
		"content_mismatch": t("Content mismatch", "フィールドデータが一致しません"),
		"recorder_unavailable": t("Match service unavailable", "試合に接続できません"),
		"unavailable": t("Match service unavailable", "試合に接続できません"),
		"daily_traffic": tr(Policy.DAILY_TRAFFIC)}

# English ordinals for a place in line: 1st, 2nd, 3rd, 4th, 11th to 13th, 21st.
static func ordinal(n: int) -> String:
	if n % 100 in [11, 12, 13]: return "%dth" % n
	return "%d%s" % [n, {1: "st", 2: "nd", 3: "rd"}.get(n % 10, "th")]

# A room waiting in the match-slot line: its place and the service's estimate in whole minutes, rounded
# up, then the most it can take, counted down (`passed`: the seconds since the room was read). The room page also asks
# the player to stay: a game that stops reading its room loses the place.
func line_text(room: Dictionary, keep_page := false, passed := 0) -> String:
	var line: Dictionary = room.line
	var place := int(line.position)
	var text := t("Waiting for a match slot: %s in line" % ordinal(place), "試合枠の空きを待っています（%d番目" % place)
	var estimate: Variant = line.get("estimate_seconds")
	if estimate is int or estimate is float:
		var minutes := maxi(1, ceili(float(estimate) / 60.0))
		text += t(", about %d minute%s" % [minutes, "" if minutes == 1 else "s"], "・約%d分" % minutes)
	var longest: Variant = line.get("longest_seconds")
	if longest is int or longest is float:
		var left := maxi(0, int(longest) - passed)
		text += t(", at most %d:%02d", "・最長%d:%02d") % [left / 60, left % 60]
	text += t("", "）")
	if keep_page: text += t(". Keep this page open to hold your place.", "。このページを開いたままお待ちください。")
	return text

# The agent a player brings, under it the agent's squad and the player's own ID. The host's page keeps a column free
# at the right, for Remove beside each other player.
func _member(rows: VBoxContainer, member: Dictionary, seat: int, host: bool) -> void:
	var tail := "_ja" if ui.language == "ja" else "_en"
	var id := str(member.display_name)
	var agent := str(member.get("recruit_name"+tail, id))
	var squad := str(member.get("squad_name"+tail, ""))
	var row := _row(rows, 88 if squad != "" else 64)
	# The squad's color in the match. Two players of one squad share it.
	var tint: Color = ui.INK
	if member.has("team"):
		tint = SQUADS[int(member.team)]
		var bar := ColorRect.new()
		bar.name = "SquadColor"
		bar.color = tint
		bar.size = Vector2(5,row.custom_minimum_size.y)
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(bar)
	var words := "%s" + (t(" (you)", "（自分）") if member.mine else "")
	var aside := 108 if host else 0
	_name_cell(row, words, agent, Rect2(22,4,360-aside,32), 19, ui.INK, "display").name = "Agent"
	if squad != "": _name_cell(row, "%s", squad, Rect2(22,34,504-aside,25), 16, tint).name = "Squad"
	if agent != id: _name_cell(row, "%s", id, Rect2(22,row.custom_minimum_size.y-29,360-aside,23), 14, ui.MUTED).name = "PlayerID"
	var state := t("Ready","準備完了") if member.ready else t("Not ready","準備中")
	_cell(row, state, Rect2(388-aside,4,138,32), 16, ui.MINT if member.ready else ui.MUTED, "display").horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var role := t("Operator", "オペレーター") if member.role == "operator" else t("Field agent", "戦闘員")
	_cell(row, role, Rect2(388-aside,row.custom_minimum_size.y-31,138,25), 15, ui.MUTED).horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	if host and not member.mine:
		# Named by the player, so that the focus stays with them when the list changes.
		var remove := _button("RoomRemove"+id, t("Remove","外す"), Rect2(430,(row.custom_minimum_size.y-40)/2,96,40), _remove_open.bind(seat))
		remove.add_theme_font_size_override("font_size", 17)
		remove.reparent(row, false)
		remove.accessibility_name = "%s  %s  %s" % [remove.text, agent, id]

# The host confirms a removal over the page, as a report is sent (ui.gd _report_open).
func _remove_open(seat: int) -> void:
	if ui.stage.has_node("RemovePanel"): return
	var member: Dictionary = flow.room.members[seat]
	var id := str(member.display_name)
	var agent := str(member.get("recruit_name"+("_ja" if ui.language == "ja" else "_en"), id))
	var panel: ColorRect = ui._rect(0,0,1280,720,Color("#09131fe8"))
	panel.name = "RemovePanel"
	panel.z_index = 1 # Over the maintenance line too (ui.gd show_notice).
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.set_meta("player",id)
	ui._rect(350,184,580,352,ui.NAVY).reparent(panel,false)
	_cell(panel, t("Remove player","参加者を外す"), Rect2(382,202,516,44), 28, ui.MINT, "display").name = "Title"
	_name_cell(panel, "%s", agent, Rect2(382,256,516,34), 22, ui.INK, "display").name = "Agent"
	if agent != id: _name_cell(panel, "%s", id, Rect2(382,290,516,24), 16, ui.MUTED).name = "PlayerID"
	_cell(panel, t("Everyone's Ready is withdrawn, and a room in line loses its place. They can return only if you invite them.",
		"全員の準備完了が取り消され、待機中のルームは順番を失います。この参加者は、招待しない限り戻れません。"),
		Rect2(382,326,516,110), 19, ui.INK, "body", true).name = "Notice"
	var cancel := _button("Cancel", t("Cancel","キャンセル"), Rect2(382,454,244,48), remove_close)
	cancel.disabled = false
	cancel.reparent(panel,false)
	var confirm := _button("Confirm", t("Remove","外す"), Rect2(654,454,244,48), _remove_send.bind(id), true)
	confirm.reparent(panel,false)
	for pair: Array in [[cancel,confirm],[confirm,cancel]]:
		var other: NodePath = pair[0].get_path_to(pair[1])
		for key in ["focus_previous","focus_next","focus_neighbor_top","focus_neighbor_left","focus_neighbor_bottom","focus_neighbor_right"]:
			pair[0].set(key,other)
	cancel.grab_focus()

func remove_close() -> bool:
	var panel := ui.stage.get_node_or_null("RemovePanel") as Control
	if not panel: return false
	ui.stage.remove_child(panel)
	panel.queue_free()
	var opener := ui.stage.find_child(("RoomRemove"+str(panel.get_meta("player"))).validate_node_name(), true, false) as Control
	if opener: opener.grab_focus()
	return true

func _remove_send(player: String) -> void:
	remove_close()
	# The player's row goes with the answer: the focus waits on the list.
	(ui.stage.get_node("RoomScroll") as Control).grab_focus()
	flow.remove_player(player)

# The page was drawn again under an open question: it is asked again about the same player, wherever they are in the
# list now, or no longer when they have left.
func _remove_again(player: String, confirming: bool) -> void:
	var seat: int = flow.room.get("members",[]).find_custom(func(member: Dictionary) -> bool: return member.display_name == player)
	if seat >= 0 and ui.stage.find_child(("RoomRemove"+player).validate_node_name(), true, false):
		_remove_open(seat)
		if confirming: ui.stage.get_node("RemovePanel/Confirm").grab_focus()
	else: (ui.stage.get_node("RoomScroll") as Control).grab_focus()

func removed_text() -> String:
	return t("The host removed you from the room.", "ルームの作成者によって、ルームから外されました。")

# A typed name, cut to its place, with the whole of it in the tooltip.
func _name_cell(row: Control, words: String, typed: String, box: Rect2, px: int, tint: Color, family := "body") -> Label:
	var font: Font = ui.display_font if family == "display" else ui.regular_font
	var cell := _cell(row, Names.fit(words,[typed],font,px,box.size.x), box, px, tint, family)
	ui._trim_label(cell,int(box.size.x))
	cell.mouse_filter = Control.MOUSE_FILTER_PASS
	cell.tooltip_text = words % typed
	return cell

func _ai(rows: VBoxContainer, room: Dictionary) -> void:
	if not room.get("fill", false): return
	var tier: String = ui.tr(ui.TIERS[DIFFICULTIES.find(room.bot_difficulty)-1])
	_cell(_row(rows,40), t("Bots fill the rest  ·  %s", "残りはAIが参加  ·  %s") % tier, Rect2(22,0,504,40),17,ui.MINT,"display").name = "RoomAI"

func _observer(room: Dictionary) -> void:
	var observer := t("Observer left", "観戦者（退出済み）") if room.observer_left else t("Full-field observer", "全体を見られる観戦者")
	var label: Label = ui._text(observer+"  ·  "+room.observer_name,132,239,556,25,17,ui.MINT,"display")
	label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	label.mouse_filter = Control.MOUSE_FILTER_PASS
	label.tooltip_text = label.text
	ui._trim_label(label,556)
	ui._text(t("No career credit.", "戦績には反映されません。"),132,263,556,26,16,ui.MUTED)

func draw_room() -> void:
	# Another member's Ready draws the page again: an open report stays, and so does the question before a removal.
	var report: Control = ui.report_lift() if ui.page=="room_detail" else null
	var removal: Control = ui.stage.get_node_or_null("RemovePanel") if ui.page=="room_detail" else null
	var player := str(removal.get_meta("player")) if removal else ""
	var confirming: bool = removal and removal.get_node("Confirm").has_focus()
	_draw_room()
	if report: ui.report_return(report)
	if player != "": _remove_again(player,confirming)

func _draw_room() -> void:
	var room: Dictionary = flow.room
	if room.get("mode")=="seasonal":
		_season_room(room)
		return
	var exhibition: bool = room.get("mode") == "exhibition"
	var saved := _page("room_detail", t("Exhibition", "エキシビション") if exhibition else t("Ordinary Rank War", "通常ランク戦"), flow.back)
	if room.is_empty() or room.get("mode") not in ["ordinary","exhibition"]: return
	var revision := int(room.map_revision)
	var terms := str(room.terms_id)
	var opened: bool = room.state == "open"
	var legacy := opened and not room.has("squad_count")
	var host: bool = opened and room.creator and not legacy
	ui._text(_field(room),132,157,556,45,24,ui.INK,"display")
	var summary := "    ·    ".join([_format(room), _privacy(room.privacy), _capacity(room)])
	ui._text(summary,132,202,348,31,17,ui.MUTED)
	var preview_box := Rect2(715,164,433,313 if host else 401)
	if host:
		_invite_box()
		_config(room.map_id, room.privacy, false)
		field_preview(preview_box,ui.MAPS[ui.stage.get_node("RoomMap").selected])
	else:
		var fields: Array = flow._field_names(room.map_id)
		field_preview(preview_box,fields[0] if fields.size() == 3 else "")
	if exhibition: _observer(room)
	var top := 298 if exhibition else 245
	var rows := _rows(Rect2(132,top,556,(477 if host else 565)-top))
	var mine := false
	var my_ready := false
	var ready_count := 0
	for seat in room.members.size():
		var member: Dictionary = room.members[seat]
		if member.mine:
			mine = true
			my_ready = member.ready
		if member.ready: ready_count += 1
		_member(rows,member,seat,host)
	_ai(rows, room)
	var targets := []
	for i in room.members.size():
		var member: Dictionary = room.members[i]
		if not member.mine:
			targets.append({"label":member.display_name, "reasons":["cheating","abuse"],
				"body":{"room":room.id,"revision":revision,"seat":i}})
	ui.report_button(flow.session,Rect2(878,84,108,42),targets)
	var progress := t("%d of %d ready", "%d/%d人 準備完了") % [ready_count, int(room.human_count)]
	if room.members.is_empty(): progress = t("Waiting for players", "参加者を待っています")
	ui._text(progress,480,202,208,31,17,ui.MINT,"display",HORIZONTAL_ALIGNMENT_RIGHT)
	if exhibition and room.my_role == "observer" and (room.deployable or not opened):
		_button("RoomStopObserving",t("Stop observing","観戦を終了"),Rect2(910,602,238,44),flow.stop_observing)
		if not opened:
			if room.state == "locked" and room.has("fixture_id"):
				_button("RoomWatch",ui.tr("Watch Rank War"),Rect2(700,602,198,44),flow.watch.exhibition,true)
			ui.stage.get_node("RoomStatus").text = t("Exhibition locked", "エキシビション確定")
			_restore(saved)
			return
	if room.state in ["sealing", "locked"]:
		_transfer(room)
		_restore(saved)
		return
	var leave := _button("RoomLeave", t("Close room", "ルームを閉じる") if room.creator else t("Leave room", "ルームを退出"), Rect2(700, 602, 198, 44), flow.leave_room)
	leave.disabled = flow.busy or not opened
	if legacy:
		ui.stage.get_node("RoomStatus").text = t("Leave this room to start a new match.", "新しい試合を始めるには、このルームを退出してください。")
		return
	if mine:
		var caption := t("Cancel ready", "準備を取り消す") if my_ready else t("Ready", "準備完了")
		# Taking Ready back is what leaves the line.
		if my_ready and room.get("line") is Dictionary: caption = t("Leave line", "待機をやめる")
		var ready := _button("RoomReady", caption, Rect2(910, 602, 238, 44), flow.set_ready.bind(not my_ready, revision, terms), true)
		ready.set_meta("accepted", my_ready)
	_sync_ready()
	_restore(saved)

func _sync_ready() -> void:
	var room: Dictionary = flow.room
	(ui.stage.get_node("RoomStatus") as Label).text = flow.message
	var ready := ui.stage.get_node_or_null("RoomReady") as Button
	if not ready: return
	var approved_terms: bool = room.terms_id == "ordinary-v1" and room.audience == "participants_and_named_grantees"
	if room.get("mode") == "exhibition":
		approved_terms = approved_terms and room.get("eligibility") == "exhibition_only" and not str(room.get("observer_name", "")).is_empty()
	ready.disabled = flow.busy or room.state != "open" or (not ready.get_meta("accepted") and not approved_terms)

# A choice is saved as it is made. The answer draws the page again; until then nothing else can be picked.
func _save(draft: Dictionary) -> void:
	var room: Dictionary = flow.room
	if _map_id(draft) == room.map_id and draft.privacy == room.privacy: return
	flow.change_config(_map_id(draft), draft.privacy, int(room.map_revision))
	if not flow.busy:
		# Not sent (the session is over): the page goes back to what the room has.
		flow.draft_config = {}
		draw_room()
		return
	for key in ["RoomMap","RoomWeather","RoomTime","RoomPrivacy"]:
		(ui.stage.get_node(key) as OptionButton).disabled = true
	_sync_ready()

func _transfer(room: Dictionary) -> void:
	var labels := transfer_labels()
	var caption: String = labels.get(flow.transfer_status, labels.unavailable) if room.state == "locked" else t("Preparing match", "試合を準備中")
	if room.get("can_unready",false) and flow.transfer.phase == "idle":
		_button("RoomUnready", t("Cancel ready", "準備を取り消す"), Rect2(700,602,198,44),
			flow.set_ready.bind(false, int(room.map_revision), str(room.terms_id)))
	if room.state == "locked":
		var own := str(room.get("seat_state", ""))
		var offer: String = flow.transfer_offer()
		var box := Rect2(910, 602, 238, 44)
		if flow.transfer_status == "retry_grant":
			var retry_label := t("Retry match reconnect", "試合への再接続を再試行") if flow.grant_kind == "rejoin" else t("Retry transfer", "転送を再試行")
			_button("RoomRetryTransfer", retry_label, box, flow.retry_transfer, true)
		elif flow.transfer.phase in ["seated", "paired"]:
			# A peer can leave after the one-shot paired event. A count can qualify
			# that event, but must never promote this helper to seated or paired.
			if flow.transfer_status == "paired":
				if int(room.get("connected_count", 0)) < int(room.human_count): caption = labels.seated
		elif flow.transfer_status == "recorder_unavailable":
			# The recorder refused a join. The previous poll can still
			# report this seat connected until the room closes.
			caption = labels.recorder_unavailable
		elif offer == "rejoin":
			if flow.transfer_status in ["", "releasing"]: caption = t("Match seat ready to reconnect", "試合席に再接続できます")
			_button("RoomRejoin", t("Reconnect to match", "試合に再接続"), box, flow.begin_transfer.bind("rejoin"), true)
		elif offer == "admission":
			_button("RoomTransfer", t("Enter match", "試合に参加"), box, flow.begin_transfer, true)
		elif own == "expired": caption = t("Match seat expired", "試合席の有効期限が切れました")
		elif flow.transfer.phase == "idle" and own == "connected": caption = labels.releasing
		elif flow.transfer.phase == "idle" and own == "disconnected": caption = t("Match seat disconnected", "試合席は切断されています")
	ui.stage.get_node("RoomStatus").text = caption

func _season_name(row: Control, caption: String, box: Rect2, px: int, tint: Color) -> void:
	var label := _cell(row,caption,box,px,tint)
	label.mouse_filter = Control.MOUSE_FILTER_PASS
	label.tooltip_text = caption
	ui._trim_label(label,int(box.size.x))

func _season_room(room: Dictionary) -> void:
	var saved := _page("room_detail",t("Season · Round %d","シーズン戦 · 第%d戦") % room.round,flow.back)
	var locked: bool = room.state=="locked"
	var picking: bool = room.get("can_choose",false)
	var chosen: bool = room.has("map_id")
	var title := t("Lineup locked","出場確定") if locked else t("Check-in","出場受付")
	if not locked and room.state=="makeup": title = t("Makeup check-in","再試合受付")
	ui._text(title,132,157,333,42,24,ui.INK,"display")
	ui._text(t("%d / %d squads","%d / %d 部隊") % [room.ready_squads,room.squad_count],
		472,160,214,38,18,ui.MINT,"body",HORIZONTAL_ALIGNMENT_RIGHT)
	var rows := _rows(Rect2(132,214,553 if locked else 1016,258 if picking else 345))
	var season = flow.session.season
	if not locked:
		for entry: String in room.entries:
			var row := _row(rows,57)
			_season_name(row,season._entry_name(entry),Rect2(16,5,352,46),20,ui.MINT if entry==room.mine else ui.INK)
			if entry==room.chooser:
				_cell(row,t("Picks field","選択権"),Rect2(377,5,140,46),16,ui.MUTED)
		var state := t("Checked in","受付済み") if room.checked_in else t("Fighter + Operator required","戦闘員とオペレーターが必要です")
		_cell(_row(rows,54),state,Rect2(16,3,504,47),18,ui.MINT)
		if room.get("lock_error")=="round_team":
			ui.stage.get_node("RoomStatus").text = t("Change lineup. A player represented another squad this round.","他部隊で出場済みの隊員がいます。出場者を変更してください。")
		elif not room.get("lock_error","").is_empty():
			ui.stage.get_node("RoomStatus").text = t("Waiting for admission","試合の割り当て待ち")
	elif room.has("lineup"):
		var prior := ""
		for member: Dictionary in room.lineup:
			var row := _row(rows,38)
			if prior!=member.entry:
				_season_name(row,season._entry_name(member.entry),Rect2(10,2,199,34),16,ui.MINT)
			prior = member.entry
			var role: String = t("Reserve","控え") if member.role=="reserve" else season._role(member)
			_cell(row,role,Rect2(218,2,129,34),15,ui.MUTED)
			_season_name(row,member["ja" if ui.language=="ja" else "en"],Rect2(345,2,181,34),17,ui.MINT if member.mine else ui.INK)
	if not locked:
		var caption := t("Cancel check-in","受付を取り消す") if room.checked_in else t("Check in","出場登録")
		var ready := _button("RoomReady",caption,Rect2(878,602,270,44),flow.season_ready.bind(not room.checked_in),true)
		ready.disabled = flow.busy or room.terms.id!="seasonal-v1" or room.terms.audience!="signed_in_after_seal"
	else:
		var preview := ""
		var heading := t("Selecting field","フィールド選択中")
		if chosen:
			preview = flow._field_names(room.map_id)[0]
			heading = _field(room) if "." in room.map_id else ui.tr(preview)
		elif picking:
			if flow.draft_config.is_empty():
				flow.draft_config = {"field":_slug(ui.selected_map),"weather":_slug(ui.selected_weather),"period":_slug(ui.selected_time)}
			var draft: Dictionary = flow.draft_config
			_picker("RoomMap", t("Field","フィールド"),Rect2(132,520,230,43),ui.MAPS,_keys(ui.MAPS),draft,"field",false)
			_picker("RoomWeather", ui.tr("Weather"),Rect2(377,520,171,43),ui.WEATHER,_keys(ui.WEATHER),draft,"weather",false)
			_picker("RoomTime", ui.tr("Time"),Rect2(563,520,122,43),ui.TIMES,_keys(ui.TIMES),draft,"period",false)
			preview = ui.MAPS[ui.stage.get_node("RoomMap").selected]
			heading = t("Choose the field","フィールドを選択")
			_button("RoomApply",t("Confirm field","フィールド決定"),Rect2(891,602,257,44),func(): flow.season_pick(_map_id(draft)),true)
		ui._text(heading,715,153,433,47,19,ui.MINT,"display")
		if not chosen:
			ui._text("",1038,153,110,47,19,ui.MINT,"mono",HORIZONTAL_ALIGNMENT_RIGHT).name = "RoomSeconds"
			season_clock(room)
		if not preview.is_empty(): field_preview(Rect2(715,208,433,249),preview)
		else:
			ui._rect(715,208,433,249,ui.SURFACE)
			ui._text(season._entry_name(room.chooser),735,292,393,73,23,ui.INK,"display",HORIZONTAL_ALIGNMENT_CENTER,true)
		if room.role=="reserve":
			ui.stage.get_node("RoomStatus").text = t("Reserve · No transfer","控えのため転送はありません")
		elif chosen:
			if room.fixture_state=="allocating":
				ui.stage.get_node("RoomStatus").text = t("Preparing field","フィールド準備中")
			else: _transfer(room)
	_restore(saved)

func season_clock(room: Dictionary) -> void:
	var timer := ui.stage.get_node_or_null("RoomSeconds") as Label
	if timer: timer.text = t("%d s","%d 秒") % room.choice_seconds

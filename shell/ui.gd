# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Control

var transfer_chart: Callable
var field_chart: Callable
var mole_claw := true # Off in a match on a server from before 0.2.0, which has neither the claw nor the wound cover.

# Presentation extracted from 0.65.53 game/ui.gd. Player and fixture records live on the server.
signal button_activated
signal volume_changed(level: float)
signal mix_changed(effects: float, ambience: float)
signal music_level_changed(level: float)
signal title_field_selected(field: String)
signal title_preview_requested(field: String)
signal music_cue(cue: String)
signal title_built
# The field's pause sheet: resume, rematch, menu, trigger_set.
signal field_action(command: String)
signal settings_requested

const Guide := preload("res://shell/guide_text.gd")
const DeviceSettings := preload("res://shell/device_settings.gd")
const BASE := Vector2(1280, 720)
const NAVY := Color("#101c2a")
const PANEL := Color("#162737")
const COPY_ICON := Vector2(11,13)
const SURFACE := Color("#23384a")
const LINE := Color("#395263")
const INK := Color("#f1f4e9")
const MUTED := Color("#b1c3c9")
const MINT := Color("#78e9be")
const TEAL := Color("#287c70")  # Mint in shade: a second button that stands out beside a mint one.
const GUN_GUIDE := {
	"Handgun":"Quick sidearm for close engagements.",
	"Assault Rifle":"Hold fire for steady midrange pressure.",
	"Shotgun":"Grouped Asteroid shots. Ctrl + click widens the spread.",
	"Gatling Cannon":"Hold fire to build up its sustained firing rate.",
	"Grenade Gun":"Lobs a Meteor arc over cover."
}
const TIERS := ["Away Teams","A Rank","B Rank Upper","B Rank Middle","B Rank Lower","C Rank"]
const MAPS := ["Cityscape A", "Cityscape B", "Cityscape C", "Cityscape D", "Riverbank A", "Industrial Area", "Forest", "Exhibition Hall"]
const WEATHER := ["Clear","Rainstorm","Snow"]
const TIMES := ["Day","Night"]
var selected_map := "Cityscape A"
var selected_weather := "Clear"
var selected_time := "Day"
var selected_difficulty := "B Rank Middle"
var device := DeviceSettings.new()
@onready var settings := preload("res://shell/settings_screen.gd").new(self)
var look_sensitivity := 1.0
var field_details := true
var graphics := "full"
const DEFAULT_MASTER_VOLUME := 0.5
var volume := DEFAULT_MASTER_VOLUME
var effects_volume := 1.0
var ambience_volume := 1.0
var music_volume := 1.0
var fullscreen := false
var language := "en"

const Account := preload("res://shell/account.gd")
var account: Account
var branch_session
var stage: Control
var page := ""
var parent_page := "menu"
# The live field stays under its menu pages; only its owner removes it.
var field_scene: Node
var japanese_font: Font
var initial_settings: Dictionary
var title_ready := false
# Until the account is ready the title shows only the logo, the account row and
# Settings, Controls and Quit. The play section keeps its nodes, names and places, hidden.
var play_section: Array[Control] = []
# Where _title_focus last put focus; while focus is still there the player has not moved it.
var title_default_focus: Control
# Signing in, Sign In Again shows greyed until the browser has had time to open (account.gd sign_in_again);
# account_wait draws the row again when it can be used.
var account_waiting := false
var account_wait := Timer.new()
# The pages that announce maintenance before it starts, besides the title (show_notice): never one over a match.
const ROOM_PAGES := ["rank_connect","rank_entry","rank_retry","room_directory","room_create","room_detail","practice_wait"]
# The notice's words change as time passes, also while the service says nothing new.
var notice_clock := Timer.new()
# Where the Player ID's Copy button puts the handle; tests without a display read it here.
var clipboard_set: Callable = DisplayServer.clipboard_set
var animated_load := false
var display_font := SystemFont.new()
var regular_font := SystemFont.new()
var mono_font := SystemFont.new()

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	display_font.font_names = PackedStringArray(["Bahnschrift", "Segoe UI", "Arial"])
	display_font.font_weight = 700
	regular_font.font_names = PackedStringArray(["Segoe UI", "Arial"])
	mono_font.font_names = PackedStringArray(["Consolas", "Courier New"])
	var regular := FontVariation.new()
	regular.base_font = japanese_font
	regular.variation_opentype = {2003265652: 450}
	var bold := FontVariation.new()
	bold.base_font = japanese_font
	bold.variation_opentype = {2003265652: 700}
	display_font.fallbacks = [bold]
	regular_font.fallbacks = [regular]
	mono_font.fallbacks = regular_font.fallbacks
	theme = Theme.new()
	theme.default_font = regular_font
	stage = Control.new()
	stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(stage)
	resized.connect(_fit)
	_fit()
	account_wait.one_shot = true
	add_child(account_wait)
	account_wait.timeout.connect(_account_wait_over)
	add_child(notice_clock)
	notice_clock.timeout.connect(show_notice)
	notice_clock.start(1.0)
	_load_device_settings()
	# Prime the actual localized Settings layout while the loading plate is present.
	# Its first font shaping otherwise blocks the first Settings click.
	stage.hide()
	if animated_load:
		await RenderingServer.frame_post_draw
		# The engine prepares its popups with the first list to enter the scene.
		# With the Settings text in the same frame the cube stuttered for 27 to 34 ms.
		_place(OptionButton.new(),Rect2(0,0,200,40))
		await RenderingServer.frame_post_draw
	settings.open()
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
	show_menu()
	stage.show()
	title_ready = true
	title_built.emit()

func _fit() -> void:
	if stage == null or size.x <= 0.0 or size.y <= 0.0:
		return
	var factor := minf(size.x / BASE.x, size.y / BASE.y)
	stage.size = BASE
	stage.scale = Vector2.ONE * factor
	stage.position = (size - BASE * factor) * 0.5
	if page=="menu":
		stage.position.x = 0.0
	queue_redraw()

# Frozen ui.gd::_draw: while the Operator desk exists, navy fills the window behind its pages,
# so its pause sheet and Settings sit over plain navy, not the title's city behind the shell.
func _desk_backdrop() -> bool:
	return page in ["pause","settings"] and is_instance_valid(field_scene) and field_scene.desk != null

func _draw() -> void:
	if _desk_backdrop():
		draw_rect(Rect2(Vector2.ZERO,size),NAVY)
	elif page=="menu":
		var scale_x := stage.scale.x
		draw_rect(Rect2(0,0,420*scale_x,size.y),NAVY)
		draw_rect(Rect2(420*scale_x,0,3*scale_x,size.y),MINT)

func _begin(next_page: String) -> void:
	for child in stage.get_children():
		if child == field_scene: continue
		if branch_session and child == branch_session.squads.photo:
			# Keep the current photo and its worker alive across directory redraws.
			if next_page not in ["branch_squads","branch_members"]: child.hide()
			continue
		if branch_session and child == branch_session.portrait:
			child.hide()
			child.reparent(branch_session,false)
			continue
		stage.remove_child(child)
		child.queue_free()
	page = next_page
	_fit()
	mouse_filter = Control.MOUSE_FILTER_STOP
	show_notice()

func _place(control: Control, box: Rect2) -> void:
	control.position = box.position
	control.size = box.size
	stage.add_child(control)

func _rect(x: float, y: float, w: float, h: float, tint: Color) -> ColorRect:
	var node := ColorRect.new()
	node.color = tint
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(node, Rect2(x, y, w, h))
	return node

func _text(value: String, x: float, y: float, w: float, h: float, px: int, tint: Color = INK, family: String = "body", alignment: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT, wrap := false) -> Label:
	var label := _label(value,px,tint,family)
	if wrap:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.horizontal_alignment = alignment
	_place(label, Rect2(x, y, w, h))
	return label

func _label(value: String, px: int, tint: Color, family: String) -> Label:
	var label := Label.new()
	label.text = value
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var font := regular_font
	if family == "display":
		font = display_font
	elif family == "mono":
		font = mono_font
	label.add_theme_font_override("font", font)
	label.add_theme_font_size_override("font_size", px)
	label.add_theme_color_override("font_color", tint)
	return label

func _style(background: Color, border: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.set_border_width_all(1)
	style.border_color = border
	style.set_corner_radius_all(3)
	style.content_margin_left = 12
	style.content_margin_right = 12
	return style

func _style_button(button: Button, primary := false, selected := false, accent := MINT) -> void:
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var bg := accent if primary else SURFACE
	var edge := accent if primary or selected else LINE
	var fg := NAVY if primary and accent != TEAL else INK
	button.add_theme_stylebox_override("normal", _style(bg, edge))
	button.add_theme_stylebox_override("hover", _style(bg.lightened(0.12), accent))
	if button is CheckBox:
		button.add_theme_stylebox_override("hover_pressed",button.get_theme_stylebox("hover"))
		# Unboxed as before, but with the margins of its other states: the default one put a greyed
		# box against its label (a page a member may see but not change).
		button.add_theme_stylebox_override("disabled",_style(Color.TRANSPARENT,Color.TRANSPARENT))
	button.add_theme_stylebox_override("pressed", _style(bg.darkened(0.14), accent))
	var focus := _style(Color.TRANSPARENT, INK)
	focus.set_border_width_all(2)
	button.add_theme_stylebox_override("focus", focus)
	button.add_theme_font_override("font", display_font)
	button.add_theme_font_size_override("font_size", 19)
	for key in ["font_color", "font_focus_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
		button.add_theme_color_override(key, fg)

func _style_popup(picker: OptionButton) -> void:
	var menu_theme := Theme.new()
	menu_theme.set_stylebox("panel","PopupMenu",_style(PANEL,LINE))
	menu_theme.set_stylebox("hover","PopupMenu",_style(SURFACE,MINT))
	menu_theme.set_font("font","PopupMenu",regular_font)
	menu_theme.set_font_size("font_size","PopupMenu",18)
	menu_theme.set_constant("v_separation","PopupMenu",9)
	picker.get_popup().theme = menu_theme

func _button(caption: String, box: Rect2, callback: Callable, primary := false, selected := false, container: Container = null) -> Button:
	var button := Button.new()
	button.text = caption
	_style_button(button,primary,selected)
	button.pressed.connect(button_activated.emit)
	if callback.is_valid():
		button.pressed.connect(callback)
	if container:
		button.custom_minimum_size = box.size
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		container.add_child(button)
	else:
		_place(button, box)
	return button

func report_button(session, box: Rect2, targets: Array, field = null) -> void:
	if targets.is_empty(): return
	var open := _button("通報" if language=="ja" else "Report",box,_report_open.bind(session,targets,field))
	open.name = "Report"
	open.set_meta("targets",targets)


func _report_picker(panel: Control, key: String, y: int) -> OptionButton:
	var picker := OptionButton.new()
	picker.name = key
	picker.fit_to_longest_item = false
	picker.clip_text = true
	picker.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_style_button(picker)
	_style_popup(picker)
	_place(picker,Rect2(382,y,516,46))
	picker.reparent(panel,false)
	return picker


func _report_reasons(index: int, targets: Array, picker: OptionButton) -> void:
	var words := {"cheating":["Cheating","不正行為"], "abuse":["Abusive play","迷惑行為"],
		"name":["Offensive squad name","不適切な部隊名"], "emblem":["Offensive emblem","不適切なエンブレム"]}
	picker.clear()
	for reason: String in targets[index].reasons:
		picker.add_item(words[reason][int(language=="ja")])
		picker.set_item_metadata(picker.item_count-1,reason)
	picker.select(0)


func _report_open(session, targets: Array, field) -> void:
	if stage.has_node("ReportPanel"): return
	var ja := language=="ja"
	var panel := _rect(0,0,1280,720,Color("#09131fe8"))
	panel.name = "ReportPanel"
	panel.z_index = 1 # Over the maintenance line too (show_notice).
	panel.set_meta("targets",targets)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_rect(350,184,580,352,NAVY).reparent(panel,false)
	var title := _text("通報" if ja else "Report",382,202,516,44,28,MINT,"display")
	title.reparent(panel,false)
	var target := _report_picker(panel,"Target",256)
	for row: Dictionary in targets: target.add_item(row.label)
	var reasons := _report_picker(panel,"Reasons",320)
	target.item_selected.connect(_report_reasons.bind(targets,reasons))
	_report_reasons(0,targets,reasons)
	var notice := _text("",382,376,516,56,19,INK,"body",HORIZONTAL_ALIGNMENT_LEFT,true)
	notice.name = "Notice"
	notice.reparent(panel,false)
	var cancel := _button("キャンセル" if ja else "Cancel",Rect2(382,454,244,48),_report_close)
	cancel.name = "Cancel"
	cancel.reparent(panel,false)
	var confirm := _button("通報する" if ja else "Send report",Rect2(654,454,244,48),
		_report_send.bind(session,targets,panel),true)
	confirm.name = "Confirm"
	confirm.reparent(panel,false)
	var controls := [target,reasons,cancel,confirm]
	for i in controls.size():
		var item: Control = controls[i]
		item.focus_previous = item.get_path_to(controls[i-1])
		item.focus_next = item.get_path_to(controls[(i+1)%controls.size()])
		item.focus_neighbor_top = item.focus_previous
		item.focus_neighbor_left = item.focus_previous
		item.focus_neighbor_bottom = item.focus_next
		item.focus_neighbor_right = item.focus_next
	if field:
		panel.set_meta("field",field)
		if field.replaying: field.replay_views.overlay(true)
	target.grab_focus()


# The open panel taken off a page about to be drawn again, and put back with that page's targets.
func report_lift() -> Control:
	var panel := stage.get_node_or_null("ReportPanel") as Control
	if not panel: return null
	var focus := get_viewport().gui_get_focus_owner()
	panel.set_meta("focus",str(focus.name) if focus and panel.is_ancestor_of(focus) else "Cancel")
	stage.remove_child(panel)
	return panel


func report_return(panel: Control) -> void:
	if not panel.get_node("Confirm").disabled:
		var targets: Array = panel.get_meta("targets")
		var picker := panel.get_node("Target") as OptionButton
		var chosen: String = targets[picker.selected].label
		var open := stage.get_node_or_null("Report")
		var now: Array = open.get_meta("targets") if open else []
		var place := now.find_custom(func(row): return row.label==chosen)
		# Whoever was picked has left. Never slide the report onto someone else.
		if place < 0:
			panel.queue_free()
			return
		targets.assign(now)
		picker.clear()
		for row: Dictionary in targets: picker.add_item(row.label)
		picker.select(place)
	stage.add_child(panel)
	panel.get_node(str(panel.get_meta("focus"))).grab_focus()


func _report_send(session, targets: Array, panel: Control) -> void:
	if session.busy and session.operation=="rank_poll": session.cancel_request()
	if account.state != "ready":
		# A match's room page outlives the service, but nothing is sent until it is back.
		panel.get_node("Notice").text = "通報を送信できませんでした。" if language=="ja" else "Could not send report."
		return
	if session.busy:
		panel.get_node("Notice").text = "通信中です。少し待ってから再度お試しください。" if language=="ja" else "Busy. Try again in a moment."
		return
	var target: Dictionary = targets[panel.get_node("Target").selected]
	var reasons: OptionButton = panel.get_node("Reasons")
	var reason: String = reasons.get_item_metadata(reasons.selected)
	if reason=="emblem": panel.set_meta("sha",target.sha)
	for key in ["Confirm","Cancel","Target","Reasons"]: panel.get_node(key).disabled = true
	panel.get_node("Notice").text = "送信中…" if language=="ja" else "Sending..."
	session._request("report","/v1/reports",HTTPClient.METHOD_POST,target.body.merged({"reason":reason}))


func report_answer(code: int, reply: Variant) -> void:
	var panel := stage.get_node_or_null("ReportPanel")
	# An answer to a panel that a new page took away is not the open one's.
	if not panel or not panel.get_node("Cancel").disabled: return
	var ja := language=="ja"
	var words := "通報を送信できませんでした。" if ja else "Could not send report."
	if code==200 and reply is Dictionary:
		words = "通報を受け付けました。" if ja else "Thanks for your report."
		if panel.has_meta("sha"): panel.get_meta("field").emblems.hide_drawing(panel.get_meta("sha"))
	elif code==429 and reply is Dictionary and reply.get("error")=="report_limit":
		words = "通報件数が上限に達しました。" if ja else "Report limit reached."
	panel.get_node("Notice").text = words
	var close: Button = panel.get_node("Cancel")
	close.disabled = false
	close.text = "閉じる" if ja else "Close"
	close.focus_next = NodePath(".")
	close.focus_previous = NodePath(".")
	close.grab_focus()


func _report_close() -> void:
	var panel := stage.get_node("ReportPanel")
	if panel.get_node("Cancel").disabled: return
	if panel.has_meta("field") and panel.get_meta("field").replaying:
		panel.get_meta("field").replay_views.overlay(false)
	stage.remove_child(panel)
	panel.queue_free()
	var open := stage.get_node_or_null("Report")
	if open: open.grab_focus()


func _focus_button(caption: String) -> bool:
	for child in stage.get_children():
		if child is Button and child.text == caption and child.visible:
			child.grab_focus()
			return true
	return false

# Frozen ui.gd::_sheet. A `literal` title and context are names the players typed: shown as written,
# and told whole (`whole` is the title before its names were cut to fit) under the pointer.
func _sheet(title: String, context := "", literal := false, whole := "") -> void:
	_rect(0, 0, BASE.x, BASE.y, Color("#09131fbb"))
	_rect(90, 58, 1100, 604, NAVY)
	_rect(90, 58, 1100, 3, MINT)
	if not context.is_empty():
		var over := _trim_label(_text(context,132,83,1016,26,16,MINT,"mono"),1016)
		if literal: _literal(over,context)
	var natural_width := display_font.get_string_size(title,HORIZONTAL_ALIGNMENT_LEFT,-1,54).x
	var heading_size := clampi(floori(54.0*1016.0/maxf(1.0,natural_width)),22,54)
	var heading := _trim_label(_text(title,130,92 if context.is_empty() else 113,1016,69,heading_size,INK,"display"),1016)
	if literal: _literal(heading,whole if not whole.is_empty() else title)
	_rect(132, 193, 1016, 1, LINE)

func _literal(label: Label, full: String) -> void:
	label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	label.tooltip_text = full
	label.mouse_filter = Control.MOUSE_FILTER_PASS

# `whole` is the title before its names were cut to fit.
func rank_sheet(title: String, literal := false, whole := "") -> void:
	_rect(0, 0, BASE.x, BASE.y, Color("#09131fbb"))
	_rect(90, 58, 1100, 604, NAVY)
	for i in 3:
		var stripe := _rect(141+i*10, 90, 6, 30, MINT)
		stripe.rotation = 0.34
	var width := display_font.get_string_size(title if literal else tr(title), HORIZONTAL_ALIGNMENT_LEFT, -1, 37).x
	var px := clampi(floori(37.0*964.0/maxf(1.0,width)), 20, 37)
	var heading := _trim_label(_text(title,181,74,964,60,px,INK,"display"),964)
	if literal:
		heading.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		heading.tooltip_text = whole if not whole.is_empty() else title
		heading.mouse_filter = Control.MOUSE_FILTER_PASS
	_rect(132, 145, 1016, 1, LINE)
	_rect(132, 584, 1016, 1, LINE)

func show_menu(focus_caption := "Enter Rank War") -> void:
	_begin("menu")
	mole_claw = true
	title_field_selected.emit(selected_map)
	for i in 3:
		var stripe := _rect(42+i*9,64,5,24,MINT)
		stripe.rotation = 0.34
	var word := _text("TRIGGER",76,36,0,77,56,INK,"display")
	_text("ON",word.position.x+word.size.x+10,36,0,77,56,MINT,"display")
	var play_start := stage.get_child_count()
	_text("Rank War",40,138,340,27,22,INK,"display")
	var rank := _button("Enter Rank War",Rect2(40,168,204,47),_open_rank,true)
	rank.name = "RankWarButton"
	rank.disabled = true
	var season := _button("Season",Rect2(254,168,126,47),_open_season)
	_style_button(season,true,false,TEAL)
	season.name = "SeasonButton"
	season.disabled = true
	var watch := _button("Watch Rank War",Rect2(40,222,340,40),_open_watch)
	watch.name = "WatchButton"
	watch.disabled = true
	# The field is chosen here for Practice alone. A room and Watch have their own.
	_text("Practice",40,282,340,27,22,INK,"display")
	var fields := OptionButton.new()
	fields.name = "FieldSelector"
	fields.accessibility_name = "Practice field"
	_style_button(fields)
	for district: String in MAPS:
		fields.add_item(district)
	fields.select(MAPS.find(selected_map))
	_style_popup(fields)
	fields.item_selected.connect(func(index: int):
		button_activated.emit()
		_select_map(fields.get_item_text(index),true))
	_place(fields,Rect2(40,312,340,38))
	# Their words say what they are; the names are left to the pointer and screen readers.
	_button(selected_weather,Rect2(40,358,165,35),_cycle_condition.bind(true)).tooltip_text = "Weather"
	_button(selected_time,Rect2(215,358,165,35),_cycle_condition.bind(false)).tooltip_text = "Time"
	var practice := _button("Start Practice",Rect2(40,401,340,47),_open_practice,true)
	practice.name = "PracticeButton"
	practice.disabled = true
	_text("Branch",40,468,340,27,22,INK,"display")
	var branch_button := _button("Agents & Squads",Rect2(40,498,340,39),_open_branch)
	branch_button.name = "BranchButton"
	branch_button.disabled = true
	play_section.assign(stage.get_children().slice(play_start))
	for node in play_section:
		node.visible = false
	if account:
		update_account(account.state, account.account_id, account.display_name)
	_rect(40,621,340,1,LINE).name = "TitleFooter"
	var controls_y := 644
	_button("Settings",Rect2(40,controls_y,98,39),settings.open).name="SettingsButton"
	_button("Controls",Rect2(147,controls_y,106,39),func(): _open_help("menu"))
	_button("Quit",Rect2(262,controls_y,118,39),func(): get_tree().quit())
	show_update()
	title_default_focus = null
	# A caption on the hidden play section (Branch, left when the account stops being ready) gives way.
	if focus_caption == "Enter Rank War" or not _focus_button(focus_caption):
		_title_focus()

# The title's default focus: Enter Rank War once signed in, else the account row's action when it can be
# used, else Settings.
func _title_focus() -> void:
	var target := stage.get_node("SettingsButton") as Control
	var rank := stage.get_node_or_null("RankWarButton") as Button
	var action := stage.get_node_or_null("AccountAction") as Button
	if rank and rank.visible and not rank.disabled:
		target = rank
	elif action and action.visible and (not action.disabled or account_waiting):
		target = action
	target.grab_focus()
	title_default_focus = target

# Focus the player has not moved follows the account (Settings, Sign In, then Enter Rank War), so it never
# stays on Sign Out right after signing in. Focus lost with a hidden control, or left on a disabled button,
# goes the same way; any other focus the player chose stays. Signing in, focus that followed the account stays
# on the row's button, then Sign In Again, also while it waits greyed (_title_focus): a second click or Enter on
# Sign In does nothing.
func _follow_title_focus() -> void:
	if not is_inside_tree() or not stage.has_node("SettingsButton"):
		return
	var focused := get_viewport().gui_get_focus_owner()
	if (focused == null or not focused.visible or focused == title_default_focus
			or (focused is BaseButton and (focused as BaseButton).disabled)):
		_title_focus()

func _open_branch() -> void:
	if account and account.state == "ready":
		branch_session.enter()

func _open_rank() -> void:
	if account and account.state == "ready":
		branch_session.rooms.enter()

func _open_season() -> void:
	if account and account.state == "ready":
		branch_session.season.enter()

# Frozen's Practice button: the field, weather and time chosen on this page.
func _open_watch() -> void:
	if branch_session: branch_session.rooms.enter(false,true)

func _open_practice() -> void:
	if account and account.state == "ready":
		branch_session.rooms.enter(true)

func place_recruit_portrait(record: Dictionary, node_name: String, box: Rect2) -> void:
	branch_session.place_portrait(record,node_name,box)

func update_account(state: String, _id: String, display_name: String) -> void:
	if state == "ready" and not branch_session:
		branch_session = load("res://shell/branch_session.gd").new(self)
		add_child(branch_session)
	show_update()
	if branch_session and state != "ready":
		branch_session.selected_agent = ""
	# A match in play has its own connection: it ends with the account, not with the service (rank_transfer.gd KEPT).
	if branch_session and not branch_session.account_id.is_empty() and (state != "ready" or branch_session.account_id != _id) and not branch_session.rooms.in_play() and not branch_session.rooms.stopped:
		branch_session.leave(true)
	var branch_button := stage.get_node_or_null("BranchButton") as Button
	var rank := stage.get_node_or_null("RankWarButton") as Button
	if rank:
		rank.disabled = state != "ready"
	var season := stage.get_node_or_null("SeasonButton") as Button
	if season: season.disabled = state != "ready"
	var watch := stage.get_node_or_null("WatchButton") as Button
	if watch: watch.disabled = state != "ready"
	var practice := stage.get_node_or_null("PracticeButton") as Button
	if practice:
		practice.disabled = state != "ready"
	if branch_button:
		branch_button.disabled = state != "ready"
	if page == "menu":
		for node in play_section:
			node.visible = state == "ready"
	if page != "menu" or state == "guest":
		return
	var row := stage.get_node_or_null("AccountAction") as Button
	var label := stage.get_node_or_null("AccountStatus") as Label
	if not row:
		row = _button("", Rect2(229,555,151,39), _account_action)
		row.name = "AccountAction"
		label = _text("",40,555,177,39,16,MUTED)
		label.name = "AccountStatus"
		_before_footer([row,label])
	var offline_logout := stage.get_node_or_null("OfflineSignOut") as Button
	if state == "unavailable" and not offline_logout:
		offline_logout = _button("Sign Out", Rect2(125,555,94,39), account.sign_out)
		offline_logout.name = "OfflineSignOut"
		_before_footer([offline_logout])
		var hint := _text("Can't reach the server. The game keeps trying.",40,594,340,26,15,MUTED)
		hint.name = "ReconnectHint"
	if offline_logout:
		offline_logout.visible = state == "unavailable"
	# The service said it is full: the game asks again by itself when it says, or on Retry.
	var full_hint := stage.get_node_or_null("FullHint") as Label
	if state == "full" and not full_hint:
		full_hint = _text("The service is full. The game asks again by itself.",40,594,340,26,15,MUTED)
		full_hint.name = "FullHint"
	if full_hint:
		full_hint.visible = state == "full"
	# This version is no longer served; the download page's address, and nothing else to do.
	var update_hint := stage.get_node_or_null("UpdateHint") as Label
	if state == "update_required" and not update_hint:
		update_hint = _text("",40,594,340,26,15,MUTED)
		update_hint.name = "UpdateHint"
		update_hint.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		update_hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		update_hint.mouse_filter = Control.MOUSE_FILTER_PASS
	if update_hint:
		update_hint.visible = state == "update_required"
		update_hint.text = account.update_url
		update_hint.tooltip_text = account.update_url
	# After Sign In Again the earlier page may still be open in the browser; only the newest one can finish.
	var newest_hint := stage.get_node_or_null("NewestTabHint") as Label
	if state == "authorizing" and account.signin_restarted and not newest_hint:
		newest_hint = _text("Use the newest browser tab to sign in.",40,594,340,26,15,MUTED)
		newest_hint.name = "NewestTabHint"
	if newest_hint:
		newest_hint.visible = state == "authorizing" and account.signin_restarted
	show_notice()
	# The handle is the account's, never a
	# name the player chose, and others type it to invite them (rank_rooms.gd invite). Signed in, the row says so and
	# the line below shows the handle whole as the Player ID; a click copies it. Only the words before it may give way.
	var player_id := stage.get_node_or_null("PlayerId") as Button
	if state == "ready" and not player_id:
		_text("Player ID:",40,594,0,26,14,MUTED).name = "PlayerIdCaption"
		# As high as its 14 px text needs, clear of Sign Out above (to y 594) and the separator (y 621).
		player_id = player_id_button(display_name,Rect2(200,597,180,22),14)
		# Usually made on signing in after the title was drawn: kept beside the row, so Tab goes Sign Out, the ID, Settings.
		var at := label.get_index()+1
		for node: Control in [stage.get_node("PlayerIdCaption"),player_id]:
			stage.move_child(node,at)
			at += 1
	if player_id:
		var words := stage.get_node("PlayerIdCaption") as Label
		for node: Control in [words,player_id]:
			node.visible = state == "ready"
		var copied := player_id.get_node("CopiedShown") as Timer
		if state != "ready": copied.stop()
		if copied.is_stopped(): player_id.text = display_name if state == "ready" else ""
		# The ID's field runs from the words to the row's end.
		var words_width := ceilf(words.get_theme_font("font").get_string_size(tr(words.text),HORIZONTAL_ALIGNMENT_LEFT,-1,14).x)
		var id_width := ceilf(player_id.get_theme_font("font").get_string_size(display_name,HORIZONTAL_ALIGNMENT_LEFT,-1,14).x
			+player_id.get_theme_stylebox("normal").get_minimum_size().x)+COPY_ICON.x+6.0
		player_id.position.x = minf(40.0+words_width+8.0,380.0-id_width)
		player_id.size.x = 380.0-player_id.position.x
		words.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		words.size.x = maxf(0.0,player_id.position.x-46.0)
	label.size.x = 80 if state == "unavailable" else 177
	var caption := "Retry"
	var status := "Offline"
	match state:
		"signed_out":
			status = "Not signed in"
			caption = "Sign In / Create Account"
		"ready":
			status = "Signed in"
			caption = "Sign Out"
		"authorizing":
			status = "Check your browser"
			caption = "Sign In Again"
		"signing_out","revoke_pending":
			status = "Signing out"
		"connecting","renewing":
			status = "Connecting"
		"full":
			status = "Server full"
		"maintenance":
			status = "Maintenance"
		"update_required":
			status = "Update required"
			caption = "Download"
	# A caption changing under the focus (Sign In / Create Account, Sign In Again, then Sign Out) is no longer what the
	# player chose: focus there follows the account, so it never stays on Sign Out right after signing in.
	if row.text != caption and is_inside_tree() and get_viewport().gui_get_focus_owner() == row:
		title_default_focus = row
	row.text = caption
	row.disabled = state not in ["ready","signed_out","authorizing","unavailable","revoke_pending","full","maintenance"] and not (state == "update_required" and not account.update_url.is_empty())
	account_waiting = state == "authorizing" and account.sign_in_again_in() > 0
	if account_waiting:
		row.disabled = true
		if account_wait.is_inside_tree():
			account_wait.start(account.sign_in_again_in() / 1000.0)
	# Only buttons of use now: while connecting, signing out, or with no download address,
	# the status says what is happening and the action is hidden. Signing in, Sign In Again stands beside
	# "Check your browser": the provider's page gives up after five minutes (account.gd sign_in_again). It shows
	# greyed while it waits for the browser to open.
	row.visible = not row.disabled or account_waiting
	label.text = status
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	# Japanese captions are wider: Sign out grew over Retry and the status touched it. Keep the English
	# row's 10 px between the buttons, after the status too. English "Sign Out" (title case) needs 96 px of
	# its 94, so the English Retry starts 2 px later.
	row.position = Vector2(229,555)
	row.size.x = 151
	# Japanese もう一度ログイン needs more than Retry's 151 px: the button grows to the left, still ending the row,
	# and the status keeps 10 px from it.
	if state == "authorizing":
		row.size.x = maxf(151.0,row.get_combined_minimum_size().x)
		row.position.x = 380.0-row.size.x
		label.size.x = minf(177.0,row.position.x-50.0)
	# Signed out, one button across the row says what the provider's page offers: signing in or making an account
	# under one name. The status would only repeat it.
	label.visible = state != "signed_out"
	if state == "signed_out":
		row.position = Vector2(40,138)
		row.size.x = 340
	if offline_logout and offline_logout.visible:
		var status_end := 40.0+label.get_theme_font("font").get_string_size(tr(status),HORIZONTAL_ALIGNMENT_LEFT,-1,label.get_theme_font_size("font_size")).x
		# The status holds its whole caption: Japanese "オフライン" fills the 80 px exactly.
		label.size.x = maxf(80.0,status_end-40.0)
		offline_logout.position.x = maxf(125.0,status_end+10.0)
		offline_logout.size.x = maxf(94.0,offline_logout.get_combined_minimum_size().x)
		row.position.x = offline_logout.position.x+offline_logout.size.x+10.0
		row.size.x = 380.0-row.position.x
	_follow_title_focus()

# Under the title's last row, whatever the account's state: a newer version is out. Where this one is no longer served
# the account row says so instead (update_account).
func show_update() -> void:
	if page != "menu": return
	var offered: bool = account != null and account.update_available and account.state != "update_required"
	var line := stage.get_node_or_null("UpdateAvailable") as Label
	if offered and not line:
		line = _text("Update available",40,691,220,22,15,MUTED)
		line.name = "UpdateAvailable"
		var download := _button("Download",Rect2(270,690,110,24),func(): OS.shell_open(account.UPDATE_PAGE))
		download.name = "UpdateDownload"
		download.add_theme_font_size_override("font_size",14)
		download.size = Vector2(110,24)
	if line:
		line.visible = offered
		(stage.get_node("UpdateDownload") as Button).visible = offered

# What is known of maintenance (service_notice.gd), on one line. On the title it is the line under the account row; where
# another line stands there (the Player ID, a hint) it goes between the separator and Settings, the title's only free
# place. The room pages announce it, before it starts, under their sheet.
func show_notice() -> void:
	if not account: return
	var words := ""
	var begun: bool = account.notice.begun()
	if (page == "menu" and account.state not in ["guest","update_required"]) or (page in ROOM_PAGES and not begun):
		words = account.notice.text(language == "ja")
	var line := stage.get_node_or_null("ServiceNotice") as Label
	if line == null and not words.is_empty():
		line = _text("",0,0,0,0,14,MUTED) # 15, the hints' size, is 8 px too wide for two dates.
		line.name = "ServiceNotice"
		line.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		line.z_index = 1 # A room page draws its sheet after this.
	if line:
		var taken: bool = (account.state in ["ready","full"] or (account.state == "unavailable" and not begun)
			or (account.state == "authorizing" and account.signin_restarted))
		var box := Rect2(40,622,340,22) if taken else Rect2(40,594,340,26)
		if page != "menu":
			box = Rect2(132,672,1016,28)
			line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			line.add_theme_font_size_override("font_size",18)
			line.add_theme_color_override("font_color",INK)
		line.text = words
		line.visible = not words.is_empty()
		line.position = box.position
		line.size = box.size
	# Maintenance says why nothing answers; without it, the general words.
	var lost := stage.get_node_or_null("ReconnectHint") as Label
	if lost:
		lost.visible = account.state == "unavailable" and (words.is_empty() or not begun)
		lost.text = "Sign-in didn't finish." if account.sign_in_ended else "Can't reach the server. The game keeps trying."

func _account_action() -> void:
	match account.state:
		"signed_out": account.sign_in()
		"authorizing":
			account.sign_in_again()
			# A new attempt keeps the state, so the account emits nothing: the row waits again and names the newest tab.
			update_account(account.state, account.account_id, account.display_name)
		"ready": account.sign_out()
		"unavailable","full","maintenance": account.retry()
		"revoke_pending": account.refresh()
		"update_required":
			if account.update_url.begins_with("https://"): OS.shell_open(account.update_url)

# Copies exactly the handle shown, and says so on the button for 2 s.
# The account row's controls made after the title was drawn (on a real start main.gd title_uncovered adds the account
# after show_menu) go before the footer, as when the account was there first: Tab runs down the page, the play
# section, the row, then Settings, Controls and Quit.
func _before_footer(nodes: Array) -> void:
	var footer := stage.get_node_or_null("TitleFooter")
	if not footer: return
	for node: Node in nodes:
		stage.move_child(node,footer.get_index())

# The Player ID as a field: a click copies it, and it says so for 2 s.
func player_id_button(handle: String, box: Rect2, px: int) -> Button:
	var field := _button(handle,box,_copy_player_id)
	field.name = "PlayerId"
	field.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	field.tooltip_text = tr("Copy")
	field.accessibility_name = tr("Player ID:")
	field.alignment = HORIZONTAL_ALIGNMENT_LEFT
	field.add_theme_font_override("font",regular_font)
	field.add_theme_font_size_override("font_size",px)
	field.size = box.size  # The larger font it was made with had stretched it.
	var icon := Control.new()
	icon.name = "CopyIcon"
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	icon.offset_left = -COPY_ICON.x-10.0
	icon.offset_top = -COPY_ICON.y*0.5
	icon.offset_right = -10.0
	icon.offset_bottom = COPY_ICON.y*0.5
	icon.draw.connect(func():
		icon.draw_rect(Rect2(0.5,0.5,7,9),MUTED,false,1.0)
		icon.draw_rect(Rect2(3.5,3.5,7,9),SURFACE)
		icon.draw_rect(Rect2(3.5,3.5,7,9),MUTED,false,1.0))
	field.add_child(icon)
	var copied := Timer.new()
	copied.name = "CopiedShown"
	copied.one_shot = true
	copied.wait_time = 2.0
	field.add_child(copied)
	copied.timeout.connect(func(): field.text = account.display_name)
	return field

func _copy_player_id() -> void:
	clipboard_set.call(account.display_name)
	var field := stage.get_node("PlayerId") as Button
	field.text = tr("Copied")
	field.get_node("CopiedShown").start()

func _account_wait_over() -> void:
	if account:
		update_account(account.state, account.account_id, account.display_name)

func _trim_label(label: Label,width: float) -> Label:
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.size.x = width
	return label

func _translated_list(values: PackedStringArray, separator: String) -> String:
	var captions := PackedStringArray()
	for value in values: captions.append(tr(value))
	return separator.join(captions)

func _select_map(district: String,preview_transfer := false) -> void:
	selected_map = district
	save_device_settings()
	if page=="menu":
		var fields: OptionButton = stage.get_node("FieldSelector")
		fields.select(MAPS.find(district))
		if preview_transfer: title_preview_requested.emit(district)
		else: title_field_selected.emit(district)
	else:
		show_menu(district)

func _cycle_condition(change_weather: bool) -> void:
	if change_weather:
		selected_weather=WEATHER[(WEATHER.find(selected_weather)+1)%WEATHER.size()]
	else:
		selected_time=TIMES[(TIMES.find(selected_time)+1)%TIMES.size()]
	save_device_settings()
	show_menu(selected_weather if change_weather else selected_time)

func _open_help(origin: String, guide_focus:=false) -> void:
	parent_page = origin
	_begin("help")
	_sheet("Field controls")
	_button("Trigger guide",Rect2(930,124,218,49),_open_trigger_guide.bind("Attacker"))
	_text("Key bindings",132,216,460,36,24,INK,"display")
	_build_control_list()
	_rect(674,222,1,382,LINE)
	_text("Settings",717,216,429,36,24,INK,"display")
	var sensitivity := settings.slider("SensitivitySetting","Mouse sensitivity",Rect2(717,274,431,75),0.4,2.0,0.1,look_sensitivity,func(speed: float):
		look_sensitivity=speed)
	sensitivity.grab_focus()
	settings.slider("MasterSetting","Game volume",Rect2(717,382,431,75),0.0,1.0,0.05,volume,func(level: float):
		volume=level
		volume_changed.emit(level))
	_button("Back", Rect2(930, 552, 218, 52), _leave_help, true)
	if guide_focus: _focus_button("Trigger guide")

func _build_control_list() -> void:
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.focus_mode = Control.FOCUS_ALL
	scroll.get_v_scroll_bar().focus_mode = Control.FOCUS_NONE
	_place(scroll,Rect2(132,263,510,353))
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation",6)
	scroll.add_child(list)
	var sections := {
		"Movement":[["W A S D","Move or swim."],["X on land","Crouch, or stand up again. A dash or a jump also stands you up."],["Shift + direction","Dash."],["Space","Jump or vault through a broken window."],["Hold Space","Move into a wall to bound up it."],["Hold X in water","Dive. Release in open water to surface."],["Space at ice edge","Swim toward the rim to climb out."]],
		"Camera":[["Mouse / arrows","Look and aim."],["P","Swap shoulders."],["F","Toggle rifle scope."],["Wheel","Adjust the active scope's zoom."],["Z / C","While scoped, select the left / right rifle. Press again to cycle its zoom."],["Ctrl+Z / Ctrl+C","With two rifles scoped, pin or clear the left / right hand's aim point for its next shot."],["Rifle sights","The ring shows where your shot can land. Red means out of range. The brackets show your spread without the scope."],["Twin rifles","Only the selected rifle firing through the center of its scope gains scoped accuracy."]],
		"Triggers":[["LMB / RMB","Use left / right trigger."],["Ctrl + click","Use that hand's alternate action."],["Mouse 4 / 5","Use the left / right hand's alternate action."],["Q / E","Cycle left / right trigger."],["T / G / B","Switch to another left-hand slot, in slot order. Empty slots keep their key."],["Y / H / N","Switch to another right-hand slot in the same order."],["Z / C","Change left / right trigger mode."]],
		"Grasshopper":[["Ctrl + click","Place a pad with that hand. Repeat to place more. Each lasts 4 seconds."],["Z / C + Wheel","Hold Z for the left hand or C for the right. Scroll up to turn its latest pad clockwise, down to turn it back."]],
		"Shield":[["Hold LMB / RMB","Raise that hand's Shield. Release Fixed Shield to move or attack."],["Ctrl+Z / Ctrl+C","Switch the left / right normal Shield between panel and sphere. The sphere covers every direction while moving and breaks most easily."],["Ctrl + click","Widen a panel or aim at a teammate to project a Shield."],["Z / C","Switch the left / right Shield between normal and Fixed. Fixed braces you inside a stronger enclosure."]],
		"Kogetsu":[["Z / C","With Genyo fitted, cycle the left / right blade through Genyo L, Genyo R and Senku if fitted."],["Ctrl + click","Use the selected option. Genyo curves left or right from your aim."]],
		"Scorpion":[["Click / Ctrl + click","Cut with the compact or the long blade. Up close the long one is Split (Skill 4) or Fan (Skill 8). With a missing arm, Skill sets the shoulder blade's power."],["Ctrl+Z / Ctrl+C","Mole Claw. The left / right blade runs under the floor and comes up at a rival within 7 m. You can't move until then. Dash or jump to give it up."],["Z / C","Cover a wound or lost leg with the left / right Scorpion. Press again to release. A second leg support moves you faster."],["Click support side","With one leg lost, kick with the supported leg. Skill improves kick power."],["WASD","With both legs lost, walk on your supports. Skill 8 unlocks the roll. Skill 9 gives full roll speed."],["LMB + RMB","Release all supports, then press both buttons for Mantis. Skill extends it faster. Stagger clicks for independent cuts."]],
		"Shooter cubes":[["LMB / RMB","Click the same hand once to form and again to fire."],["Tap Ctrl+Z / Ctrl+C","Take the next preset for the left / right hand's next cube."],["Z / C","Cycle Viper's programmed path."]],
		"Bullet adjustment":[["Hold Ctrl+Z / Ctrl+C","Open the left / right hand's triangle. Ctrl may be let go. Let go of Z / C to apply it to the next cube, or press Esc to cancel."],["Mouse","Move the dot between power, speed and range."],["Wheel","Choose 1, 8 or 27 pieces."],["G","Scatter formed pieces at your aim."],["H","Switch between a single volley and waves."]],
		"Hound guidance":[["Z / C","Cycle the left / right Hound pattern. Seek turns immediately, Late seek delays, Straight flies unguided, and Arc turns hardest in midflight."],["Ctrl + fire","Designate by sight when releasing a Hound."]],
		"Composite bullets":[["Hold LMB + RMB","Start composing both active Shooter rounds. You can let go. Hold both again to cancel."],["LMB or RMB","Click to fire the finished Shooter composite."],["Composite-only gun","Fit both rounds to the same gun. Select either one and hold to fire."]],
		"Match":[["R","Mark a rival or rally point."],["Ctrl + J","Toggle personal radar. Leave it off to save trion and receive shared scans."],["Hold V / J","Share a finer radar scan. Higher resolution costs more."],["Hold Tab","Show scoreboard."],["` (backquote)","Show or hide field control hints."],["Alt + B","Bail out of a Rank War if all rivals are over 60 m away."],["Esc","Open the menu."]],
		"Operator desk":[["1 / 2 / 3 / 4","Warn that teammate about the rival you point at. On a place, send them there. On a teammate, have them cover that one."],["Space","Warn everyone who can use the report."],["V","Ask a teammate for a radar scan."],["F","Switch a teammate's night or underwater vision."],["Drag","Take a rival to a teammate or Everyone to warn them, or to the ground to show where you expect it. Take a teammate, a card or Everyone to the ground to send them there, to another teammate to cover them, or to an order's flag to join it."],["Pause while dragging","Rest on several teammates to warn each of them."],["Right-drag","Draw an arrow for the squad, or for the teammate it starts on."],["Right-click","Open more orders. Drag an order's flag to move it, or its line to add a stop. The gold star is your captain's rally, which comes first."],["Wheel / middle drag","Zoom or move the map."],["White marker","This rival is about to meet someone. A call still helps."],["Dots / soft area","Where the rival you point at moved / how far a lost one can have got."],["Crossing lines","Two teammates hit the same rival."],["Arrows","Three: they turned to your report. Two: they already faced it."],["Frame / cross","The rival is in sight / nobody is in sight there."],["Crossed blades","That teammate is in a fight."],["Red arc / plate","A hit came from that side / a Shield stopped one there."],["Spikes / drops","Rivals are close by / Trion is low."]]
	}
	if not mole_claw:
		sections.Scorpion = [["Click / Ctrl + click","Cut with the compact blade or the selected shape. With a missing arm, Skill sets the shoulder blade's power."],["Ctrl+Z / Ctrl+C","Cycle the left / right shape. Straight reaches farthest. Split (Skill 4) has two edges. Fan (Skill 8) has three. Wider shapes hit less hard. Each cut can score one hit."],["Z / C","Brace a missing leg with the left / right Scorpion. Press again to release. A second support moves you faster."]]+sections.Scorpion.slice(3)
	for section: String in sections:
		var heading := _label(section,19,MINT,"display")
		heading.custom_minimum_size.y = 31
		list.add_child(heading)
		var grid := GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override("h_separation",14)
		grid.add_theme_constant_override("v_separation",4)
		list.add_child(grid)
		for binding: Array in sections[section]:
			var key := _label(binding[0],16,INK,"mono")
			key.custom_minimum_size = Vector2(160,26)
			grid.add_child(key)
			var action_label := _label(binding[1],17,INK,"body")
			action_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			action_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			grid.add_child(action_label)
	scroll.gui_input.connect(func(event: InputEvent):
		if not event is InputEventKey or not event.pressed: return
		var bar := scroll.get_v_scroll_bar()
		match event.keycode:
			KEY_UP: scroll.scroll_vertical -= 30
			KEY_DOWN: scroll.scroll_vertical += 30
			KEY_PAGEUP: scroll.scroll_vertical -= int(bar.page)
			KEY_PAGEDOWN: scroll.scroll_vertical += int(bar.page)
			KEY_HOME: scroll.scroll_vertical = 0
			KEY_END: scroll.scroll_vertical = int(bar.max_value)
			_: return
		scroll.accept_event()
	)

func _open_trigger_guide(family: String,first := "Asteroid") -> void:
	_begin("trigger_guide")
	_sheet("Trigger guide")
	_button("Field controls",Rect2(930,124,218,49),_open_help.bind(parent_page,true))
	_text("Category",132,213,199,35,23,INK,"display")
	if family=="Composite":
		_text("First round",378,213,422,35,23,INK,"display")
	else:
		_text("Trigger",378,213,183,35,23,INK,"display")
		_text("How to use",585,213,563,35,23,INK,"display")
	_rect(351,217,1,392,LINE)
	var nav_y := 264
	for category: String in Guide.FAMILIES.keys()+["Gunner","Composite"]:
		var active := category==family
		var choice := _button(category,Rect2(132,nav_y,194,39),_open_trigger_guide.bind(category),false,active)
		choice.alignment = HORIZONTAL_ALIGNMENT_LEFT
		if active:
			_rect(132,nav_y,4,39,MINT)
			choice.grab_focus()
		nav_y += 46
	var y := 260
	if family=="Composite":
		for i in Guide.BASES.size():
			var bullet: String = Guide.BASES[i]
			_button(bullet,Rect2(378+i*190,256,179,39),_open_trigger_guide.bind(family,bullet),false,bullet==first)
		_text("Shooter: Main + Sub    ·    Gunner: two slots on one gun",378,309,770,27,17,MUTED)
		y = 352
		for second: String in Guide.BASES:
			_rect(378,y,770,1,LINE)
			_text(Guide.label(first,second),378,y+5,770,27,20,MINT,"display")
			_text(Guide.description(first,second),378,y+33,770,24,17)
			y += 68
		return
	if family=="Gunner":
		for form: String in Guide.FORMS:
			_rect(378,y,770,2,LINE)
			_text(form,378,y+10,197,29,19,MINT,"display")
			_text(GUN_GUIDE[form],585,y+8,563,29,17)
			_text(tr("Ammo · %s")%_translated_list(Guide.AMMO[form]," / "),585,y+36,563,24,16,MUTED)
			y += 69
		return
	var scroll := ScrollContainer.new()
	scroll.name = "GuideRows"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.focus_mode = Control.FOCUS_ALL
	_place(scroll,Rect2(378,260,770,374))
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation",0)
	scroll.add_child(rows)
	for chip: String in Guide.FAMILIES[family]:
		var divider := ColorRect.new()
		divider.color = LINE
		divider.custom_minimum_size.y = 2
		rows.add_child(divider)
		var row := Control.new()
		var lines: PackedStringArray = tr(Guide.OLD_SCORPION if chip=="Scorpion" and not mole_claw else Guide.HELP[chip]).split("\n")
		row.custom_minimum_size.y = 23+24*lines.size()
		rows.add_child(row)
		var title := _label(chip,19,MINT,"display")
		title.position = Vector2(0,10)
		title.size = Vector2(200,30)
		row.add_child(title)
		for i in lines.size():
			var instruction := _label(lines[i],17,INK,"body")
			instruction.position = Vector2(207,12+i*24)
			instruction.size = Vector2(548,24)
			row.add_child(instruction)
	if family=="Shooter":
		rows.add_child(_label("Tap Ctrl+Z (left) or Ctrl+C (right) for the next preset. Hold it to adjust.",17,MINT,"body"))
		rows.add_child(_label(tr("Firing both shooters delays Shield by %.2f s.") % Guide.FULL_ATTACK_RECOVERY,17,MUTED,"body"))


func _leave_help() -> void:
	save_device_settings()
	if parent_page == "pause":
		show_pause("Controls")
	else:
		show_menu("Controls")

# Frozen ui.gd::show_pause, drawn by its slice in the field pack. The shared
# match keeps running underneath, so one seat cannot restart it; Practice is
# its trainee's alone.
func show_pause(focus_caption := "Resume") -> void:
	if not settings_requested.is_connected(_pause_settings): settings_requested.connect(_pause_settings)
	if field_scene and field_scene.desk:
		_begin("pause")
		_rect(0,0,1280,720,Color("#09131fae"))
		_rect(389,155,502,410,NAVY)
		_rect(389,155,502,3,MINT)
		_text(field_scene.desk_fields[0],434,177,412,28,16,MINT,"mono")
		_text("Menu",431,205,412,65,54,INK,"display")
		_text("The match continues live.",434,285,412,30,20,MUTED)
		_button("Resume",Rect2(434,336,412,53),choose.bind("resume"),true)
		_button("Settings",Rect2(434,402,412,49),settings.open.bind("pause")).name="SettingsButton"
		_button("Return to menu",Rect2(434,484,412,49),choose.bind("menu"))
		_focus_button(focus_caption)
		return
	load("res://battle_frontend/battle_menu.gd").draw(self,focus_caption)
	var practising: bool = branch_session != null and branch_session.rooms.practice
	for child in stage.get_children():
		if child is Button and child.text == "Restart match":
			# Frozen names it "Restart practice" there.
			if practising: child.text = tr("Restart practice")
			else:
				child.disabled = true
				child.focus_mode = Control.FOCUS_NONE
		elif not practising and child is Label and child.text == "Paused":
			# Frozen's sheet stops its own match; nobody can stop this one.
			child.text = "Menu"
		elif practising and child is Label and child.text == "RANK WAR":
			child.text = "PRACTICE"

func _pause_settings() -> void:
	settings.open("pause")

func choose(command: String) -> void:
	field_action.emit(command)

func _pause_trigger_set() -> void:
	field_action.emit("trigger_set")

func close_subpanel() -> bool:
	if stage.has_node("ReportPanel"):
		_report_close()
		return true
	if branch_session and branch_session.rooms.active:
		branch_session.rooms.back()
		return true
	if branch_session and page.begins_with("season_"):
		branch_session.season.back()
		return true
	if branch_session and page.begins_with("branch_") and not branch_session.squads.page.is_empty():
		branch_session.squads.back()
		return true
	match page:
		"branch", "branch_connect": branch_session.leave()
		"character_design": branch_session.cancel_design()
		"appearance": branch_session.look.back()
		"parameters": branch_session.parameters.back()
		"trigger_set": branch_session.fitting.back()
		"branch_confirm": branch_session.menu.cancel_removal()
		"settings": settings.close()
		"help": _leave_help()
		"trigger_guide": _open_help(parent_page,true)
		_: return false
	return true

func save_device_settings() -> void:
	device.save({
		"language": language, "fullscreen": fullscreen, "field_details": field_details, "graphics": graphics,
		"look_sensitivity": look_sensitivity, "volume": volume, "effects_volume": effects_volume,
		"ambience_volume": ambience_volume, "music_volume": music_volume, "preview_field": selected_map,
		"preview_weather": selected_weather, "preview_time": selected_time, "preview_group": selected_difficulty
	})

func _load_device_settings() -> void:
	var values: Dictionary = initial_settings if not initial_settings.is_empty() else device.restore(MAPS,WEATHER,TIMES)
	initial_settings = {}
	set_language(values.language)
	set_fullscreen(values.fullscreen)
	field_details = values.field_details
	graphics = values.graphics
	look_sensitivity = values.look_sensitivity
	volume = values.volume
	effects_volume = values.effects_volume
	ambience_volume = values.ambience_volume
	music_volume = values.music_volume
	selected_map = values.preview_field if values.preview_field in MAPS else selected_map
	selected_weather = values.preview_weather if values.preview_weather in WEATHER else selected_weather
	selected_time = values.preview_time if values.preview_time in TIMES else selected_time
	selected_difficulty = values.preview_group if values.preview_group in TIERS else selected_difficulty

func set_language(code: String) -> void:
	language = code
	TranslationServer.set_locale(code)

func set_fullscreen(enabled: bool, window: Window = null) -> void:
	fullscreen=enabled
	if DisplayServer.get_name()=="headless": return
	if not window: window = get_window()
	var in_fullscreen := window.mode in [Window.MODE_FULLSCREEN,Window.MODE_EXCLUSIVE_FULLSCREEN]
	if fullscreen and not in_fullscreen:
		window.mode=Window.MODE_FULLSCREEN
	elif not fullscreen and in_fullscreen:
		window.mode=Window.MODE_WINDOWED

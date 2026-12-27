# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Node

const Policy := preload("res://shell/request_policy.gd")
var flow
var ui
var active := false
var broadcast := false
var leaving := false
var creating := false
var viewer
var fid := ""
var after := 0
var result := {}
var labels := PackedStringArray()
var next_read := 0
var awaiting_result := false

func _init(controller) -> void:
	flow = controller
	ui = flow.ui

# The engine turns processing on as the node becomes ready. Only a match to read does here.
func _ready() -> void:
	set_process(false)

func clear() -> void:
	set_process(false)
	active = false
	creating = false
	leaving = false
	broadcast = false
	fid = ""
	after = 0
	awaiting_result = false
	viewer = null
	result = {}
	labels.clear()

func t(en: String, ja: String) -> String:
	return flow.menu.t(en,ja)

func button(id: String, label: String, box: Rect2, action: Callable, primary := false) -> Button:
	var control: Button = ui._button(label,box,action,primary)
	control.name = "Watch"+id
	return control

func offer() -> void:
	active = true
	broadcast = true
	ui._begin("watch_terms")
	ui.rank_sheet("Watch Rank War")
	flow.menu.field_preview(Rect2(132,168,489,314),ui.selected_map)
	picker("Field",t("Field","フィールド"),Rect2(132,523,489,42),ui.MAPS,"selected_map")
	picker("Weather",ui.tr("Weather"),Rect2(661,195,235,42),ui.WEATHER,"selected_weather")
	picker("Time",ui.tr("Time"),Rect2(912,195,236,42),ui.TIMES,"selected_time")
	picker("Level",t("Bot level","AIの強さ"),Rect2(661,283,487,42),ui.TIERS,"selected_difficulty")
	ui._text(t("Follow a fighter or use four cameras.", "隊員を追うか、4画面で観戦できます。"),661,352,487,42,19,ui.INK)
	ui._rect(661,528,487,1,ui.LINE)
	ui._text(t("One bot match a day. It earns no career credit.", "AI戦の観戦は1日1試合。戦績には反映されません。"),661,540,487,36,17,ui.MUTED)
	button("Back","Back",Rect2(132,604,150,43),exit_title)
	var recordings := button("Recordings",flow.recordings.title(),Rect2(588,604,272,43),flow.recordings.refresh)
	ui._style_button(recordings,true,false,ui.TEAL)
	button("Start",t("Watch bot match","AI戦を観戦"),Rect2(876,604,272,43),start,true).grab_focus()

func picker(id: String, title: String, box: Rect2, values: Array, chosen: String) -> void:
	ui._text(title,box.position.x,box.position.y-29,box.size.x,25,16,ui.MUTED)
	var control := OptionButton.new()
	control.name = "Watch"+id
	control.accessibility_name = title
	ui._style_button(control)
	ui._style_popup(control)
	for value: String in values: control.add_item(ui.tr(value))
	control.select(values.find(ui.get(chosen)))
	control.item_selected.connect(func(i: int):
		ui.set(chosen,values[i])
		ui.save_device_settings()
		if chosen=="selected_map": flow.menu._preview(values[i])
		ui.button_activated.emit())
	ui._place(control,box)

func start() -> void:
	if flow.session.busy: return
	flow._drop_field()
	clear()
	active = true
	broadcast = true
	creating = true
	flow.room = {}
	waiting(t("Preparing exhibition","観戦を準備しています"))
	var menu = flow.menu
	var map := "%s.%s.%s" % [menu._slug(ui.selected_map),menu._slug(ui.selected_weather),menu._slug(ui.selected_time)]
	flow._request("watch_create","/v1/rooms",{"request_id":flow.squads.request_id(),"map_id":map,
		"creator_role":"observer","bot_count":0,"privacy":"private","squad_count":0,"fill":true,
		"bot_difficulty":menu.DIFFICULTIES[1+ui.TIERS.find(ui.selected_difficulty)],"squad_id":"","recruit_id":""})

func waiting(message: String) -> void:
	ui._begin("watch_wait")
	ui.rank_sheet("Watch Rank War")
	ui._text(message,190,284,900,120,24,ui.INK,"body",HORIZONTAL_ALIGNMENT_CENTER,true)
	if not leaving: button("Back","Back",Rect2(132,604,150,43),leave).grab_focus()

func exhibition() -> void:
	flow.poll.stop()
	if flow.session.operation=="rank_poll": flow.session.cancel_request()
	active = true
	waiting(t("Waiting for transfer","転送を待っています"))
	connect_feed()

func connect_feed() -> void:
	fid = str(flow.room.fixture_id)
	next_read = 0
	set_process(true)

func _process(_dt: float) -> void:
	if not active or leaving or flow.session.busy or not flow._owns_session(): return
	var now := Time.get_ticks_msec()
	if now < next_read: return
	next_read = now+100
	if fid.is_empty():
		flow._request("watch_lock","/v1/rooms/"+flow.room.id)
	elif awaiting_result:
		flow._request("watch_result","/v1/fixtures/"+fid+"/observation-result")
	elif viewer and not viewer.capture.pending.is_empty():
		flow._request("watch_bookmark","/v1/fixtures/"+fid+"/observe/bookmarks",viewer.capture.pending)
		viewer.capture.pending = {}
	else:
		flow._request("watch_sample","/v1/fixtures/"+fid+"/observe?after="+str(after))

func completed(action: String, status: int, code: int, reply: Variant) -> void:
	if not active: return
	creating = false
	if action=="leave":
		if code in [200,404]: exit_title()
		else:
			leaving = false
			waiting(t("Could not confirm departure. Use Back to retry.","退出を確認できませんでした。戻るを押して再試行してください。"))
		return
	if action=="create" and code==409 and reply is Dictionary and reply.get("error")=="already_in_room":
		creating = true
		flow._request("watch_recover","/v1/rooms")
		return
	if action=="bookmark" and code in [200,400,404,409,503]:
		if viewer: viewer.capture.acknowledged(status==HTTPRequest.RESULT_SUCCESS and code==200)
		return
	if action=="sample" and code==404:
		awaiting_result = true
		if viewer: viewer.hide()
		if is_instance_valid(flow.field): flow.field.hide()
		return
	if code==409 and action in ["sample","result"] and reply is Dictionary and reply.get("error")=="observer_waiting":
		if action=="result":
			if ui.page!="watch_wait": waiting(t("Confirming result","試合結果を確定中"))
			next_read = Time.get_ticks_msec()+500
		return
	if action=="sample" and code==429 and reply is Dictionary and reply.get("error")=="observer_rate": return
	if status!=HTTPRequest.RESULT_SUCCESS or code!=200 or not reply is Dictionary:
		var reason := Policy.daily_refusal(code,reply)
		failed(tr(reason) if reason else "")
		return
	if action=="result":
		result = reply
		set_process(false)
		finish()
		return
	if action=="sample":
		var frame: Dictionary = reply.view
		if frame.fixture_id != fid or frame.map_id != flow.room.map_id or not frame.has("cards"):
			failed()
			return
		after = int(frame.cursor)
		ui.account.observer_heartbeat()
		if viewer: viewer.sample(frame)
		elif is_instance_valid(flow.field):
			ui._begin("watch_live")
			viewer = preload("res://shell/watch_views.gd").new()
			flow.field.add_child(viewer)
			viewer.setup(self,flow.field,frame)
		else: load_field(frame)
		return
	if action=="recover":
		var current = reply.get("current")
		if not current is Dictionary or current.my_role!="observer" or current.privacy!="private" or int(current.human_count)>0 or not current.get("fill",false):
			failed()
			return
		if current.state=="open":
			# An empty private room may be waiting for its owner's guests.
			if leaving: exit_title()
			else: waiting(t("An exhibition is open. Return to the room directory to manage it.","ルームがあります。ルーム一覧で確認してください。"))
			return
		reply = {"room":current}
	if not reply.get("room") is Dictionary:
		failed()
		return
	flow.room = reply.room
	if leaving:
		release_room()
		return
	var room: Dictionary = flow.room
	if room.my_role!="observer" or room.mode!="exhibition" or room.eligibility!="exhibition_only" or room.terms_id!="ordinary-v1" or room.audience!="participants_and_named_grantees":
		failed()
		return
	if action=="create":
		flow._request("watch_launch","/v1/rooms/"+room.id+"/watch",{"map_revision":int(room.map_revision),"terms_id":room.terms_id})
	elif room.state=="locked": connect_feed()
	elif room.state=="sealing": set_process(true)
	else: failed()

func load_field(frame: Dictionary) -> void:
	set_process(false)
	ui._begin("watch_loading")
	ui.music_cue.emit("")
	var field := preload("res://shell/city_walk.gd").new()
	field.name = "CityWalk"
	field.graphics = ui.graphics
	field.watching = true
	field.replaying = true
	field.fonts = [ui.display_font,ui.regular_font,ui.mono_font]
	field.emblems.account = ui.account
	field.seat = 0
	field.map_id = frame.map_id
	field.looks = frame.looks
	field.replay_looks = frame.looks
	field.teams = frame.teams
	var lang := 1 if ui.language=="ja" else 0
	for pair in frame.squads: field.squads.append(pair[lang])
	for pair in frame.names: field.fighters.append(pair[lang])
	flow.field = field
	ui.field_scene = field
	ui.stage.add_child(field)
	var panel := preload("res://shell/field_transfer.gd").new()
	ui.stage.add_child(panel)
	panel.setup(ui.display_font,ui.mono_font)
	var names: Array = flow._field_names(frame.map_id)
	panel.open(names[0],"Watch Rank War",names[1],names[2],"Preparing field")
	ui.transfer_chart.call(names[0],panel)
	var loaded := await field.load_audience(panel,ui.language)
	if not active or not is_instance_valid(field) or flow.field!=field: return
	if not loaded:
		failed()
		return
	# Recheck authority after warm-up and reveal the current positions only.
	for part: Array in frame.changes:
		field.world_line(int(part[0]),int(part[1]),int(part[2]),part[3])
	set_process(true)

func failed(reason := "") -> void:
	set_process(false)
	leaving = false
	viewer = null
	flow._drop_field()
	waiting(reason if reason else t("Observation unavailable. Check the room or return to the title.","観戦できません。ルームを確認するかタイトルに戻ってください。"))

func back() -> void:
	if ui.page=="settings": ui.settings.close()
	elif viewer and not awaiting_result: viewer.toggle_menu()
	elif ui.page in ["watch_terms","watch_result"]: exit_title()
	else: leave()

func exit_title() -> void:
	flow.session.leave(false,"Watch Rank War")

func leave() -> void:
	if leaving: return
	leaving = true
	set_process(false)
	viewer = null
	flow._drop_field()
	waiting(t("Leaving exhibition","観戦を終了しています"))
	if creating: return # The create response supplies the room to release.
	if flow.session.busy: flow.session.cancel_request()
	release_room()

func release_room() -> void:
	if flow.room.is_empty(): exit_title()
	else: flow._request("watch_leave","/v1/rooms/"+flow.room.id+"/leave",{})

func finish() -> void:
	if ui.page != "agents":
		if is_instance_valid(flow.field): labels = flow.field.squads.duplicate()
		viewer = null
		flow._drop_field()
	ui._begin("watch_result")
	ui.rank_sheet(t("Exhibition results","エキシビション結果"))
	var seconds := int(result.terminal_tick/60.0)
	ui._text("%d:%02d" % [seconds/60,seconds%60],945,81,203,46,24,ui.MUTED,"mono",HORIZONTAL_ALIGNMENT_RIGHT)
	ui._text(ui.tr("Squad"),155,162,670,32,17,ui.MUTED)
	ui._text(t("Points","得点"),984,162,140,32,17,ui.MUTED,"body",HORIZONTAL_ALIGNMENT_RIGHT)
	var order := range(result.scores.size())
	order.sort_custom(func(a,b): return result.scores[a]>result.scores[b])
	var y := 207
	for team: int in order:
		var winner: bool = result.winners.has(float(team))
		var tint: Color = ui.MINT if winner else ui.INK
		ui._rect(132,y,1016,66,ui.SURFACE if winner else ui.PANEL)
		if winner: ui._rect(132,y,4,66,ui.MINT)
		var squad: String = labels[team] if team<labels.size() else t("Squad %d","第%d部隊") % (team+1)
		var name_label: Label = ui._trim_label(ui._text(squad,155,y,659,66,23,tint,"display"),659)
		name_label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		name_label.tooltip_text = squad
		name_label.mouse_filter = Control.MOUSE_FILTER_PASS
		if winner: ui._text(t("Winner","勝利"),829,y,162,66,19,tint,"display",HORIZONTAL_ALIGNMENT_RIGHT)
		ui._text(str(int(result.scores[team])),1020,y,104,66,27,tint,"mono",HORIZONTAL_ALIGNMENT_RIGHT)
		y += 74
	ui._text(t("Exhibition. No career credit.","エキシビション。戦績には反映されません。"),132,517,1016,46,17,ui.MUTED)
	button("Title","Return to menu",Rect2(132,604,224,43),exit_title).grab_focus()
	flow.agents.offer(fid,int(result.get("agent_seconds",0)),Rect2(474,604,230,43))
	if broadcast: button("Again",t("Watch again","もう一度観戦"),Rect2(890,604,258,43),start,true)

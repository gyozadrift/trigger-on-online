# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const Names := preload("res://shell/agent_names.gd")
const ROWS := 5
var timeline
var button: Button
var active := false
var queued := false
var loading := false
var body := {}
var items := []
var offset := 0
var before := 3
var after := 7
var notice := ""

func t(en: String, ja: String) -> String:
	return timeline.t(en,ja)

func setup(bar) -> void:
	timeline = bar
	button = timeline.ui._button(t("Bookmarks","しおり"),Rect2(988,662,146,46),open)
	button.reparent(bar,false)
	button.disabled = true

func available() -> bool:
	var flow = timeline.flow
	return not loading and flow.field.replay_shown>=0 and flow.field.replay_target<0 \
		and flow.requested_seek<0 and flow.checking_seek<0

func writing() -> bool:
	return (queued or loading) and not body.is_empty()

func open() -> void:
	if timeline.panel or not available(): return
	active = true
	offset = 0
	timeline.flow.field.replay_views.overlay(true)
	if timeline.flow.field.replay_playing: timeline.flow._toggle_replay()
	enqueue({})

func close() -> void:
	active = false
	queued = false
	items.clear()
	button.grab_focus()

func enqueue(request: Dictionary) -> void:
	notice = ""
	body = request
	queued = true
	draw_page()
	timeline.flow._next_chunk()

func request() -> bool:
	if not queued: return false
	queued = false
	loading = true
	var flow = timeline.flow
	flow.session._request("rank_bookmarks","/v1/replays/"+flow.result_fixture+"/bookmarks",
		HTTPClient.METHOD_GET if body.is_empty() else HTTPClient.METHOD_POST,body)
	return true

func valid_view(view: Variant, count: int) -> bool:
	if not view is Dictionary: return false
	if view.get("mode")=="overview": return view.size()==1
	if view.get("mode") in ["agent","orbit"]:
		if not timeline._index(view.get("seat"),count): return false
		if view.mode=="agent": return view.size()==2
	elif view.get("mode")=="free":
		if not view.get("eye") is Array or view.eye.size()!=3: return false
		for v in view.eye:
			if not v is float or not is_finite(v) or absf(v)>2048: return false
	else: return false
	return view.size()==4 and view.get("yaw") is float and absf(view.yaw)<=PI+0.000001 \
		and view.get("pitch") is float and view.pitch>=-1.000001 and view.pitch<=1.020001

func received(code: int, data: Dictionary) -> bool:
	loading = false
	var record: Dictionary = timeline.flow.sealed
	if code==409 and data.get("error") in ["bookmark_limit","recording_full"]:
		notice = t("No space for another bookmark","しおりの保存上限に達しました")
	elif code==404 and body.get("action")=="delete":
		# The item could have been removed in another session. Re-read
		# only while the list is open. A lost grant will also refuse this GET.
		if active: enqueue({})
		return true
	elif code!=200 or data.get("fixture")!=record.fixture or data.get("seal_sha256")!=record.seal_sha256: return false
	else:
		if not data.get("bookmarks") is Array or data.bookmarks.size()>32: return false
		for item in data.bookmarks:
			if not item is Dictionary or not item.get("id") is String or item.id.length()!=32 or not item.id.is_valid_hex_number(): return false
			if not timeline._index(item.get("tick"),int(record.terminal_tick)+1): return false
			if not timeline._index(item.get("before"),1801) or not timeline._index(item.get("after"),1801): return false
			if not item.get("views") is Array or item.views.size() not in [1,4]: return false
			for camera in item.views:
				if not valid_view(camera,record.teams.size()): return false
		if not active: return true
		items = data.bookmarks
		if body.get("action")=="save":
			notice = t("Saved","保存しました")
			for i in items.size():
				if items[i].tick==body.tick: offset = i-i%ROWS
		if offset>=items.size(): offset = maxi(0,offset-ROWS)
	if active: draw_page()
	return true

func save() -> void:
	if not available(): return
	var field = timeline.flow.field
	enqueue({"action":"save","tick":int(field.replay_tick),"before":60*before,"after":60*after,
		"views":field.replay_views.selection()})

func remove(id: String) -> void:
	enqueue({"action":"delete","id":id})

func reopen(item: Dictionary) -> void:
	var flow = timeline.flow
	before = int(item.before/60.0)
	after = int(item.after/60.0)
	timeline.close()
	flow._seek(item.tick,flow.field.replay_views.restore_selection.bind(item.views))

func move(direction: int) -> void:
	offset += direction*ROWS
	draw_page()

func adjust(lead: bool, delta: int) -> void:
	if lead: before = clampi(before+delta,0,30)
	else: after = clampi(after+delta,0,30)
	draw_page()

func controls(x: int, lead: bool) -> void:
	var value := before if lead else after
	timeline.label(t("Before","前") if lead else t("After","後"),x,150,90,16,timeline.ui.MUTED)
	timeline.button("-",Rect2(x+91,146,44,40),adjust.bind(lead,-1)).disabled = value==0
	timeline.label("%d s"%value,x+150,150,54,16,timeline.ui.INK)
	timeline.button("+",Rect2(x+200,146,44,40),adjust.bind(lead,1)).disabled = value==30

func draw_page() -> void:
	var ui = timeline.ui
	timeline.sheet(button.text,writing())
	if queued or loading:
		var status: String = t("Loading…","読込中…")
		if writing():
			status = t("Saving…","保存中…") if body.action=="save" else t("Deleting…","削除中…")
		timeline.label(status,82,180,880,18,ui.MUTED)
		return
	timeline.label(notice,360,82,600,16,ui.MINT)
	controls(82,true)
	controls(371,false)
	var field = timeline.flow.field
	timeline.label(timeline.stamp(int(field.replay_tick)),763,150,181,18,ui.INK)
	timeline.button(t("Save bookmark","しおりを保存"),Rect2(969,146,223,40),save)
	timeline.clip.controls(timeline)
	if items.is_empty():
		timeline.label(t("No bookmarks","しおりはありません"),82,266,780,18,ui.MUTED)
		return
	for i in range(offset,mini(offset+ROWS,items.size())):
		var item: Dictionary = items[i]
		var y := 234+65*(i-offset)
		timeline.button(timeline.stamp(int(item.tick)),Rect2(82,y,142,42),reopen.bind(item))
		var modes := {"agent":t("Follow","追従"),"orbit":t("Orbit","周回"),"overview":t("Map","全体"),"free":t("Free","自由")}
		var summary := PackedStringArray()
		var followed := []
		for camera in item.views:
			summary.append(modes[camera.mode]+(" %s" if camera.has("seat") else ""))
			if camera.has("seat"): followed.append(timeline.name_of(camera.seat))
		var words := "   /   ".join(summary)
		timeline.named(timeline.label(Names.fit(words,followed,ui.regular_font,16,592),249,y+5,592,16,ui.INK),words % followed)
		timeline.label("%d s  /  %d s"%[int(item.before/60.0),int(item.after/60.0)],853,y+5,188,16,ui.MUTED)
		timeline.button(t("Delete","削除"),Rect2(1064,y,128,42),remove.bind(item.id))
	timeline.button(t("Previous","前へ"),Rect2(922,588,128,40),move.bind(-1)).disabled = offset==0
	timeline.button(t("Next","次へ"),Rect2(1064,588,128,40),move.bind(1)).disabled = offset+ROWS>=items.size()

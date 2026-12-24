# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Control

# At most one service page lives with a playback. The seek strip and list
# use the same marks, including simultaneous bailouts.
const ROWS := 4
const LEAD := 180
var flow
var ui
var open_button: Button
var panel: ColorRect
var page := -1
var queued := 0
var loading := -1
var marks := []
var more := false
var indexed := false
var offset := 0
var pins := []
var bookmarks := preload("res://shell/replay_bookmarks.gd").new()
var clip := preload("res://shell/replay_clip.gd").new()

func _exit_tree() -> void:
	clip.cancel()

static func _index(value: Variant, limit: int) -> bool:
	return value is float and value>=0 and value<limit and value==floor(value)

static func valid(data: Dictionary, record: Dictionary, index: int) -> bool:
	if data.get("fixture")!=record.fixture or data.get("seal_sha256")!=record.seal_sha256: return false
	if data.get("page")!=index or not data.get("indexed") is bool: return false
	if not data.get("marks") is Array or data.marks.size()>512: return false
	if data.has("next") and (data.next!=index+1 or index>=999 or data.marks.size()!=512): return false
	if not data.indexed: return index==0 and data.marks.is_empty()
	if index>0 and data.marks.is_empty(): return false
	var count: int = record.teams.size()
	var limit := int(record.terminal_tick)+1
	var previous := 1
	for mark in data.marks:
		if not mark is Dictionary or not _index(mark.get("victim"),count) or not mark.has("actor"): return false
		if not _index(mark.get("tick"),limit) or mark.tick<previous: return false
		previous = int(mark.tick)
		if not _index(mark.get("end"),limit) or mark.end<mark.tick: return false
		if not mark.get("amount") is float or not is_finite(mark.amount) or mark.amount<0: return false
		if mark.actor==null:
			if mark.has("final") or mark.amount!=0 or mark.tick!=mark.end or mark.get("bailout")!=mark.tick: return false
		elif not _index(mark.actor,count) or mark.amount<=0 or mark.has("voluntary"): return false
		if mark.has("bailout"):
			if not _index(mark.bailout,limit) or mark.bailout<mark.end or not mark.has("scorer"): return false
			if mark.scorer!=null and not _index(mark.scorer,count): return false
			if mark.has("wound") and not _index(mark.wound,count): return false
			if mark.actor!=null and mark.get("final")!=mark.end: return false
			if mark.has("voluntary") and (mark.voluntary!=true or mark.has("wound")): return false
		elif mark.has("scorer") or mark.has("wound") or mark.has("final"): return false
	return true

static func pre_roll(mark: Dictionary) -> int:
	return maxi(0,int(mark.tick)-LEAD)

static func stamp(tick: int) -> String:
	return "%d:%02d.%02d" % [floori(tick/3600.0),floori(tick/60.0)%60,floori(tick%60*100.0/60.0)]

func t(en: String, ja: String) -> String:
	return flow.menu.t(en,ja)

func setup(controller) -> void:
	flow = controller
	ui = flow.ui
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	open_button = ui._button(t("Highlights","ハイライト"),Rect2(836,662,142,46),open)
	open_button.reparent(self,false)
	open_button.disabled = true
	bookmarks.setup(self)
	flow.report_match(Rect2(592,662,102,46))
	# Highlights and bookmarks must cover the whole strip.
	if ui.stage.has_node("Report"): ui.stage.move_child(ui.stage.get_node("Report"),get_index())

func request() -> bool:
	if clip.request(): return true
	if queued<0: return bookmarks.request()
	loading = queued
	queued = -1
	var suffix := "" if loading==0 else "?page=%d"%loading
	flow.session._request("rank_highlights","/v1/replays/"+flow.result_fixture+"/highlights"+suffix,HTTPClient.METHOD_GET)
	return true

func received(data: Dictionary) -> bool:
	if not valid(data,flow.sealed,loading): return false
	if page!=loading: offset = 0 if loading>page else maxi(0,data.marks.size()-ROWS)
	page = loading
	loading = -1
	marks = data.marks
	more = data.has("next")
	indexed = data.indexed
	open_button.disabled = false
	strip()
	if panel:
		if bookmarks.active: move_child(panel,-1)
		else: draw_page()
	return true

func name_of(index: Variant) -> String:
	return "-" if index==null else flow.field.fighters[int(index)]

func strip() -> void:
	for pin in pins:
		pin.hide()
		pin.queue_free()
	pins.clear()
	var slider: HSlider = flow.replay_slider
	var grip := slider.get_theme_icon("grabber").get_width()
	var last := -100.0
	for i in marks.size():
		var mark: Dictionary = marks[i]
		var x: float = slider.position.x+grip*0.5+(slider.size.x-grip)*mark.tick/slider.max_value
		# Nearby ticks share a single target. The list resolves every member.
		if x-last<18:
			var group: Button = pins.back()
			group.text = "+"
			group.tooltip_text = open_button.text
			continue
		last = x
		var pin := Button.new()
		pin.name = "Impact%d"%i
		pin.flat = true
		pin.add_theme_stylebox_override("normal",StyleBoxEmpty.new())
		pin.add_theme_stylebox_override("hover",StyleBoxEmpty.new())
		pin.add_theme_stylebox_override("pressed",StyleBoxEmpty.new())
		pin.add_theme_stylebox_override("focus",StyleBoxEmpty.new())
		pin.clip_text = true
		pin.focus_mode = Control.FOCUS_NONE
		pin.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		pin.text = "◆" if mark.has("bailout") else "●"
		pin.tooltip_text = stamp(int(mark.tick))+"   "+name_of(mark.victim)
		pin.add_theme_font_size_override("font_size",12)
		pin.add_theme_color_override("font_color",Color("#ffbc83") if mark.has("bailout") else ui.MINT)
		pin.pressed.connect(select_pin.bind(i,pin))
		add_child(pin)
		pin.size = Vector2(18,20)
		pin.position = Vector2(roundf(x-pin.size.x*0.5),roundf(661-pin.size.y*0.5))
		pins.append(pin)

func select_pin(i: int, pin: Button) -> void:
	offset = i-i%ROWS
	if pin.text=="+": open()
	else: choose(marks[i])

func choose(mark: Dictionary, follow := -1) -> void:
	close()
	if flow.field.replay_playing: flow._toggle_replay()
	var action := Callable()
	if follow>=0: action = flow.field.replay_views.follow_mark.bind(follow,int(mark.tick))
	flow._seek(pre_roll(mark),action)

func close() -> void:
	if bookmarks.active and bookmarks.writing(): return
	clip.cancel(true)
	if panel:
		panel.hide()
		panel.queue_free()
		panel = null
		flow.field.replay_views.overlay(false)
	if bookmarks.active: bookmarks.close()
	else: open_button.grab_focus()

func open() -> void:
	if panel: return
	flow.field.replay_views.overlay(true)
	if flow.field.replay_playing: flow._toggle_replay()
	# A grantee re-opening the list needs a fresh read even when the page
	# is already buffered. Do not show stale rows pending the reply.
	if flow.sealed.you=="viewer" and loading<0 and queued<0: turn(page)
	else: draw_page()

func turn(index: int) -> void:
	queued = index
	draw_page()
	flow._next_chunk()

func move_by(direction: int) -> void:
	var at := offset+direction*ROWS
	if at<0 or at>=marks.size(): turn(page+direction)
	else:
		offset = at
		draw_page()

func label(caption: String, x: int, y: int, w: int, px: int, color: Color) -> Label:
	var value: Label = ui._label(caption,px,color,"body")
	value.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	value.position = Vector2(x,y)
	value.size = Vector2(w,32)
	panel.add_child(value)
	return value

# A label with names in it: its tooltip has them in full.
func named(value: Label, full: String) -> void:
	value.tooltip_text = full
	value.mouse_filter = Control.MOUSE_FILTER_PASS

func button(caption: String, box: Rect2, action: Callable) -> Button:
	var item := Button.new()
	item.text = caption
	ui._style_button(item)
	item.add_theme_font_size_override("font_size",16)
	item.position = box.position
	item.size = box.size
	item.pressed.connect(ui.button_activated.emit)
	item.pressed.connect(action)
	panel.add_child(item)
	return item

func sheet(title: String, locked := false) -> Button:
	if panel:
		panel.hide()
		panel.queue_free()
	panel = ColorRect.new()
	panel.color = Color("#071320f5")
	panel.size = Vector2(1280,720)
	add_child(panel)
	label(title,82,82,300,25,ui.MINT)
	var back := button(t("Close","閉じる"),Rect2(1064,78,128,40),close)
	back.disabled = locked
	if not locked: back.grab_focus()
	return back

func draw_page() -> void:
	sheet(open_button.text)
	label(t("Start 3 s earlier","3秒前から再生"),395,82,400,16,ui.MUTED)
	if queued>=0 or loading>=0:
		label(t("Loading…","読込中…"),82,180,880,18,ui.MUTED)
		return
	if marks.is_empty():
		label(t("No highlights","ハイライトなし") if indexed else t("Recorded before highlights were available","ハイライト対応前の記録です"),82,180,880,18,ui.MUTED)
		return
	for head in [[t("Time","時間"),82],[t("Actor","攻撃者"),235],[t("Victim","被弾者"),512],[t("Damage","ダメージ"),759],[t("Follow","追従"),942]]:
		label(head[0],head[1],140,150,15,ui.MUTED)
	for i in range(offset,mini(marks.size(),offset+ROWS)):
		draw_row(i,185+(i-offset)*94)
	label("%d - %d" % [page*512+offset+1,page*512+mini(offset+ROWS,marks.size())],85,592,310,16,ui.MUTED)
	button(t("Previous","前へ"),Rect2(922,588,128,40),move_by.bind(-1)).disabled = page==0 and offset==0
	button(t("Next","次へ"),Rect2(1064,588,128,40),move_by.bind(1)).disabled = not more and offset+ROWS>=marks.size()

func draw_row(index: int, y: int) -> void:
	var m: Dictionary = marks[index]
	button(stamp(int(m.tick)),Rect2(82,y,126,40),choose.bind(m))
	named(label(name_of(m.actor),235,y+4,250,18,ui.INK),name_of(m.actor))
	named(label(name_of(m.victim),512,y+4,235,18,ui.INK),name_of(m.victim))
	label("%.1f"%m.amount,759,y+4,149,18,ui.MINT)
	if m.actor!=null:
		button(t("Actor","攻撃者"),Rect2(942,y,116,40),choose.bind(m,int(m.actor))).name = "FollowMarkA%d"%index
	button(t("Victim","被弾者"),Rect2(1068,y,124,40),choose.bind(m,int(m.victim))).name = "FollowMarkV%d"%index
	if not m.has("bailout"): return
	if m.has("voluntary"):
		label(t("Voluntary exit","自主退出"),235,y+42,250,15,ui.MUTED)
	elif m.has("final"):
		label(t("Last hit","最終打")+"  "+stamp(int(m.final)),235,y+42,245,15,ui.MUTED)
	label(t("Bailout","緊急脱出")+"  "+stamp(int(m.bailout)),512,y+42,217,15,ui.MUTED)
	if m.has("wound"): named(label(t("Wound","傷")+"  "+name_of(m.wound),735,y+42,222,15,ui.MUTED),name_of(m.wound))
	named(label(t("Point","得点")+"  "+name_of(m.scorer),965,y+42,237,15,ui.MUTED),name_of(m.scorer))

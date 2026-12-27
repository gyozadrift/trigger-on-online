# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const City := preload("res://shell/city_walk.gd")
const Bounds := preload("res://shell/replay_bounds.gd")
const Policy := preload("res://shell/request_policy.gd")

var flow
var ui
var active := false
var from_season := false
var rows: Array = []
var cursors := [""]
var next_cursor := ""
var notice := ""
var sharing := {}
var readers: Array = []

func _init(controller) -> void:
	flow = controller
	ui = flow.ui

func clear() -> void:
	active = false
	from_season = false
	cursors = [""]
	next_cursor = ""
	rows.clear()
	notice = ""
	sharing = {}
	readers = []

func t(en: String, ja: String) -> String:
	return flow.menu.t(en,ja)

func title() -> String:
	return t("Recordings","試合記録")

func return_title() -> String:
	return t("Box score","試合結果") if from_season else title()

func clip_notice() -> String:
	return t("Whoever saves a clip keeps the file, even after sharing ends.",
		"共有を解除しても、保存した人の手元に動画ファイルが残ります。")

func back() -> void:
	if from_season:
		refresh()
		return
	if ui.page in ["recordings","recordings_loading"]:
		flow.session.cancel_request()
		clear()
		flow.watch.offer()
	else:
		refresh()

func refresh(message := "") -> void:
	if from_season:
		flow.reset()
		flow.session.season.replay_notice = message
		flow.session.season._box()
		return
	flow.watch.clear()
	flow.session.cancel_request()
	flow._drop_field()
	active = true
	sharing = {}
	readers = []
	notice = message
	_loading("recordings_loading")
	var before: String = cursors.back()
	flow._request("history","/v1/replays"+("?before="+before if before else ""))

func _turn(forward: bool) -> void:
	if forward: cursors.append(next_cursor)
	else: cursors.pop_back()
	refresh()

func _loading(key: String) -> void:
	ui._begin(key)
	ui.rank_sheet(title())
	ui._text(t("Loading…","読み込み中…"),132,300,1016,64,24,ui.MUTED,"body",HORIZONTAL_ALIGNMENT_CENTER)
	ui._button("Back",Rect2(132,604,150,43),back).grab_focus()

func _clock(ticks: int) -> String:
	var seconds := floori(ticks/60.0)
	return "%d:%02d" % [floori(seconds/60.0),seconds%60]

func _list() -> void:
	ui._begin("recordings")
	ui.rank_sheet(title())
	if not notice.is_empty():
		ui._text(notice,420,75,728,61,17,ui.MINT,"body",HORIZONTAL_ALIGNMENT_RIGHT,true)
	if rows.is_empty():
		ui._text(t("No recordings available","視聴できる記録はありません"),132,300,1016,64,23,ui.MUTED,"body",HORIZONTAL_ALIGNMENT_CENTER)
	var focus: Button
	for i in rows.size():
		var row: Dictionary = rows[i]
		var names: Array = flow._field_names(row.map_id)
		var field: String = ui.tr(names[0]) if names.size()==3 else row.map_id
		var conditions := "   /   ".join([ui.tr(names[1]),ui.tr(names[2])]) if names.size()==3 else ""
		var y := 153+71*i
		var mode := t("Rank War","ランク戦")
		if row.mode=="field-practice": mode = t("Practice","訓練")
		if row.mode=="exhibition": mode = t("Exhibition","エキシビション")
		if row.mode=="seasonal": mode = t("Seasonal","シーズン戦")
		ui._text(mode,132,y,169,60,20,ui.MINT,"display")
		ui._text(field,308,y,233,32,21,ui.INK,"display")
		ui._text(conditions,308,y+31,233,27,16,ui.MUTED)
		var expires := Time.get_datetime_string_from_unix_time(int(row.expires_at),true).left(16)
		ui._text(t("Expires","視聴期限"),551,y,207,29,15,ui.MUTED)
		ui._text(expires+" UTC",551,y+27,207,30,16,ui.INK,"mono")
		if row.status=="ready":
			ui._text(_clock(int(row.terminal_tick)),766,y,75,60,19,ui.INK,"mono",HORIZONTAL_ALIGNMENT_RIGHT)
			if row.get("can_share",false):
				ui._button(t("Share","共有"),Rect2(865,y+9,128,43),_manage.bind(row))
			var play: Button = ui._button(t("Play","再生"),Rect2(1006,y+9,142,43),_open.bind(row.fixture))
			play.name = "RecordingPlay%d" % i
			if not focus: focus = play
		else:
			var state := t("Void","無効") if row.status=="void" else t("Pending","準備中")
			ui._text(state,993,y,155,60,19,ui.MUTED,"body",HORIZONTAL_ALIGNMENT_CENTER).name = "RecordingState%d" % i
		if i < rows.size()-1: ui._rect(132,y+65,1016,1,ui.LINE)
	ui._button("Back",Rect2(132,604,150,43),back)
	var reload: Button = ui._button(t("Refresh","更新"),Rect2(300,604,163,43),refresh)
	ui._text(t("Kept for 24 hours","保存期間は24時間です"),481,604,291,43,16,ui.MUTED)
	if cursors.size()>1: ui._button(t("Previous","前へ"),Rect2(790,604,165,43),_turn.bind(false))
	if not next_cursor.is_empty(): ui._button(t("Next","次へ"),Rect2(978,604,170,43),_turn.bind(true))
	(focus if focus else reload).grab_focus()

func _manage(row: Dictionary) -> void:
	sharing = row
	readers = []
	_share_request()

func _share_request(body: Variant = null) -> void:
	_loading("recording_loading")
	flow._request("shares","/v1/replays/"+sharing.fixture+"/shares",body)

func _sharing(message := "") -> void:
	ui._begin("recording_shares")
	ui.rank_sheet(t("Share recording","記録の共有"))
	var names: Array = flow._field_names(sharing.map_id)
	var field: String = ui.tr(names[0]) if names.size()==3 else sharing.map_id
	var expires := Time.get_datetime_string_from_unix_time(int(sharing.expires_at),true).left(16)
	ui._text(field+"   /   "+_clock(int(sharing.terminal_tick)),665,76,483,30,20,ui.INK,"display",HORIZONTAL_ALIGNMENT_RIGHT)
	ui._text(t("Expires  ","視聴期限  ")+expires+" UTC",665,106,483,26,16,ui.MUTED,"body",HORIZONTAL_ALIGNMENT_RIGHT)
	var edit := LineEdit.new()
	edit.name = "SharePlayer"
	edit.placeholder_text = t("Player ID","プレイヤーID")
	edit.accessibility_name = edit.placeholder_text
	edit.max_length = 64
	edit.add_theme_font_size_override("font_size",18)
	edit.add_theme_stylebox_override("normal",ui._style(ui.PANEL,ui.LINE))
	edit.add_theme_stylebox_override("focus",ui._style(ui.PANEL,ui.MINT))
	ui._place(edit,Rect2(132,164,420,44))
	var grant: Button = ui._button(t("Grant access","共有する"),Rect2(564,164,178,44),
		func(): _share_request({"action":"grant","player":edit.text.strip_edges()}),true)
	grant.disabled = true
	edit.text_changed.connect(func(value: String): grant.disabled = value.strip_edges().is_empty())
	edit.text_submitted.connect(func(_value: String):
		if not grant.disabled: grant.pressed.emit())
	ui._text(message,762,159,386,54,16,ui.MINT,"body",HORIZONTAL_ALIGNMENT_RIGHT,true)
	ui._text(clip_notice(),132,559,1016,33,16,ui.MUTED)
	if readers.is_empty():
		ui._text(t("Only participants can watch","現在は参加者のみ視聴できます"),132,312,1016,64,22,ui.MUTED,"body",HORIZONTAL_ALIGNMENT_CENTER)
	for i in readers.size():
		var x := 132+floori(i/4.0)*532
		var y := 249+i%4*78
		var player: String = readers[i]
		ui._rect(x,y,484,68,ui.PANEL)
		ui._trim_label(ui._text(player,x+18,y,303,68,20,ui.INK),303)
		ui._button(t("Revoke","共有を解除"),Rect2(x+333,y+13,136,42),_share_request.bind({"action":"revoke","player":player}))
	ui._button("Back",Rect2(132,604,150,43),back)
	ui._button(t("Refresh","更新"),Rect2(300,604,163,43),_share_request)
	edit.grab_focus()

func _shares_reply(ok: bool, code: int, reply: Variant) -> void:
	if ok and reply.get("players") is Array and reply.players.size()<=8:
		readers = reply.players
		_sharing()
		return
	var reason: String = reply.get("error","") if reply is Dictionary else ""
	match reason:
		"already_participating": _sharing(t("Already a participant","参加者には共有済みです"))
		"player_unavailable": _sharing(t("Check the Player ID and sign-in status","プレイヤーIDとログイン状況を確認してください"))
		"share_limit": _sharing(t("Sharing limit reached","共有の上限に達しました"))
		"recording_full": _sharing(t("No space for another share","共有に必要な空き容量がありません"))
		_: refresh(refusal(code,reply) if code in [403,404] or Policy.daily_traffic(code,reply) else t("Couldn't confirm access. Reopen Share.","共有状況を確認できません。共有画面を開き直してください。"))

func _open(fixture: String) -> void:
	flow.result_fixture = fixture
	_loading("recording_loading")
	flow._request("recording","/v1/replays/"+fixture)

static func _hash(value: Variant) -> bool:
	return value is String and value.length()==64 and value.is_valid_hex_number() and value==value.to_lower()

# The authenticated service checks the journal seal and separate result.
# Bind each response to this fixture, position and exact sealed byte range.
static func indexed(record: Dictionary, fixture: String) -> bool:
	if not Bounds.manifest(record): return false
	if record.get("fixture")!=fixture or not _hash(record.get("seal_sha256")): return false
	if not record.get("chunks") is Array or record.chunks.is_empty(): return false
	if not record.get("terminal_tick") is float or record.terminal_tick!=floor(record.terminal_tick): return false
	var previous := 0
	for i in record.chunks.size():
		var part: Variant = record.chunks[i]
		if not part is Dictionary or part.get("index")!=i or not _hash(part.get("sha256")): return false
		if not part.get("first_tick") is float or not part.get("last_tick") is float: return false
		if part.first_tick!=floor(part.first_tick) or part.last_tick!=floor(part.last_tick): return false
		if part.first_tick<=previous or part.last_tick<part.first_tick or part.last_tick>record.terminal_tick: return false
		previous = int(part.last_tick)
	if record.get("mode")=="field-practice":
		return not record.has("official_result") and record.terminal_tick-previous<6
	var result: Variant = record.get("official_result")
	return previous==record.terminal_tick and result is Dictionary and result.get("fixture")==fixture \
		and result.get("terminal_tick")==previous and result.get("replay_seal_sha256")==record.seal_sha256

static func read_chunk(bytes: PackedByteArray, record: Dictionary, index: int) -> Variant:
	var reply := bounded_chunk(bytes,record,index)
	return null if reply.has("error") else reply

static func read_manifest(bytes: PackedByteArray) -> Dictionary:
	var error := Bounds.wire(bytes,"manifest")
	if not error.is_empty(): return {"error":error}
	var reply: Variant = JSON.parse_string(bytes.get_string_from_utf8())
	if not reply is Dictionary: return {"error":"manifest_invalid"}
	if reply.get("format")!="city-walk-v1":
		return {"error":"format_unavailable","format":str(reply.get("format","?")).left(40)}
	if reply.has("playback") or reply.has("practice_events") or not Bounds.manifest(reply):
		return {"error":"manifest_invalid"}
	if not _hash(reply.get("field_pack_sha256")) or not _hash(reply.get("content_sha256")):
		return {"error":"manifest_invalid"}
	return reply

static func bounded_chunk(bytes: PackedByteArray, record: Dictionary, index: int) -> Dictionary:
	if bytes.size()>Bounds.BYTES.chunk: return {"error":"chunk_large"}
	if index<0 or index>=record.get("chunks",[]).size(): return {"error":"chunk_invalid"}
	var part: Dictionary = record.chunks[index]
	if part.index!=index: return {"error":"chunk_invalid"}
	var prefix := '{"fixture":"%s","frames":' % record.fixture
	var suffix := ',"index":%d,"sha256":"%s"}' % [index,part.sha256]
	if bytes.size()<=prefix.length()+suffix.length(): return {"error":"chunk_invalid"}
	if bytes.slice(0,prefix.length())!=prefix.to_ascii_buffer() or bytes.slice(-suffix.length())!=suffix.to_ascii_buffer(): return {"error":"chunk_invalid"}
	var body := bytes.slice(prefix.length(),bytes.size()-suffix.length())
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(body)
	if hash.finish().hex_encode()!=part.sha256: return {"error":"chunk_invalid"}
	var error := Bounds.wire(body,"chunk")
	if not error.is_empty(): return {"error":error}
	var frames: Variant = JSON.parse_string(body.get_string_from_ascii())
	if not frames is Array or frames.is_empty() or frames.size()>30: return {"error":"chunk_invalid"}
	var last: int = part.first_tick-1
	var changes := 0
	var teams := Bounds.team_count(record)
	for frame in frames:
		error = Bounds.frame_error(frame)
		if not error.is_empty(): return {"error":error}
		if frame.fighters.size()!=record.teams.size() or frame.tick<=last: return {"error":"frame_invalid"}
		if not Bounds.score(frame,teams,record.terminal_tick):
			return {"error":"frame_invalid"}
		changes += frame.get("world",[]).size()
		last = int(frame.tick)
	if changes!=part.get("world",0): return {"error":"world_invalid"}
	if frames[0].tick!=part.first_tick or last!=part.last_tick: return {"error":"chunk_invalid"}
	return {"frames":frames}

# The field pack of 0.1.0 and 0.1.1. 0.2.0's differs from it only in art and sound, so a recording under either plays.
# The service goes on naming this one, because the older games play no other.
const FIRST_PACK := "db2d80c4bd33bba58b8cd789049519b4896e47b594c461945557b479886d26ad"

static func compatible(record: Dictionary, pack: String, content: String) -> bool:
	return record.get("format")=="city-walk-v1" and record.get("status")=="ready" \
		and pack.length()==64 and record.get("field_pack_sha256") in [pack,FIRST_PACK] \
		and content.length()==64 and record.get("content_sha256")==content

static func follow_seat(record: Dictionary) -> int:
	for i in record.teams.size():
		var row: Dictionary = record.teams[i]
		if row.seat==record.you or row.get("team","")==str(record.you).replace("operator-","squad-"): return i
	return 0

func missing(record: Dictionary) -> String:
	var pin := str(record.get("field_pack_sha256","")).left(12)
	return t("Field pack unavailable for %s  %s","対応フィールドがありません  %s  %s") % [record.map_id,pin]

func installed(record: Dictionary) -> bool:
	var slug := str(record.map_id).get_slice(".",0)
	if slug not in City.FIELDS or flow._field_names(record.map_id).size()!=3: return false
	var pack := FileAccess.get_file_as_string("res://shell/city_walk.sha256").strip_edges()
	var path := OS.get_executable_path().get_base_dir().path_join("fields/"+slug+".json")
	return compatible(record,pack,FileAccess.get_sha256(path)) and City.installed(slug)

func completed(action: String, result: int, code: int, reply: Variant) -> void:
	if not active: return
	var ok := result==HTTPRequest.RESULT_SUCCESS and code==200 and reply is Dictionary
	if action=="rank_shares":
		_shares_reply(ok,code,reply)
		return
	if action=="rank_history":
		rows = []
		next_cursor = ""
		if ok and reply.get("fixtures") is Array:
			rows = reply.fixtures
			next_cursor = reply.get("next","")
		else:
			notice = t("Couldn't load recordings. Refresh to retry.","記録の取得に失敗しました。再読み込みしてください。")
		_list()
		return
	if not ok or not indexed(reply,flow.result_fixture):
		refresh(refusal(code,reply))
		return
	if not installed(reply):
		if from_season:
			refresh(missing(reply))
			return
		notice = missing(reply)
		flow.result_fixture = ""
		_list()
		return
	flow.sealed = reply
	mount_field(reply)
	flow._open_replay()

# A sealed recording can also arrive after losing the connection during
# the initial transfer. In that case there is no playable field to reuse.
func mount_field(reply: Dictionary) -> void:
	var field := City.new()
	field.name = "CityWalk"
	field.fonts = [ui.display_font,ui.regular_font,ui.mono_font]
	field.emblems.account = ui.account
	field.graphics = ui.graphics
	field.map_id = reply.map_id
	field.desk_fields = flow._field_names(reply.map_id)
	field.practice = reply.mode=="field-practice"
	field.bodyless = true
	field.seat = follow_seat(reply)
	field.seal_roster(reply.teams,ui.language)
	if not active:
		# A participant can reach standings before the field finished loading.
		field.desk_team = int(field.teams[field.seat])
		field.operating = str(reply.you).begins_with("operator-")
	field.replay_chunk_needed.connect(flow._replay_chunk)
	flow.field = field
	ui.field_scene = field
	ui.stage.add_child(field)

func refusal(code: int, reply: Variant) -> String:
	if Policy.daily_traffic(code,reply): return tr(Policy.DAILY_TRAFFIC)
	if reply is Dictionary and reply.get("error") is String:
		var reason: String = reply.error
		if reason=="format_unavailable": return t("Unsupported recording format  %s","未対応の記録形式  %s")%reply.format
		if reason=="pack_unavailable": return missing(reply)
		var name := reason.get_slice("_",0)
		var labels := {"manifest":t("Recording index","記録の索引"),"chunk":t("Recording segment","記録の区間"),
			"world":t("Field change","地形の変化"),"effect":t("Effect","エフェクト"),"frame":t("Recorded pose","記録された姿勢")}
		if labels.has(name):
			match reason.get_slice("_",1):
				"large": return labels[name]+t(" too large","が大きすぎます")
				"depth": return labels[name]+t(" nested too deeply","の階層が深すぎます")
				"invalid": return t("Invalid ","不正な")+labels[name]
	if code==409 and reply is Dictionary and reply.get("error")=="void":
		return t("Recording void","記録は無効です")
	if code==200: return t("Recording damaged","記録が破損しています")
	if code in [403,404] and flow.sealed.get("you")=="viewer" and flow.sealed.get("mode") in ["ordinary","exhibition"]:
		return t("Sharing ended or recording expired","共有が解除されたか、視聴期限が切れました")
	if code==403 or code==404: return t("Recording access denied or expired","視聴権限がないか、視聴期限が切れています")
	return t("Recording unavailable","記録を視聴できません")

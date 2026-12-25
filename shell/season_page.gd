# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted
# The season and the actions available to this account come from one signed-in read.
const PATH := "/v1/season"
const Policy := preload("res://shell/request_policy.gd")
const Emblem := preload("res://shell/emblem.gd")
const PER_PAGE := 3
var _session: WeakRef
var session:
	get: return _session.get_ref()
var ui:
	get: return session.ui

var data := {}
var selected_season := ""
var message := ""
var selected := 0
var first := 0
var round_index := 0
var cursors := [""]
var _tips: Theme
var submission := {}
var draw_offset := 0
var fixtures := []
var results := {}
var scores := {}
var replay_notice := ""
var table_offset := 0
var result_offset := 0
var box_origin := -1
var show_table := false
var retry_read := Callable()

func _init(controller: Node) -> void:
	_session = weakref(controller)

func reset() -> void:
	data = {}
	selected_season = ""
	submission = {}
	cursors = [""]
	draw_offset = 0
	fixtures = []
	message = ""
	first = 0
	selected = 0
	round_index = 0
	results = {}
	scores = {}
	table_offset = 0
	result_offset = 0
	box_origin = -1
	show_table = false
	retry_read = Callable()

func enter(standings := false, id := "") -> void:
	if session.busy or ui.account.state != "ready": return
	session.account_id = ui.account.account_id
	reset()
	selected_season = id
	show_table = standings
	_read()

func back() -> void:
	if session.busy: session.cancel_request()
	if ui.page == "season_box":
		if box_origin >= 0: _schedule(box_origin)
		else: _table()
	elif ui.page == "season_notices":
		_table()
	elif ui.page == "season_table" or (ui.page in ["season_loading","season_offline"] and data.has("season") and data.season):
		show_table = false
		_home()
	elif ui.page == "season_schedule":
		_draw(draw_offset)
	elif ui.page == "season_policy":
		_terms()
	elif ui.page in ["season_terms", "season_confirm", "season_draw"]:
		_home()
	else:
		session.leave(false, "Season")

func _t(en: String, ja: String) -> String:
	return ja if ui.language == "ja" else en

func _date(at: int) -> String:
	return Time.get_datetime_string_from_unix_time(at, true)

func _name(row: Dictionary) -> String:
	return row.names[1 if ui.language == "ja" else 0]

func _person(row: Dictionary) -> String:
	return row.recruit_name_ja if ui.language == "ja" else row.recruit_name_en

func _role(row: Dictionary) -> String:
	return _t("Operator", "オペレーター") if row.role == "operator" else _t("Fighter", "戦闘員")

func _button(key: String, caption: String, box: Rect2, callback: Callable, primary := false) -> Button:
	var b: Button = ui._button(caption, box, callback, primary)
	b.name = "Season" + key
	return b

func _sheet(page: String, title: String) -> void:
	ui._begin("season_" + page)
	ui.rank_sheet(title)
	_button("Back", ui.tr("Back"), Rect2(132,602,132,44), back).grab_focus()

func _label(value: String, x: int, y: int, w: int, size := 20, highlighted := false) -> Label:
	var cell: Label = ui._text(value, x, y, w, 34, size, ui.MINT if highlighted else ui.INK)
	cell.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	cell.mouse_filter = Control.MOUSE_FILTER_PASS
	cell.tooltip_text = value
	cell.theme = _tip_theme()
	return ui._trim_label(cell, w)

# A full name told over the result lines beside it: the default tooltip lets them show through.
func _tip_theme() -> Theme:
	if _tips == null:
		_tips = Theme.new()
		_tips.set_stylebox("panel", "TooltipPanel", ui._style(ui.NAVY, ui.LINE))
	return _tips

func _wait() -> void:
	_sheet("loading", _t("Rank War Season", "ランク戦シーズン"))
	ui._text(_t("Connecting…", "通信中…"),132,165,810,52,21,ui.MUTED)

func _read() -> void:
	retry_read = _read
	_wait()
	var suffix := "" if selected_season.is_empty() else "/" + selected_season
	if cursors.size() > 1:
		suffix = "/" + str(data.season.id)
		if not str(cursors.back()).is_empty(): suffix += "?after=" + str(cursors.back())
	session._request("season_page", PATH + suffix, HTTPClient.METHOD_GET)

func _refresh() -> void:
	# Follow a new registration from the current season. Keep an explicitly
	# older season selected when rereading its standings.
	enter(false, selected_season if not data.get("next_season","").is_empty() else "")

func completed(action: String, result: int, code: int, reply: Variant) -> void:
	if action == "season_manifest":
		var reader = session.rooms.recordings
		if code == 404:
			replay_notice = _t("Replay expired", "再生期限切れ")
		elif result != HTTPRequest.RESULT_SUCCESS or code != 200 or not reply is Dictionary or not reader.indexed(reply,scores.recording) or reply.get("mode") != "seasonal":
			replay_notice = reader.refusal(code,reply)
		elif not reader.installed(reply):
			replay_notice = reader.missing(reply)
		else:
			replay_notice = ""
		_box()
		return
	if result != HTTPRequest.RESULT_SUCCESS or not reply is Dictionary or code >= 500:
		_sheet("offline", _t("Season", "シーズン"))
		ui._text(_t("Couldn't reach the season service.", "シーズン情報を取得できませんでした。"),132,176,865,60,21)
		_button("Retry", ui.tr("Retry"), Rect2(926,602,222,44), _submit if action == "season_change" else retry_read, true)
		return
	if action == "season_standings":
		if code == 200 and reply.get("standings") is Array:
			results = reply
			_table()
		else:
			message = _t("Standings unavailable.", "順位を取得できません。")
			_home()
		return
	if action == "season_box":
		if code == 200 and reply.get("squads") is Array:
			scores = reply
			session._request("season_manifest","/v1/replays/"+scores.recording,HTTPClient.METHOD_GET)
		else:
			message = _t("Result unavailable. Refresh the season.", "試合結果がありません。更新してください。")
			_home()
		return
	if action == "season_change":
		var choice: Dictionary = data.choices[selected]
		reset()
		if code == 200:
			match choice.action:
				"take-back": message = _t("Entry taken back.", "参加申請を取り消しました。")
				"withdraw-entry": message = _t("Squad withdrawn.", "棄権しました。")
				_: message = _t("Role confirmed.", "役割を確定しました。")
		else:
			match reply.get("error", ""):
				"signup_closed": message = _t("Registration has closed.", "受付は終了しました。")
				"season_full": message = _t("No squad places remain.", "参加枠が埋まりました。")
				"already_entered": message = _t("You already confirmed a role.", "すでに参加を確定しています。")
				_: message = _t("Entry changed. Check your squad.", "登録内容が変わりました。部隊を確認してください。")
		_read()
		return
	if code != 200 or not reply.has("season"):
		reset()
		message = _t("Season unavailable.", "シーズン情報を表示できません。")
		if Policy.daily_traffic(code,reply): message = ui.tr(Policy.DAILY_TRAFFIC)
	else:
		data = reply
		selected = 0
		if first >= data.get("entries", []).size(): first = 0
	if show_table and data.get("season"):
		show_table = false
		_standings()
	else:
		_home()

func _home() -> void:
	_sheet("home", _t("Rank War Season", "ランク戦シーズン"))
	_button("Refresh", _t("Refresh", "更新"), Rect2(998,84,150,42), _refresh)
	ui._text(message,280,600,362,48,16,ui.MINT,"body",HORIZONTAL_ALIGNMENT_LEFT,true)
	if not data.get("season"):
		ui._text(_t("No season announced.", "シーズンの予定はありません。"),132,173,810,52,21,ui.MUTED)
		return
	if not data.previous_season.is_empty():
		_button("Older",_t("Previous season","前のシーズン"),Rect2(572,84,198,42),enter.bind(false,data.previous_season))
	if not data.next_season.is_empty():
		_button("Newer",_t("Next season","次のシーズン"),Rect2(782,84,198,42),enter.bind(false,data.next_season))
	var terms: Dictionary = data.season.terms
	var state: String = data.season.state
	var heading: String = {"signup":_t("Registration", "参加受付中"), "active":_t("Registration closed", "受付終了"),
		"withdrawn":_t("Season withdrawn", "開催中止"), "closed_early":_t("Closed early", "早期終了"),
		"closed":_t("Final", "終了")}[state]
	ui._rect(132,170,352,390,ui.SURFACE)
	_label(heading,151,184,320,24,true)
	_label(_t("Signup deadline · UTC", "受付締切 · UTC"),151,226,315,16)
	_label(_date(terms.signup),151,253,315,21)
	_button("Terms",_t("Rules & schedule", "規定・日程"),Rect2(151,301,314,40),_terms)
	ui._rect(151,362,314,1,ui.LINE)
	_options()
	_label(_t("Entries", "参加部隊"),518,163,205,25)
	_label(_t("%d / %d ready", "%d / %d 部隊確定") % [data.places,terms.squad_limit],752,163,220,18,true)
	_list()
	if not data.get("opening", []).is_empty():
		_button("Standings",_t("Standings","順位・試合結果"),Rect2(650,602,214,44),_standings)
		_button("Draw",_t("Draw & fixtures", "開幕順位・対戦日程"),Rect2(879,602,269,44),_draw,true)

func _options() -> void:
	if data.choices.is_empty():
		var hint := _t("A captain can enter a squad with a fighter and an Operator on separate accounts.",
			"隊長が申請できます。戦闘員とオペレーターは別々のアカウントが必要です。")
		if not data.mine.is_empty(): hint = _t("Your role is confirmed.", "参加を確定しました。")
		elif data.season.state != "signup": hint = _t("See the published schedule.", "日程をご確認ください。")
		ui._text(hint,151,380,311,140,18,ui.MUTED,"body",HORIZONTAL_ALIGNMENT_LEFT,true)
		return
	var choice: Dictionary = data.choices[selected]
	_label(_name(choice),151,374,314,21,true)
	_label(_role(choice) + " · " + _person(choice),151,406,314,17)
	if data.choices.size() > 1:
		_button("Cycle", _t("Switch", "切替") + "   %d / %d" % [selected+1,data.choices.size()],Rect2(151,448,314,35),_cycle)
	_button("Action",_verb(choice),Rect2(151,497,314,46),_confirm,choice.action in ["enter", "confirm"])

func _verb(choice: Dictionary) -> String:
	match choice.action:
		"enter": return _t("Enter squad", "参加を申請")
		"confirm": return _t("Confirm role", "参加を確定")
		"withdraw-entry": return _t("Withdraw squad", "シーズンを棄権")
		_: return _t("Take back entry", "申請を取り消す")

func _cycle() -> void:
	selected = (selected + 1) % data.choices.size()
	_home()
	ui.stage.get_node("SeasonCycle").grab_focus()

func _list() -> void:
	if data.entries.is_empty():
		ui._text(_t("No entries yet.", "参加部隊はありません。"),518,224,590,50,20,ui.MUTED)
	var end := mini(first + PER_PAGE, data.entries.size())
	if first > 0 or cursors.size() > 1:
		_button("Previous", "‹", Rect2(1038,161,49,38), _turn.bind(-1))
	if end < data.entries.size() or not data.next.is_empty():
		_button("Next", "›", Rect2(1099,161,49,38), _turn.bind(1))
	for i in range(first, end):
		var entry: Dictionary = data.entries[i]
		var y := 211 + (i - first) * 120
		ui._rect(518,y,630,1,ui.LINE)
		var mine: bool = entry.id == data.mine
		var status: String = {"pending":_t("Pending", "確認待ち"), "ready":_t("Ready", "参加確定"),
			"withdrawn":_t("Withdrawn", "棄権"), "incomplete":_t("Incomplete", "未成立"), "released":_t("Season withdrawn", "開催中止")}[entry.status]
		_label(_name(entry),518,y+6,418,22,mine)
		_label(status,946,y+6,202,18,entry.status == "ready").horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		var fighters := PackedStringArray()
		var desk := ""
		for member in entry.members:
			if member.role == "operator": desk = _person(member)
			else: fighters.append(_person(member))
		_label(_t("Fighters", "戦闘員"),518,y+41,118,16)
		_label(_t("Operator", "オペレーター"),518,y+72,118,16)
		_label("  /  ".join(fighters) if fighters.size() else "-",640,y+41,508,17)
		_label(desk if desk else "-",640,y+72,508,17)

func _turn(direction: int) -> void:
	first += direction * PER_PAGE
	if first < 0:
		cursors.pop_back()
		first = 30 # Last three-row slice of a full 32-entry service page.
		_read()
	elif first >= data.entries.size():
		cursors.append(data.next)
		first = 0
		_read()
	else:
		_home()

func _confirm() -> void:
	var choice: Dictionary = data.choices[selected]
	_sheet("confirm",_verb(choice))
	_label(_name(choice),134,181,1006,28,true)
	var taking: bool = choice.action in ["take-back", "withdraw-entry"]
	var notice: String
	if choice.action == "withdraw-entry":
		notice = _t("Your squad will leave the season and lose its placement. Previous results and locked lineups stay. You cannot undo this.", "部隊はシーズンを棄権し、順位がつかなくなります。過去の結果と確定済みの出場者は変わりません。取り消すことはできません。")
	elif taking:
		notice = _t("This releases your place and clears every member's confirmation.", "参加枠を解放し、部隊全員の参加確定を取り消します。")
	else:
		_label(_role(choice) + " · " + _person(choice),134,230,1006,21)
		notice = data.notice[ui.language]
	ui._rect(132,299,1016,202,ui.SURFACE)
	ui._text(notice,162,315,954,168,22,ui.INK,"body",HORIZONTAL_ALIGNMENT_LEFT,true)
	submission = {"request_id":Crypto.new().generate_random_bytes(16).hex_encode(),
		"squad_id":choice.squad_id,"revision":int(choice.revision),"entry":choice.entry}
	if not taking:
		submission.merge({"recruit_id":choice.recruit_id,"role":choice.role,"terms_id":data.notice.id})
	_button("Accept", _verb(choice) if taking else _t("Agree & confirm", "同意して確定"),Rect2(885,602,263,44),_submit,true)

func _submit() -> void:
	_wait()
	session._request("season_change",PATH + "/" + data.season.id + "/" + data.choices[selected].action,HTTPClient.METHOD_POST,submission)

func _terms() -> void:
	_sheet("terms",_t("Rules & schedule", "規定・日程"))
	var terms: Dictionary = data.season.terms
	_button("Policy",_t("Competition rules", "大会規定"),Rect2(836,84,312,42),_policy)
	_label(_t("Signup deadline · UTC", "受付締切 · UTC"),132,160,300,17,true)
	_label(_date(terms.signup),132,191,300)
	_label(_t("Season ends · UTC", "シーズン終了 · UTC"),493,160,300,17,true)
	_label(_date(terms.closes),493,191,300)
	_label(_t("Scoring", "得点規定"),855,160,293,17,true)
	_label(terms.scoring,855,191,293,18)
	ui._rect(132,246,1016,119,ui.SURFACE)
	_label(_t("Up to %d squads   /   %d fighters per squad   /   Withdrawn after %d no-shows",
		"上限 %d 部隊　／　各部隊の出撃上限 %d 人　／　欠場 %d 回で棄権") % [terms.squad_limit,terms.fighters,terms.no_shows],151,259,968,19)
	_label(_t("Enemy defeat +1    ·    Friendly defeat -1    ·    Last squad standing +2",
		"敵撃破 +1　　味方撃破 -1　　生存点 +2"),151,307,968,18)
	_label(_t("Rounds · UTC", "試合日程 · UTC"),132,381,255,21,true)
	_label(_t("Fixture window", "試合受付"),453,381,305,18)
	_label(_t("Makeup window", "再試合受付"),828,381,320,18)
	for i in range(round_index,mini(round_index+2,terms.rounds.size())):
		var window: Array = terms.rounds[i]
		var y := 422 + 76 * (i - round_index)
		ui._rect(132,y,1016,1,ui.LINE)
		_label(_t("Round %d", "第%d戦") % (i+1),132,y+19,245,20)
		for j in 2:
			_label(_date(window[2*j]),453+375*j,y+4,320,18)
			_label(_date(window[2*j+1]),453+375*j,y+34,320,18)
	if round_index > 0:
		_button("Previous",_t("Previous", "前へ"),Rect2(784,602,175,44),_rounds.bind(-2))
	if round_index + 2 < terms.rounds.size():
		_button("Next",_t("Next", "次へ"),Rect2(973,602,175,44),_rounds.bind(2))

func _rounds(delta: int) -> void:
	round_index += delta
	_terms()

func _policy() -> void:
	_sheet("policy",_t("Competition rules", "大会規定"))
	var terms: Dictionary = data.season.terms
	_label(_t("Draw & byes", "組み合わせと休み"),132,153,998,20,true)
	ui._text(terms.pairing[ui.language],132,189,1016,162,17,ui.INK,"body",HORIZONTAL_ALIGNMENT_LEFT,true)
	ui._rect(132,363,1016,1,ui.LINE)
	_label(_t("Check-in & withdrawals", "受付と棄権"),132,374,998,20,true)
	ui._text(terms.windows[ui.language],132,410,1016,166,17,ui.INK,"body",HORIZONTAL_ALIGNMENT_LEFT,true)

func _entry_name(entry: String) -> String:
	for row in data.opening:
		if row.entry == entry: return _name(row)
	return ""

func _draw(offset := 0) -> void:
	draw_offset = offset
	_sheet("draw",_t("Opening draw", "開幕順位"))
	var columns := [_t("Seed", "順位"),_t("Squad", "部隊"),_t("Prior rank", "前季の順位"),_t("Bonus", "初期点"),_t("Lot", "抽選順")]
	var positions := [140,242,692,901,1056]
	for i in columns.size():
		_label(columns[i],positions[i],163,182,17,true)
	for i in range(offset,mini(offset+7,data.opening.size())):
		var row: Dictionary = data.opening[i]
		var y := 210 + (i-offset)*52
		var mine: bool = row.entry == data.mine
		if mine: ui._rect(132,y,1016,51,ui.SURFACE)
		ui._rect(132,y,1016,1,ui.LINE)
		_label("%02d" % row.seed,140,y+8,92,21,mine)
		_label(_name(row),242,y+8,428,21,mine)
		_label(_t("New", "新規") if row.claim == null else "#%d" % row.claim,692,y+8,206,19)
		_label("+%d" % row.bonus,901,y+8,133,21,true)
		_label("%d" % row.draw,1056,y+8,77,18)
	if offset > 0:
		_button("Previous",_t("Previous", "前へ"),Rect2(320,602,144,44),_draw.bind(offset-7))
	if offset + 7 < data.opening.size():
		_button("Next",_t("Next", "次へ"),Rect2(477,602,144,44),_draw.bind(offset+7))
	if not data.schedule.any(func(b: Dictionary): return not b.fixtures.is_empty()):
		_label(_t("Waiting for three squads", "3部隊未満のため保留"),738,605,410,19,true)
	else:
		_button("Schedule",_t("Fixtures & byes", "対戦日程"),Rect2(850,602,298,44),_my_fixture,true)

func _my_fixture() -> void:
	fixtures = []
	for block in data.schedule:
		for game in block.fixtures:
			fixtures.append({"game":game,"block":block})
	var preferred := 0
	for i in fixtures.size():
		var game: Dictionary = fixtures[i].game
		if game.id in data.locked_rooms:
			preferred = i
			break
		if data.mine in game.entries:
			preferred = i
			if game.state in ["scheduled","open","waiting","makeup"]: break
	_schedule(preferred)

func _schedule(index: int) -> void:
	var game: Dictionary = fixtures[index].game
	var block: Dictionary = fixtures[index].block
	_sheet("schedule",_t("Fixtures & byes", "対戦日程"))
	var group := 0
	for i in block.groups.size():
		if game.entries[0] in block.groups[i]:
			group = i
			break
	var round_title := _t("Round %d   /   Group %d", "第%d戦　／　第%dグループ") % [game.round,group+1]
	_label(round_title,132,166,505,24,true)
	var status: String = {"scheduled":_t("Scheduled", "予定"), "open":_t("Check-in", "受付中"),
		"waiting":_t("Awaiting makeup", "再試合待ち"), "makeup":_t("Makeup", "再試合受付中"),
		"locked":_t("Locked", "出場確定"), "applied":_t("Final", "確定"), "void":_t("Void", "無効")}[game.state]
	_label(status,683,166,465,21,true).horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ui._rect(132,218,538,265,ui.SURFACE)
	for i in game.entries.size():
		var entry: String = game.entries[i]
		var y: int = 235 + 59*i
		_label(_entry_name(entry),154,y,400,22,entry == data.locked_rooms.get(game.id,data.mine))
		if entry == game.chooser:
			_label(_t("Picks field", "選択権"),551,y,113,16,true)
	for i in 2:
		var y := 216 + i*135
		_label(_t("Check-in · UTC", "受付 · UTC") if i == 0 else _t("Makeup · UTC", "再試合 · UTC"),712,y,430,19,true)
		_label(_t("From", "開始"),712,y+39,86,17)
		_label(_date(game.windows[2*i]),803,y+39,329,20)
		_label(_t("Until", "締切"),712,y+76,86,17)
		_label(_date(game.windows[2*i+1]),803,y+76,329,20)
	for bye in block.byes:
		if bye.round == game.round:
			_label(_t("Bye · 0 points", "休み・0点"),132,516,203,19,bye.entry == data.mine)
			_label(_entry_name(bye.entry),351,516,523,21,bye.entry == data.mine)
	_label("%d / %d" % [index+1,fixtures.size()],941,516,206,18).horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	if fixtures.size() > 1:
		_button("Previous",_t("Previous", "前へ"),Rect2(841,602,147,44),_schedule.bind(posmod(index-1,fixtures.size())))
		_button("Next",_t("Next", "次へ"),Rect2(1001,602,147,44),_schedule.bind((index+1)%fixtures.size()))
	if not data.mine.is_empty() or not data.locked_rooms.is_empty():
		_button("Mine",_t("My fixture", "自分の試合"),Rect2(285,602,183,44),_my_fixture)
		if game.id in data.locked_rooms or (data.mine in game.entries and game.state in ["open","makeup"]):
			_button("Room",_t("Open room","試合室へ"),Rect2(487,602,234,44),session.rooms.open_season.bind(game, data.season.id),true)
	if game.state == "applied":
		_button("Box",_t("Box score","試合結果"),Rect2(487,602,234,44),_read_box.bind(game.id,index),true)

func _standings() -> void:
	retry_read = _standings
	_wait()
	session._request("season_standings",PATH + "/" + data.season.id + "/standings",HTTPClient.METHOD_GET)

func _pager(key: String, x: int, y: int, offset: int, count: int, limit: int, go: Callable) -> void:
	if count <= limit: return
	if offset > 0: _button(key+"Prev","‹",Rect2(x,y,48,38),go.bind(offset-limit))
	_label("%d / %d" % [1+offset/limit,ceili(float(count)/limit)],x+51,y,88,17).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if offset + limit < count: _button(key+"Next","›",Rect2(x+142,y,48,38),go.bind(offset+limit))

func _table() -> void:
	var final: bool = data.season.state in ["closed","closed_early"]
	_sheet("table",_t("Final standings","最終順位") if final else _t("Provisional standings","暫定順位"))
	_button("Refresh",_t("Refresh","更新"),Rect2(998,84,150,42),enter.bind(true,data.season.id))
	var rows: Array = results.standings
	_label(_t("Rank","順位"),144,161,76,17,true)
	_label(_t("Squad","部隊"),231,161,262,17,true)
	_label(_t("Played","試合数"),492,161,105,17,true).horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_label(_t("Points","得点"),607,161,97,17,true).horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	# A season's rows name no drawing and no color, and the place stands beside it: one plain shield for all.
	var shield := Emblem.crest(Emblem.standard,ui.MUTED,"","")
	for i in range(table_offset,mini(rows.size(),table_offset+7)):
		var team: Dictionary = rows[i]
		var y := 206 + 51*(i-table_offset)
		var mine: bool = team.entry == data.mine
		if mine: ui._rect(132,y,587,50,ui.SURFACE)
		ui._rect(132,y,587,1,ui.LINE)
		_label(_t("Out","棄権") if team.withdrawn else str(int(team.place)),145,y+8,80,20,mine)
		var badge := TextureRect.new()
		badge.texture = shield
		badge.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		badge.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ui._place(badge,Rect2(231,y+4,31,42))
		_label(_name(team),270,y+8,256,20,mine)
		_label(str(int(team.played)),534,y+8,63,19).horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_label(str(int(team.points)),617,y+8,87,23,true).horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_pager("Table",502,605,table_offset,rows.size(),7,func(n): table_offset = n; _table())
	_label(_t("Results","試合結果"),766,161,380,20,true)
	var games := []
	for block in data.schedule:
		for game in block.fixtures:
			if game.state == "applied": games.append(game)
	games.reverse()
	if games.is_empty(): _label(_t("No results yet","確定した試合はありません"),766,227,370,18)
	for i in range(result_offset,mini(games.size(),result_offset+4)):
		var game: Dictionary = games[i]
		var y := 206 + 77*(i-result_offset)
		var caption := _t("Round %d","第%d戦") % game.round
		_label(caption,766,y,197,18,true)
		_button("Box"+str(i),_t("Box score","試合結果"),Rect2(980,y,168,38),_read_box.bind(game.id))
		var names := PackedStringArray()
		for id in game.entries: names.append(_entry_name(id))
		_label("  /  ".join(names),766,y+35,382,16)
	_pager("Results",958,525,result_offset,games.size(),4,func(n): result_offset = n; _table())
	_button("Notices",_t("Season notices","シーズンのお知らせ"),Rect2(884,602,264,44),_notices)

func _notices(offset := 0) -> void:
	var reasons := {
		"no_show":_t("No-show","欠場"), "no_show_limit":_t("Withdrawn after no-shows","欠場による棄権"),
		"captain_withdrew":_t("Captain withdrew squad","隊長による棄権"), "disbanded":_t("Squad disbanded","部隊解散"),
		"operator_removed":_t("Removed by the operator","運営による参加取消"),
		"operator_void":_t("Voided by the operator","運営による試合無効"),
		"recording_void":_t("Recording void","記録無効"), "makeup_expired":_t("Void after makeup","再試合不成立で無効"),
		"too_few_squads":_t("Void · too few squads","部隊不足で試合無効"),
		"season_closed":_t("Void · season ended","シーズン終了で試合無効"),
		"redrawn":_t("Fixture redrawn","再抽選"), "fixture_cancelled":_t("Fixture cancelled","試合中止"),
		"season_withdrawn":_t("Season withdrawn","開催中止")}
	_sheet("notices",_t("Season notices","シーズンのお知らせ"))
	var rows: Array = data.lines.filter(func(line): return reasons.has(line.reason))
	rows.reverse()
	_label("UTC",142,161,274,17,true)
	_label(_t("Squad or fixture","部隊・試合"),434,161,337,17,true)
	_label(_t("Decision","内容"),806,161,337,17,true)
	if rows.is_empty(): _label(_t("No notices","お知らせはありません"),142,227,820,19)
	for i in range(offset,mini(offset+7,rows.size())):
		var line: Dictionary = rows[i]
		var y := 206 + 51*(i-offset)
		var name := _entry_name(line.entry)
		if not line.fixture.is_empty():
			for block in data.schedule:
				for game in block.fixtures:
					if game.id != line.fixture: continue
					var tag := _t("Round %d","第%d戦") % game.round
					if name.is_empty():
						var names := PackedStringArray()
						for id in game.entries: names.append(_entry_name(id))
						name = " / ".join(names)
					name = tag + "   " + name
		ui._rect(132,y,1016,1,ui.LINE)
		_label(_date(line.at),142,y+8,274,18)
		_label(name if name else "–",434,y+8,354,19)
		_label(reasons[line.reason],806,y+8,341,19,true)
	_pager("Notices",958,605,offset,rows.size(),7,_notices)

func _read_box(id: String, origin := -1) -> void:
	box_origin = origin
	retry_read = _read_box.bind(id,origin)
	_wait()
	session._request("season_box",PATH + "/" + data.season.id + "/box/" + id,HTTPClient.METHOD_GET)

func _box() -> void:
	_sheet("box",_t("Round %d   /   Box score","第%d戦　／　試合結果") % scores.round)
	for i in range(scores.squads.size()):
		var team: Dictionary = scores.squads[i]
		var x := 132 + (i%2)*518
		var y := 163 + (i/2)*208
		ui._rect(x,y,498,195,ui.SURFACE)
		_label(_name(team),x+15,y+6,299,21,true)
		_label(str(int(team.points)),x+398,y+6,81,24,true).horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		if team.bonus:
			_label(_t("Survival +%d","生存 +%d") % team.bonus,x+302,y+6,127,15)
		ui._rect(x+14,y+44,468,1,ui.LINE)
		for j in range(team.people.size()):
			var person: Dictionary = team.people[j]
			var top := y+44+j*28
			_label(person.player,x+15,top,175,16)
			var agent := _person(person) if person.has("recruit_name_en") else ""
			_label(agent,x+193,top,148,16)
			var desk: bool = person.role=="operator"
			_label(_role(person),x+344,top,105,15,desk)
			_label("·" if desk else str(int(person.points)),x+441,top,38,17).horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	if replay_notice.is_empty():
		_button("Replay",_t("Watch replay","リプレイを見る"),Rect2(863,602,285,44),session.rooms.season_replay.bind(scores.recording),true)
	else:
		_label(replay_notice,289,606,859,18).horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

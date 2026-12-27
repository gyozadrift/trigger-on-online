# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Node

const Names := preload("res://shell/agent_names.gd")
const Policy := preload("res://shell/request_policy.gd")

var session
var ui
var squads
var entry
var menu
var watch
var agents
var recordings
var transfer := preload("res://shell/rank_transfer.gd").new()
var transfer_fixture := ""
var transfer_status := ""
var stopped := false # The page that says the operator ended the match stays while the service goes away.
var admission_request := {}
var grant_kind := ""
var grant_action := ""
var grant_sequence := 0 # Never reset: a completion belongs to one POST, not just one fixture.
var rank_account: Node
var rank_owner := ""
var had_local_seat := false
var awaiting_seat_poll := false
var poll := Timer.new()
var active := false
# The live field, kept under its menu, standings and replay pages.
var field: Node
var field_fitting := {}
# After the ending: the fixture whose sealed result and replay this seat reads.
var result_fixture := ""
var sealed := {}
var result_tries := 0
var result_timer := Timer.new()
var replay_timer := Timer.new()
var replay_slider: HSlider
var replay_label: Label
var replay_toggle: Button
var timeline
var chunk_queue: Array[int] = []
var next_replay_check := 0
var requested_seek := -1.0
var checking_seek := -1.0
var seek_action := Callable()
# The connection dropped mid-field: one look for a sealed result before the rejoin route.
var lost_check := false
var squad_id := ""
var room := {}
var directory := {}
var online := 0  # Accounts using the service now, this one included.
var message := ""
var invitee := ""
var menu_cue := "title" # The menu music that the field interrupted.
var form_map := ""
var line_clock := Timer.new()  # Each second of a wait in line, whose longest is counted down.
var line_read := 0             # When the line was last read, in ticks.
var form_privacy := "listed"
var form_squad_count := 4
var form_difficulty := "b-middle"
var draft_config := {}
var create_body := {}
var season_game := {}
var season_choice := {}
# Frozen's Practice: a room of this player alone, made from the title's field, weather
# and time, readied and entered without a room page.
var practice := false
var practice_agent_id := ""  # Frozen ui.practice_agent_id: the Branch agent picked for Practice.
var practice_ready := -1  # The room revision this seat has readied.
var practice_leaving := false  # The trainee asked out: the room is ended as soon as it is known.
var practice_blocked := false  # This Deploy has looked for a Practice left behind.
var practice_tries := 0  # Transfers begun since the ready, the retries counted.
var left_behind := ""  # The Practice room found left behind, or the one being restarted: ended once.
# The room that waited in the match-slot line. When the service starts it, its seat is moved into the
# match as Practice's is: after a long wait nobody may be at the screen to press Enter match in the join window.
var line_room := ""
# The agent a seat was last moved to by itself (_seated_otherwise): refused once, it is not asked for again.
var moved_agent := ""
# Practice's terms; no others are accepted.
const PRACTICE_TERMS := "field-practice-v1"
# Frozen ui.gd:2488 and 2491, the result's first and last buttons.
const RETURN_TO_MENU := Rect2(132,550,241,57)
const REMATCH := Rect2(907,550,241,57)
# Practice has no room page to retry a transfer from: it retries by itself, this often.
const PRACTICE_TRIES := 4
const STRAY_LOOKS := 20  # Seconds a left-behind Practice is given to release its fixture.
var stray_looks := 0
var busy: bool:
	get: return session.busy and session.operation != "rank_poll"

func _init(connection) -> void:
	session = connection
	ui = session.ui
	squads = session.squads
	entry = preload("res://shell/rank_entry.gd").new(self)
	menu = preload("res://shell/room_menu.gd").new(self)
	watch = preload("res://shell/rank_watch.gd").new(self)
	add_child(watch)
	agents = preload("res://shell/agent_files.gd").new(self)
	add_child(agents)
	recordings = preload("res://shell/recordings.gd").new(self)
	transfer.key_ready.connect(_transfer_key)
	transfer.status_changed.connect(_transfer_state)
	transfer.field_entered.connect(_field_entered)
	transfer.field_frame.connect(_field_frame)
	transfer.field_fx.connect(_field_fx)
	transfer.field_world.connect(_field_world)
	transfer.match_ended.connect(_match_ended)
	ui.field_action.connect(_field_action)
	ui.music_cue.connect(func(cue: String) -> void:
		if cue in ["title","branch"]: menu_cue = cue)
	add_child(transfer)
	result_timer.one_shot = true
	result_timer.timeout.connect(_fetch_result)
	add_child(result_timer)
	replay_timer.wait_time = 0.1
	replay_timer.timeout.connect(_replay_progress)
	add_child(replay_timer)
	poll.wait_time = 1.0
	poll.timeout.connect(_poll)
	add_child(poll)
	line_clock.timeout.connect(_line_second)
	add_child(line_clock)

func reset() -> void:
	active = false
	stopped = false
	watch.clear()
	recordings.clear()
	if session.busy and session.operation.begins_with("rank_"): session.cancel_request()
	_drop_field()
	_stop_transfer()
	poll.stop()
	if is_instance_valid(rank_account):
		if rank_account.is_connected("status_changed", _rank_account_changed):
			rank_account.disconnect("status_changed", _rank_account_changed)
		if rank_account.tree_exiting.is_connected(reset): rank_account.tree_exiting.disconnect(reset)
	rank_account = null
	rank_owner = ""
	squad_id = ""
	room = {}
	directory = {}
	online = 0
	draft_config = {}
	create_body = {}
	season_game = {}
	season_choice = {}
	invitee = ""
	message = ""
	form_privacy = "listed"
	form_squad_count = 4
	form_difficulty = "b-middle"
	form_map = ""
	practice = false
	practice_agent_id = ""
	practice_ready = -1
	practice_leaving = false
	practice_blocked = false
	left_behind = ""
	line_room = ""
	poll.wait_time = 1.0

func _is_ours() -> bool:
	return active and is_instance_valid(rank_account) and rank_account == ui.account and session.account_id == rank_owner

# Signed in with the service answering: what every request needs.
func _owns_session() -> bool:
	return _is_ours() and rank_account.get("state") == "ready" and rank_account.get("account_id") == rank_owner

# A match in play keeps its pages while the account service is away (rank_transfer.gd KEPT).
func in_play() -> bool:
	return _is_ours() and transfer.bound_account == rank_account and transfer.owner_id == rank_owner and transfer.in_play()

func _rank_account_changed(state: String, id: String, _name: String) -> void:
	if in_play() or stopped: return
	if state != "ready" or id != rank_owner: reset()

func open_season(game: Dictionary, season_id: String) -> void:
	if session.busy or ui.account.state!="ready": return
	season_game = game.merged({"season_id":season_id})
	enter()

func season_ready(yes: bool) -> void:
	if season_game.is_empty() or room.get("state") not in ["open","makeup"]: return
	_act("ready",{"attempt":int(room.attempt),"terms_id":room.terms.id,"ready":yes,"membership":room.membership})

func season_pick(map_id: String) -> void:
	if season_game.is_empty() or not room.get("can_choose"): return
	if season_choice.get("map_id")!=map_id or season_choice.get("attempt")!=room.attempt:
		season_choice = {"map_id":map_id,"request_id":squads.request_id(),"attempt":int(room.attempt)}
	_act("map",season_choice)

func _season_reply(action: String, result: int, code: int, reply: Variant) -> void:
	if result==HTTPRequest.RESULT_SUCCESS and code==200 and reply is Dictionary and reply.get("room") is Dictionary:
		var updated: Dictionary = reply.room
		if updated.get("id")!=season_game.id or updated.get("mode")!="seasonal": return
		if action=="rank_poll" and not awaiting_seat_poll and message.is_empty():
			if updated==room: return
			if updated.has("choice_seconds") and room.merged({"choice_seconds":updated.choice_seconds},true)==updated:
				room = updated
				menu.season_clock(room)
				return
		message = ""
		_detail(updated)
		if poll.is_stopped(): poll.start()
		return
	# Past the account's day the check-in is not polled again: the season page says why.
	var spent := Policy.daily_traffic(code,reply)
	if code in [403,404] or room.is_empty() or spent:
		reset()
		session.season.message = tr(Policy.DAILY_TRAFFIC) if spent else menu.t("Check-in unavailable.","現在は出場受付を利用できません。")
		session.season._read()
		return
	message = menu.t("Could not update. Refreshing…","変更できません。更新中…")
	menu.draw_room()
	if poll.is_stopped(): poll.start()

func _bind_account() -> void:
	if rank_account != ui.account or rank_owner != ui.account.account_id:
		if active: reset()
		rank_account = ui.account
		rank_owner = ui.account.account_id
		rank_account.connect("status_changed", _rank_account_changed)
		rank_account.tree_exiting.connect(reset)
	active = true
	session.account_id = ui.account.account_id

func season_replay(fixture: String) -> void:
	if session.busy or ui.account.state != "ready": return
	_bind_account()
	recordings.active = true
	recordings.from_season = true
	recordings._open(fixture)

func enter(practising := false, watching := false) -> void:
	if session.busy or ui.account.state != "ready": return
	_bind_account()
	practice = practising
	practice_ready = -1
	practice_leaving = false
	if watching:
		watch.offer()
		return
	ui._begin("rank_connect")
	if not season_game.is_empty():
		ui.rank_sheet(menu.t("Season","シーズン"))
		_request("fixture","/v1/rooms/"+str(season_game.id))
		return
	ui._sheet("Practice" if practice else "Enter Rank War")
	if not practice:
		# The Enter Rank War sheet it becomes (rank_entry.gd draw, frozen rank_entry.gd:42 and 104).
		ui._rect(132,587,1016,1,ui.LINE)
		ui._text(menu.t("Loading squads…","部隊を読み込み中…"),132,310,1016,62,22,ui.MUTED,"body",HORIZONTAL_ALIGNMENT_CENTER)
	ui._button("Back", Rect2(132,604,150,43), exit_title).grab_focus()
	_request("squads", "/v1/squads")

func exit_title() -> void:
	session.leave(false, "Season" if not season_game.is_empty() else ("Start Practice" if practice else "Enter Rank War"))

# A Practice room for one Branch agent, as the server takes it. No squad is named: the
# server finds the agent's own, and an agent without one trains alone.
static func practice_body(recruit_id: String, map_id: String, request_id: String) -> Dictionary:
	return {"squad_id":"","recruit_id":recruit_id,"privacy":"private","map_id":map_id,"creator_role":"trainee","bot_count":0,"bot_difficulty":"b-middle","request_id":request_id}

# Practice with the picked agent: the room, with the title's field as frozen's has.
func start_practice() -> void:
	if practice_agent_id.is_empty(): return
	var slug := func(caption: String) -> String: return caption.to_lower().replace(" ","-")
	create_body = practice_body(practice_agent_id,"%s.%s.%s" % [slug.call(ui.selected_map),slug.call(ui.selected_weather),slug.call(ui.selected_time)],squads.request_id())
	practice_blocked = false
	left_behind = ""
	stray_looks = 0
	_practice_create()

func _practice_create() -> void:
	message = ""
	_practice_wait()
	_request("create","/v1/rooms",create_body)

func _practice_terms() -> bool:
	return room.get("terms_id") == PRACTICE_TERMS and room.get("audience") == "participants"

func _practice_wait() -> void:
	var text: String = menu.t("Preparing practice","訓練を準備しています")
	if practice_leaving: text = menu.t("Leaving practice","訓練を終了しています")
	# A transfer that still fails after its retries, or cannot be retried, in the room page's words.
	elif transfer_status in ["content_mismatch", "daily_traffic"] or (practice_tries >= PRACTICE_TRIES and (transfer_status == "retry_grant" or transfer_status in transfer.FAILURES)):
		text = menu.transfer_labels()[transfer_status]
	elif not message.is_empty(): text = message
	# A start that failed is not readied again unasked: the server may have no slot for a while.
	var retry: bool = not practice_leaving and room.get("state") == "open" and room.get("start_error","") != "" and _practice_terms()
	var shown := ui.stage.get_node_or_null("PracticeStatus") as Label
	# The poll comes here each second: an unchanged page is left alone, and keeps its focus.
	if ui.page == "practice_wait" and shown and shown.text == text and ui.stage.has_node("PracticeRetry") == retry: return
	ui._begin("practice_wait")
	ui._sheet("Practice")
	ui._text(text,132,245,1016,72,22,ui.INK).name = "PracticeStatus"
	var back: Button = ui._button("Back",Rect2(132,604,150,43),leave_practice)
	back.disabled = practice_leaving
	if retry:
		var again: Button = ui._button("Retry",Rect2(924,604,224,43),_practice_ready)
		again.name = "PracticeRetry"
		again.grab_focus()
	elif not practice_leaving: back.grab_focus()

# Leaving Practice ends it: the room is this player's alone.
func leave_practice() -> void:
	if not _owns_session():
		# The room cannot be ended without the service: the next Practice ends it as one left behind.
		session.leave(true)
		return
	practice_leaving = true
	if room.is_empty():
		if session.busy and session.operation in ["rank_create","rank_cancel"]:
			# The create may already have made the room: its answer is waited for, and the room ended then.
			# The end of a Practice being restarted, or left behind, is on its way: the title would drop it.
			_practice_wait()
			return
		exit_title()
		return
	_stop_transfer()
	_drop_field()
	if session.busy: session.cancel_request()
	_act("cancel",{})

# Frozen's "Restart practice" (main.gd "reset"): the same agent on the same field, in a new
# room. This one is ended first and its fixture's release waited for, as a Practice left behind.
func restart_practice() -> void:
	if not _owns_session():
		session.leave(true)
		return
	var ended := str(room.id)
	create_body = practice_body(practice_agent_id,str(room.map_id),squads.request_id())
	# Stopped here: the old fixture's end would otherwise be read as a lost seat, and Practice left.
	_stop_transfer()
	_drop_field()
	room = {}
	practice_ready = -1  # The new room is at revision 1 again.
	practice_blocked = true  # The Practice in the way is known: a refused create is not looked into.
	left_behind = ended
	stray_looks = 0
	message = menu.t("Restarting practice","訓練をやり直しています")
	_practice_wait()
	_request("cancel","/v1/rooms/"+ended+"/cancel",{})

# Back on the retry page. A Practice room is ended on the way, unless ending it is what failed.
func _retry_back() -> void:
	if practice and not practice_leaving: leave_practice()
	else: exit_title()

# The one ready a start takes: unasked for a new room, by the Retry button after a start that failed.
func _practice_ready() -> void:
	if busy: return
	practice_ready = int(room.map_revision)
	practice_tries = 0
	set_ready(true,practice_ready,PRACTICE_TERMS)

# The room of one moves itself along: ready on its terms, then the transfer.
func _practice_step() -> void:
	if is_instance_valid(field): return
	if practice_leaving:
		leave_practice()
		return
	if room.get("mode") != "field-practice":
		# Only Practice's own room is moved along without its page.
		exit_title()
		return
	if room.get("state") == "open":
		if not _practice_terms():
			message = menu.t("Update the game to start this practice.","この訓練を始めるにはゲームを更新してください。")
		elif practice_ready != int(room.map_revision) and room.get("start_error","") == "": _practice_ready()
	elif transfer_fixture.is_empty() and transfer_status != "content_mismatch" and practice_tries < PRACTICE_TRIES and not busy:
		# Either offer: the first admission, or back into a seat this game lost.
		var offer := transfer_offer()
		if not offer.is_empty():
			practice_tries += 1
			begin_transfer(offer)
	if ui.page != "rank_field": _practice_wait()

func manage_squads() -> void:
	if busy: return
	squads.selected = squad_id
	reset()
	ui.music_cue.emit("branch")
	squads.refresh("squads")

func pick_squad(id: String) -> void:
	squad_id = id
	entry.draw()

# The agent to play in the squad on the sheet, kept as Branch keeps it.
func play_as(recruit_id: String) -> void:
	moved_agent = ""
	for squad: Dictionary in squads.data.get("squads", []):
		if squad.id == squad_id:
			_request("play_as","/v1/squads/"+squad_id+"/play_as",{"revision":int(squad.revision),"request_id":squads.request_id(),"recruit_id":recruit_id})

func back_entry() -> void:
	if busy: return
	stopped = false
	if not _owns_session():
		# A match kept without the service is left for the title: the room pages need the service.
		session.leave(true)
		return
	if not season_game.is_empty():
		var id: String = season_game.season_id
		reset()
		session.season.enter(false,id)
		return
	_drop_field()
	_stop_transfer()
	poll.stop()
	if session.busy: session.cancel_request()
	enter()

func _drop_field() -> void:
	agents.clear()
	result_timer.stop()
	_clear_playback()
	result_fixture = ""
	lost_check = false
	sealed = {}
	ui.field_scene = null
	if is_instance_valid(field):
		field.queue_free()
		# The field and its result page changed the cue; the room pages resume theirs.
		ui.music_cue.emit(menu_cue)
	field = null

func _clear_playback() -> void:
	if is_instance_valid(timeline): timeline.clip.cancel()
	replay_timer.stop()
	requested_seek = -1.0
	checking_seek = -1.0
	chunk_queue.clear()
	timeline = null
	seek_action = Callable()

func back() -> void:
	if menu.remove_close(): return
	if ui.page == "agents":
		agents.back()
		return
	if is_instance_valid(timeline) and timeline.panel:
		timeline.close()
		return
	if recordings.active:
		recordings.back()
		return
	if watch.active:
		watch.back()
		return
	if is_instance_valid(field):
		# Esc inside the field's pages, as frozen main.gd and ui.close_subpanel.
		match ui.page:
			"pause": _field_action("resume")
			"pause_set": ui.show_pause("Trigger Loadout")
			"settings": ui.settings.close()
			"help": ui._leave_help()
			"trigger_guide": ui._open_help(ui.parent_page,true)
			"replay": _show_result()
			"result_pending": exit_title()
		return
	match ui.page:
		"rank_connect", "rank_entry": exit_title()
		"rank_retry": _retry_back()
		"practice_wait": leave_practice()
		"room_create": open_directory()
		_: back_entry()

func _request(action: String, path: String, body: Variant = null) -> void:
	if not _owns_session() or busy: return
	if session.busy: session.cancel_request()
	if body == null:
		session._request("rank_"+action,path,HTTPClient.METHOD_GET)
	else:
		session._request("rank_"+action,path,HTTPClient.METHOD_POST,body)

func open_directory() -> void:
	_request("directory","/v1/rooms")

func _poll() -> void:
	if not _owns_session() or session.busy: return
	if practice and room.is_empty():
		# No room of its own yet, or none any more: nothing to ask about, unless a Practice left
		# behind was ended and its fixture is still being released: it is looked for until it is
		# gone, then the create is sent; one that stays is refused once more, with the reason.
		if ui.page == "practice_wait" and not practice_leaving and not left_behind.is_empty():
			stray_looks += 1
			if stray_looks > STRAY_LOOKS: _practice_create()
			else: open_directory()
		return
	if practice and ui.page == "practice_wait":
		# A failed transfer is tried again from here, not from where it fails: the helper can
		# fail inside begin_transfer, and a retry from that failure would call itself.
		if practice_tries < PRACTICE_TRIES:
			if transfer_status == "retry_grant":
				practice_tries += 1
				retry_transfer()
			elif not transfer_fixture.is_empty() and transfer.phase == "idle" and not awaiting_seat_poll: _stop_transfer()
		# A step refused while another request was out is taken up here.
		_practice_step()
		if session.busy: return
	if ui.page in ["room_directory","room_detail","practice_wait"]:
		_request("poll","/v1/rooms" if season_game.is_empty() else "/v1/rooms/"+str(season_game.id))

func refresh() -> void:
	message = ""
	if season_game.is_empty(): open_directory()
	else: _request("fixture","/v1/rooms/"+str(season_game.id))

func show_create() -> void:
	if busy: return
	if session.busy: session.cancel_request()
	poll.stop()
	message = ""
	menu.draw_create()

func _seat() -> Dictionary:
	for squad: Dictionary in squads.data.get("squads", []):
		if squad.id == squad_id: return {"squad_id":squad_id, "recruit_id":squad.controlled_id}
	return {}

func create_room(observer := false) -> void:
	if observer and form_difficulty.is_empty(): return
	var body := {"squad_id":"","recruit_id":""} if observer else _seat()
	if body.is_empty(): return
	body.merge({"privacy":form_privacy,"map_id":form_map,"creator_role":"observer" if observer else "player","bot_count":0,"bot_difficulty":"b-middle"})
	body.squad_count = form_squad_count
	if form_difficulty != "":
		body.fill = true
		body.bot_difficulty = form_difficulty
	var previous := create_body.duplicate()
	previous.erase("request_id")
	if previous != body:
		create_body = body
		create_body.request_id = squads.request_id()
	_request("create","/v1/rooms",create_body)

func _seated_otherwise(current: Dictionary) -> bool:
	if practice or current.get("state") != "open" or current.get("line") is Dictionary: return false
	var seat := _seat()
	return not seat.is_empty() and seat.recruit_id != moved_agent and current.members.any(func(member: Dictionary) -> bool: return member.mine and member.recruit_id != seat.recruit_id)

func join_room(id: String) -> void:
	var seat := _seat()
	if not seat.is_empty(): _request("join","/v1/rooms/"+id+"/join",seat)

func _act(action: String, body: Dictionary) -> void:
	if not room.is_empty(): _request(action,"/v1/rooms/"+str(room.id)+"/"+action,body)

func change_config(id: String, privacy: String, revision: int) -> void:
	_act("map",{"map_id":id,"privacy":privacy,"map_revision":revision})

func set_ready(ready: bool, revision: int, terms: String) -> void:
	_act("ready",{"map_revision":revision,"terms_id":terms,"ready":ready})

func invite(account_id: String) -> void:
	_act("invite", {"account_id":account_id})

func remove_player(player: String) -> void:
	_act("remove", {"player":player})

func stop_observing() -> void:
	if room.get("my_role") == "observer": _act("leave", {})

func leave_room() -> void:
	_act("cancel" if room.creator else "leave", {})

func _forget_grant() -> void:
	var obsolete := grant_action
	grant_action = ""
	grant_kind = ""
	admission_request.clear()
	if not obsolete.is_empty() and session.busy and session.operation == obsolete: session.cancel_request()

func _stop_transfer() -> void:
	_forget_grant()
	transfer.stop()
	transfer.account = null
	transfer_fixture = ""
	transfer_status = ""
	had_local_seat = false
	awaiting_seat_poll = false

func _live_transfer() -> bool:
	return in_play() and room.get("state") == "locked" and not transfer_fixture.is_empty() and room.get("fixture_id") == transfer_fixture

func transfer_offer() -> String:
	# Recompute from each own-seat snapshot, including polls AFTER a helper failure.
	if not _owns_session() or room.get("state") != "locked" or not transfer.valid_seat(room.get("seat")): return ""
	if transfer.phase != "idle" or awaiting_seat_poll: return ""
	if room.get("fixture_state")=="allocating": return ""
	match room.get("seat_state"):
		"waiting":
			if not had_local_seat: return "admission"
		"disconnected":
			if room.get("rejoinable", false) == true: return "rejoin"
	return ""

func begin_transfer(kind := "admission") -> void:
	if busy or kind not in ["admission", "rejoin"] or kind != transfer_offer(): return
	if not preload("res://shell/city_walk.gd").installed(str(room.map_id).get_slice(".", 0)):
		# This seat's field art is not the build's own: no admission is asked for.
		transfer_status = "content_mismatch"
		if active and ui.page == "room_detail": menu.draw_room()
		return
	grant_kind = kind # Freeze the endpoint alongside the key, independent of later polls.
	transfer_fixture = str(room.fixture_id)
	transfer.account = rank_account
	transfer_status = "connecting"
	transfer.begin(transfer_fixture, str(room.seat), str(room.map_id).get_slice(".", 0))
	if active and ui.page == "room_detail": menu.draw_room()

func _transfer_key(public_key: String, version: int, content_hash: String) -> void:
	if not _live_transfer() or transfer.phase != "grant" or grant_kind not in ["admission", "rejoin"]: return
	admission_request = {"public_key":public_key, "version":version, "content_sha256":content_hash}
	retry_transfer()

func retry_transfer() -> void:
	if not _live_transfer() or transfer.phase != "grant" or admission_request.is_empty() or not grant_action.is_empty(): return
	if session.busy and session.operation in ["rank_poll", "rank_directory"]: session.cancel_request()
	if busy or not _owns_session():
		_transfer_state("retry_grant")
		return
	grant_sequence += 1
	var action := grant_kind + "_" + str(grant_sequence)
	grant_action = "rank_" + action
	_transfer_state("connecting")
	_request(action, "/v1/fixtures/" + transfer_fixture + "/" + grant_kind, admission_request)

func _transfer_state(state: String) -> void:
	if transfer_fixture.is_empty():
		_stop_transfer()
		return
	if state == "stopped":
		_match_stopped()
		return
	if not _owns_session() and not in_play():
		# A match kept without the service lost its own connection too: its result and its rejoin need the service.
		_stop_transfer()
		if active: session.leave(true)
		return
	if transfer.phase == "idle":
		_forget_grant() # No helper remains that can prove possession of this key.
		if transfer_status in ["seated", "paired"]: awaiting_seat_poll = true
	if state == "seated": had_local_seat = true
	transfer_status = state
	if state == "paired":
		transfer.enter_field()
	if practice and is_instance_valid(field) and transfer.phase == "idle":
		# Practice has no result to look for: back to the title.
		exit_title()
		return
	if is_instance_valid(field) and result_fixture.is_empty() and transfer.phase == "idle":
		# The seat lost its connection. The match may have ended meanwhile:
		# show its sealed result if there is one, otherwise offer the rejoin route.
		_drop_unfinished()
		result_fixture = transfer_fixture
		lost_check = true
		result_tries = 0
		_fetch_result()
		return
	if active and ui.page == "room_detail": menu.draw_room()
	elif active and practice and ui.page == "practice_wait": _practice_step()

func _drop_unfinished() -> void:
	if not field.active:
		# A results page replaces the transfer panel. Detach the unfinished
		# field now so its suspended warm-up cannot draw over that page.
		ui.stage.remove_child(field)
		_drop_field()

func _field_names(map_id: String) -> Array:
	# "riverbank-a.rainstorm.night" as the menus name it: field, weather, time.
	var parts := map_id.split(".")
	var names := []
	if parts.size()==1 and not season_game.is_empty():
		for name: String in ui.MAPS:
			if menu._slug(name)==parts[0]: return [name,"",""]
	if parts.size() != 3: return names
	for pair: Array in [[parts[0],ui.MAPS],[parts[1],ui.WEATHER],[parts[2],ui.TIMES]]:
		for name: String in pair[1]:
			if name.to_lower().replace(" ","-") == pair[0]: names.append(name)
	return names

func _loading_field(scene: Node) -> bool:
	if not is_instance_valid(scene) or scene != field: return false
	# The helper closes after delivering a terminal, even while the panel
	# is drawing. The same account can finish that fixture without a pipe, and without the service.
	return _live_transfer() or (_is_ours() and not result_fixture.is_empty()
			and result_fixture == transfer_fixture and room.get("fixture_id") == result_fixture
			and not scene.pending_ending.is_empty())

func _field_entered(setup: Dictionary) -> void:
	if not _live_transfer() or ui.page != ("practice_wait" if practice else "room_detail"): return
	var names := _field_names(str(setup.map_id))
	if names.size() != 3:
		_stop_transfer()
		message = menu.t("Field unavailable.", "フィールドを読み込めません。")
		_room_page()
		return
	if session.busy: session.cancel_request()
	poll.stop()
	_drop_field()
	ui._begin("rank_field")
	ui.music_cue.emit("")
	field = preload("res://shell/city_walk.gd").new()
	var loading := field
	field.name = "CityWalk"
	field.fonts = [ui.display_font,ui.regular_font,ui.mono_font]
	field.emblems.account = ui.account
	field.graphics = ui.graphics
	field.hud.details = ui.field_details
	field.details_changed.connect(func(enabled: bool):
		ui.field_details = enabled
		ui.save_device_settings())
	field.desk_fields = names
	field.arms.presets = preload("res://client/shooter_presets.gd").load_all()
	field.arms.agent = practice_agent_id if practice else str(_seat().get("recruit_id",""))
	for member: Dictionary in room.get("members",[]):
		if member.get("mine",false) and member.has("recruit_id"): field.arms.agent = str(member.recruit_id)
	field_fitting = setup.get("fitting",{}).duplicate(true)
	# The Trigger Loadout sheet reads saved routes from the build's "fitting" settings.
	if field_fitting.has("viper_paths"):
		field_fitting["fitting"] = {"viper_paths":field_fitting.viper_paths}
		field_fitting.erase("viper_paths")
	ui.field_scene = field
	ui.stage.add_child(field)
	var panel := preload("res://shell/field_transfer.gd").new()
	ui.stage.add_child(panel)
	panel.setup(ui.display_font,ui.mono_font)
	# A rival knows only the field until all seats are deployed.
	var destination := "Rank War  /  Operator" if setup.has("role") else "Rank War  /  Field agent"
	panel.open(names[0],"Practice" if practice else destination,names[1],names[2],"Preparing field")
	await panel.present()
	if not _loading_field(loading): return
	field.leave_requested.connect(back_entry)
	field.menu_requested.connect(func() -> void:
		ui.mole_claw = field.arms.mole_claw
		ui.show_pause())
	field.desk_opened.connect(_desk_opened)
	field.call_accepted.connect(ui.button_activated.emit)
	field.finished.connect(_await_result)
	field.replay_chunk_needed.connect(_replay_chunk)
	var loaded: bool = ui.transfer_chart.call(names[0],panel)
	if loaded:
		panel.set_step("Assigning transfer points",0.35)
		await panel.present()
		if not _loading_field(loading): return
		loaded = await field.initialize(setup,transfer,ui.look_sensitivity,panel,ui.language)
	if not is_instance_valid(loading) or loading != field or not loading.is_inside_tree(): return
	panel.queue_free()
	if not loaded:
		_drop_field()
		_stop_transfer()
		message = menu.t("Field unavailable.", "フィールドを読み込めません。")
		_room_page()
		poll.start()
	elif room.get("mode")=="seasonal" and not loading.bodyless and result_fixture.is_empty():
		var conditions: Array = loading.desk_fields
		var text := "   /   ".join([ui.tr(conditions[0]),ui.tr(conditions[1]),ui.tr(conditions[2])])
		var bar: ColorRect = ui._rect(400,109,480,42,Color(0.04,0.10,0.15,0.90))
		var label: Label = menu._cell(bar,text,Rect2(0,0,480,42),19,ui.MINT,"display")
		label.name = "SeasonConditions"
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var fade := bar.create_tween()
		fade.tween_interval(4.0)
		fade.tween_property(bar,"modulate:a",0.0,0.35)
		fade.tween_callback(bar.queue_free)

func _desk_opened() -> void:
	if ui.page == "rank_field": ui.page = "operator"

# The page a room waits on: its own, or Practice's.
func _room_page() -> void:
	if practice: _practice_wait()
	else: menu.draw_room()

func _field_world(place: int, part: int, parts: int, text: String) -> void:
	if is_instance_valid(field): field.world_line(place,part,parts,text)

func _field_fx(tick: int, items: Array) -> void:
	if _live_transfer() and is_instance_valid(field): field.receive_fx(tick,items)

func _field_frame(frame: Dictionary) -> void:
	# The match keeps running while this seat's menu is open.
	if _live_transfer() and is_instance_valid(field): field.receive(frame)

# The frozen pause sheet's commands. Restart is disabled in a match: one seat cannot
# restart a shared match. Practice is its trainee's alone.
func _field_action(command: String) -> void:
	if not is_instance_valid(field) or not result_fixture.is_empty(): return
	match command:
		"rematch":
			# Frozen's "reset": the pack says "rematch" under both captions.
			if practice: restart_practice()
		"resume":
			ui._begin("operator" if field.desk else "rank_field")
			field.sensitivity = ui.look_sensitivity # Settings changed on the sheet apply at once, as in frozen.
			field.hud.details = ui.field_details
			field.resume()
		"menu":
			# Frozen returns to the title. A match's seat stays reserved for a rejoin;
			# Practice ends with its trainee's leaving.
			if practice: leave_practice()
			else: exit_title()
		"trigger_set":
			# Frozen ui.gd::_pause_trigger_set: the locked fitting, read only.
			ui._begin("pause_set")
			var inspector = preload("res://client/trigger_set.gd").new()
			inspector.in_match = true
			inspector.draft = field_fitting.duplicate(true)
			inspector.rules = session.rules
			inspector.japanese = ui.language == "ja"
			inspector.display_font = ui.display_font
			inspector.regular_font = ui.regular_font
			inspector.mono_font = ui.mono_font
			inspector.closed.connect(ui.show_pause.bind("Trigger Loadout"))
			inspector.match_path_edited.connect(_field_route.bind(inspector))
			ui._place(inspector,Rect2(0,0,1280,720))

static func _default_route(entries: Array) -> int:
	for i in entries.size():
		if entries[i] is Dictionary and entries[i].get("default",false): return i
	return 0

static func _milli(points: Array) -> Array:
	var out := []
	for point: Array in points: out.append([roundi(float(point[0])*1000.0),roundi(float(point[1])*1000.0)])
	return out

# A saved-route edit as the worker takes it. It holds each slot's routes with the
# default first, so the list and the old-to-new mapping go in that order: `old` is
# the slot's list before the edit, `entries` after it. Returns [old count, mapping, routes].
static func route_edit(old: Array, entries: Array, edit: Dictionary) -> Array:
	if old.is_empty(): old = [{}]
	var count := entries.size()
	var first := _default_route(entries)
	var old_first := _default_route(old)
	var removed := bool(edit.get("remove",false)) and count==old.size()-1
	var mapping := []
	for r in old.size():
		var i := (r+old_first)%old.size()
		if removed and i>int(edit.index): i -= 1
		mapping.append((mini(i,count-1)-first+count)%count)
	var routes := []
	for r in count:
		var entry: Dictionary = entries[(r+first)%count]
		routes.append([_milli(entry.horizontal),_milli(entry.vertical)])
	return [old.size(),mapping,routes]

# Frozen's one exception to the locked fitting: a loose Viper's saved routes, edited
# on the pause sheet, apply to the running match. The worker may refuse (a gun's
# route stays as fitted).
func _field_route(edit: Dictionary, inspector) -> void:
	var slot := int(edit.get("slot",-1))
	if slot not in range(8) or not is_instance_valid(field): return
	var before: Array = field_fitting.get("fitting",{}).get("viper_paths",[])
	var saved: Array = inspector.viper_paths.encode()
	var sent := route_edit(before[slot] if slot<before.size() and before[slot] is Array else [],saved[slot],edit)
	transfer.bank(slot,sent[0],sent[1],sent[2])
	field_fitting["fitting"] = {"viper_paths":saved}
	field.set_routes(saved)

# The worker committed the final record and said who left the field.
func _match_ended(ending: Dictionary) -> void:
	if not is_instance_valid(field) or transfer_fixture.is_empty(): return
	if practice:
		# Practice has no result: the server's time limit returns the trainee to the title.
		exit_title()
		return
	result_fixture = transfer_fixture
	sealed = {}
	var page := "operator" if field.desk else "rank_field"
	if ui.page != page: ui._begin(page)
	field.finish(ending)

# Standings come only from the sealed result, which the room service
# publishes once the worker has exited.
func _await_result() -> void:
	if result_fixture.is_empty(): return
	if not _owns_session():
		# The field says it is over in the middle of its own frame, which goes on: taking it away there crashed the game.
		_leave_result.call_deferred()
		return
	result_tries = 0
	_fetch_result()

# The service is still away, and with it the result: the title says why.
func _leave_result() -> void:
	if result_fixture.is_empty(): return
	if _owns_session(): _await_result()
	else: session.leave(true)

func _fetch_result() -> void:
	if result_fixture.is_empty() or not _owns_session(): return
	if session.busy:
		result_timer.start(0.2)
		return
	session._request("rank_result","/v1/replays/"+result_fixture,HTTPClient.METHOD_GET)

func _pending_result() -> void:
	if ui.page != "result_pending":
		if is_instance_valid(field): field.hush()
		ui._begin("result_pending")
		ui._sheet(menu.t("Confirming result","試合結果を確定中"))
		ui._button("Return to menu",RETURN_TO_MENU,exit_title).grab_focus()
	result_timer.start(0.5 if result_tries < 120 else 5.0)

func _result_reply(result: int, code: int, reply: Variant) -> void:
	if result_fixture.is_empty(): return
	if result == HTTPRequest.RESULT_SUCCESS and code == 200 and reply is Dictionary and reply.get("official_result") is Dictionary and recordings.indexed(reply,result_fixture):
		if not is_instance_valid(field): recordings.mount_field(reply)
		lost_check = false
		sealed = reply
		_show_result()
		return
	var state: String = str(reply.get("error","")) if code == 409 and reply is Dictionary else ""
	if lost_check:
		if state == "pending":
			# Live and closing journals are both pending. Keep rejoin for an active room.
			if not season_game.is_empty():
				_drop_field()
				_stop_transfer()
				enter()
			else: _request("lost_room","/v1/rooms")
			return
		lost_check = false
		if state != "void":
			back_entry()
			return
	if (code==409 and reply is Dictionary and reply.get("error") not in ["void","pending"]) or (reply is Dictionary and reply.has("error") and code==200):
		_refuse_playback(code,reply)
		return
	if code in [200,403,404] and result==HTTPRequest.RESULT_SUCCESS:
		_refuse_playback(code,reply)
		return
	result_tries += 1
	if state == "pending" and result_tries >= 2:
		_pending_result()
		return
	var void_recording := state == "void"
	if not void_recording and result_tries < 120:
		result_timer.start(0.5)
		return
	# No standings are invented on the client: either the recording is an
	# audited void, or its seal has not arrived within a minute.
	_without_result("Result unavailable","The recording could not be sealed. No result was awarded." if void_recording else "The result has not been sealed yet.")

func _without_result(title: String, why: String) -> void:
	if is_instance_valid(field): field.hush()
	ui._begin("results")
	ui._sheet(title)
	ui._text(why,132,309,1016,78,22,ui.INK,"body",HORIZONTAL_ALIGNMENT_CENTER,true)
	ui._button("Return to menu",RETURN_TO_MENU,exit_title).grab_focus()

# The operator ended the match for an urgent fix, and the service closes right after: there is no result to ask it for.
func _match_stopped() -> void:
	stopped = true
	poll.stop()
	if is_instance_valid(field): _drop_unfinished()
	_stop_transfer()
	_without_result(menu.t("Match stopped","試合中止"),menu.t("The match was stopped for an urgent fix. No result was awarded.","緊急の修正のため、試合を中止しました。試合結果は付与されません。"))

# Frozen ui.gd::show_results from the sealed result.
func _show_result() -> void:
	if not is_instance_valid(field) or sealed.is_empty(): return
	_clear_playback()
	if field.replaying:
		session.cancel_request()
		field.stop_replay()
	field.hush()
	field.seal_roster(sealed.teams,ui.language)
	var standings: Dictionary = field.standings(sealed.official_result)
	ui._begin("results")
	ui.music_cue.emit("standings")
	# Frozen ui.gd:2479-2485: frozen's sheet, its one summary line and its board.
	# Typed names give way so that the words around them fit at the sheet's smallest heading size.
	ui._sheet(Names.fit(standings.words,standings.leaders,ui.display_font,22,1016),"",true,standings.headline)
	var summary: String = standings.summary
	for row: Dictionary in standings.card:
		if row.bonus: summary = Names.fit(tr("%s secured the survival bonus (+2)"),[row.name],ui.regular_font,21,1016)
	var said: Label = ui._text(summary,132,205,1016,39,21,ui.MUTED)
	if summary != standings.summary: ui._literal(said,standings.summary)
	var board: Control = load("res://battle_frontend/battle_menu.gd").Standings.new()
	board.heading = ui.display_font
	board.body = ui.regular_font
	board.numbers = ui.mono_font
	board.own = field.desk_team
	board.japanese = ui.language == "ja"
	board.mouse_filter = Control.MOUSE_FILTER_PASS
	board.name = "FinalScoreboard"
	ui._place(board,Rect2(132,254,1016,270))
	board.refresh(standings.card)
	report_match(Rect2(132,614,132,40))
	# Frozen's buttons in frozen's places (ui.gd:2488-2491). The online ones keep theirs where frozen's
	# leave room: Replay, whose place Agent files and Rematch now cover, stands in the gap between them.
	if str(sealed.you).begins_with("fighter-"):
		var available := int(sealed.expires_at)-int(Time.get_unix_time_from_system())
		agents.offer(result_fixture,available,Rect2(513,550,254,57))
	# A season's result keeps Return to menu narrow, for Season standings beside it.
	ui._button("Return to menu",Rect2(132,550,175,57) if not season_game.is_empty() else RETURN_TO_MENU,exit_title)
	# Online only: the participants' recording, promised by the room's terms.
	if recordings.installed(sealed):
		ui._button("Replay",Rect2(777,550,120,57),_open_replay)
	else:
		ui._text(recordings.missing(sealed),513,612,635,40,15,ui.MUTED,"body",HORIZONTAL_ALIGNMENT_RIGHT,true)
	if not season_game.is_empty():
		ui._button(menu.t("Season standings","シーズン順位"),Rect2(318,550,183,57),_season_standings)
		ui._button(menu.t("Season","シーズン"),REMATCH,back_entry,true).grab_focus()
		return
	# A rematch needs every participant to ready again in a room.
	ui._button("Rematch",REMATCH,back_entry,true)
	ui._focus_button("Rematch")

func report_match(box: Rect2) -> void:
	if sealed.get("mode")=="field-practice": return
	var targets := []
	var ja: bool = ui.language=="ja"
	for fighter: Dictionary in sealed.teams:
		if fighter.seat==sealed.you: continue
		var reasons := []
		# Only a person's look has a face. A name proves nothing: a person may have ended theirs in the service's mark.
		if fighter.look.has("face"):
			reasons.append_array(["cheating","abuse"])
		reasons.append("name")
		if fighter.look.has("emblem"): reasons.append("emblem")
		var label := "%s  ·  %s  /  %s" % [fighter.seat.get_slice("-",1),
			Names.marked(fighter.fighter_ja if ja else fighter.fighter,fighter.look,ja), fighter.squad_ja if ja else fighter.squad]
		targets.append({"label":label, "reasons":reasons, "sha":fighter.look.get("emblem",""),
			"body":{"replay":result_fixture,"seat":fighter.seat}})
	ui.report_button(session,box,targets,field)


func _season_standings() -> void:
	var id: String = season_game.season_id
	reset()
	session.season.enter(true,id)

func _open_replay() -> void:
	if not is_instance_valid(field) or sealed.is_empty(): return
	ui._begin("replay")
	ui.music_cue.emit("")
	chunk_queue.clear()
	var looks: Array = sealed.teams.map(func(row: Dictionary) -> Dictionary: return row.look)
	if field.bodyless and not field.scenery:
		var loading := field
		ui.page = "replay_loading"
		var panel := preload("res://shell/field_transfer.gd").new()
		ui.stage.add_child(panel)
		panel.setup(ui.display_font,ui.mono_font)
		var names: Array = field.desk_fields
		panel.open(names[0],"Replay",names[1],names[2],"Preparing field")
		ui.transfer_chart.call(names[0],panel)
		var loaded: bool = await field.load_audience(panel,ui.language)
		if not is_instance_valid(loading) or loading != field: return
		panel.queue_free()
		if not loaded:
			if recordings.active: recordings.refresh(recordings.missing(sealed))
			else: _show_result()
			return
		ui.page = "replay"
	field.start_replay(sealed,looks,sealed.chunks)
	field.replay_views = preload("res://shell/watch_views.gd").new()
	field.add_child(field.replay_views)
	field.move_child(field.replay_views,field.hud.get_index())
	field.replay_views.setup(watch,field,{})
	ui._rect(0,650,1280,70,Color("#09131fcc"))
	if sealed.has("world_end_tick"):
		var at := int(sealed.world_end_tick/60.0)
		var stamp := "%d:%02d" % [floori(at/60.0),at%60]
		ui._rect(0,618,1280,32,Color("#09131fcc"))
		ui._text(menu.t("Field changes stop at %s. The field stays as it was then.","%s 以降の地形変化は記録されていません。その時点の地形を表示します。") % stamp,
			24,618,1232,32,16,ui.INK,"body",HORIZONTAL_ALIGNMENT_CENTER)
	ui._button(recordings.return_title() if recordings.active else "Standings",Rect2(12,662,146,46),back)
	replay_toggle = ui._button("Pause",Rect2(168,662,108,46),_toggle_replay)
	replay_slider = HSlider.new()
	replay_slider.name = "ReplaySeek"
	replay_slider.min_value = 0
	replay_slider.max_value = int(sealed.terminal_tick)
	replay_slider.step = 1
	ui._place(replay_slider,Rect2(290,672,292,26))
	replay_slider.value_changed.connect(_seek)
	replay_label = ui._text("",703,662,128,46,17,ui.INK,"mono")
	# Signing out is the title's alone.
	ui._button(menu.t("Exit","タイトルへ"),Rect2(1144,662,124,46),exit_title)
	timeline = preload("res://shell/replay_timeline.gd").new()
	ui._place(timeline,Rect2(0,0,1280,720))
	timeline.setup(self)
	replay_toggle.grab_focus()
	next_replay_check = Time.get_ticks_msec()+15000
	replay_timer.start()
	_next_chunk()

func _toggle_replay() -> void:
	if not is_instance_valid(field) or (timeline and timeline.clip.state!=0): return
	field.replay_playing = not field.replay_playing
	replay_toggle.text = menu.t("Pause","一時停止") if field.replay_playing else menu.t("Play","再生")

func _replay_progress() -> void:
	if not is_instance_valid(field) or not field.replaying or not is_instance_valid(replay_slider):
		replay_timer.stop()
		return
	if requested_seek<0.0 and checking_seek<0.0:
		replay_slider.set_value_no_signal(field.replay_tick)
	if timeline:
		timeline.bookmarks.button.disabled = not timeline.bookmarks.available()
	var at := int(field.replay_tick/60.0)
	var total := int(float(sealed.terminal_tick)/60.0)
	replay_label.text = "%d:%02d / %d:%02d" % [floori(at/60.0),at%60,floori(total/60.0),total%60]
	# Paused and fully buffered players still need a grant and a valid seal.
	if Time.get_ticks_msec()>=next_replay_check and not session.busy:
		session._request("rank_recheck","/v1/replays/"+result_fixture,HTTPClient.METHOD_GET)

func _commit_seek(tick: float) -> void:
	field.replay_views.after_seek = seek_action
	seek_action = Callable()
	field.replay_seek(tick)

func _seek(tick: float, action := Callable()) -> void:
	if timeline and timeline.clip.state!=0: return
	field.replay_views.after_seek = Callable()
	field.replay_views.follow_after_seek = -1
	seek_action = action
	if sealed.get("you")!="viewer":
		_commit_seek(tick)
		return
	# A viewer's grant can change even for a fully buffered recording.
	# Coalesce drags, but never use an earlier reply to authorize a newer seek.
	requested_seek = tick
	_next_chunk()

func _replay_chunk(index: int) -> void:
	chunk_queue.append(index)
	_next_chunk()

func _next_chunk() -> void:
	if result_fixture.is_empty() or session.busy or not _owns_session(): return
	if requested_seek>=0.0:
		checking_seek = requested_seek
		requested_seek = -1.0
		chunk_queue.push_front(field.replay_segment(checking_seek))
	if chunk_queue.is_empty():
		if timeline: timeline.request()
		return
	session._request("rank_chunk_%d" % chunk_queue[0],"/v1/replays/%s/chunks/%d" % [result_fixture,chunk_queue[0]],HTTPClient.METHOD_GET)

func _refuse_playback(code: int, reply: Variant) -> void:
	var notice: String = recordings.refusal(code,reply)
	if recordings.active:
		recordings.refresh(notice)
		return
	_drop_field()
	ui._begin("results")
	ui._sheet(notice)
	ui._button("Return to menu",RETURN_TO_MENU,exit_title).grab_focus()

func _recheck_reply(result: int, code: int, reply: Variant, clip := false) -> void:
	if not is_instance_valid(field) or not field.replaying: return
	if result!=HTTPRequest.RESULT_SUCCESS or code!=200 or not reply is Dictionary or reply!=sealed:
		_refuse_playback(code,reply)
		return
	next_replay_check = Time.get_ticks_msec()+15000
	if clip and timeline: timeline.clip.authorized()
	_next_chunk()

func _chunk_reply(index: int, result: int, code: int, reply: Variant) -> void:
	if not is_instance_valid(field) or not field.replaying or chunk_queue.is_empty() or chunk_queue[0]!=index: return
	chunk_queue.pop_front()
	if result!=HTTPRequest.RESULT_SUCCESS or code!=200 or not reply is Dictionary or not reply.get("frames") is Array:
		_refuse_playback(code,reply)
		return
	field.replay_frames(index,reply.frames)
	if checking_seek>=0.0:
		if requested_seek<0.0: _commit_seek(checking_seek)
		checking_seek = -1.0
	_next_chunk()

func _detail(updated: Dictionary) -> void:
	if not transfer_fixture.is_empty() and (updated.get("fixture_id", "") != transfer_fixture or updated.get("state") != "locked" or updated.get("seat") != room.get("seat") or updated.get("seat_state") == "expired"):
		_stop_transfer()
	awaiting_seat_poll = false
	if updated.get("id") != room.get("id") or updated.get("map_revision") != room.get("map_revision"):
		draft_config = {}
	var waited: bool = room.get("line") is Dictionary and updated.get("id") == room.get("id")
	room = updated
	# A waiting room is read at the pace its line asks for, within request_policy.gd's bounds.
	poll.wait_time = Policy.poll_seconds(room.line) if room.get("line") is Dictionary else 1.0
	if room.get("line") is Dictionary:
		line_room = str(room.id)
		line_read = Time.get_ticks_msec()
		message = menu.line_text(room, not practice)
		if line_clock.is_stopped(): line_clock.start()
	elif waited and room.get("start_error", "") == "": message = ""
	if room.get("id") != line_room or (room.get("state") == "open" and not room.get("line") is Dictionary): line_room = ""
	match room.get("start_error", ""):
		"admission_closed": message = menu.t("Match admission is closed", "試合の受付を停止しています")
		"fixture_budget": message = menu.t("No funded fixture slot", "試合の割り当て枠がありません")
		"recorder_unavailable": message = menu.t("Match service unavailable", "試合に接続できません")
		"worker_unavailable": message = menu.t("Match service unavailable", "試合に接続できません")
		"month_cap": message = menu.t("Matches are paused until next month", "来月まで試合を休止しています")
		"line_full": message = menu.t("Every match slot and the line are full", "試合枠と待機列が満員です")
		"line_expired": message = menu.t("Your place in line expired", "待機の期限が切れました")
		"line_absent": message = menu.t("A player lost connection while waiting", "待機中に接続が切れた参加者がいます")
		"line_left": message = menu.t("The room left the line. Ready again to rejoin it", "待機列から外れました。もう一度準備すると待機列に戻ります")
	if room.get("start_day_cap", false): message = menu.t("Matches are paused until 00:00 UTC", "UTC 0時まで試合を休止しています")
	if practice: _practice_step()
	else:
		menu.draw_room()
		if not line_room.is_empty() and transfer_offer() == "admission":
			line_room = ""
			begin_transfer()

# Only the words change: the page, with an open list or a half-typed invitation, stays.
func _line_second() -> void:
	if not room.get("line") is Dictionary:
		line_clock.stop()
		return
	var before := message
	message = menu.line_text(room, not practice, (Time.get_ticks_msec()-line_read)/1000)
	var status := ui.stage.get_node_or_null("PracticeStatus" if practice else "RoomStatus") as Label
	if status and status.text == before: status.text = message

# Whether a poll of the waiting room's page differs from the last only in the line's estimate and its longest.
func _only_estimate_moved(reply: Dictionary) -> bool:
	var current: Variant = reply.get("current")
	if practice or ui.page != "room_detail" or not ui.stage.has_node("RoomStatus"): return false
	if not (current is Dictionary and current.get("line") is Dictionary and room.get("line") is Dictionary): return false
	var same: Dictionary = current.duplicate(true)
	for key in ["estimate_seconds","longest_seconds"]:
		if room.line.has(key): same.line[key] = room.line[key]
	if same != room: return false
	var rest := reply.duplicate()
	rest.erase("current")
	var before := directory.duplicate()
	before.erase("current")
	return rest == before

func completed(action: String, result: int, code: int, reply: Variant) -> void:
	if not _owns_session() and not in_play(): return
	if action == "rank_agents":
		agents.completed(result,code,reply)
		return
	if action in ["rank_shares","rank_history","rank_recording"]:
		recordings.completed(action,result,code,reply)
		return
	if action.begins_with("rank_watch_"):
		watch.completed(action.trim_prefix("rank_watch_"),result,code,reply)
		return
	if action == "rank_lost_room":
		if not lost_check or result_fixture.is_empty(): return
		lost_check = false
		if result != HTTPRequest.RESULT_SUCCESS or code != 200 or not reply is Dictionary or not reply.has("current"):
			back_entry()
		elif reply.current is Dictionary and reply.current.get("fixture_id") == result_fixture and reply.current.get("state") == "locked":
			back_entry()
		else:
			_pending_result()
		return
	if action == "rank_result":
		_result_reply(result,code,reply)
		return
	if action=="rank_bookmarks":
		if not timeline: return
		if result!=HTTPRequest.RESULT_SUCCESS or not reply is Dictionary or not timeline.bookmarks.received(code,reply):
			_refuse_playback(code,reply)
			return
		_next_chunk()
		return
	if action=="rank_highlights":
		if not timeline: return
		if result!=HTTPRequest.RESULT_SUCCESS or code!=200 or not reply is Dictionary or not timeline.received(reply):
			_refuse_playback(code,reply)
			return
		_next_chunk()
		return
	if action in ["rank_recheck","rank_clip"]:
		_recheck_reply(result,code,reply,action=="rank_clip")
		return
	if action.begins_with("rank_chunk_"):
		_chunk_reply(int(action.trim_prefix("rank_chunk_")),result,code,reply)
		return
	if action.begins_with("rank_admission_") or action.begins_with("rank_rejoin_"):
		if action != grant_action: return
		grant_action = ""
		if not _live_transfer() or transfer.phase != "grant" or admission_request.is_empty(): return
		if result == HTTPRequest.RESULT_SUCCESS and code == 200 and reply is Dictionary and reply.get("admission") is Dictionary:
			admission_request.clear()
			transfer.provide(reply.admission)
		elif result == HTTPRequest.RESULT_SUCCESS and Policy.daily_traffic(code,reply):
			# Past the account's day: not an overload, and asking again is refused again.
			transfer.stop()
			admission_request.clear()
			_transfer_state("daily_traffic")
		elif result != HTTPRequest.RESULT_SUCCESS or code >= 500 or code in [401, 408, 425, 429] or (code >= 200 and code < 300):
			# Transport loss, overload or an unreadable success: the POST may have committed. After a 401 the
			# account renews its sign-in.
			# Retry the same endpoint with the same live proof key, even if the poll changed.
			_transfer_state("retry_grant")
		else:
			transfer.stop()
			admission_request.clear()
			_transfer_state("invalid_ticket" if code in [400,403,404,409] else "unavailable")
		return
	if not season_game.is_empty():
		_season_reply(action,result,code,reply)
		return
	if action == "rank_map": draft_config = {}
	if action in ["rank_poll","rank_directory"] and in_play() and (result != HTTPRequest.RESULT_SUCCESS or code >= 500 or code == 401):
		return # The match waits on its own connection. Its page stays, and the room is read again.
	if result != HTTPRequest.RESULT_SUCCESS or code != 200 or not reply is Dictionary:
		poll.stop()
		if code == 409 and reply is Dictionary and reply.get("room") is Dictionary:
			message = menu.t("The room changed. Review it and ready again.", "ルームが変更されました。確認して再度準備してください。")
			_detail(reply.room)
			poll.start()
		elif practice_leaving and action == "rank_create":
			# No room was made, or its answer is lost: there is none known to end.
			exit_title()
		elif practice and action == "rank_create" and not practice_blocked and code == 409 and reply is Dictionary and reply.get("error") == "already_in_room":
			# A Practice left behind (the game was closed, an answer was lost) may be what is
			# in the way: it is looked for, once a Deploy.
			practice_blocked = true
			message = str(reply.get("detail",""))
			open_directory()
		else:
			# A ready that got no answer may not have been taken: the room is readied again when it is looked at.
			practice_ready = -1
			# Nor may the end of a Practice left behind: Retry ends it again.
			if action == "rank_cancel": left_behind = ""
			ui._begin("rank_retry")
			ui._sheet("Practice" if practice else "Enter Rank War")
			if not practice: ui._rect(132,587,1016,1,ui.LINE)
			var reason: String = menu.t("Room service unavailable.", "ルームに接続できません。")
			if reply is Dictionary and code >= 400 and code < 500: reason = str(reply.get("detail",reason))
			if reply is Dictionary and reply.get("error") == "room_waiting": reason = menu.t("This room is waiting for a match slot.", "このルームは試合枠の空きを待っています。")
			if reply is Dictionary and reply.get("error") == "removed_from_room": reason = menu.removed_text()
			if practice: ui._text(reason,132,245,1016,72,22,ui.INK)
			else: ui._text(reason,200,285,880,122,22,ui.INK,"body",HORIZONTAL_ALIGNMENT_CENTER,true)
			ui._button("Back",Rect2(132,604,150,43),_retry_back)
			var reload_squad: bool = action in ["rank_squads","rank_play_as"] or (reply is Dictionary and reply.get("error") == "selection_changed")
			# A Practice room that is known is looked at again: entering anew would leave it behind.
			ui._button("Retry",Rect2(924,604,224,43),enter.bind(practice) if reload_squad or (practice and room.is_empty()) else refresh).grab_focus()
		return
	if action == "rank_play_as":
		_request("squads","/v1/squads")
		return
	if action == "rank_squads":
		squads.accept_snapshot(reply)
		message = ""
		if not practice: entry.draw()
		elif squads.data.recruits.size() == 1:
			# Frozen ui.gd show_menu: with one agent Practice starts at once, without the sheet.
			practice_agent_id = str(squads.data.recruits[0].id)
			start_practice()
		else: entry.open_practice()
		return
	if practice and action == "rank_cancel":
		# The trainee left: the room is gone and so is its fixture. Otherwise it was the
		# Practice left behind that is ended, and the one asked for is made now.
		if practice_leaving: exit_title()
		else:
			# Its fixture, if it had one, is released a moment later: the room is looked for
			# again before the create (now, then from the poll).
			open_directory()
			if poll.is_stopped(): poll.start()
		return
	if action in ["rank_poll","rank_directory"]:
		# Who is online changes nothing about the rooms, so it draws no page again.
		online = int(reply.get("online",0))
		reply.erase("online")
		menu.show_online()
		var unchanged: bool = directory == reply and ((reply.current == null and room.is_empty()) or reply.current == room)
		if not unchanged and action == "rank_poll" and not awaiting_seat_poll and _only_estimate_moved(reply):
			# The estimate moves on every read while a match runs (the service's line_estimate): only its words are
			# set, so the host's open map picker or invite box is not drawn again under them every poll.
			directory = reply
			room = reply.current
			line_read = Time.get_ticks_msec()
			message = menu.line_text(room, true)
			menu._sync_ready()
			return
		directory = reply
		if unchanged and action == "rank_poll" and not awaiting_seat_poll: return
		if reply.current is Dictionary and reply.current.get("mode") == "field-practice" and (not practice or room.is_empty()):
			# A Practice left behind (the game was closed, an answer was lost) has no page and
			# stands in the way of every other room: it is ended, once.
			var stray := str(reply.current.id)
			if left_behind != stray:
				left_behind = stray
				_request("cancel","/v1/rooms/"+stray+"/cancel",{})
			elif practice: pass # Ended already; the poll looks again until its fixture is released.
			else:
				# Ended already; its fixture takes a moment to be released.
				room = reply.current
				menu.draw_directory()
		elif practice and room.is_empty():
			# The look after a refused create found no Practice in the way: the room that is,
			# is the player's to leave; none at all, and the create is sent again.
			if reply.current is Dictionary: _practice_wait()
			else:
				left_behind = ""
				_practice_create()
		elif reply.current is Dictionary:
			# Back to a room from the sheet with another agent chosen: the seat takes that one.
			if action == "rank_directory" and _seated_otherwise(reply.current):
				moved_agent = str(_seat().recruit_id)
				join_room(str(reply.current.id))
			else: _detail(reply.current)
		else:
			if transfer_status == "recorder_unavailable":
				message = menu.transfer_labels().recorder_unavailable
			if room.get("id") in reply.get("removed", []): message = menu.removed_text()
			_stop_transfer()
			room = {}
			poll.wait_time = 1.0
			if practice:
				# Practice has no directory: its room is gone (an unjoined fixture is released), and so is Practice.
				exit_title()
				return
			menu.draw_directory()
	else:
		message = menu.t("Invitation sent.", "招待しました。") if action == "rank_invite" else ""
		if action == "rank_invite": invitee = ""
		if action == "rank_create": create_body = {}
		if reply.room is Dictionary:
			directory.current = reply.room
			_detail(reply.room)
		else:
			_stop_transfer()
			room = {}
			draft_config = {}
			invitee = ""
			if practice:
				exit_title()
				return
			open_directory()
			return
	if active and poll.is_stopped(): poll.start()

# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Node

const Menu := preload("res://shell/branch_menu.gd")
const Portrait := preload("res://shell/branch_portrait.gd")
const Choices := preload("res://client/build_choices.gd")
const Fitting := preload("res://client/trigger_set.gd")
const Policy := preload("res://shell/request_policy.gd")
const NAMES := ["first_name","last_name","generated_first_name","generated_last_name"]

var squads
var rooms
var season
var look
var parameters
var fitting: Fitting
var shooter_presets := preload("res://client/shooter_presets.gd").load_all()
var rules := {}
var ui
var menu: Menu
var account_id := ""
var roster := {}
var selected_agent := ""
var editing_id := ""
var design := {}
var portrait: Portrait
var channel: HTTPRequest
# A request the policy retries goes again on the same channel after its wait, so nothing else starts
# meanwhile; cancelling or leaving drops it. `sent` is what to send again.
var policy := Policy.new()
var sent := {}
var deadline_msec := 0
var last_poll_msec := 0
var longest_poll_gap := 0
var chunk_reader := Thread.new()
var busy: bool:
	get: return is_instance_valid(channel)
var operation := ""
var next_focus := ""
var message := ""
var direct_key := ""
var random_key := ""

func _init(interface: Control) -> void:
	set_process(false)
	ui = interface
	menu = Menu.new(interface,self)
	squads = preload("res://shell/squad_directory.gd").new(self)
	rooms = preload("res://shell/rank_rooms.gd").new(self)
	season = preload("res://shell/season_page.gd").new(self)
	add_child(rooms)
	look = preload("res://shell/appearance_menu.gd").new(self)
	parameters = preload("res://shell/parameter_menu.gd").new(self)

func _ready() -> void:
	preload("res://shell/branch_archive.gd").prepare()

func _exit_tree() -> void:
	if chunk_reader.is_started(): chunk_reader.wait_to_finish()
	preload("res://shell/branch_archive.gd").finish()

func enter() -> void:
	if busy or ui.account.state != "ready": return
	account_id = ui.account.account_id
	ui.music_cue.emit("branch")
	ui._begin("branch_connect")
	ui._sheet("Branch")
	ui._button("Back",Rect2(132,604,159,44),leave).grab_focus()
	next_focus = "Direct Recruit"
	_fetch()

func cancel_request() -> void:
	set_process(false)
	if chunk_reader.is_started(): chunk_reader.wait_to_finish()
	if busy:
		channel.cancel_request()
		channel.queue_free()
		channel = null
	operation = ""

func leave(clear_selection := false, focus := "Agents & Squads") -> void:
	cancel_request()
	rooms.reset()
	season.reset()
	squads.reset()
	account_id = ""
	roster = {}
	shooter_presets.adopt("")
	design = {}
	rules = {}
	if clear_selection: selected_agent = ""
	editing_id = ""
	message = ""
	direct_key = ""
	random_key = ""
	if is_instance_valid(portrait):
		portrait.get_parent().remove_child(portrait)
		portrait.queue_free()
		portrait = null
	ui.music_cue.emit("title")
	ui.show_menu(focus)

func _fetch() -> void:
	_send("roster","",HTTPClient.METHOD_GET)

func _send(action: String, path: String, method: int, body: Dictionary = {},revision := 0) -> void:
	_request(action,"/v1/branch"+path,method,body,revision)

func _request(action: String,path: String,method: int,body: Dictionary = {},revision := 0) -> void:
	if busy or account_id.is_empty() or ui.account.account_id != account_id or ui.account.state != "ready": return
	var headers: PackedStringArray = ui.account.service_headers()
	if method in [HTTPClient.METHOD_POST,HTTPClient.METHOD_PUT]: headers.append("Content-Type: application/json")
	if revision > 0: headers.append('If-Match: "%d"' % revision)
	if body.has("build"): headers.append("X-Trigger-On-Fitting: 1")
	operation = action
	channel = HTTPRequest.new()
	channel.max_redirects = 0
	# Godot's threaded HTTP cancellation waits for a blocking socket read.
	# Poll this small roster request so leaving Branch never waits for its peer.
	# Godot's HTTP timer charges the whole current frame, including work before
	# the click. Measure from this request, including on the first studio frame.
	last_poll_msec = Time.get_ticks_msec()
	deadline_msec = last_poll_msec+4000
	longest_poll_gap = 0
	set_process(true)
	# The directory also includes bounded offers, transfers and shared lineups.
	channel.body_size_limit = (4 * 1024 * 1024) if action in ["squad_read", "rank_squads", "season_page"] or action.begins_with("rank_chunk_") else (256 * 1024)
	if action in ["draft","edit"]: channel.body_size_limit = 2 * 1024 * 1024
	add_child(channel)
	channel.set_tls_options(ui.account.trust)
	sent = {"url": ui.account.endpoint+path, "headers": headers, "method": method, "body": body,
		"text": JSON.stringify(body) if method in [HTTPClient.METHOD_POST,HTTPClient.METHOD_PUT] else ""}
	_issue(channel.get_instance_id())

# By the channel's id: a retry's timer outlives a channel that a cancel or leave freed during the wait.
func _issue(source: int) -> void:
	if channel == null or source != channel.get_instance_id(): return
	last_poll_msec = Time.get_ticks_msec()
	deadline_msec = last_poll_msec+4000
	set_process(true)
	# A cancelled request (the 4 s deadline) never completes, so its connection is still there.
	_unhook(channel)
	channel.request_completed.connect(_completed.bind(channel),CONNECT_ONE_SHOT)
	if channel.request(sent.url,sent.headers,sent.method,sent.text) != OK:
		_unhook(channel)
		_completed(HTTPRequest.RESULT_CANT_CONNECT,0,[],PackedByteArray(),channel)

func _unhook(source: HTTPRequest) -> void:
	for connection in source.request_completed.get_connections():
		source.request_completed.disconnect(connection.callable)

func _process(_delta: float) -> void:
	if chunk_reader.is_started():
		if not chunk_reader.is_alive():
			var decoded: Dictionary = chunk_reader.wait_to_finish()
			_dispatch(HTTPRequest.RESULT_SUCCESS,200,decoded)
		return
	var now := Time.get_ticks_msec()
	longest_poll_gap = maxi(longest_poll_gap,now-last_poll_msec)
	last_poll_msec = now
	if busy and now >= deadline_msec:
		channel.cancel_request()
		_completed(HTTPRequest.RESULT_TIMEOUT,0,[],PackedByteArray(),channel)

func open_editor(id: String) -> void:
	if busy: return
	editing_id = id
	direct_key = Crypto.new().generate_random_bytes(16).hex_encode()
	if id.is_empty():
		_send("draft","/draft",HTTPClient.METHOD_POST,{"random":false})
	else:
		_send("edit","/recruits/"+id,HTTPClient.METHOD_GET)

func cancel_design() -> void:
	if busy: return
	shooter_presets.adopt("")
	design = {}
	menu.redraw("Direct Recruit" if editing_id.is_empty() else "Edit agent")
	editing_id = ""
	direct_key = ""

func open_trigger_set() -> void:
	ui._begin("trigger_set")
	fitting = Fitting.new()
	fitting.draft = design.build.duplicate(true)
	fitting.rules = rules
	fitting.agent_id = editing_id
	fitting.shooter_presets = shooter_presets
	fitting.japanese = ui.language == "ja"
	fitting.display_font = ui.display_font
	fitting.regular_font = ui.regular_font
	fitting.mono_font = ui.mono_font
	fitting.confirmed.connect(_stage_fitting)
	fitting.closed.connect(menu.show_design.bind("Trigger Loadout"))
	ui._place(fitting,Rect2(0,0,1280,720))

func _stage_fitting(updated: Dictionary) -> void:
	design.build = updated
	design.role = Choices.field_position(updated)
	menu.show_design("Trigger Loadout")

func save_design() -> void:
	if busy or design.is_empty(): return
	var names := {}
	for key: String in NAMES:
		names[key] = design[key]
	var personal := {}
	for key: String in preload("res://shell/wardrobe_options.gd").PERSONAL:
		personal[key] = int(design.appearance[key])
	var body := {"names":names,"look":{"appearance":personal,"vibe":design.vibe}}
	body.build = Choices.writable(design.build)
	if editing_id.is_empty():
		body.merge({"request_id":direct_key,"suggestion":design.suggestion})
		_send("create","/recruits",HTTPClient.METHOD_POST,body)
	else:
		body.revision = int(design.revision)
		_send("save","/recruits/"+editing_id,HTTPClient.METHOD_PUT,body)

func random_recruit() -> void:
	if busy: return
	if random_key.is_empty(): random_key = Crypto.new().generate_random_bytes(16).hex_encode()
	_send("random","/recruits",HTTPClient.METHOD_POST,{"request_id":random_key,"random":true})

func rename(value: String) -> void:
	if squads.page == "squads":
		squads.rename(value)
		return
	_send("rename","/name",HTTPClient.METHOD_PUT,{"branch_name":value,"revision":int(roster.revision)})

func release(id: String, revision: int) -> void:
	_send("release","/recruits/"+id,HTTPClient.METHOD_DELETE,{},revision)

const MANIFESTS := ["season_manifest","rank_result","rank_recording","rank_recheck","rank_clip"]

func _completed(result: int, code: int, headers: PackedStringArray, bytes: PackedByteArray, source: HTTPRequest) -> void:
	if source != channel: return
	var action := operation
	var reply: Variant
	if action.begins_with("rank_chunk_") and code==200 and result==HTTPRequest.RESULT_SUCCESS:
		var task := preload("res://shell/recordings.gd").bounded_chunk.bind(bytes,rooms.sealed,int(action.trim_prefix("rank_chunk_")))
		if chunk_reader.start(task)==OK: return
		reply = {"error":"chunk_invalid"}
	elif action in MANIFESTS and code==200 and result==HTTPRequest.RESULT_SUCCESS:
		reply = rooms.recordings.read_manifest(bytes)
	elif result==HTTPRequest.RESULT_BODY_SIZE_LIMIT_EXCEEDED:
		reply = {"error":"chunk_large" if action.begins_with("rank_chunk_") else "manifest_large"}
	elif not bytes.is_empty():
		reply = JSON.parse_string(bytes.get_string_from_utf8())
	var answer: Dictionary = policy.decide(int(sent.get("method", HTTPClient.METHOD_GET)), sent.get("body", {}), result, code,
		headers, reply if reply is Dictionary else {})
	# A recording's chunk or manifest that may have reached the service was charged as it started: not sent again.
	if answer.state == "retry" and (action.begins_with("rank_chunk_") or action in MANIFESTS) and Policy.reached(result):
		answer.state = "failed"
	if answer.state == "retry" and not answer.unavailable:
		# Held busy through the wait: the deadline covers it and the next try's own 4 s.
		set_process(true)
		deadline_msec = Time.get_ticks_msec()+int(answer.wait*1000)+4000
		get_tree().create_timer(answer.wait).timeout.connect(_issue.bind(channel.get_instance_id()),CONNECT_ONE_SHOT)
		return
	if result != HTTPRequest.RESULT_SUCCESS or code >= 500 or not reply is Dictionary:
		push_warning("Branch %s failed (transport %d, HTTP %d, %d bytes, %d ms elapsed, longest frame %d ms)." %
			[action,result,code,bytes.size(),Time.get_ticks_msec()-deadline_msec+4000,longest_poll_gap])
	_dispatch(result,code,reply)
	# The account last: its state change can make the menu leave Branch, which frees the channel.
	if answer.state == "full":
		ui.account.server_full(answer.wait)
	if answer.state == "maintenance":
		ui.account.server_maintenance(reply,answer.wait)
	if code == 426:
		ui.account.update_required(reply if reply is Dictionary else {})

func _dispatch(result: int, code: int, reply: Variant) -> void:
	set_process(false)
	channel.queue_free()
	channel = null
	var action := operation
	operation = ""
	# The account's ID is empty while the service is lost; a match in play still needs its answers (rank_rooms.gd).
	var playing: bool = rooms.in_play()
	if account_id.is_empty() or (ui.account.account_id != account_id and not playing): return
	if code == 401:
		if not playing: leave(true)
		ui.account.refresh()
		if not playing: return
	if action=="report":
		ui.report_answer(code if result==HTTPRequest.RESULT_SUCCESS else 0,reply)
		if ui.page=="replay": rooms._next_chunk()
		# The room's buttons and its seat waited for this answer.
		elif rooms.transfer_status=="retry_grant": rooms.retry_transfer()
		elif ui.page=="room_detail": rooms.menu.draw_room()
		return
	if action in ["squad_read","squad_write","squad_emblem"]:
		squads.completed(action,result,code,reply)
		return
	if action.begins_with("season_"):
		season.completed(action,result,code,reply)
		return
	if action.begins_with("rank_"):
		rooms.completed(action,result,code,reply)
		return
	if result != HTTPRequest.RESULT_SUCCESS or code != 200 or not reply is Dictionary:
		message = "Branch unavailable"
		if code == 422 and reply is Dictionary: message = str(reply.get("detail",message))
		if Policy.daily_traffic(code,reply): message = Policy.DAILY_TRAFFIC
		if code in [404,409] and action != "roster":
			message = "The Branch changed. Review the current record."
			design = {}
			next_focus = "Edit agent"
			_fetch()
		else:
			_notice()
		return
	match action:
		"roster":
			roster = reply
			if next_focus == "first_survivor":
				next_focus = "Direct Recruit" if roster.recruits.is_empty() else "Agent"+str(roster.recruits[0].id)
			menu.redraw(next_focus)
			if not message.is_empty(): _notice()
		"edit","draft":
			rules = reply.rules
			design = reply.recruit if action=="edit" else reply.draft
			menu.show_design()
		"create","random","save":
			selected_agent = reply.recruit.id
			if action=="create": shooter_presets.adopt(selected_agent)
			next_focus = "Edit agent" if action=="save" else "Agent"+selected_agent
			random_key = ""
			direct_key = ""
			design = {}
			_fetch()
		"release","rename":
			if action=="release": selected_agent = ""
			next_focus = "BranchName" if action=="rename" else "first_survivor"
			_fetch()

func _notice() -> void:
	var notice := ui.stage.get_node_or_null("BranchNotice") as Label
	if not notice:
		notice = ui._text("",308,616,571,40,16,ui.INK)
		notice.name = "BranchNotice"
	notice.text = tr(message)
	message = ""

func place_portrait(record: Dictionary, node_name: String, box: Rect2) -> void:
	if not is_instance_valid(portrait):
		portrait = Portrait.new()
	elif portrait.get_parent():
		portrait.get_parent().remove_child(portrait)
	portrait.name = node_name
	ui._place(portrait,box)
	portrait.show()
	var person := {}
	if not record.is_empty():
		person = {"id":record.get("id",""),"profile":{"appearance":record.appearance,"vibe":record.vibe}}
	portrait.show_agent(person)

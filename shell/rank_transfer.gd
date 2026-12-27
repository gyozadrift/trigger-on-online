# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Node

signal status_changed(state: String)
signal key_ready(public_key: String, version: int, content_sha256: String)

signal field_entered(setup: Dictionary)
signal field_frame(frame: Dictionary)
signal field_fx(tick: int, items: Array)
# One line of the seat's world feed: lasting changes, in order, none dropped.
signal field_world(place: int, part: int, parts: int, text: String)
# The worker committed the match's final record: tick, reason and who left.
signal match_ended(ending: Dictionary)

# Assign the shell's account.gd node. Its ID guards the operation lifetime;
# it is never used as the seat alias or sent to the worker.
@export var account: Node

const PROGRAM := "account/TriggerOnAccount.exe"
const PIPE_LIMIT := 16384
const REPLY_LIMIT := 512
# The match has its own connection, the helper's, so it outlives the account service: these account states keep it, and
# the account asks again meanwhile. Any other (a sign-out, a refused sign-in) ends it. An update waits until after it.
const KEPT := ["ready", "connecting", "renewing", "unavailable", "full", "maintenance", "update_required"]
const FAILURES := ["udp_unavailable", "invalid_ticket", "recorder_unavailable", "content_mismatch", "unavailable", "stopped"]

var launcher := Thread.new()
var pid := -1
var pipe: FileAccess
var diagnostics: FileAccess
var incoming := PackedByteArray()
var request_data := {}
var phase := "idle"
var deadline := 0
var serial := 0
var bound_account: Node
var owner_id := ""
var field_allowed := false
var field_slug := ""
var field_state := "off"
var seasonal := false
var start_map := ""
var reveal_ready := false
var last_tick := -1
var ended := false
var confirmed_sequence := 0
var last_seq := 0
var desk_seq := 0
var next_move_us := 0
const SAFE_INT := 9007199254740991

func _ready() -> void:
	# Poll before CityWalk poses the agents. Reacquiring a contact after a
	# skipped snapshot resets its rig, which must be posed again before draw.
	process_priority = -1
	set_process(phase != "idle")

func _matches(value: String, pattern: String) -> bool:
	return RegEx.create_from_string(pattern).search(value) != null

func valid_seat(value: Variant) -> bool:
	return value is String and _matches(value, "\\A(?:dev-[a-p]|desk-[a-d]|fighter-(?:[1-9]|1[0-6])|operator-[1-4])\\z")

func begin(fixture: String, seat: String, map_id: String) -> void:
	stop()
	if not _matches(fixture, "\\A[0-9a-f]{32}\\z") or not valid_seat(seat):
		_fail("invalid_ticket")
		return
	if not _matches(map_id, "\\A[a-z0-9][a-z0-9_-]{0,63}\\z"):
		_fail("content_mismatch")
		return
	if not is_instance_valid(account) or not account.has_signal("status_changed") or account.get("state") != "ready":
		_fail("unavailable")
		return
	var id: Variant = account.get("account_id")
	if not id is String or id.is_empty():
		_fail("unavailable")
		return
	bound_account = account
	owner_id = id
	bound_account.connect("status_changed", _account_changed)
	bound_account.tree_exiting.connect(_account_exiting)
	var path := OS.get_executable_path().get_base_dir().path_join(PROGRAM)
	if not FileAccess.file_exists(path):
		_fail("unavailable")
		return
	request_data = {"op":"prepare", "fixture":fixture, "seat":seat, "map_id":map_id}
	field_allowed = true
	field_slug = map_id
	seasonal = seat.begins_with("fighter-") or seat.begins_with("operator-")
	phase = "launch"
	deadline = Time.get_ticks_msec() + 20000
	if launcher.start(_launch.bind(path)) != OK:
		_fail("unavailable")
		return
	set_process(true)

func _launch(path: String) -> Dictionary:
	var args := preload("res://shell/service_binding.gd").arguments()
	args.append("--rank-seat")
	return OS.execute_with_pipe(path, args, false)

func _collect() -> void:
	var child: Dictionary = launcher.wait_to_finish()
	if not child.is_empty():
		pid = child.pid
		pipe = child.stdio
		diagnostics = child.stderr

func _send(message: Dictionary) -> bool:
	if pipe == null:
		return false
	var bytes := (JSON.stringify(message) + "\n").to_utf8_buffer()
	if bytes.size() > PIPE_LIMIT:
		return false
	pipe.store_buffer(bytes)
	return pipe.get_error() == OK

func provide(grant: Dictionary) -> void:
	if phase != "grant" or not _same_account():
		_fail("unavailable")
		return
	# Godot's JSON parser represents JSON numbers as floats. Restore the
	# integral wire type without accepting fractional ports or rounding them.
	var admission := grant.duplicate(false)
	for field in ["worker_port", "version", "generation", "seat_generation"]:
		var value: Variant = admission.get(field)
		if value is float:
			var generation_field: bool = field in ["generation", "seat_generation"]
			var minimum := 0 if generation_field else 1
			var maximum := 9007199254740991 if generation_field else 65535
			if not is_finite(value) or value < minimum or value > maximum or floor(value) != value:
				_fail("invalid_ticket")
				return
			admission[field] = int(value)
	phase = "connect_sent"
	deadline = Time.get_ticks_msec() + 16000
	if not _send({"op":"connect", "admission":admission}):
		_fail("unavailable")

func deploy() -> bool:
	if phase!="paired" or field_state!="loading" or not _same_account(): return false
	field_state = "deployed"
	deadline = Time.get_ticks_msec() + 55000
	if _send({"op":"deployed","v":1}): return true
	_fail("unavailable")
	return false

func enter_field() -> void:
	if phase != "paired" or not field_allowed or field_state != "off" or not _same_account():
		return
	field_state = "entering"
	deadline = Time.get_ticks_msec() + 10000
	if not _send({"v":1, "op":"enter"}):
		_fail("unavailable")

func _axes(values: Array, size_required: int) -> bool:
	if values.size() != size_required:
		return false
	for value in values:
		if not value is int or value < -1000 or value > 1000:
			return false
	return true

# `reach`: how far from the chest, in centimetres, the reticle rests along `sight`.
func move(sequence: int, movement: Array, aim: Array, buttons: int, hands := 0, presses := 0, cycles := 0, sight: Array = [], reach := 0) -> bool:
	if phase != "paired" or field_state != "ready" or not _same_account():
		return false
	if sequence <= last_seq or sequence > SAFE_INT or buttons < 0 or buttons > 127:
		return false
	if hands < 0 or hands > 15 or presses < 0 or presses > 255 or cycles < 0 or cycles > 255:
		return false
	if not _axes(movement, 2) or not _axes(aim, 3) or not _axes(sight, 3) or reach < 0 or reach > 65535:
		return false
	var now := Time.get_ticks_usec()
	if now < next_move_us:
		return false
	next_move_us = now + 8334
	last_seq = sequence
	if not _send({"v":1, "op":"move", "seq":sequence, "move":movement, "aim":aim, "buttons":buttons, "hands":hands, "presses":presses, "cycles":cycles, "sight":sight, "reach":reach}):
		# The field asks from inside its own frame, and failing here would take it away under itself. _process first reads
		# what the helper left, which may be the ending, and fails by this time at the latest.
		if deadline == 0: deadline = Time.get_ticks_msec() + 1000
		return false
	return true

func desk_action(command: Dictionary) -> int:
	if phase != "paired" or field_state != "ready" or not _same_account(): return 0
	desk_seq += 1
	return desk_seq if _send(command.merged({"v":1,"op":"desk","seq":desk_seq})) else 0

# R is reliable like the panel keys. It carries the look at the press.
func field_call(front: Vector3, left: bool) -> bool:
	if phase != "paired" or field_state != "ready" or not _same_account(): return false
	var aim := [roundi(front.x*1000),roundi(front.z*1000),roundi(front.y*1000)]
	return _send({"v":1,"op":"call","aim":aim,"left":int(left)})

# Frozen's in-field Shooter panel: one key of one hand, raised or lowered.
func panel(edge: int, sight: Array = [], reach := 0) -> bool:
	# 56..91: the Shooter panel's keys. 96..104: F; Z, C; Ctrl+Z, Ctrl+C; the wheel with Z or C held. 105, 106: Ctrl+J, J.
	# 107..112: the three reserve rows for the left hand, then the right.
	if phase != "paired" or field_state != "ready" or not _same_account() or edge < 56 or edge > 112 or (edge > 91 and edge < 96): return false
	if not sight.is_empty():
		if edge not in [99,100] or not _axes(sight,3) or reach<0 or reach>65535: return false
		return _send({"v":1,"op":"panel","edge":edge,"sight":sight,"reach":reach})
	return _send({"v":1,"op":"panel","edge":edge})

# A Shooter slot's [power, speed, range, pieces, tracking] for its next cube, all at once.
func tune(slot: int, values: Array) -> bool:
	if phase != "paired" or field_state != "ready" or not _same_account(): return false
	return _send({"v":1,"op":"tune","slot":slot,"shares":values.slice(0,3),"pieces":values[3],"tracking":values[4]})

# A loose Viper's saved routes after an edit in the field menu, in thousandths, in
# the worker's order (the default route first). `mapping` says where each of the
# `old` routes now is. The worker may refuse: a gun's route stays as fitted.
func bank(slot: int, old: int, mapping: Array, routes: Array) -> bool:
	if phase != "paired" or field_state != "ready" or not _same_account() or slot < 0 or slot > 7: return false
	return _send({"v":1,"op":"bank","slot":slot,"old":old,"mapping":mapping,"routes":routes})

func request_reveal() -> void:
	# Even if the helper just closed, drain its final messages before
	# deciding whether the transfer failed or the match ended.
	if field_state == "ready" and _same_account(): _send({"v":1,"op":"reveal"})

# The account names nobody while the service is lost. It names the same player again afterwards, or the match ends.
func _keeps(state: String, id: String) -> bool:
	return state in KEPT and (id == owner_id or (id.is_empty() and state != "ready"))

func _same_account() -> bool:
	return bound_account == account and _account_keeps()

func _account_keeps() -> bool:
	return is_instance_valid(bound_account) and _keeps(str(bound_account.get("state")), str(bound_account.get("account_id")))

# From the helper's start until the match has ended or its own connection is lost.
func in_play() -> bool:
	return phase != "idle" and not ended and _account_keeps()

func _account_changed(state: String, id: String, _display_name: String) -> void:
	if not _keeps(state, id):
		_fail("unavailable")

func _account_exiting() -> void:
	stop()

func _process(_delta: float) -> void:
	if not _same_account() or (deadline != 0 and Time.get_ticks_msec() >= deadline):
		_fail("unavailable")
		return
	if launcher.is_started():
		if launcher.is_alive():
			return
		_collect()
		if pid == -1 or not _send(request_data):
			_fail("unavailable")
			return
		request_data.clear()
		phase = "key"
	if pipe == null or diagnostics == null:
		_fail("unavailable")
		return
	diagnostics.get_buffer(256) # Never forward or log child diagnostics.
	var reply_bound := PIPE_LIMIT if field_state != "off" else REPLY_LIMIT
	if field_state == "entering": reply_bound = 49152
	# In the field a broken wall arrives as tens of kilobytes of world lines:
	# take them in one frame, so the views behind them are not held back.
	var chunk := pipe.get_buffer(65536 if field_state != "off" else 2048)
	incoming.append_array(chunk)
	var run := serial
	while true:
		var nl := incoming.find(10)
		if nl < 0:
			break
		if nl == 0 or nl + 1 > reply_bound:
			_fail("unavailable")
			return
		var line := incoming.slice(0, nl)
		incoming = incoming.slice(nl + 1)
		for byte in line:
			if byte < 32 or byte > 126:
				_fail("unavailable")
				return
		var parser := JSON.new()
		if parser.parse(line.get_string_from_ascii()) != OK or not parser.data is Dictionary:
			_fail("unavailable")
			return
		_receive(parser.data)
		# A synchronous signal handler can provide(), stop(), or begin again.
		if serial != run:
			return
	if incoming.size() >= reply_bound or (chunk.is_empty() and not OS.is_process_running(pid)):
		_fail("unavailable")

func _receive(msg: Dictionary) -> void:
	if msg.get("op") == "confirmed" and phase == "paired" and field_state == "ready":
		confirmed_sequence = maxi(confirmed_sequence,mini(int(msg.ack),last_seq))
		return
	# The helper validates exact wire types, dimensions and seat before IPC.
	if msg.get("op") == "field" and phase == "paired" and field_state == "entering":
		if msg.get("v") != 1 or str(msg.get("map_id")).get_slice(".",0) != field_slug:
			_fail("unavailable")
			return
		field_state = "loading" if seasonal else "ready"
		deadline = 0
		field_entered.emit(msg)
		return
	if msg.get("op")=="conditions" and phase=="paired" and field_state=="deployed":
		if msg.get("v")!=1 or str(msg.get("map_id")).get_slice(".",0)!=field_slug:
			_fail("unavailable")
			return
		start_map = msg.map_id
		field_state = "ready"
		deadline = 0
		return
	if msg.get("op") == "frame" and phase == "paired" and field_state == "ready":
		if msg.get("v") != 1 or not msg.has("tick"):
			_fail("unavailable")
			return
		var tick := int(msg.tick)
		if tick > last_tick:
			last_tick = tick
			if msg.get("reveal",false): reveal_ready = true
			confirmed_sequence = maxi(confirmed_sequence,mini(int(msg.confirmed),last_seq))
			field_frame.emit(msg)
		return
	if msg.get("op") == "fx" and phase == "paired" and field_state == "ready":
		# The rest of a view's Trigger items; the helper has checked their shape.
		if msg.get("v") == 1 and msg.get("fx") is Array and int(msg.get("tick",-1)) == last_tick:
			field_fx.emit(last_tick,msg.fx)
		return
	if msg.get("op") == "world" and phase == "paired" and field_state == "ready":
		# The helper has checked the line's shape and bounds.
		field_world.emit(int(msg.place),int(msg.part),int(msg.parts),str(msg.text))
		return
	if msg.get("op") == "ended" and phase == "paired" and field_state == "ready" and not ended:
		ended = true
		match_ended.emit(msg)
		return
	if msg.get("op") == "key" and phase == "key" and msg.size() == 4:
		var pk: Variant = msg.get("public_key")
		var sha: Variant = msg.get("content_sha256")
		if msg.get("version") != 9 or not pk is String or not sha is String:
			_fail("unavailable")
			return
		if not _matches(pk, "\\A[A-Za-z0-9_-]{43}\\z") or not _matches(sha, "\\A[0-9a-f]{64}\\z"):
			_fail("unavailable")
			return
		phase = "grant"
		# HTTP has its own per-request timeout. Do not age out the proof key
		# while the player is deciding whether to retry an ambiguous POST.
		deadline = 0
		key_ready.emit(pk, 9, sha)
		return
	if msg.get("op") != "status" or msg.size() != 2 or not msg.get("state") is String:
		_fail("unavailable")
		return
	var state: String = msg.state
	if state == "ended" and ended:
		_fail(state) # The helper closed its connection after the ending.
		return
	if state in FAILURES:
		_fail(state)
		return
	if state == "connecting" and phase == "connect_sent":
		phase = "connecting"
	elif state == "seated" and phase == "connecting":
		phase = "seated"
		deadline = 0 # QUIC idle and ping deadlines now apply in the child.
	elif state == "paired" and phase == "seated":
		phase = "paired"
	else:
		_fail("unavailable")
		return
	status_changed.emit(state)

func _fail(state: String) -> void:
	# After the ending, the helper closing its pipe is the normal exit.
	var finished := ended
	stop()
	if not finished: status_changed.emit(state)

func stop() -> void:
	serial += 1
	field_allowed = false
	field_state = "off"
	reveal_ready = false
	seasonal = false
	start_map = ""
	last_tick = -1
	ended = false
	confirmed_sequence = 0
	last_seq = 0
	desk_seq = 0
	next_move_us = 0
	phase = "idle"
	deadline = 0
	set_process(false)
	if is_instance_valid(bound_account):
		if bound_account.is_connected("status_changed", _account_changed):
			bound_account.disconnect("status_changed", _account_changed)
		if bound_account.tree_exiting.is_connected(_account_exiting):
			bound_account.tree_exiting.disconnect(_account_exiting)
	bound_account = null
	owner_id = ""
	# Reap even a launch racing with logout or window destruction.
	if launcher.is_started():
		_collect()
	if pid != -1 and OS.is_process_running(pid):
		OS.kill(pid)
	if pipe != null:
		pipe.close()
	if diagnostics != null:
		diagnostics.close()
	pipe = null
	diagnostics = null
	pid = -1
	incoming.clear()
	request_data.clear()

func _exit_tree() -> void:
	stop()

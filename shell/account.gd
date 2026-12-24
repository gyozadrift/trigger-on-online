# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Node

signal status_changed(state: String, account_id: String, display_name: String)
signal update_offered

var state := "guest"
var account_id := ""
var display_name := ""
var endpoint := ""
var token := ""
var trust: TLSOptions
var heartbeat := Timer.new()
var lobby := preload("res://shell/service_poll.gd").new()
var identity := preload("res://shell/identity_operation.gd").new()
var browser_login := false
var identity_operation := ""
# When the current sign-in attempt started (Time.get_ticks_msec), for Sign In Again.
var signin_started := 0
# Whether this sign-in attempt replaced an earlier one (Sign In Again), whose page may still be open.
var signin_restarted := false
var renew_at := 0
var logout_pending := false
# The heartbeat retries a lost service with back-off and shows it unavailable only after 3 failures in a row;
# the service's "full" and "maintenance" answers are states of their own, asked again when the service says. Sign-out,
# a POST without a request id, is not retried.
const Policy := preload("res://shell/request_policy.gd")
var policy := Policy.new()
var release_policy := Policy.new()
# What the service has said of maintenance; the title and the room pages show it (ui.gd show_notice).
var notice := preload("res://shell/service_notice.gd").new()
# While nobody is signed in only /v1/release is asked, about this often: it brings the notice and a newer version.
const RELEASE_SECONDS := 300.0
# Every request here: how long it may take, and the largest answer it takes.
const TIMEOUT := 2.5
const LIMIT := 4096
var release_probe: HTTPRequest
var release_turn := 0
# What a background try leaves on screen: only the player's Retry shows "Connecting" from these.
const QUIET := ["unavailable", "full", "maintenance"]
# The only page Download opens. The service says that an update is needed, never where it is, so whoever took the
# service over could not send players to a program of their own.
const UPDATE_PAGE := "https://github.com/gyozadrift/trigger-on-online/releases"
# The service no longer serves this version (426). Nothing else works until the game is updated.
var update_url := ""
# A newer version is out and this one still plays: the title says so, and nothing waits for it.
var update_available := false
# "unavailable" because a sign-in the player started did not finish: the game waits for the player.
var sign_in_ended := false

func _ready() -> void:
	heartbeat.wait_time = 2.0
	heartbeat.one_shot = true
	add_child(heartbeat)
	add_child(lobby)
	add_child(identity)
	identity.event.connect(_identity_event)
	heartbeat.timeout.connect(refresh)
	lobby.completed.connect(_completed)
	var binding := preload("res://shell/service_binding.gd").connection()
	if binding.is_empty():
		return
	var url := str(binding.url)
	var pem := str(binding.pem)
	browser_login = true
	if pem.length() > 8192:
		return
	var issuer := X509Certificate.new()
	if pem.is_empty() or issuer.load_from_string(pem) != OK:
		return
	trust = TLSOptions.client(issuer)
	endpoint = url
	check_release()
	refresh()

# Before signing in, ask the service which versions it serves, so an old game shows the update route at
# once. The service refuses it anyway on every request; this only spares the player a sign-in first.
# One chain for as long as the game runs: each answer sets the next try, and signed in the lobby poll asks instead.
func check_release() -> void:
	if state == "update_required" or not is_inside_tree() or is_instance_valid(release_probe):
		return
	if state == "ready" or not token.is_empty():
		_check_release_in(_release_wait())
		return
	var probe := HTTPRequest.new()
	release_probe = probe
	probe.timeout = TIMEOUT
	probe.max_redirects = 0
	probe.body_size_limit = LIMIT
	add_child(probe)
	probe.set_tls_options(trust)
	probe.request_completed.connect(func(result: int, code: int, headers: PackedStringArray, body: PackedByteArray):
		probe.queue_free()
		release_probe = null
		var reply: Variant = JSON.parse_string(body.get_string_from_utf8()) if body.size() in range(2, LIMIT + 1) else null
		if result != HTTPRequest.RESULT_SUCCESS or code != 200 or body.size() > LIMIT:
			# A lost service is asked again, as the heartbeat is.
			var told: Dictionary = reply if reply is Dictionary else {}
			var answer: Dictionary = release_policy.decide(HTTPClient.METHOD_GET, {}, result, code, headers, told)
			_hear(answer.state, told)
			_check_release_in(maxf(answer.wait, 0.05) if answer.state in ["retry", "full", "maintenance"] else _release_wait())
			return
		_check_release_in(_release_wait())
		if not reply is Dictionary:
			return
		notice.read(reply)
		var mine := str(ProjectSettings.get_setting("application/config/version"))
		if reply.get("minimum") is String and older(mine, reply.minimum):
			update_required(reply)
		elif reply.get("current") is String and older(mine, reply.current):
			update_available = true
			update_offered.emit())
	if probe.request(endpoint + "/v1/release", PackedStringArray([version_header()])) != OK:
		probe.queue_free()
		release_probe = null
		_check_release_in(1.0)

# Only the latest wait asks, so a check started meanwhile leaves one chain, not two.
func _check_release_in(seconds: float) -> void:
	release_turn += 1
	get_tree().create_timer(seconds).timeout.connect(_release_due.bind(release_turn), CONNECT_ONE_SHOT)

func _release_due(turn: int) -> void:
	if turn == release_turn:
		check_release()

# Spread, so games that opened together do not ask together.
func _release_wait() -> float:
	return RELEASE_SECONDS * randf_range(0.8, 1.2)

# The notice learns from every answer but a 200, which is read whole (service_notice.gd read).
func _hear(answer: String, reply: Dictionary) -> void:
	match answer:
		"maintenance": notice.refused(reply)
		"retry": notice.heard = notice.Heard.NOTHING
		_: notice.heard = notice.Heard.ANSWER

# Whether release `mine` is before `minimum`, both MAJOR.MINOR.PATCH; anything else is not older.
static func older(mine: String, minimum: String) -> bool:
	var a := mine.split(".")
	var b := minimum.split(".")
	if a.size() != 3 or b.size() != 3:
		return false
	for i in 3:
		if not a[i].is_valid_int() or not b[i].is_valid_int():
			return false
		if a[i].to_int() != b[i].to_int():
			return a[i].to_int() < b[i].to_int()
	return false

func sign_in() -> void:
	if browser_login and state == "signed_out":
		_begin_identity("signin", "authorizing")

# The title's Sign In Again. The sign-in page gives up on a sign-in after five minutes while the helper
# waits ten (identity_operation.gd), so the player can start a new attempt. identity.start ends this attempt's helper,
# and its loopback listener with it, before starting the next, whose port, state and PKCE verifier are its own: the
# earlier page's callback finds no listener, or one that refuses its state. The button waits until the browser has
# had time to open: the helper starts, checks the service (up to 4 s, player_binding.py) and only then opens the page,
# so an earlier press, a second click or Enter on Sign In / Create Account included, could end an attempt whose page
# is still to come, and that stale page could open after the new one.
const SIGN_IN_AGAIN_AFTER_MS := 10000

# Milliseconds before this attempt's Sign In Again can be used; 0 once it can.
func sign_in_again_in() -> int:
	return maxi(0, signin_started + SIGN_IN_AGAIN_AFTER_MS - Time.get_ticks_msec())

func sign_in_again() -> void:
	if not (browser_login and state == "authorizing" and identity_operation == "signin" and sign_in_again_in() == 0):
		return
	# A sign-in that finished as the player pressed is delivered, not thrown away with its helper.
	if not identity.deliver_written():
		_begin_identity("signin", "authorizing")

func sign_out() -> void:
	if not browser_login or endpoint.is_empty():
		return
	logout_pending = true
	renew_at = 0
	heartbeat.stop()
	# The heartbeat may still be waiting for a reply. Its callback ignores
	# signed-out sessions.
	# Withdraw room consent immediately. Even when the game service is
	# unreachable the helper must retire the refresh grant at the issuer.
	if not token.is_empty():
		var headers := service_headers()
		headers.append("Content-Type: application/json")
		token = ""
		var closing := HTTPRequest.new()
		add_child(closing)
		closing.timeout = TIMEOUT
		closing.max_redirects = 0
		closing.body_size_limit = LIMIT
		closing.set_tls_options(trust)
		closing.request_completed.connect(closing.queue_free.unbind(4))
		if closing.request(endpoint + "/v1/logout", headers, HTTPClient.METHOD_POST, "{}") != OK:
			closing.queue_free()
	_begin_identity("logout", "signing_out")

func renew_session() -> void:
	if browser_login and identity_operation.is_empty() and not logout_pending:
		_begin_identity("renew", state if state == "ready" or state in QUIET else "renewing")

func _begin_identity(action: String, next: String) -> void:
	identity_operation = action
	if action == "signin":
		signin_restarted = state == "authorizing"
		signin_started = Time.get_ticks_msec()
	if next != "ready":
		_set_state(next)
	if not identity.start(action):
		_identity_event({"event":"unavailable"})

func _identity_event(message: Dictionary) -> void:
	var action := identity_operation
	identity_operation = ""
	if message.get("event") == "signed_out":
		token = ""
		renew_at = 0
		logout_pending = false
		_set_state("signed_out")
		return
	if message.get("event") == "access" and action in ["signin","restore","renew"] and not logout_pending:
		var access: Variant = message.get("access")
		var seconds := int(message.get("expires_in", 0))
		if access is String and access.length() <= 3000 and access.split(".").size() == 3 and seconds >= 1 and seconds <= 86400:
			token = access
			renew_at = Time.get_ticks_msec() + maxi(500, (seconds - mini(30, seconds / 4)) * 1000)
			refresh()
			return
	token = ""
	if logout_pending:
		_set_state("revoke_pending")
		return
	sign_in_ended = action == "signin"
	_set_state("unavailable")
	# A restore or renewal lost with the service is tried again, with the same back-off; a sign-in the player started
	# waits for the player.
	if action in ["restore", "renew"]:
		var answer: Dictionary = policy.decide(HTTPClient.METHOD_GET, {}, HTTPRequest.RESULT_CANT_CONNECT, 0, PackedStringArray(), {})
		heartbeat.start(maxf(answer.wait, 0.05))

# Every service request starts from these: the account's bearer token and the game's release version, which a service
# with a minimum refuses without. Built here and nowhere else.
func service_headers() -> PackedStringArray:
	return PackedStringArray(["Authorization: Bearer " + token, version_header()])

static func version_header() -> String:
	return "X-Trigger-On-Version: " + str(ProjectSettings.get_setting("application/config/version"))

func observer_heartbeat() -> void:
	# Each accepted live feed read authenticated this same account. Keep
	# the independent timer for token renewal and if the feed goes quiet.
	if state=="ready" and not logout_pending and Time.get_ticks_msec()+int(heartbeat.wait_time*1000)<renew_at:
		heartbeat.start()

func refresh() -> void:
	if state == "update_required":
		return
	if endpoint.is_empty():
		_set_state("unavailable")
		return
	if not identity_operation.is_empty():
		return
	if browser_login:
		if logout_pending:
			sign_out()
			return
		if token.is_empty():
			_begin_identity("restore", state if state in QUIET else "renewing")
			return
		if Time.get_ticks_msec() >= renew_at:
			renew_session()
			return
	if lobby.busy():
		return
	heartbeat.stop()
	if state != "ready" and not state in QUIET:
		_set_state("connecting")
	if not lobby.ask(endpoint, "/v1/lobby", service_headers(), trust, TIMEOUT, LIMIT):
		_answered(HTTPRequest.RESULT_CANT_CONNECT, 0, PackedStringArray(), {})

# The player's Retry: shows "Connecting" while it asks, which a background try does not.
func retry() -> void:
	if state in QUIET:
		_set_state("connecting")
	refresh()

# The next lobby poll: the service's interval, but never past the token's renewal.
func _next_poll(poll: float) -> float:
	if renew_at <= 0:
		return poll
	return minf(poll, maxf(0.05, (renew_at - Time.get_ticks_msec()) / 1000.0))

func _completed(result: int, code: int, headers: PackedStringArray, body: PackedByteArray) -> void:
	if browser_login and (token.is_empty() or logout_pending):
		return
	if result == HTTPRequest.RESULT_SUCCESS and code == 200:
		var parser := JSON.new()
		if parser.parse(body.get_string_from_utf8()) == OK:
			var reply: Variant = parser.data
			if (reply is Dictionary and reply.get("version") == 1 and reply.get("account_id") is String
				and reply.account_id.length() in range(1,65) and (account_id.is_empty() or account_id == reply.account_id)
				and reply.get("display_name") is String and reply.display_name.length() in range(1, 65)):
				policy.decide(HTTPClient.METHOD_GET, {}, result, code, headers, reply)
				notice.read(reply)
				_set_state("ready", reply.account_id, reply.display_name)
				heartbeat.start(_next_poll(Policy.poll_seconds(reply)))
				return
			if reply is Dictionary and reply.get("account_id") is String:
				sign_out()
				return
		# Not the service's own answer: a poll that was lost, which ends no match.
		_answered(HTTPRequest.RESULT_CANT_CONNECT, 0, PackedStringArray(), {})
		return
	if code == 426:
		var told: Variant = JSON.parse_string(body.get_string_from_utf8()) if body.size() in range(2, LIMIT + 1) else null
		update_required(told if told is Dictionary else {})
		return
	if browser_login and code == 401:
		if state == "connecting":
			sign_out()
			return
		token = ""
		_set_state("renewing")
		renew_session()
		return
	var parsed: Variant = JSON.parse_string(body.get_string_from_utf8()) if body.size() in range(2, LIMIT + 1) else null
	_answered(result, code, headers, parsed if parsed is Dictionary else {})

func _answered(result: int, code: int, headers: PackedStringArray, reply: Dictionary) -> void:
	var answer: Dictionary = policy.decide(HTTPClient.METHOD_GET, {}, result, code, headers, reply)
	_hear(answer.state, reply)
	match answer.state:
		"full", "maintenance":
			_set_state(answer.state)
			heartbeat.start(answer.wait)
		"retry":
			if answer.unavailable:
				_set_state("unavailable")
			elif state != "ready" and not state in QUIET:
				_set_state("connecting")
			heartbeat.start(maxf(answer.wait, 0.05))
		_:
			# Refused, not lost: asking soon changes nothing, but the title says the game keeps trying, and a match
			# may be waiting for the account.
			_set_state("unavailable")
			heartbeat.start(Policy.CAP_SECONDS)

# The service's 426, from the heartbeat or from Branch: the update route, and no retry, since asking again
# cannot change the answer.
func update_required(_reply: Dictionary) -> void:
	update_url = UPDATE_PAGE
	heartbeat.stop()
	_set_state("update_required")

# Another request of this account was told the service is full (branch_session.gd): the whole game waits.
func server_full(wait: float) -> void:
	if state in ["ready", "connecting", "unavailable"]:
		_set_state("full")
		heartbeat.start(maxf(wait, 0.05))

# The same for maintenance.
func server_maintenance(reply: Dictionary, wait: float) -> void:
	if state in ["ready", "connecting", "unavailable"]:
		notice.refused(reply)
		_set_state("maintenance")
		heartbeat.start(maxf(wait, 0.05))

func _set_state(next: String, id := "", title := "") -> void:
	if next == state and id == account_id and display_name == title:
		return
	# The update route lasts until the game is updated and started again: a late sign-in answer does not end it.
	if state == "update_required":
		return
	if next != "unavailable":
		sign_in_ended = false
	state = next
	account_id = id
	display_name = title
	status_changed.emit(state, account_id, display_name)

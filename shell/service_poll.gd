# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Node
# One GET at a time, on a thread of its own. The lobby is asked every 2 s, in a match too, and a TLS handshake is
# several milliseconds of work, which the drawing thread cannot spare. Godot's threaded HTTPRequest will not do: it
# reads blocking, and at its timeout the game waits for that read, so a service that takes a request and then says
# nothing would stop the whole game until the connection closed. Here no read blocks, and the time limit is the clock's.

# As HTTPRequest's request_completed, results included.
signal completed(result: int, code: int, headers: PackedStringArray, body: PackedByteArray)

const PAUSE_USEC := 2000
const REFUSED := {
	HTTPClient.STATUS_CANT_RESOLVE: HTTPRequest.RESULT_CANT_RESOLVE,
	HTTPClient.STATUS_CANT_CONNECT: HTTPRequest.RESULT_CANT_CONNECT,
	HTTPClient.STATUS_TLS_HANDSHAKE_ERROR: HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR}

var worker := Thread.new()
var quitting := false

# The engine turns processing on as the node becomes ready. Only a request in flight needs it.
func _ready() -> void:
	set_process(busy())

func _exit_tree() -> void:
	drop()

func busy() -> bool:
	return worker.is_started()

# `origin` is https://host:port, or http:// against a test's own server. False when nothing was sent.
func ask(origin: String, path: String, headers: PackedStringArray, trust: TLSOptions, seconds: float, limit: int) -> bool:
	if busy():
		return false
	quitting = false
	if worker.start(_fetch.bind(origin, path, headers, trust, Time.get_ticks_msec() + int(seconds * 1000), limit)) != OK:
		return false
	set_process(true)
	return true

# Forgets the request in flight, if any.
func drop() -> void:
	set_process(false)
	quitting = true
	if worker.is_started():
		worker.wait_to_finish()

func _process(_delta: float) -> void:
	if worker.is_alive():
		return
	set_process(false)
	var answer: Array = worker.wait_to_finish()
	completed.emit(answer[0], answer[1], answer[2], answer[3])

static func _failed(result: int) -> Array:
	return [result, 0, PackedStringArray(), PackedByteArray()]

func _fetch(origin: String, path: String, headers: PackedStringArray, trust: TLSOptions, deadline: int, limit: int) -> Array:
	var secure := origin.begins_with("https://")
	var place := origin.trim_prefix("https://").trim_prefix("http://").split(":")
	var client := HTTPClient.new()
	if client.connect_to_host(place[0], place[1].to_int() if place.size() == 2 else (443 if secure else 80),
			trust if secure else null) != OK:
		return _failed(HTTPRequest.RESULT_CANT_CONNECT)
	var sent := false
	var answered := false
	var told := -1
	var body := PackedByteArray()
	while not quitting:
		if Time.get_ticks_msec() >= deadline:
			return _failed(HTTPRequest.RESULT_TIMEOUT)
		client.poll()
		var status := client.get_status()
		answered = answered or client.has_response()
		if status in REFUSED:
			return _failed(REFUSED[status])
		if status == HTTPClient.STATUS_BODY:
			told = client.get_response_body_length()    # Forgotten once the connection closes.
			body.append_array(client.read_response_body_chunk())
			if body.size() > limit:
				return _failed(HTTPRequest.RESULT_BODY_SIZE_LIMIT_EXCEEDED)
			# The answer is whole. The service closes the connection behind it, and one more poll would log that as a
			# TLS error each time.
			if told >= 0 and body.size() == told:
				break
		elif status == HTTPClient.STATUS_CONNECTED and not sent:
			if client.request(HTTPClient.METHOD_GET, path, headers) != OK:
				return _failed(HTTPRequest.RESULT_CONNECTION_ERROR)
			sent = true
		elif status in [HTTPClient.STATUS_CONNECTED, HTTPClient.STATUS_DISCONNECTED, HTTPClient.STATUS_CONNECTION_ERROR]:
			break
		OS.delay_usec(PAUSE_USEC)
	if not answered or quitting:
		return _failed(HTTPRequest.RESULT_CONNECTION_ERROR)
	if told >= 0 and told != body.size():
		return _failed(HTTPRequest.RESULT_CONNECTION_ERROR)
	var code := client.get_response_code()
	# The service never sends the game elsewhere.
	if code >= 300 and code < 400:
		return _failed(HTTPRequest.RESULT_REDIRECT_LIMIT_REACHED)
	return [HTTPRequest.RESULT_SUCCESS, code, client.get_response_headers(), body]

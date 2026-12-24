# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted
# The game's one policy for service requests: what to do after each answer. The contract with the
# service, the 503 shape, `Retry-After` and `poll_seconds`, is the service's.
# A request path keeps one of these per channel and asks it after every completed request.

const BASE_SECONDS := 1.0          # The first back-off's ceiling; it doubles per failure in a row.
const CAP_SECONDS := 60.0          # No back-off waits longer.
const UNAVAILABLE_AFTER := 3       # Failures in a row before the game shows the service as unavailable.
const POLL_BOUNDS := Vector2(1.0, 30.0)
const RETRY_AFTER_BOUNDS := Vector2(5.0, 300.0)
const DEFAULT_POLL_SECONDS := 2.0
# The service's answer when an account has used its day's traffic (the service's own
# text). The game shows it where it shows a refusal; game_locale.gd has its Japanese.
const DAILY_TRAFFIC := "Daily traffic limit reached. Try again after 00:00 UTC."
# And when an account asks to watch a second match in a UTC day (WATCH_REFUSAL there).
const DAILY_WATCH := "You can watch one match a day. Try again after 00:00 UTC."
# The failures that happen before the request reaches the service. Any other transport failure (a timeout, no answer)
# may come after the service started answering, and so after it charged the read.
const UNSENT := [HTTPRequest.RESULT_CANT_CONNECT, HTTPRequest.RESULT_CANT_RESOLVE, HTTPRequest.RESULT_CONNECTION_ERROR,
	HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR]

var failures := 0
var rng := RandomNumberGenerator.new()


func _init(seed_value := -1) -> void:
	if seed_value >= 0:
		rng.seed = seed_value
	else:
		rng.randomize()


# What to do with a completed request. `method` is HTTPClient's; `body` is what was sent (a POST or PUT is retried
# only when it carries a `request_id`, which makes it safe to send twice); `reply` is the parsed JSON, or {}.
# Returns {"state": "ok" | "failed" | "retry" | "full" | "maintenance", "wait": seconds before the next try, "unavailable": bool}.
# "failed" is an answer the request path shows as it is (a 4xx, or a request that is not retried). A 429 is overload
# only with `Retry-After`; without it, it is the service's own pacing or quota answer (an observer read before the next
# frame, a room or replay allowance), which asking again cannot change.
func decide(method: int, body: Dictionary, result: int, code: int, headers: PackedStringArray, reply: Dictionary) -> Dictionary:
	var transport := result != HTTPRequest.RESULT_SUCCESS
	if not transport and code < 500 and not (code == 429 and _retry_after(headers) > 0.0):
		failures = 0
		return {"state": "ok" if code < 400 else "failed", "wait": 0.0, "unavailable": false}
	var safe := method == HTTPClient.METHOD_GET or body.has("request_id")
	if not transport and code == 503 and str(reply.get("reason", "")) == "full":
		# Not a failure of the service: it answers, and says when to come back.
		failures = 0
		var told := _seconds(reply.get("retry_after"), _retry_after(headers))
		return {"state": "full", "wait": clampf(told if told > 0.0 else RETRY_AFTER_BOUNDS.x, RETRY_AFTER_BOUNDS.x, RETRY_AFTER_BOUNDS.y), "unavailable": false}
	if not transport and code == 503 and str(reply.get("reason", "")) == "maintenance":
		# As full, but every game is told the same end: each waits up to a fifth less or more, so they do not all
		# return in the same second.
		failures = 0
		var told := _seconds(reply.get("retry_after"), _retry_after(headers))
		var middle := clampf(told if told > 0.0 else RETRY_AFTER_BOUNDS.x, RETRY_AFTER_BOUNDS.x, RETRY_AFTER_BOUNDS.y)
		return {"state": "maintenance", "wait": rng.randf_range(maxf(RETRY_AFTER_BOUNDS.x, middle * 0.8),
			minf(RETRY_AFTER_BOUNDS.y, middle * 1.2)), "unavailable": false}
	failures += 1
	var unavailable := failures >= UNAVAILABLE_AFTER
	if not safe:
		return {"state": "failed", "wait": 0.0, "unavailable": unavailable}
	# Full jitter: anywhere from 0 to the ceiling, so many games that lost the service at once do not return together.
	var wait := rng.randf_range(0.0, minf(CAP_SECONDS, BASE_SECONDS * pow(2.0, failures - 1)))
	var told := _retry_after(headers)
	if told > 0.0:
		wait = maxf(wait, clampf(told, RETRY_AFTER_BOUNDS.x, RETRY_AFTER_BOUNDS.y))
	return {"state": "retry", "wait": wait, "unavailable": unavailable}


# The lobby's poll interval: the service's `poll_seconds`, within fixed bounds, or the game's own 2 s without one.
static func poll_seconds(reply: Dictionary) -> float:
	var value: Variant = reply.get("poll_seconds")
	if not (value is int or value is float) or is_nan(float(value)):
		return DEFAULT_POLL_SECONDS
	return clampf(float(value), POLL_BOUNDS.x, POLL_BOUNDS.y)


static func _retry_after(headers: PackedStringArray) -> float:
	for line in headers:
		if line.to_lower().begins_with("retry-after:"):
			return _seconds(line.substr(12).strip_edges(), 0.0)
	return 0.0


# A number of seconds from a JSON value or a header's text; an HTTP date or anything else is not one.
static func _seconds(value: Variant, otherwise: float) -> float:
	if value is int or value is float:
		return float(value) if float(value) > 0.0 and not is_nan(float(value)) else otherwise
	if value is String and value.is_valid_int():
		return float(value.to_int()) if value.to_int() > 0 else otherwise
	return otherwise


# Whether a failed request may have reached the service: a path whose reads are charged as they start (a recording)
# does not send those again.
static func reached(result: int) -> bool:
	return result != HTTPRequest.RESULT_SUCCESS and not result in UNSENT


# Whether an answer is the service's refusal for an account past its day's traffic.
static func daily_traffic(code: int, reply: Variant) -> bool:
	return code == 429 and reply is Dictionary and reply.get("error") == "daily_traffic"


# The English text of the service's refusal for the account's day, its traffic or its one watched match; or "".
static func daily_refusal(code: int, reply: Variant) -> String:
	if daily_traffic(code, reply): return DAILY_TRAFFIC
	if code == 429 and reply is Dictionary and reply.get("error") == "daily_watch": return DAILY_WATCH
	return ""

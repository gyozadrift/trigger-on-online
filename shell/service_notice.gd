# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted
# Maintenance of the service, announced or running: the optional `notice` in the 200 replies of /v1/lobby and
# /v1/release, and the 503 whose reason is "maintenance". The service gives seconds, never a time of day: they are kept
# against the PC's running time (Time.get_ticks_msec) and shown in its own local time.

const MOST_AHEAD := 604800     # `in`: up to a week before the start.
const MOST_LASTING := 86400    # `for`, and the `retry_after` a time is shown from: up to a day.
# How long after the end a service that does not answer is still called maintenance.
const OVERDUE_MSEC := 6 * 3600 * 1000
# How long before its announced start maintenance may begin and still be that one.
const EARLY_MSEC := 600 * 1000
const TEXT := {
	"before": ["Maintenance %s to %s", "メンテナンス：%s～%s"],
	"until": ["Server maintenance until about %s", "メンテナンス中（%s頃まで）"],
	"longer": ["Maintenance is taking longer than planned.", "メンテナンスが予定より長引いています。"],
	"now": ["Server maintenance. The game tries again by itself.", "メンテナンス中です。自動で再接続します。"]
}
const MONTHS := ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

# The service's last word: another answer, "maintenance", or none at all.
enum Heard { ANSWER, MAINTENANCE, NOTHING }

var known := false     # A window is known; `starts` and `ends` are in Time.get_ticks_msec().
var starts := 0
var timed := false     # Its end is known too.
var ends := 0
var heard := Heard.ANSWER


# A 200 reply. One without a notice, or with anything but the agreed one, clears what was known.
func read(reply: Dictionary) -> void:
	heard = Heard.ANSWER
	known = false
	timed = false
	var notice: Variant = reply.get("notice")
	if not notice is Dictionary or notice.size() != 3 or not notice.get("kind") is String or notice.kind != "maintenance":
		return
	if not _whole(notice.get("in"), 0, MOST_AHEAD) or not _whole(notice.get("for"), 1, MOST_LASTING):
		return
	known = true
	timed = true
	starts = Time.get_ticks_msec() + int(notice["in"]) * 1000
	ends = starts + int(notice["for"]) * 1000


# A 503 for maintenance. Without a usable `retry_after` an end that was announced still stands, if its window has begun
# or is about to: maintenance well before it is another one.
func refused(reply: Dictionary) -> void:
	heard = Heard.MAINTENANCE
	var now := Time.get_ticks_msec()
	if not known or starts - now > EARLY_MSEC:
		timed = false
		starts = now
	starts = mini(starts, now)
	known = true
	if _whole(reply.get("retry_after"), 1, MOST_LASTING):
		timed = true
		ends = now + int(reply.retry_after) * 1000


func begun() -> bool:
	return known and Time.get_ticks_msec() >= starts


# What to show now, or "" when there is nothing to say of maintenance.
func text(japanese: bool) -> String:
	if not known:
		return ""
	var now := Time.get_ticks_msec()
	var language := int(japanese)
	if now < starts:
		return TEXT.before[language] % [_clock(starts, now, japanese), _clock(ends, starts, japanese, now)]
	if timed and now < ends:
		return TEXT.until[language] % _clock(ends, now, japanese)
	if heard == Heard.ANSWER or (heard == Heard.NOTHING and now >= (ends if timed else starts) + OVERDUE_MSEC):
		return ""
	return TEXT.longer[language] if timed else TEXT.now[language]


# JSON numbers arrive as floats: a whole number within the bounds, and nothing else.
static func _whole(value: Variant, least: int, most: int) -> bool:
	return (value is int or value is float) and value >= least and value <= most and floorf(value) == value


# The tick `at` as local time, with its date unless that is the day of the tick `beside`. `now` is the present tick.
func _clock(at: int, beside: int, japanese: bool, now := beside) -> String:
	var local := int(Time.get_unix_time_from_system()) + int(Time.get_time_zone_from_system().bias) * 60
	return clock(local + roundi((at - now) / 1000.0), local + roundi((beside - now) / 1000.0), japanese)


# Seconds of local time in words, to the nearest minute: each poll counts the seconds anew, and 9:59:59 is 10:00.
static func clock(at: int, beside: int, japanese: bool) -> String:
	var time := Time.get_datetime_dict_from_unix_time(nearest_minute(at))
	var day := Time.get_datetime_dict_from_unix_time(nearest_minute(beside))
	var shown := "%d:%02d" % [time.hour, time.minute]
	if not japanese:
		shown = "%d:%02d %s" % [posmod(time.hour - 1, 12) + 1, time.minute, "AM" if time.hour < 12 else "PM"]
	if time.year == day.year and time.month == day.month and time.day == day.day:
		return shown
	return ("%d月%d日 " % [time.month, time.day] if japanese else "%s %d, " % [MONTHS[time.month - 1], time.day]) + shown


static func nearest_minute(seconds: int) -> int:
	return floori((seconds + 30) / 60.0) * 60

# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Node
# The drawn emblems of the squads on one field. A look names its emblem by hash. The fighter is drawn at once
# with the default mark, and the bytes are asked for here: every hash still missing goes in one request, and nothing
# waits for the answer. Without one the default stays.

signal arrived(sha: String, texture: Texture2D)

const Policy := preload("res://shell/request_policy.gd")
const Emblem := preload("res://shell/emblem.gd")
const MOST := 16      # One request's hashes (the service's own limit).
const TEXT := 1240    # An emblem's bytes in base64.
# The hash goes into the request's path, so nothing else a look holds may.
static var named := RegEx.create_from_string("\\A[0-9a-f]{64}\\z")

var account           # The signed-in account (account.gd). Without one, every emblem is the default.
var policy := Policy.new()
var textures := {}    # By hash. Null while it is asked for, and for good when the service does not have it.
var hidden := {}
var missing: Array[String] = []
var asked: Array[String] = []
var next_msec := 0
var channel := HTTPRequest.new()

func _init() -> void:
	channel.max_redirects = 0
	channel.body_size_limit = 64*1024
	# Not threaded: Godot's threaded cancellation waits for a blocking read, so leaving a field could wait for its peer.
	channel.timeout = 10.0
	channel.request_completed.connect(_completed)
	add_child(channel)

# The engine turns processing on as the node becomes ready. Only a missing hash does here.
func _ready() -> void:
	set_process(not missing.is_empty())

# The emblem a look names, or null for the default: `arrived` brings a missing one later.
func texture(sha: Variant) -> Texture2D:
	if account == null or not sha is String or named.search(sha) == null: return null
	if not textures.has(sha):
		textures[sha] = null
		missing.append(sha)
		set_process(true)
	return textures[sha]

# A late answer to a request already in flight must not put the drawing back.
func hide_drawing(sha: String) -> void:
	hidden[sha] = true
	textures[sha] = null
	missing.erase(sha)
	set_process(not missing.is_empty())
	arrived.emit(sha,null)

# On the next frame, so that all the looks of this one go together.
func _process(_delta: float) -> void:
	# Without a token (a renewal that failed during a match) the refusal would lose the emblem for good: it waits.
	if not asked.is_empty() or Time.get_ticks_msec() < next_msec or account.token.is_empty(): return
	set_process(false)
	asked = missing.slice(0,MOST)
	missing = missing.slice(MOST)
	channel.set_tls_options(account.trust)
	if channel.request(account.endpoint+"/v1/emblems/"+",".join(asked),account.service_headers()) != OK:
		_completed(HTTPRequest.RESULT_CANT_CONNECT,0,[],PackedByteArray())

func _completed(result: int, code: int, headers: PackedStringArray, bytes: PackedByteArray) -> void:
	var reply: Variant = JSON.parse_string(bytes.get_string_from_utf8()) if not bytes.is_empty() else null
	var answer := policy.decide(HTTPClient.METHOD_GET,{},result,code,headers,reply if reply is Dictionary else {})
	if answer.state in ["retry","full","maintenance"]:
		for sha in hidden: asked.erase(sha)
		missing = asked+missing
		next_msec = Time.get_ticks_msec()+int(answer.wait*1000)
	elif answer.state == "ok" and reply is Dictionary and reply.get("emblems") is Dictionary:
		for sha in asked:
			if hidden.has(sha): continue
			textures[sha] = _drawn(sha,reply.emblems.get(sha))
			if textures[sha]: arrived.emit(sha,textures[sha])
	asked = []
	set_process(not missing.is_empty())

# Only the very bytes the look named are drawn.
static func _drawn(sha: String, text: Variant) -> Texture2D:
	if not text is String or text.length() != TEXT: return null
	var data := Marshalls.base64_to_raw(text)
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	digest.update(data)
	if digest.finish().hex_encode() != sha: return null
	var texture := Emblem.crest(data,Emblem.CLOTH)
	if texture == null: return null
	# The squad photo is taken by another program, which is sent the drawing itself. A page draws it in the squad's color.
	texture.set_meta(&"text",text)
	return texture

# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Node

signal unavailable

# The release's own tracks, which are not in the public source. They are
# checked against these sizes and hashes.
const TRACKS := {
	"branch.ogg": [1236292, "e3dc87ba3bb2099d0546e1e0ab4c92d91e19863479c0ed65c808f3706a6aa3bf"],
	"title_1.ogg": [1809357, "9c49dbb1c81d2561cf8c303369a7ae66c3a1cea52527629899ecb7130dd5d1aa"],
	"title_2.ogg": [2300519, "08886ffadc005ee2fd0dea6e41acb198be063c0909ebe2b25869fc69385b261c"],
	"title_3.ogg": [1867896, "7edcbc25c69a71201036a5e1cbcf830cceab41e82422fdd9fe646ef4d0602034"]
}
# The result track ships in the field pack, which is mounted before any match.
const STANDINGS := "res://battle_frontend/art/music/standings.ogg"
const BRANCH_LOOP_OFFSET := 6.8434167

var state := "loading"
var cue := ""
var _active := ""
var _loader := Thread.new()
var _tracks: Dictionary
var _titles: Array[AudioStream] = []
var _voices: Dictionary
var _fade: Tween

func _ready() -> void:
	for key in ["title","branch","standings"]:
		var voice := AudioStreamPlayer.new()
		voice.bus = &"Music"
		voice.add_to_group(key + "_music_voice")
		add_child(voice)
		_voices[key] = voice
	var directory := OS.get_executable_path().get_base_dir().path_join("music")
	if OS.has_feature("editor"):
		directory = ProjectSettings.globalize_path("res://build/player/music")
	if _loader.start(_read_tracks.bind(directory),Thread.PRIORITY_LOW) != OK:
		_install({})

static func _read_tracks(directory: String) -> Dictionary:
	var loaded := {}
	for filename: String in TRACKS:
		var file := FileAccess.open(directory.path_join(filename),FileAccess.READ)
		var pin: Array = TRACKS[filename]
		if not file or file.get_length() != pin[0]:
			return {}
		var bytes := file.get_buffer(pin[0])
		file.close()
		if bytes.size() != pin[0]:
			return {}
		var hash := HashingContext.new()
		hash.start(HashingContext.HASH_SHA256)
		hash.update(bytes)
		if hash.finish().hex_encode() != pin[1]:
			return {}
		# Index the authenticated Vorbis data here. The mixer streams the
		# compressed packets from memory throughout playback and looping.
		var stream := AudioStreamOggVorbis.load_from_buffer(bytes)
		if not stream:
			return {}
		stream.loop = true
		stream.loop_offset = BRANCH_LOOP_OFFSET if filename == "branch.ogg" else 0.0
		loaded[filename] = stream
	return loaded

func _process(_delta: float) -> void:
	if not _loader.is_alive():
		_install(_loader.wait_to_finish())

func _exit_tree() -> void:
	if _loader.is_started():
		_loader.wait_to_finish()
	if _fade:
		_fade.kill()
	for voice: AudioStreamPlayer in _voices.values():
		voice.stop()
		voice.stream = null
	_titles.clear()
	_tracks.clear()

func _install(tracks: Dictionary) -> void:
	set_process(false)
	if tracks.is_empty():
		state = "unavailable"
		unavailable.emit()
		return
	_tracks = tracks
	_voices.branch.stream = _tracks["branch.ogg"]
	state = "ready"
	select(cue)

func _next_title(previous: AudioStream) -> AudioStream:
	if _titles.is_empty():
		_titles.assign([_tracks["title_1.ogg"],_tracks["title_2.ogg"],_tracks["title_3.ogg"]])
		_titles.shuffle()
		if _titles.back() == previous:
			_titles.push_front(_titles.pop_back())
	return _titles.pop_back()

func select(next: String) -> void:
	cue = next
	if state != "ready" or _active == cue:
		return
	_active = cue
	if _fade:
		_fade.kill()
	if cue == "title":
		var title: AudioStreamPlayer = _voices.title
		# A fast return can reverse an audible fade. Keep that stream and its
		# position; shuffle when starting a fresh title after the prior one stops.
		if not title.playing:
			var opening := not title.stream and not _fade
			title.stream = _next_title(title.stream)
			if opening:
				title.play()
				return
	if cue == "standings" and not _voices.standings.stream and ResourceLoader.exists(STANDINGS):
		_voices.standings.stream = load(STANDINGS)
	_fade = create_tween().set_parallel()
	for key: String in _voices:
		var voice: AudioStreamPlayer = _voices[key]
		if key == cue and voice.stream:
			if not voice.playing:
				voice.volume_linear = 0.0
				voice.play()
			_fade.tween_property(voice,"volume_linear",1.0,0.16 if key == "title" else 0.35)
		elif voice.playing:
			_fade.tween_property(voice,"volume_linear",0.0,0.28)
	_fade.chain().tween_callback(_stop_inactive)

func _stop_inactive() -> void:
	for key: String in _voices:
		if key != cue:
			_voices[key].stop()

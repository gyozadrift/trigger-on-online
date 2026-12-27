# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Node

signal unavailable

const Media := preload("res://shell/verified_media.gd")
const Songs := preload("res://client/menu_sound_pin.gd")
# The result track ships in the field pack, which is mounted before any match.
const STANDINGS := "res://battle_frontend/art/music/standings.ogg"

var state := "loading"
var cue := ""
var _active := ""
var _loader := Thread.new()
var _tracks: Dictionary
var _voices: Dictionary
var _fade: Tween

func _ready() -> void:
	for key in ["title","branch","standings"]:
		var voice := AudioStreamPlayer.new()
		voice.bus = &"Music"
		voice.add_to_group(key + "_music_voice")
		add_child(voice)
		_voices[key] = voice
	var directory := OS.get_executable_path().get_base_dir().path_join("shell-media")
	if OS.has_feature("editor"):
		directory = ProjectSettings.globalize_path("res://build/player/shell-media")
	if _loader.start(_read_tracks.bind(directory),Thread.PRIORITY_LOW) != OK:
		_install({})

static func _read_tracks(directory: String) -> Dictionary:
	var loaded := {}
	for filename: String in Songs.LOOP_FROM:
		var bytes: PackedByteArray = Media.read_part(directory,filename)
		if bytes.is_empty():
			return {}
		# Index the authenticated Vorbis data here. The mixer streams the
		# compressed packets from memory throughout playback and looping.
		var stream := AudioStreamOggVorbis.load_from_buffer(bytes)
		if not stream:
			return {}
		stream.loop = true
		stream.loop_offset = Songs.LOOP_FROM[filename]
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
	_tracks.clear()

func _install(tracks: Dictionary) -> void:
	set_process(false)
	if tracks.is_empty():
		state = "unavailable"
		unavailable.emit()
		return
	_tracks = tracks
	_voices.title.stream = _tracks["title_1.ogg"]
	_voices.branch.stream = _tracks["branch.ogg"]
	state = "ready"
	select(cue)

func select(next: String) -> void:
	cue = next
	if state != "ready" or _active == cue:
		return
	_active = cue
	if _fade:
		_fade.kill()
	if cue == "title" and not _fade:
		# The game opens on the title: its song starts at full level.
		_voices.title.play()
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

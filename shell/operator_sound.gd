# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Node

# Tones for reports, heard by this player alone: at the Operator's desk, and by the fighter a report reaches.
# The original has none. All are effects the game already has: [its cue, level, pitch].
const TONES := {
	"heard":["ui_press",0.9,1.5], "report":["ui_press",0.8,1.0], "beat":["ui_press",1.0,1.5], "dull":["ui_press",0.5,0.6],
	"seen":["confirm",1.0,1.0], "contact":["starmaker",1.0,1.0], "struck":["incoming",0.6,1.0],
	"hit":["body",0.3,1.0], "assist":["confirm",0.8,1.25], "covered":["shield",0.4,1.0], "out":["bailout",0.8,1.0], "fallen":["composite_ready",0.4,1.0],
	"scan":["raygust_mode",0.4,1.0]}
# Each seat's own step up, so a report also sounds of whom it went to.
const LANES := [1.0,1.19,1.33,1.5]

var _voices: Array[AudioStreamPlayer2D] = []

func _ready() -> void:
	for i in 6:
		var voice := AudioStreamPlayer2D.new()
		voice.bus = &"Effects"
		voice.max_distance = 1e6  # Only its side is heard, not how far it is.
		add_child(voice)
		_voices.append(voice)

# `at` is a point on the screen: a sound comes from its side of the map.
func play(kind: String, lane := 0, at := Vector2.INF) -> void:
	if DisplayServer.get_name()=="headless": return
	var tone: Array = TONES[kind]
	var voice := _voices[0]
	for other in _voices:
		if not other.playing:
			voice = other
			break
	voice.stream = load("res://battle_frontend/sound.gd").CUES[tone[0]]
	voice.volume_linear = tone[1]
	voice.pitch_scale = tone[2]*LANES[lane]
	voice.global_position = at if at.is_finite() else voice.get_viewport_rect().size*0.5
	voice.play()

# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted
# The online game's look over the original's fields: the original's 4x edge smoothing, glow on
# what shines, soft corner shading, a little contrast and shadows past 40 m. The field's own light,
# fog and sky stay as recorded from the original (city_conditions.gd).

const Wear := preload("field_surface_wear.gd")
const LIGHT := ["smooth","tone"]
const FULL := ["smooth","tone","glow","corners","shadows","surfaces"]

# Any other level names its parts (tools/field_pictures.gd): "glow+corners".
static func parts(level: String) -> Array:
	return FULL if level=="full" else (LIGHT if level=="light" else Array(level.split("+")))

# Full must not show a fighter better than Light does: by night the longer shadows did, so they are the day's.
# Once a field's condition is applied, before anything copies its environment.
static func apply(scenery: Node3D, view: Viewport, level: String, night: bool) -> void:
	var on := parts(level)
	view.msaa_3d = Viewport.MSAA_4X if "smooth" in on else Viewport.MSAA_DISABLED
	for child in scenery.get_children():
		if child is WorldEnvironment: _finish(child.environment,on,night)
		elif child is DirectionalLight3D: _reach(child,"shadows" in on and not night)
	var deep := scenery.get_meta("underwater_environment",null) as Environment
	if deep: _finish(deep,on,night)

static func _finish(air: Environment, on: Array, night: bool) -> void:
	# More contrast darkens what is already dark: a night keeps the original's tones.
	air.adjustment_enabled = "tone" in on and not night
	air.adjustment_contrast = 1.04
	air.adjustment_saturation = 1.06
	# What shines glows at night. By day it adds nothing but a haze over the clouds.
	air.glow_enabled = "glow" in on and night
	air.glow_intensity = 4.0
	air.glow_strength = 1.4
	air.glow_bloom = 0.0
	air.glow_hdr_threshold = 0.45
	air.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	air.ssao_enabled = "corners" in on
	air.ssao_radius = 1.2
	air.ssao_intensity = 2.2
	air.ssao_light_affect = 0.5

const REACH := {"directional_shadow_mode":DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS,"directional_shadow_max_distance":120.0,
	"directional_shadow_split_1":0.10,"directional_shadow_split_2":0.26,"directional_shadow_split_3":0.55,"directional_shadow_fade_start":0.85}

static func _reach(sun: DirectionalLight3D, far: bool) -> void:
	if not sun.has_meta("recorded_shadows"):
		var recorded := {}
		for key: String in REACH: recorded[key] = sun.get(key)
		sun.set_meta("recorded_shadows",recorded)
	var wanted: Dictionary = REACH if far else sun.get_meta("recorded_shadows")
	for key: String in REACH: sun.set(key,wanted[key])

# Once a field is loaded, before its first draw builds the programs.
static func prepare(scenery: Node3D, level: String, night: bool) -> void:
	Wear.dress(scenery,"surfaces" in parts(level))
	Wear.light_windows(scenery,night)

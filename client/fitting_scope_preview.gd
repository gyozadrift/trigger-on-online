# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends SubViewportContainer

const Optics = preload("res://client/fitting_optics.gd")
const Reticle = preload("res://client/fitting_reticle.gd")

signal range_drawn

var viewport := SubViewport.new()
var camera := Camera3D.new()
var reticle := Reticle.new()
var japanese := false
var muzzle := Vector3.ZERO
var aim_point := Vector3.UP*1.16

var lane: Node3D
var rifle_name := ""
var arm_index := 0
var magnification := 6
var metres := 30.0
var profile: Dictionary

const EMBEDDED_LANE := "res://client/studio/scope_lane.bin"
const RANGE_SIZE := 9215512
const RANGE_HASH := "0b4ec3d154a6859b83d4c16b3734c5cf517d005fb02cb6448bba94a594595f53"
static var verified_scene: PackedScene
# Its shaders stay compiled with the scene above, until the game closes.
static var drawn_before := false

static func approved_lane(path: String) -> PackedScene:
	var file := FileAccess.open(path,FileAccess.READ)
	if not file or file.get_length() != RANGE_SIZE:
		return null
	var bytes := file.get_buffer(RANGE_SIZE)
	file.close()
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(bytes)
	if bytes.size() != RANGE_SIZE or hash.finish().hex_encode() != RANGE_HASH:
		return null
	# Decode the exact checked bytes. Reopening a pathname here would allow a
	# replaced companion to execute resource constructors after verification.
	var bundle: Dictionary = bytes_to_var_with_objects(bytes)
	var scene := PackedScene.new()
	scene.set("_bundled",bundle)
	return scene

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	stretch = true
	viewport.own_world_3d = true
	viewport.gui_disable_input = true
	viewport.msaa_3d = Viewport.MSAA_2X
	add_child(viewport)
	if not verified_scene:
		var location := EMBEDDED_LANE if FileAccess.file_exists(EMBEDDED_LANE) else OS.get_executable_path().get_base_dir().path_join("studio/scope_lane.bin")
		verified_scene = approved_lane(location)
	if not verified_scene:
		push_error("The verified optical test range is missing or damaged.")
		return
	lane = verified_scene.instantiate()
	viewport.add_child(lane)
	lane.add_child(camera)
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	camera.near = 0.5
	camera.current = true
	viewport.add_child(reticle)
	reticle.japanese = japanese
	reticle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	viewport.size_changed.connect(_picture)
	if not drawn_before: _draw_in_steps()
	_picture()

# A first start compiles a shader for most kinds of surface, up to a second each, and the
# window answers only between frames: so one part a frame.
func _draw_in_steps() -> void:
	var parts := lane.find_children("*","GeometryInstance3D",true,false)
	for part: GeometryInstance3D in parts: part.hide()
	for part: GeometryInstance3D in parts:
		await get_tree().process_frame
		if not is_inside_tree(): return # Back was pressed.
		part.show()
		viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	await get_tree().process_frame
	drawn_before = true
	range_drawn.emit()

func configure(rifle: String, stats: Dictionary, arm: int, zoom: int, distance: float) -> void:
	rifle_name = rifle
	profile = preload("res://client/fitting_readout.gd").rifle({"stats":stats},rifle)
	arm_index = arm
	magnification = zoom
	metres = distance
	if is_node_ready(): _picture()

func _picture() -> void:
	if rifle_name.is_empty() or not camera.is_inside_tree(): return
	muzzle = Vector3(0,1.16,metres)
	# The target stands on the same mark while the measuring point moves.
	# Use the optical eye offset of a standing agent at the field camera.
	camera.position = Optics.scoped_eye(Vector3(0,0,metres),Vector2.UP,-1.0 if arm_index==0 else 1.0)
	camera.look_at(aim_point)
	camera.fov = Optics.scoped_fov(magnification)
	camera.far = maxf(560.0,metres+350.0)
	# A compact view retains the field HUD's angular scale and line weights.
	var field_height: float = ProjectSettings.get_setting("display/window/size/viewport_height")
	var field_scale := maxf(1.0,viewport.size.y)/field_height
	reticle.scale = Vector2.ONE*field_scale
	reticle.size = Vector2(viewport.size)/field_scale
	reticle.scope_names[1-arm_index] = ""
	reticle.scope_rings[1-arm_index].clear()
	reticle.scope_bands[1-arm_index] = Reticle.Band.NO_READING
	reticle.scope_distances[1-arm_index] = -1
	reticle.scope_arm = arm_index
	reticle.scope_names[arm_index] = rifle_name
	reticle.scope_zooms[arm_index] = magnification
	reticle.apply_scope_slice(camera,arm_index,profile,muzzle,aim_point)
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE

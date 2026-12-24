# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Node

const TITLE := "res://shell/main.tscn"
const Media := preload("res://shell/verified_media.gd")
const DeviceSettings := preload("res://shell/device_settings.gd")
var title_reader := Thread.new()
var media_reader := Thread.new()
var previous_disable_3d: bool
var studio_worker := OS.get_cmdline_user_args() == PackedStringArray(["--squad-studio-worker"])

func _enter_tree() -> void:
	# The opening is entirely 2D. The field enables 3D when it adds a live camera.
	previous_disable_3d = get_viewport().disable_3d
	if not studio_worker: get_viewport().disable_3d = true

func _init() -> void:
	if studio_worker: return
	# The scene owns its script dependencies. One joinable load keeps their
	# preparation off the cube's render thread and pairs every start with a join.
	if title_reader.start(ResourceLoader.load.bind(TITLE,"PackedScene")) != OK:
		push_error("Could not start the title scene reader.")
	var directory := OS.get_executable_path().get_base_dir().path_join("shell-media")
	if OS.has_feature("editor"):
		directory = ProjectSettings.globalize_path("res://build/player/shell-media")
	if media_reader.start(Media.read_shell.bind(directory)) != OK:
		push_error("Could not start the title media reader.")

func _ready() -> void:
	if studio_worker:
		$Cube.hide()
		$Cube.queue_free()
		add_child(load("res://shell/squad_studio.tscn").instantiate())
		return
	# The first rounded box builds a canvas program, 16 to 29 ms on a new device. Drawn behind
	# the plate in the first frame, before the cube's clock starts, it spares the menu's.
	var box := Panel.new()
	var rounded := StyleBoxFlat.new()
	rounded.set_corner_radius_all(3)
	rounded.set_border_width_all(1)
	box.add_theme_stylebox_override("panel",rounded)
	box.size = Vector2(16,16)
	add_child(box)
	RenderingServer.frame_post_draw.connect(box.queue_free,CONNECT_ONE_SHOT)
	# Keep the frozen cube over the actual title while the renderer prepares its first frame.
	var overlay := CanvasLayer.new()
	overlay.name = "StartupOverlay"
	overlay.layer = 100
	add_child(overlay)
	var cube: Control = $Cube
	cube.reparent(overlay, false)
	var size := get_window().size
	var animated_load := DisplayServer.get_name() != "headless" and not DeviceSettings.has_saved_device() and (
		size.y <= 1440 and size.x * 720 <= size.y * 2560)
	if animated_load:
		# The first field on a new device is the static Cityscape A opening.
		await RenderingServer.frame_post_draw
		while title_reader.is_alive():
			await get_tree().process_frame
	var packed: PackedScene = title_reader.wait_to_finish() if title_reader.is_started() else null
	if not packed:
		get_tree().quit(2)
		return
	var title := packed.instantiate()
	title.media_reader = media_reader
	add_child(title)
	title.process_mode = Node.PROCESS_MODE_DISABLED
	if DisplayServer.get_name() != "headless":
		if is_instance_valid(title.view.scenery):
			# Preprocess the saved field's particles and complete its first GL
			# passes without swapping a partially initialized scene to the window.
			# This work is included in process-creation-to-input measurements.
			cube.hide()
			RenderingServer.force_draw(false,1.0 / 60.0)
			RenderingServer.force_draw(false,1.0 / 60.0)
			cube.begin_presentation()
		await RenderingServer.frame_post_draw
		# The frozen shader finishes its opening at 0.20 s. Wait for that
		# actual pose to be presented, including on high-refresh monitors.
		while not cube.opening_complete() or not title.presentation_ready:
			await RenderingServer.frame_post_draw
	cube.finish()
	overlay.queue_free()
	title.process_mode = Node.PROCESS_MODE_INHERIT
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
	title.title_uncovered()

func _exit_tree() -> void:
	get_viewport().disable_3d = previous_disable_3d
	if title_reader.is_started():
		title_reader.wait_to_finish()
	if media_reader.is_started():
		media_reader.wait_to_finish()


# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Node3D

const Transfer := preload("res://shell/field_transfer.gd")
const Media := preload("res://shell/verified_media.gd")
const ART := "res://shell/field_art/"
# The field a new device opens on, whose captured view is drawn before the scenery is read.
const OPENING := "Cityscape A"
const FIELDS := ["Cityscape A","Cityscape B","Cityscape C","Cityscape D","Riverbank A","Industrial Area","Forest","Exhibition Hall"]
var scenery: Node3D
var stage_name := ""
var field_weather := ""
var field_time := ""
var packs: Dictionary
var opening_textures: Dictionary
var opening_layer: CanvasLayer
var opening_reader := Thread.new()
var first_texture: Texture2D
var first_texture_tier := ""
var archive: FileAccess
var mounted := {}
var path := ""
var tier := ""
var transfer: Transfer
var pending_scene_path := ""

func _ready() -> void:
	path = OS.get_executable_path().get_base_dir().path_join("title-fields.pck")
	if OS.has_feature("editor"):
		path = ProjectSettings.globalize_path("res://build/player/title-fields.pck")
	var pin = JSON.parse_string(FileAccess.get_file_as_string("res://shell/title_fields.json"))
	archive = FileAccess.open(path,FileAccess.READ)
	if pin is Dictionary and archive and archive.get_length() == int(pin.get("size_bytes",-1)) and pin.get("fields") is Dictionary:
		packs = pin.fields
		opening_textures = pin.opening_rgb
	else:
		_unavailable()
	get_viewport().size_changed.connect(_resized)

func _unavailable() -> void:
	push_error("The authored title field package is missing or differs from this build.")
	get_tree().quit(2)

func _mount_field(field: String) -> bool:
	if mounted.has(field): return true
	if not packs.has(field): return false
	var row: Dictionary = packs[field]
	var file := archive
	var offset := int(row.offset)
	var length := int(row.size_bytes)
	if file == null or offset < 0 or length <= 0 or offset + length > file.get_length(): return false
	file.seek(offset)
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	var remaining := length
	while remaining > 0:
		var bytes := file.get_buffer(mini(remaining,1024*1024))
		if bytes.is_empty(): return false
		hash.update(bytes)
		remaining -= bytes.size()
	if hash.finish().hex_encode() != row.sha256 or not ProjectSettings.load_resource_pack(path,false,offset): return false
	mounted[field] = true
	return true

func _resolution_tier() -> String:
	var resolution := get_window().size
	# The paint is projected by the original camera at native pixel density. A
	# taller or wider viewport renders the complete original geometry directly.
	if resolution.x <= 0 or resolution.y <= 0: return "standard"
	if resolution.y > 1440 or resolution.x * 720 > resolution.y * 2560: return "native"
	return "large" if resolution.y > 720 else "standard"

func _resized() -> void:
	if not stage_name.is_empty() and tier != _resolution_tier():
		show_title_field(stage_name,field_weather,field_time)

func prepare_first_field(field: String, weather: String, period: String) -> void:
	var first_tier := _resolution_tier()
	if field == OPENING and weather == "Clear" and period == "Day" and first_tier in opening_textures:
		var digest: String = opening_textures[first_tier]
		var file := path.get_base_dir().path_join("shell-media").path_join(digest + ".rgb")
		if opening_reader.start(_read_opening.bind(file,digest,first_tier)) != OK:
			_unavailable()
			return
		if DisplayServer.get_name() != "headless":
			while opening_reader.is_alive(): await get_tree().process_frame
		first_texture = opening_reader.wait_to_finish()
		first_texture_tier = first_tier
		if not first_texture:
			_unavailable()
			return
	show_title_field(field,weather,period)

static func _read_opening(file: String, digest: String, detail: String) -> Texture2D:
	var dimensions := Vector2i(2560,720) if detail == "standard" else Vector2i(5120,1440)
	var bytes := Media.read_bytes(file,dimensions.x * dimensions.y * 3,digest)
	if bytes.is_empty(): return null
	var image := Image.create_from_data(dimensions.x,dimensions.y,false,Image.FORMAT_RGB8,bytes)
	return ImageTexture.create_from_image(image)

func _scene_path(field: String, weather: String, period: String, detail: String) -> String:
	var stem := field.replace(" ","_").to_lower()
	return ART + ("%s_%s_%s_%s.scn" % [stem,weather,period,detail]).to_lower()

func show_title_field(field: String, weather: String, period: String, prepared: PackedScene = null) -> void:
	var selected_tier := _resolution_tier()
	if [field,weather,period,selected_tier] == [stage_name,field_weather,field_time,tier]: return
	if field not in FIELDS or weather not in ["Clear","Rainstorm","Snow"] or period not in ["Day","Night"]:
		push_error("Invalid title field selection.")
		return
	if is_instance_valid(scenery): scenery.free()
	if is_instance_valid(opening_layer): opening_layer.free()
	if field == OPENING and weather == "Clear" and period == "Day" and selected_tier in opening_textures:
		# This original camera has no water, particles or animated materials.
		# Its captured color is the complete view, including the frozen sky.
		var digest: String = opening_textures[selected_tier]
		var texture_path := path.get_base_dir().path_join("shell-media").path_join(digest + ".rgb")
		var texture := first_texture
		first_texture = null
		if not texture or first_texture_tier != selected_tier:
			texture = _read_opening(texture_path,digest,selected_tier)
		if not texture:
			_unavailable()
			return
		opening_layer = CanvasLayer.new()
		opening_layer.layer = -1
		add_child(opening_layer)
		var background := TextureRect.new()
		background.mouse_filter = Control.MOUSE_FILTER_IGNORE
		background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		background.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		background.texture = texture
		opening_layer.add_child(background)
		background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		get_viewport().disable_3d = true
	else:
		# Only the live 3D field needs the frozen multisampled depth buffer.
		get_viewport().disable_3d = false
		get_viewport().msaa_3d = Viewport.MSAA_4X
		if not _mount_field(field):
			_unavailable()
			return
		var scene_path := _scene_path(field,weather,period,selected_tier)
		var original := prepared
		if original == null or original.resource_path != scene_path:
			original = load(scene_path) as PackedScene
		if original == null:
			_unavailable()
			return
		scenery = original.instantiate()
		add_child(scenery)
	tier = selected_tier
	stage_name = field
	field_weather = weather
	field_time = period

func field_chart(field: String) -> Texture2D:
	if not _mount_field(field): return null
	var chart := Image.new()
	var stem := field.replace(" ","_").to_lower()
	var path := ART+stem+"_"+("ja" if TranslationServer.get_locale().begins_with("ja") else "en")+"_chart.png"
	if chart.load_png_from_buffer(FileAccess.get_file_as_bytes(path)) != OK: return null
	return ImageTexture.create_from_image(chart)

func transfer_chart(field: String, panel: Transfer) -> bool:
	var texture := field_chart(field)
	if not texture: return false
	panel.chart_field_plan(field,texture)
	return true

func preview_field(field: String, ui: Control) -> void:
	if field not in FIELDS or field == stage_name: return
	if not is_instance_valid(transfer):
		transfer = Transfer.new()
		var layer := CanvasLayer.new()
		layer.layer = 10
		add_child(layer)
		layer.add_child(transfer)
		transfer.setup(ui.display_font,ui.mono_font)
	if transfer.visible: return
	transfer.open(field,"Field preview",ui.selected_weather,ui.selected_time,"Opening field")
	await transfer.present()
	if not transfer_chart(field,transfer):
		_unavailable()
		return
	var use_opening: bool = (field == OPENING and ui.selected_weather == "Clear"
		and ui.selected_time == "Day" and _resolution_tier() in opening_textures)
	var scene_path := ""
	if not use_opening:
		scene_path = _scene_path(field,ui.selected_weather,ui.selected_time,_resolution_tier())
		if ResourceLoader.load_threaded_request(scene_path,"PackedScene") != OK:
			_unavailable()
			return
		pending_scene_path = scene_path
	transfer.set_step("Building field preview",0.4)
	await transfer.present()
	var prepared: PackedScene
	if not scene_path.is_empty():
		while ResourceLoader.load_threaded_get_status(scene_path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			await get_tree().process_frame
		prepared = ResourceLoader.load_threaded_get(scene_path) as PackedScene
		pending_scene_path = ""
		if prepared == null:
			_unavailable()
			return
	show_title_field(field,ui.selected_weather,ui.selected_time,prepared)
	transfer.set_step("Field ready",1.0)
	await transfer.present()
	transfer.hide()

func _exit_tree() -> void:
	# A native close can interrupt the transfer panel before it consumes the load.
	if not pending_scene_path.is_empty():
		ResourceLoader.load_threaded_get(pending_scene_path)
		pending_scene_path = ""
	if opening_reader.is_started():
		opening_reader.wait_to_finish()


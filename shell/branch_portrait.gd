# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Control

const Archive := preload("res://shell/branch_archive.gd")
const Fabric := preload("res://client/studio_wardrobe.gdshader")
const VIBES := ["Cool", "Fun", "Cute", "Edgy", "Sporty", "Shy", "Elegant", "Laid-back", "Studious", "Bold"]
const SKIN := ["ffffff", "f6dfc9", "e8c49f", "c69a7b", "9d7464"]
const IRIS := ["ffffff", "714939", "ce933d", "528cc5", "6caa82", "9270b9", "be5263"]

var _agent := {}
var _figures := Node2D.new()
var _backdrop: Texture2D
var _place := {}
var _shown := false
var _missing: Label

func show_agent(person: Dictionary) -> void:
	if _shown and _agent == person:
		# The same recruit moves between the wide roster and narrow design card.
		# Resizing a detached Control does not emit its in-tree resize signal.
		_layout()
		return
	_agent = person.duplicate(true)
	if is_node_ready() and not is_processing():
		_refresh()

func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	clip_contents = true
	_figures.z_index = 6
	add_child(_figures)
	resized.connect(_layout)
	# The page around it is built in this frame. With the photograph's layers in the same one,
	# the first visit's frame took 26 to 31 ms of the 33.4 allowed.
	set_process(true)

func presented() -> bool:
	return _shown

func _process(_delta: float) -> void:
	if not Archive.reader.is_alive():
		set_process(false)
		_refresh()

func _refresh() -> void:
	_shown = false
	if not Archive.open() and Archive.reader.is_alive():
		_figures.hide()
		set_process(true)
		return
	_place.clear()
	for old in _figures.get_children():
		old.free()
	_backdrop = null
	if Archive.open():
		_backdrop = Archive.texture(Archive.directory[0])
		if _backdrop:
			if _agent.is_empty():
				_shown = true
			else:
				var profile: Dictionary = _agent.get("profile", {})
				_shown = _add_photo(profile.get("appearance", {}), str(profile.get("vibe", "Cool")))
	_figures.visible = _shown
	if _shown:
		if _missing:
			_missing.hide()
	else:
		if not _missing:
			_missing = Label.new()
			_missing.mouse_filter = MOUSE_FILTER_IGNORE
			_missing.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			_missing.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			_missing.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_missing.text = "Portrait unavailable"
			add_child(_missing)
			_missing.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_missing.show()
	_layout()

func _add_photo(look: Dictionary, vibe: String) -> bool:
	var v := maxi(0, VIBES.find(vibe))
	var build := clampi(int(look.get("body", 0)), 0, 5)
	var key := "casual-%d-0" % build
	var index := Archive.index(v, "casual")
	var body: Array = index.get(key, [])
	if body.size() not in [8, 14, 23]:
		return false
	var body_depth: Array = index.get("bd-" + key, [])
	var sitter := Node2D.new()
	_figures.add_child(sitter)

	var foot: Array = index.get("shadow-" + key, [])
	if not foot.is_empty():
		var shadow := _layer(sitter, foot)
		if shadow:
			var top := clampi(ceili(392.0 * .62 - shadow.position.y), 0, shadow.texture.get_height())
			shadow.region_enabled = true
			shadow.region_filter_clip_enabled = true
			shadow.region_rect = Rect2(0, top, shadow.texture.get_width(), shadow.texture.get_height() - top)
			shadow.position.y += top
			shadow.z_index = -4

	var complexion := Color(SKIN[clampi(int(look.get("skin", 0)), 0, 4)])
	var cloth := ShaderMaterial.new()
	cloth.shader = Fabric
	cloth.set_shader_parameter("dye", Color("30889c"))
	cloth.set_shader_parameter("complexion", complexion)
	if not _layer(sitter, body, cloth):
		return false

	var face := clampi(int(look.get("face", 0)), 0, 5)
	var hair := clampi(int(look.get("hair", 0)), 0, 9)
	var tone := clampi(int(look.get("hair_tone", 0)), 0, 9)
	var eyes := clampi(int(look.get("iris", 0)), 0, 6)
	var frames := clampi(int(look.get("frames", 0)), 0, 6)
	index = Archive.index(v, "head-field-%d" % face)
	var head := Node2D.new()
	head.position = Vector2(body[4], body[5])
	sitter.add_child(head)

	var makeup := ShaderMaterial.new()
	makeup.shader = Fabric
	makeup.set_shader_parameter("head", true)
	makeup.set_shader_parameter("complexion", complexion)
	makeup.set_shader_parameter("iris_color", Color(IRIS[eyes]))
	makeup.set_shader_parameter("change_eyes", eyes != 0)
	var base := "h-field-%d-" % face
	var depth_key := "hd-field-%d-" % face
	var hair_depth: Array = index.get(depth_key + str(hair), [])
	if not _head_layer(head, index.get(base + str(hair), []), hair_depth, body_depth, [], makeup, true):
		return false
	if tone != 0:
		var pigment: Array = index.get("t-field-%d-%d-%d" % [face, hair, tone], [])
		if not _head_layer(head, pigment, hair_depth, body_depth, []):
			return false
	if frames != 0:
		var column := str(9 + frames)
		var depth: Array = index.get(depth_key + column, [])
		if not _head_layer(head, index.get(base + column, []), depth, body_depth, [hair_depth]):
			return false

	_place = {"node": sitter, "camera": body[7]}
	if body.size() >= 14:
		_place.sole = Vector2(body[8], body[9])
		_place.photo = Vector2(body[10], body[11])
		_place.exposure_camera = body[12]
		sitter.z_index = -1 if body[13] > .13 else 0
	return true

func _head_layer(head: Node2D, record: Array, depth: Array, body_depth: Array, prior: Array,
		material: ShaderMaterial = null, split_plate := false) -> bool:
	if record.size() < 4 or depth.size() != 4 or body_depth.size() != 4:
		return false
	var body_map := Archive.texture(body_depth)
	var surface_map := Archive.texture(depth)
	if not body_map or not surface_map:
		return false
	if not material:
		material = ShaderMaterial.new()
		material.shader = Fabric
	material.set_shader_parameter("depth_clipped", true)
	material.set_shader_parameter("body_depth", body_map)
	material.set_shader_parameter("surface_depth", surface_map)
	material.set_shader_parameter("tile_origin", Vector2(record[2], record[3]))
	material.set_shader_parameter("surface_origin", Vector2(depth[2], depth[3]))
	material.set_shader_parameter("pivot_in_body_map", head.position - Vector2(body_depth[2], body_depth[3]))
	var axes := head.transform
	material.set_shader_parameter("head_axes", Vector4(axes.x.x, axes.x.y, axes.y.x, axes.y.y))
	material.set_shader_parameter("prior_count", prior.size())
	for i in prior.size():
		var previous: Array = prior[i]
		var previous_map := Archive.texture(previous)
		if not previous_map:
			return false
		material.set_shader_parameter("prior_depth_%d" % i, previous_map)
		material.set_shader_parameter("prior_origin_%d" % i, Vector2(previous[2], previous[3]))
	return _layer(head, record, material, split_plate) != null

func _layer(parent: Node2D, record: Array, coloring: Material = null, split_plate := true) -> Sprite2D:
	if record.size() < 4:
		return null
	var image := Archive.texture(record)
	if not image:
		return null
	var sprite := Sprite2D.new()
	sprite.texture = image
	sprite.centered = false
	sprite.position = Vector2(record[2], record[3])
	if coloring and split_plate:
		sprite.region_enabled = true
		sprite.region_filter_clip_enabled = true
		sprite.region_rect = Rect2(0, 0, image.get_width() / 2.0, image.get_height())
	sprite.material = coloring
	parent.add_child(sprite)
	return sprite

func _layout() -> void:
	queue_redraw()
	if _place.is_empty():
		return
	var headroom := maxf(1.74, _place.get("exposure_camera", _place.camera))
	var unit := minf(size.y / headroom, size.x / (.96 * 1.06))
	var factor: float = unit * _place.camera / 392.0
	var sitter: Node2D = _place.node
	sitter.scale = Vector2.ONE * factor
	if _place.has("sole"):
		sitter.position = size * .5 - _place.sole * factor + _place.photo * unit
	else:
		sitter.position = size * .5 - Vector2(120, 196) * factor

func _draw() -> void:
	if not _backdrop:
		return
	var extent := Vector2(maxf(size.x, size.y * 768.0 / 392.0), size.y)
	draw_texture_rect(_backdrop, Rect2((size - extent) * .5, extent), false)

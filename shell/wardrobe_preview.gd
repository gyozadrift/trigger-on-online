# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Control

const Studio := preload("res://client/studio_process.gd")
const MAX_SIDE := 1024
const Options := preload("res://shell/wardrobe_options.gd")

var studio
var group_request := -1
var portrait := false
var _quarter := 0
var _look := {}
var _vibe := "Cool"
var _dressed := false
var _revision := 0
var _shown := -1
var _picture := TextureRect.new()

func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	clip_contents = true
	_picture.mouse_filter = MOUSE_FILTER_IGNORE
	_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_picture.stretch_mode = TextureRect.STRETCH_SCALE
	add_child(_picture)
	_picture.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(_refresh)
	visibility_changed.connect(_refresh)
	_refresh()

func dress(appearance: Dictionary, vibe: String) -> void:
	# Copy only native personal choices. Never pass a profile or agent identifier.
	_look.clear()
	_dressed = vibe in Options.VIBES
	_vibe = vibe if _dressed else "Cool"
	for key: String in Options.PERSONAL:
		if not appearance.has(key): continue
		var value: Variant = appearance[key]
		if not (value is int or value is float) or not (value >= 0 and value < Options.OPTIONS[key].size() and value == floorf(value)):
			_dressed = false
			break
		_look[key] = int(value)
	_refresh()

func turn() -> void:
	_quarter = (_quarter + 1) % 4
	_refresh()

func zoom() -> bool:
	portrait = not portrait
	_refresh()
	return portrait

func _refresh() -> void:
	_revision += 1
	group_request = -1
	if is_instance_valid(studio): studio.cancel(self)
	if not _dressed: _picture.texture = null
	if is_inside_tree() and _picture.is_inside_tree() and is_visible_in_tree() and _dressed:
		_submit.call_deferred(_revision)

func _submit(revision: int) -> void:
	if revision != _revision or not is_inside_tree() or not is_visible_in_tree() or is_queued_for_deletion(): return
	var extent := Vector2i(size)
	if extent.x < 1 or extent.y < 1 or extent.x > MAX_SIDE or extent.y > MAX_SIDE:
		_picture.texture = null
		return
	studio = Studio.for_window(get_window())
	group_request = studio.request(self,{"type":"wardrobe","width":extent.x,"height":extent.y,
		"appearance":_look.duplicate(),"vibe":_vibe,"quarter":_quarter,"portrait":portrait})
	if group_request < 0: _picture.texture = null

func studio_result(id: int, texture: Texture2D, _geometry: Dictionary) -> void:
	if group_request < 0 or id != group_request: return
	group_request = -1
	_picture.texture = texture
	if texture != null: _shown = _revision

func presented() -> bool:
	return is_visible_in_tree() and _shown == _revision and _picture.texture != null

func _exit_tree() -> void:
	_revision += 1
	group_request = -1
	if is_instance_valid(studio): studio.cancel(self)

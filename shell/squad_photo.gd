# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Control

const Request := preload("res://client/squad_photo_request.gd")
const Studio := preload("res://client/studio_process.gd")
const Archive := preload("res://shell/branch_archive.gd")

var emblems := preload("res://shell/emblems.gd").new()  # Its `account` is set by the page that shows the photo.
var shown := {}
var shown_waiting := ""
var studio
var picture := TextureRect.new()
var caption := Label.new()
var background: Texture2D
var composition := {}
var group_request := -1
var _displayed_geometry := {}

func presentation_geometry() -> Dictionary:
	return _displayed_geometry.duplicate(true) if presented() else {}
var failed := false

func _init() -> void:
	add_child(emblems)
	emblems.arrived.connect(_emblem_arrived)

func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	clip_contents = true
	studio = Studio.for_window(get_window())
	picture.mouse_filter = MOUSE_FILTER_IGNORE
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_SCALE
	add_child(picture)
	picture.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	add_child(caption)
	caption.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if Archive.open(): background = Archive.texture(Archive.directory[0])

func _draw() -> void:
	if background:
		var extent := Vector2(maxf(size.x,size.y*768.0/392.0),size.y)
		draw_texture_rect(background,Rect2((size-extent)*0.5,extent),false)

func display(squad: Dictionary, waiting := "Preparing squad portrait") -> void:
	shown = squad
	shown_waiting = waiting
	var shot := {}
	if not squad.get("members",[]).is_empty():
		var emblem: Texture2D = emblems.texture(squad.get("emblem"))
		shot = Request.compose(squad.members,squad.captain_recruit_id,squad.uniform,Vector2i(size),emblem.get_meta(&"text") if emblem else "")
	if shot == composition and not failed: return
	composition = shot.duplicate(true)
	group_request = -1
	failed = false
	studio.cancel(self)
	picture.texture = null
	_displayed_geometry.clear()
	caption.hide()
	if shot.is_empty(): return
	caption.text = tr(waiting)
	caption.show()
	group_request = studio.request(self,shot)
	if group_request < 0: studio_result(group_request,null,{})

# The photo is taken at once with the three bars, and again when the drawing comes.
func _emblem_arrived(sha: String, _texture: Texture2D) -> void:
	if shown.get("emblem") == sha: display(shown,shown_waiting)

func studio_result(id: int, texture: Texture2D, _geometry: Dictionary) -> void:
	if id != group_request: return
	group_request = -1
	failed = texture == null
	_displayed_geometry = _geometry.duplicate(true) if texture != null else {}
	picture.texture = texture
	caption.visible = failed
	if failed: caption.text = tr("Portrait unavailable")

func presented() -> bool:
	return picture.texture != null

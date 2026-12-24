# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends "res://game/squad_portrait.gd"

# The directory holds a still exposure. Keep it covered until all dressed
# members and their joint poses are ready, including the first shadow frame.
signal next_slice
var photo_ready := true
var _card := ColorRect.new()
var _caption := Label.new()
var _key: Array = []
var _requested := Callable()
var _revision := 0
var _building := -1
var _deadline := 0
var _paint_first := false

func _ready() -> void:
	super._ready()
	_card.name = "PortraitLoading"
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.color = Color("1e3440")
	add_child(_card)
	_card.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_card.add_child(_caption)
	_caption.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_caption.add_theme_color_override("font_color",Color("cededc"))
	_caption.add_theme_font_size_override("font_size",18)
	_card.hide()
	visibility_changed.connect(_on_visibility)
	set_process(false)

func _on_visibility() -> void:
	set_process(is_visible_in_tree() and not photo_ready)

func _sitter(agent: Dictionary) -> Dictionary:
	if agent.is_empty(): return {}
	var profile: Dictionary = agent.profile
	return {"id":agent.get("id",""),"profile":{"vibe":profile.get("vibe","Cool"),
		"appearance":Appearance.from_profile(profile.get("appearance",{}))}}

func show_agent(agent: Dictionary, uniform: Dictionary={}, is_captain := false) -> void:
	var subject := _sitter(agent)
	var outfit := uniform.duplicate(true)
	_request([subject,outfit,is_captain],_solo.bind(subject,outfit,is_captain),"Preparing agent portrait")

func _solo(agent: Dictionary, uniform: Dictionary, is_captain: bool) -> void:
	await super.show_agent(agent,uniform,is_captain)

func show_squad(branch,squad: Dictionary,uniform_override: Dictionary={}) -> void:
	var members: Array = squad.get("members",[]).duplicate()
	var sitters := {}
	for id: String in members:
		sitters[id] = _sitter(branch.agents[id])
	var shot := {"members":members,"operator":squad.get("operator",""),"captain":squad.get("captain",""),
		"uniform":Appearance.uniform_from(squad.get("uniform",{}) if uniform_override.is_empty() else uniform_override)}
	_request([shot,sitters],_group.bind({"agents":sitters},shot),"Preparing squad portrait")

func _group(branch: Dictionary,squad: Dictionary) -> void:
	await super.show_squad(branch,squad)

func _request(key: Array, action: Callable, caption: String) -> void:
	if key==_key:
		if photo_ready: _frame()
		return
	_key=key
	_revision+=1
	_requested=action
	_paint_first=true
	photo_ready=false
	_caption.text=caption
	_card.show()
	viewport.render_target_update_mode=SubViewport.UPDATE_DISABLED
	_on_visibility()

func _process(_dt: float) -> void:
	if _paint_first:
		_paint_first=false
		return
	_deadline=Time.get_ticks_usec()+4500
	_step()

func _step() -> void:
	if _building>=0:
		next_slice.emit()
	elif _requested.is_valid():
		var action := _requested
		_requested=Callable()
		_building=_revision
		await action.call()
		var current := _building==_revision
		_building=-1
		if current:
			photo_ready=true
			_card.hide()
			_frame()
			set_process(false)

func _slice_fit() -> void:
	if _building==_revision and Time.get_ticks_usec()>=_deadline:
		await next_slice

func _expose_materials() -> void:
	# First use uploads the character, then the casual fabrics and tailoring.
	# Draw each behind the opaque photo card before exposing the posed sitter.
	if DisplayServer.get_name()=="headless": return
	viewport.render_target_update_mode=SubViewport.UPDATE_ONCE
	await next_slice

func _fit_canceled() -> bool:
	return _building>=0 and _building!=_revision


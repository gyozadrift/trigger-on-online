# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const Emblem := preload("res://shell/emblem.gd")
const Picture := preload("res://shell/emblem_picture.gd")
const PAGE := "emblem"
const TITLE := "Squad Emblem"
const BOX := Rect2(74,132,512,464)
const NONE := Vector2i(-1,-1)
const INVALID := "Cannot open this picture. Choose a smaller or valid PNG or JPEG."

var _directory_ref: WeakRef
var d: Variant:
	get: return _directory_ref.get_ref()
var ui: Variant:
	get: return d.ui

var _sheet := 0
var _sid := ""
var _revision := -1
var _hash := ""
var _captain := false
var _draft: Emblem
var _grid: TextureRect
var _preview: TextureRect
var _undo: Button
var _notice: Label
var _cursor := Vector2i(32,29)
var _anchor := NONE
var _drag := NONE
var _previous := PackedByteArray()
var _tool := "Pixel"
var _ink := 0
var _mirror := false
var _samples := PackedByteArray()
var _import := PackedByteArray()
# A drawing sent but refused, by squad: the editor opens with it again.
var kept := {}


func _init(directory) -> void:
	_directory_ref = weakref(directory)


func reset() -> void:
	_sheet += 1
	_sid = ""
	_captain = false
	_draft = null
	_samples.clear()
	_import.clear()
	_previous.clear()
	_anchor = NONE
	_drag = NONE
	_cursor = Vector2i(32,29)
	_tool = "Pixel"
	_ink = 0
	_mirror = false


func back() -> void:
	if d==null or d.session.busy: return
	if d.page=="emblem_import":
		_samples.clear()
		_import.clear()
		_editor()
	else:
		reset()
		kept.clear()
		d.show("squads",TITLE)


func _can_draw(squad: Dictionary) -> bool:
	# An empty squad's founder can manage it, but it has no captain yet.
	return squad.get("can_manage",false) and not str(squad.get("captain_recruit_id","")).is_empty()


func _editable(sheet: int) -> bool:
	return d!=null and sheet==_sheet and _captain and not d.session.busy and d.selected==_sid \
		and d.page in [PAGE,"emblem_import"] and _can_draw(d.active())


func draw() -> void:
	reset()
	var squad: Dictionary = d.active()
	if squad.is_empty():
		back()
		return
	_sid = squad.id
	_revision = int(squad.revision)
	_captain = _can_draw(squad)
	_hash = squad.get("emblem","")
	_draft = Emblem.new()
	if _captain and kept.has(_sid):
		_draft.data = kept[_sid]
		_editor()
	elif _hash.is_empty():
		_editor()
	elif _hash.length()==64 and _hash.is_valid_hex_number() and _hash==_hash.to_lower():
		d.session._request("squad_emblem","/v1/emblems/"+_hash,HTTPClient.METHOD_GET)
	else:
		received({})


func received(reply: Dictionary) -> void:
	if d.page!=PAGE or _sid.is_empty(): return
	var drawings: Variant = reply.get("emblems")
	var text: Variant = drawings.get(_hash) if drawings is Dictionary else null
	if text is String and text.length()==1240:
		var bytes := Marshalls.base64_to_raw(text)
		var hash := HashingContext.new()
		hash.start(HashingContext.HASH_SHA256)
		hash.update(bytes)
		if bytes.size()==Emblem.BYTES and hash.finish().hex_encode()==_hash:
			_draft.data = bytes
			_editor()
			return
	# A missing drawing must never turn into an editable blank replacement.
	d.notice = tr("Could not load the emblem.")
	back()


func _save(sheet: int) -> void:
	if sheet!=_sheet or d==null or d.session.busy or d.page!=PAGE: return
	if d.selected!=_sid or int(d.active().get("revision",-1))!=_revision:
		d.notice = tr("The squad changed. Review the current record.")
		var drawing := {_sid:_draft.data}
		back()
		kept = drawing
		return
	if not _editable(sheet): return
	var text := Marshalls.raw_to_base64(_draft.data)
	kept = {_sid:_draft.data}
	reset()
	d.page = "squads"
	d.manage("emblem",{"emblem":text},TITLE)


func _picture(node_name: String,box: Rect2) -> TextureRect:
	var picture := TextureRect.new()
	picture.name = node_name
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui._place(picture,box)
	return picture


func _editor() -> void:
	_sheet += 1
	d.page = PAGE
	d.frame(PAGE,TITLE,"Squads")
	_grid = _picture("EmblemGrid",BOX)
	_grid.accessibility_name = tr("Emblem grid")
	if _captain:
		_grid.focus_mode = Control.FOCUS_ALL
		_grid.mouse_filter = Control.MOUSE_FILTER_STOP
		_grid.mouse_default_cursor_shape = Control.CURSOR_CROSS
		_grid.gui_input.connect(_gui_input.bind(_sheet))
		_grid.draw.connect(_lines)
		_grid.focus_entered.connect(_grid.queue_redraw)
		_grid.focus_exited.connect(_grid.queue_redraw)

	ui._text("Shade",636,130,310,32,22,ui.INK,"display")
	var shades := ButtonGroup.new()
	for i in 4:
		var swatch: Button = ui._button("",Rect2(636+i*82,172,72,44),_shade.bind(i))
		swatch.accessibility_name = tr(["Black","Dark gray","Light gray","White"][i])
		swatch.tooltip_text = swatch.accessibility_name
		swatch.toggle_mode = true
		swatch.button_group = shades
		swatch.button_pressed = i==_ink
		swatch.disabled = not _captain
		var gray := Color8(i*85,i*85,i*85)
		for state in ["normal","disabled","hover","pressed","hover_pressed"]:
			var selected: bool = state in ["pressed","hover_pressed"]
			var style: StyleBoxFlat = ui._style(gray,ui.MINT if selected else ui.LINE)
			if selected: style.set_border_width_all(4)
			swatch.add_theme_stylebox_override(state,style)
	var tools := ButtonGroup.new()
	for i in 3:
		var tool: String = ["Pixel","Line","Fill"][i]
		var choice: Button = ui._button(tool,Rect2(636+i*110,237,102,40),_choose.bind(tool))
		choice.toggle_mode = true
		choice.button_group = tools
		choice.button_pressed = _tool==tool
		choice.disabled = not _captain
	var mirror: Button = ui._button("Mirror",Rect2(636,293,157,40),Callable())
	mirror.toggle_mode = true
	mirror.button_pressed = _mirror
	mirror.disabled = not _captain
	mirror.toggled.connect(func(on: bool): _mirror = on)
	_undo = ui._button("Undo",Rect2(801,293,157,40),_undo_last.bind(_sheet))
	ui._text("Preview",998,130,206,32,22,ui.INK,"display")
	_preview = _picture("EmblemPreview",Rect2(998,172,192,263))
	_preview.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	ui._text("Arrow keys to move. Space to draw.",636,369,350,29,18,ui.MUTED)
	ui._text("For a line, choose both ends.",636,400,350,29,18,ui.MUTED)
	ui._button("Import picture",Rect2(636,458,220,42),_pick.bind(_sheet)).disabled = not _captain
	ui._text("Choose a PNG or JPEG up to 8 MB.",636,509,560,30,17,ui.MUTED)
	_notice = ui._text("",636,546,565,54,17,ui.INK,"body",HORIZONTAL_ALIGNMENT_LEFT,true)
	var cancel: Button = ui._button("Cancel",Rect2(72,628,145,39),back)
	ui._text("One change every 24 hours." if _captain else "Only the captain can edit the emblem.",238,628,710,39,18,ui.MUTED)
	ui._button("Save emblem",Rect2(986,628,219,39),_save.bind(_sheet),true).disabled = not _captain
	_update()
	if _captain: _grid.grab_focus()
	else: cancel.grab_focus()


func _update() -> void:
	_grid.texture = Emblem.texture(_draft.data)
	_preview.texture = Emblem.crest(_draft.data,d.color(d.active()))
	_undo.disabled = _draft.history.is_empty()


func _shade(ink: int) -> void:
	_ink = ink


func _choose(tool: String) -> void:
	_tool = tool
	_anchor = NONE
	_grid.queue_redraw()


func _undo_last(sheet: int) -> void:
	if not _editable(sheet): return
	_anchor = NONE
	_draft.undo()
	_update()


func _lines() -> void:
	var color := Color(0.3,0.5,0.6,0.32)
	for x in range(0,513,8): _grid.draw_line(Vector2(x,0),Vector2(x,464),color)
	for y in range(0,465,8): _grid.draw_line(Vector2(0,y),Vector2(512,y),color)
	if _anchor!=NONE:
		_grid.draw_line(Vector2(_anchor*8)+Vector2(4,4),Vector2(_cursor*8)+Vector2(4,4),ui.MINT,2)
	if _grid.has_focus():
		_grid.draw_rect(Rect2(Vector2(_cursor*8),Vector2(8,8)),Color.BLACK,false,3)
		_grid.draw_rect(Rect2(Vector2(_cursor*8),Vector2(8,8)),ui.MINT,false,2)


func _mark() -> void:
	if not Emblem.inside(_cursor): return
	match _tool:
		"Line":
			if _anchor==NONE:
				_anchor = _cursor
			else:
				_draft.line(_anchor,_cursor,_ink,_mirror)
				_anchor = NONE
		"Fill": _draft.fill(_cursor,_ink,_mirror)
		"Pixel": _draft.line(_cursor,_cursor,_ink,_mirror)
	_update()


func _gui_input(event: InputEvent,sheet: int) -> void:
	if not _editable(sheet): return
	if event is InputEventKey and event.pressed:
		match event.keycode:
			KEY_LEFT: _cursor.x = maxi(0,_cursor.x-1)
			KEY_RIGHT: _cursor.x = mini(63,_cursor.x+1)
			KEY_UP: _cursor.y = maxi(0,_cursor.y-1)
			KEY_DOWN: _cursor.y = mini(57,_cursor.y+1)
			KEY_SPACE,KEY_ENTER,KEY_KP_ENTER:
				if not event.echo: _mark()
			_: return
		_grid.accept_event()
		_grid.queue_redraw()
	elif event is InputEventMouse:
		var inside := Rect2(Vector2.ZERO,BOX.size).has_point(event.position)
		if _drag!=NONE and (not inside or (event.button_mask & MOUSE_BUTTON_MASK_LEFT)==0):
			_draft.remember(_previous)
			_drag = NONE
			_update()
		if not inside: return
		_cursor = Vector2i(event.position/8)
		if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
			if event.pressed:
				_grid.grab_focus()
				if _tool=="Pixel":
					_previous = _draft.data.duplicate()
					_drag = _cursor
					_draft.stroke(_cursor,_cursor,_ink,_mirror)
				else:
					_mark()
			elif _anchor!=NONE and _anchor!=_cursor:
				_mark()
			_update()
		elif event is InputEventMouseMotion and _drag!=NONE:
			_draft.stroke(_drag,_cursor,_ink,_mirror)
			_drag = _cursor
			_update()
		_grid.queue_redraw()


func _pick(sheet: int) -> void:
	if not _editable(sheet): return
	var result := DisplayServer.file_dialog_show(tr("Import picture"),"","",false,DisplayServer.FILE_DIALOG_MODE_OPEN_FILE,
		PackedStringArray(["*.png,*.jpg,*.jpeg;PNG / JPEG"]),_chosen.bind(sheet),ui.get_window().get_window_id())
	if result!=OK: _notice.text = INVALID


func _chosen(ok: bool,paths: PackedStringArray,_filter: int,sheet: int) -> void:
	if not ok or paths.size()!=1 or not _editable(sheet) or d.page!=PAGE: return
	_samples = Picture.read(paths[0])
	if _samples.is_empty():
		_notice.text = INVALID
		return
	_anchor = NONE
	_sheet += 1
	d.page = "emblem_import"
	d.frame("emblem_import","Import picture","Squads")
	_preview = _picture("EmblemPreview",BOX)
	var brightness := _slider("Brightness",152)
	_slider("Contrast",243)
	var dither := CheckBox.new()
	dither.name = "Dither"
	dither.text = "Dither"
	ui._style_button(dither)
	ui._place(dither,Rect2(636,344,530,40))
	dither.pressed.connect(ui.button_activated.emit)
	dither.toggled.connect(_adjust.unbind(1))
	ui._text("Only the 4 shades on the shield are sent.",636,421,552,56,18,ui.MUTED,"body",HORIZONTAL_ALIGNMENT_LEFT,true)
	ui._button("Cancel",Rect2(72,628,145,39),back)
	ui._button("Use picture",Rect2(986,628,219,39),_apply.bind(_sheet),true)
	_adjust()
	brightness.grab_focus()


func _slider(caption: String,y: int) -> HSlider:
	ui._text(caption,636,y,540,32,21,ui.INK,"display")
	var slider := HSlider.new()
	slider.name = caption
	slider.accessibility_name = tr(caption)
	slider.min_value = -100
	slider.max_value = 100
	slider.step = 1
	ui._place(slider,Rect2(636,y+36,540,34))
	slider.value_changed.connect(_adjust.unbind(1))
	return slider


func _adjust() -> void:
	_import = Picture.snap(_samples,int(ui.stage.get_node("Brightness").value),
		int(ui.stage.get_node("Contrast").value),ui.stage.get_node("Dither").button_pressed)
	_preview.texture = Emblem.texture(_import)


func _apply(sheet: int) -> void:
	if not _editable(sheet): return
	var previous := _draft.data
	_draft.data = _import
	_draft.remember(previous)
	_import = PackedByteArray()
	back()

# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const Catalog := preload("res://shell/wardrobe_options.gd")
const PAGE := "uniform"
const TITLE := "Squad Uniform"

var _directory_ref: WeakRef
var d: Variant:
	get: return _directory_ref.get_ref()
var ui: Variant:
	get: return d.ui

var _sheet: int = 0
var _sid: String = ""
var _revision: int = -1
var _squad: Dictionary = {}
var _uniform: Dictionary = {}
var _operator_id: String = ""


func _init(directory: Variant) -> void:
	_directory_ref = weakref(directory)


func reset() -> void:
	_sheet += 1
	_sid = ""
	_revision = -1
	_squad = {}
	_uniform = {}
	_operator_id = ""


func back() -> void:
	if d == null or d.session.busy:
		return
	reset()
	d.show("squads",TITLE)


func draw() -> void:
	if d == null or d.session.busy:
		return
	var current: Dictionary = d.active()
	reset()
	if current.is_empty():
		d.show("squads",TITLE)
		return

	_sid = current.id
	_revision = int(current.revision)
	_squad = current.duplicate(true)
	_uniform = _squad.get("uniform",{}).duplicate(true)
	_uniform.merge({
		"cut":0,"dye":0,"operator_uniform":true,"captain_shoulder":false,
		"headwear":0,"comms":0,"member_headwear":{},"member_comms":{}
	})
	var editable: bool = current.get("can_manage",false)
	d.page = PAGE
	d.frame(PAGE,TITLE,"Squads")
	d.preview(_preview_squad())

	var cut: OptionButton = _picker("UniformCut","Uniform style",126)
	for i in Catalog.OPTIONS.cut.size():
		d.item(cut,Catalog.OPTIONS.cut[i],i,i==int(_uniform.cut))
	cut.disabled = not editable
	cut.item_selected.connect(_choose.bind("UniformCut","cut",_sheet))

	var desk := CheckBox.new()
	desk.name = "UniformOperator"
	desk.text = "Border Operator uniform"
	desk.button_pressed = _uniform.operator_uniform
	desk.disabled = not editable
	ui._style_button(desk)
	ui._place(desk,Rect2(72,171,516,34))
	desk.pressed.connect(ui.button_activated.emit)
	desk.toggled.connect(_toggle_operator.bind(_sheet))

	var shoulder: OptionButton = _picker("UniformCaptainShoulder","Captain shoulder",210)
	d.item(shoulder,"None",false,not _uniform.captain_shoulder)
	d.item(shoulder,"Upright badge",true,_uniform.captain_shoulder)
	shoulder.disabled = not editable
	shoulder.item_selected.connect(_choose.bind("UniformCaptainShoulder","captain_shoulder",_sheet))

	ui._text("Headwear",72,414,516,34,23,ui.INK,"display")
	var wearer: OptionButton = _picker("UniformWearer","Apply to",453)
	wearer.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	d.item(wearer,tr("Squad default"),"",true)
	var labels: Dictionary = d.labels()
	for member: Dictionary in _squad.members:
		var rid: String = member.recruit_id
		d.item(wearer,labels.get(rid,rid),rid,false,true)
		if member.role == "operator":
			_operator_id = rid
	wearer.item_selected.connect(_wearer_selected.bind(_sheet))

	var hat: OptionButton = _picker("UniformHeadwear","Item",500)
	var comms: OptionButton = _picker("UniformComms","Wear with",547)
	var hint: Label = ui._text("This headwear goes with the squad uniform.",72,590,516,22,16,ui.MUTED)
	hint.name = "OperatorHeadwearHint"
	hat.allow_reselect = true
	comms.allow_reselect = true
	hat.disabled = not editable
	comms.disabled = not editable
	hat.item_selected.connect(_choose.bind("UniformHeadwear","headwear",_sheet))
	comms.item_selected.connect(_choose.bind("UniformComms","comms",_sheet))

	ui._text("Squad color",72,251,245,31,23,ui.INK,"display")
	var value: Label = ui._text(Catalog.OPTIONS.dye[int(_uniform.dye)],322,251,265,31,19,ui.MUTED,"body",HORIZONTAL_ALIGNMENT_RIGHT)
	value.name = "UniformDyeValue"
	for i in Catalog.DYES.size():
		_add_swatch(i,editable)

	cut.focus_next = ^"../UniformOperator"
	desk.focus_previous = ^"../UniformCut"
	desk.focus_next = ^"../UniformCaptainShoulder"
	shoulder.focus_previous = ^"../UniformOperator"
	shoulder.focus_next = _dye_path(int(_uniform.dye))
	wearer.focus_previous = shoulder.focus_next
	wearer.focus_next = ^"../UniformHeadwear"
	hat.focus_previous = ^"../UniformWearer"
	comms.focus_previous = ^"../UniformHeadwear"
	comms.focus_next = ^"../CancelUniform"

	var cancel: Button = ui._button("Cancel",Rect2(72,628,145,39),_cancel.bind(_sheet))
	cancel.name = "CancelUniform"
	var save: Button = ui._button("Save uniform",Rect2(986,628,219,39),_save.bind(_sheet),true)
	save.disabled = not editable
	_refresh_headwear()
	if editable:
		cut.grab_focus()
	else:
		wearer.grab_focus()


func _picker(node_name: String,caption: String,y: int) -> OptionButton:
	var label: Label = ui._text(caption,72,y,165,40,19,ui.INK,"display")
	label.name = node_name+"Label"
	return d.picker(node_name,caption,Rect2(244,y,344,40))


func _open(sheet: int) -> bool:
	return sheet == _sheet and not _sid.is_empty() and d != null and d.page == PAGE and not d.session.busy


func _editable(sheet: int) -> bool:
	if not _open(sheet) or d.selected != _sid:
		return false
	var current: Dictionary = d.active()
	return current.get("id","") == _sid and current.get("can_manage",false) and _squad.get("can_manage",false)


func _cancel(sheet: int) -> void:
	if _open(sheet):
		back()


func _save(sheet: int) -> void:
	if not _open(sheet):
		return
	var current: Dictionary = d.active()
	# manage() takes its revision from active(). Never rebase an open draft.
	if d.selected != _sid or current.get("id","") != _sid or int(current.get("revision",-1)) != _revision:
		d.notice = tr("The squad changed. Review the current record.")
		back()
		return
	if not _editable(sheet):
		return
	var uniform: Dictionary = _uniform.duplicate(true)
	# JSON reads catalog indices as floats, including choices the player never touched.
	for key in ["cut","dye","headwear","comms"]:
		uniform[key] = int(uniform[key])
	for key in ["member_headwear","member_comms"]:
		for wearer in uniform[key]:
			uniform[key][wearer] = int(uniform[key][wearer])
	reset()
	d.page = "squads"
	d.manage("uniform",{"uniform":uniform},TITLE)


func _preview_squad() -> Dictionary:
	var copy: Dictionary = _squad.duplicate(true)
	copy.uniform = _uniform.duplicate(true)
	return copy


func _update_preview() -> void:
	# The frame and its caption already exist; update only its photograph and the emblem's color.
	if is_instance_valid(d.photo):
		d.photo.display(_preview_squad())
		d._show_badge(_preview_squad())


func _wearer_id() -> String:
	var wearer: OptionButton = ui.stage.get_node("UniformWearer")
	return wearer.get_selected_metadata()


func _wearer_selected(index: int,sheet: int) -> void:
	if not _open(sheet):
		return
	var wearer: OptionButton = ui.stage.get_node("UniformWearer")
	wearer.tooltip_text = d.caption_of(wearer,index)
	_refresh_headwear()


func _choose(index: int,node_name: String,key: String,sheet: int) -> void:
	if not _editable(sheet):
		return
	var control: OptionButton = ui.stage.get_node(node_name)
	var choice: Variant = control.get_item_metadata(index)
	match key:
		"headwear":
			_select_headwear(_wearer_id(),int(choice))
			_refresh_headwear()
		"comms":
			_set_headwear_part(key,_wearer_id(),int(choice))
			_refresh_headwear()
		_:
			_uniform[key] = choice
			control.tooltip_text = control.get_item_text(index)
	_update_preview()


func _toggle_operator(enabled: bool,sheet: int) -> void:
	if not _editable(sheet):
		return
	_uniform.operator_uniform = enabled
	_refresh_headwear()
	_update_preview()


func _set_headwear_part(key: String,id: String,value: int) -> void:
	if id.is_empty():
		_uniform[key] = value
	elif value < 0:
		_uniform["member_"+key].erase(id)
	else:
		_uniform["member_"+key][id] = value


func _select_headwear(id: String,choice: int) -> void:
	var hat_count: int = Catalog.OPTIONS.headwear.size()
	var previous_hat: int = int(_uniform.member_headwear.get(id,_uniform.headwear))
	if choice < 0:
		_set_headwear_part("headwear",id,-1)
		_set_headwear_part("comms",id,-1)
	elif choice > 0 and choice < hat_count:
		_set_headwear_part("headwear",id,choice)
		if previous_hat == 0:
			_set_headwear_part("comms",id,0)
	else:
		_set_headwear_part("headwear",id,0)
		_set_headwear_part("comms",id,0 if choice==0 else choice-hat_count+1)


func _refresh_headwear() -> void:
	var main: OptionButton = ui.stage.get_node("UniformHeadwear")
	var pair: OptionButton = ui.stage.get_node("UniformComms")
	var id: String = _wearer_id()
	var hats: Array = Catalog.OPTIONS.headwear
	var phones: Array = Catalog.OPTIONS.comms
	var hat: int = int(_uniform.member_headwear.get(id,_uniform.headwear))
	var phone: int = int(_uniform.member_comms.get(id,_uniform.comms))
	var selected: int = hat if hat>0 or phone==0 else hats.size()-1+phone
	main.clear()
	if not id.is_empty():
		var squad_hat: int = int(_uniform.headwear)
		var squad_phone: int = int(_uniform.comms)
		var caption: String = tr(hats[squad_hat]) if squad_hat>0 or squad_phone==0 else tr(phones[squad_phone])
		if not _uniform.member_headwear.has(id) and not _uniform.member_comms.has(id):
			selected = -1
		d.item(main,tr("%s (squad)")%caption,-1,selected==-1)
	for i in hats.size():
		d.item(main,hats[i],i,i==selected)
	for i in range(1,phones.size()):
		var value: int = hats.size()-1+i
		d.item(main,phones[i],value,value==selected)

	pair.clear()
	pair.visible = hat>0
	ui.stage.get_node("UniformCommsLabel").visible = pair.visible
	main.focus_next = ^"../UniformComms" if pair.visible else ^"../CancelUniform"
	ui.stage.get_node("CancelUniform").focus_previous = ^"../UniformComms" if pair.visible else ^"../UniformHeadwear"
	if pair.visible:
		var inherited: bool = not id.is_empty() and not _uniform.member_comms.has(id)
		if not id.is_empty():
			d.item(pair,tr("%s (squad)")%tr(phones[int(_uniform.comms)]),-1,inherited)
		for i in phones.size():
			d.item(pair,phones[i],i,i==phone and not inherited)
	ui.stage.get_node("OperatorHeadwearHint").visible = _uniform.operator_uniform and not _operator_id.is_empty() and id==_operator_id


func _dye_path(index: int) -> NodePath:
	return NodePath("../Dye_"+str(index))


func _add_swatch(i: int,editable: bool) -> void:
	var swatch := Button.new()
	swatch.name = "Dye_"+str(i)
	swatch.accessibility_name = Catalog.OPTIONS.dye[i]
	swatch.tooltip_text = swatch.accessibility_name
	swatch.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	swatch.toggle_mode = true
	var color := Color(Catalog.DYES[i])
	var base: StyleBoxFlat = ui._style(color,ui.LINE)
	base.content_margin_left = 0
	base.content_margin_right = 0
	swatch.add_theme_stylebox_override("normal",base)
	var active: StyleBoxFlat = base.duplicate()
	active.set_border_width_all(3)
	active.border_color = ui.INK
	for state in ["pressed","hover","hover_pressed"]:
		swatch.add_theme_stylebox_override(state,active)
	var outline: StyleBoxFlat = active.duplicate()
	outline.bg_color = Color.TRANSPARENT
	outline.border_color = ui.MINT
	outline.set_expand_margin_all(2)
	swatch.add_theme_stylebox_override("focus",outline)
	var contrast: Color = ui.NAVY if color.srgb_to_linear().get_luminance()>0.32 else Color.WHITE
	for state in ["font_color","font_focus_color","font_hover_color","font_pressed_color","font_hover_pressed_color"]:
		swatch.add_theme_color_override(state,contrast)
	ui._place(swatch,Rect2(72+(i%10)*52,284+floori(i/10.0)*42,46,38))
	swatch.button_pressed = i==int(_uniform.dye)
	swatch.text = "✓" if swatch.button_pressed else ""
	swatch.disabled = not editable
	if not editable:
		swatch.add_theme_stylebox_override("disabled",active if swatch.button_pressed else base)
		swatch.add_theme_color_override("font_disabled_color",contrast)
	swatch.focus_previous = ^"../UniformCaptainShoulder"
	swatch.focus_next = ^"../UniformWearer"
	if i%10>0: swatch.focus_neighbor_left = _dye_path(i-1)
	if i%10<9: swatch.focus_neighbor_right = _dye_path(i+1)
	if i>=10: swatch.focus_neighbor_top = _dye_path(i-10)
	if i<20: swatch.focus_neighbor_bottom = _dye_path(i+10)
	swatch.pressed.connect(ui.button_activated.emit)
	swatch.pressed.connect(_choose_dye.bind(i,_sheet))


func _choose_dye(i: int,sheet: int) -> void:
	if not _editable(sheet):
		return
	var prior: Button = ui.stage.get_node("Dye_"+str(int(_uniform.dye)))
	prior.set_pressed_no_signal(false)
	prior.text = ""
	_uniform.dye = i
	var swatch: Button = ui.stage.get_node("Dye_"+str(i))
	swatch.set_pressed_no_signal(true)
	swatch.text = "✓"
	ui.stage.get_node("UniformDyeValue").text = swatch.tooltip_text
	ui.stage.get_node("UniformCaptainShoulder").focus_next = _dye_path(i)
	ui.stage.get_node("UniformWearer").focus_previous = _dye_path(i)
	_update_preview()

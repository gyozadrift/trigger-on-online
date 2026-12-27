# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Control

# Trigger fitting and its nested pages from the frozen 0.65.53 menu. Physical
# hand choices belong to the draft until its host submits the confirmed build.
signal confirmed(updated: Dictionary)
signal closed
signal match_path_edited(edit:Dictionary)
var in_match := false
const Style := preload("res://client/menu_style.gd")
const Readout := preload("res://client/fitting_readout.gd")
const Catalog := preload("res://client/fitting_catalog.gd")
const Gunner := preload("res://client/fitting_gun.gd")
const Composite := preload("res://client/fitting_composite.gd")
const ShooterAllocation := preload("res://client/fitting_allocation.gd")
const SniperOptics := preload("res://client/fitting_optics.gd")
const ViperPad := preload("res://client/viper_pad.gd")
const LocalText := preload("res://client/fitting_text.gd")
const BASE := Vector2(1280, 720)
const NAVY := Color("#101c2a")
const PANEL := Color("#162737")
const SURFACE := Color("#23384a")
const LINE := Color("#395263")
const INK := Color("#f1f4e9")
const MUTED := Color("#b1c3c9")
const MINT := Color("#78e9be")
const GUN_GUIDE := {
	"Handgun":"Quick sidearm for close engagements.",
	"Assault Rifle":"Hold fire for steady midrange pressure.",
	"Shotgun":"Grouped Asteroid shots. Ctrl + click widens the spread.",
	"Gatling Cannon":"Hold fire to build up its sustained firing rate.",
	"Grenade Gun":"Lobs a Meteor arc over cover."
}

var draft: Dictionary
var rules: Dictionary
var japanese := false
var stage := Control.new()
var page := ""
var parameters: Dictionary
var main_slots: Array
var sub_slots: Array
var main_on_left := false
var main_gun := ""
var sub_gun := ""
var gun_slot_presets := {}
var gun_composite := {"main":false,"sub":false}
var gun_composite_recipe := {"main":[],"sub":[]}
var draft_composite := false
var draft_recipe: Array = []
var gun_draft := Vector3i(4,4,4)
const ShooterDot := preload("res://client/shooter_dot.gd")
var shooter_drafts: Array = [] # The loadout's own setting, then this PC's two presets.
var shooter_preset := 0
var shooter_presets := preload("res://client/shooter_presets.gd").new()
var agent_id := "" # Whose presets they are.
var scope_defaults: Array[Dictionary]
var shooter_defaults: Array[Dictionary]
var viper_paths := preload("res://client/fitting_paths.gd").new()
var route_drafts := [[],[]]
var route_plane := 0
var route_id := 0
var route_index := 0
var route_name := ""
var route_parent := "trigger_set"
var selected_side := 0
var selected_slot := 0
var chip_family := "All categories"
var chip_query := ""
var pad: ViperPad
var display_font: SystemFont
var regular_font: Font
var mono_font: SystemFont
var last_valid := {}

func _ready() -> void:
	add_to_group("trigger_set_editor")
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(stage)
	if display_font == null: display_font = Style.display_font()
	if regular_font == null: regular_font = get_theme_default_font()
	if mono_font == null:
		mono_font = SystemFont.new()
		mono_font.font_names = ["Cascadia Mono","Consolas","Courier New"]
		mono_font.fallbacks = [Style.japanese_font(450)]
	parameters = draft.stats.duplicate()
	main_slots = draft.main.duplicate()
	sub_slots = draft.sub.duplicate()
	main_on_left = draft.main_on_left
	var saved: Dictionary = draft.get("fitting",{})
	viper_paths.load_profile(saved)
	scope_defaults = SniperOptics.read(saved.get("scope_defaults"))
	shooter_defaults = ShooterAllocation.read_defaults(saved.get("shooter_defaults"))
	for hand in ["main","sub"]:
		var physical := Readout.index_for(hand,main_on_left)
		var forms: Array = draft[hand+"_forms"]
		var projected: Array = []
		for form: String in forms:
			projected.append(null if form.is_empty() else [4,4,4])
			if not form.is_empty():
				if hand == "main": main_gun = form
				else: sub_gun = form
		gun_slot_presets[hand] = saved.gun_allocations[physical].duplicate(true) if saved.has("gun_allocations") else projected
		if saved.has("gun_recipes"):
			gun_composite_recipe[hand] = saved.gun_recipes[physical].duplicate()
			gun_composite[hand] = not gun_composite_recipe[hand].is_empty()
	if in_match: _draw_match_set("")
	else: _open_trigger_set()

func _begin(next_page: String) -> void:
	for child in stage.get_children():
		stage.remove_child(child)
		child.queue_free()
	pad = null
	page = next_page

func word(value: String) -> String:
	return LocalText.text(value) if japanese else value

func can_deploy() -> bool:
	for hand: String in ["main","sub"]:
		if gun_composite[hand] and not _composite_fit_warning(hand,gun_composite_recipe[hand]).is_empty(): return false
	return Catalog.standard_set_issues(main_slots,sub_slots).is_empty() and Readout.can_fit(parameters.trion,main_slots,sub_slots) and Gunner.slots_issue(main_gun,main_slots,gun_slots("main")).is_empty() and Gunner.slots_issue(sub_gun,sub_slots,gun_slots("sub")).is_empty()

func _confirm() -> void:
	if not can_deploy(): return
	confirmed.emit(draft if last_valid.is_empty() else last_valid)

func _remember_fit() -> void:
	if not in_match and can_deploy(): last_valid = _build_choices()

func _build_choices() -> Dictionary:
	var updated := draft.duplicate(true)
	updated.main = main_slots.duplicate()
	updated.sub = sub_slots.duplicate()
	updated.main_on_left = main_on_left
	var allocations := [[],[]]
	var recipes := [[],[]]
	for hand in ["main","sub"]:
		var physical := Readout.index_for(hand,main_on_left)
		var form := main_gun if hand=="main" else sub_gun
		allocations[physical] = gun_slots(hand).duplicate(true)
		recipes[physical] = gun_composite_recipe[hand].duplicate() if gun_composite[hand] else []
		updated[hand+"_forms"] = []
		for preset in allocations[physical]:
			updated[hand+"_forms"].append("" if preset==null else form)
	updated.fitting = {"version":1,"shooter_defaults":shooter_defaults.duplicate(true),"scope_defaults":scope_defaults.duplicate(true),
		"gun_allocations":allocations,"gun_recipes":recipes,"viper_paths":viper_paths.encode()}
	return updated

func _leave_fitting() -> void:
	if last_valid.is_empty(): closed.emit()
	else: confirmed.emit(last_valid)

func back() -> void:
	match page:
		"route": _leave_route()
		"viper_paths": _leave_paths()
		"scope_preview": _draw_trigger_set("preview")
		"gun_type": _draw_trigger_set("slot")
		"gun_tuning","shooter_settings": _leave_round_settings()
		"gun_composite": _draw_trigger_set("composite")
		"presets": _draw_trigger_set("presets")
		"trigger_set": _leave_fitting()
		_: closed.emit()

func _place(control: Control, box: Rect2) -> void:
	if control is Range or control is LineEdit or control is OptionButton or control is ViperPad or control is ShooterDot:
		control.add_to_group("fitting_control")
	control.position = box.position
	control.size = box.size
	stage.add_child(control)

func _rect(x: float, y: float, w: float, h: float, tint: Color) -> ColorRect:
	var node := ColorRect.new()
	node.color = tint
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(node, Rect2(x, y, w, h))
	return node

func _text(value: String, x: float, y: float, w: float, h: float, px: int, tint: Color = INK, family: String = "body", alignment: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT, wrap := false) -> Label:
	var label := _label(value,px,tint,family)
	if wrap:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.horizontal_alignment = alignment
	_place(label, Rect2(x, y, w, h))
	return label

func _label(value: String, px: int, tint: Color, family: String) -> Label:
	var label := Label.new()
	label.text = word(value)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var font := regular_font
	if family == "display":
		font = display_font
	elif family == "mono":
		font = mono_font
	label.add_theme_font_override("font", font)
	label.add_theme_font_size_override("font_size", px)
	label.add_theme_color_override("font_color", tint)
	return label

func _trim_label(label: Label,width: float) -> Label:
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.size.x = width
	return label

func _style_button(button: Button, primary := false, selected := false) -> void:
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var bg := MINT if primary else SURFACE
	var edge := MINT if primary or selected else LINE
	var fg := NAVY if primary else INK
	button.add_theme_stylebox_override("normal", Style.box(bg, edge))
	button.add_theme_stylebox_override("hover", Style.box(bg.lightened(0.12), MINT))
	if button is CheckBox:
		button.add_theme_stylebox_override("hover_pressed",button.get_theme_stylebox("hover"))
	button.add_theme_stylebox_override("pressed", Style.box(bg.darkened(0.14), MINT))
	var focus := Style.box(Color.TRANSPARENT, INK)
	focus.set_border_width_all(2)
	button.add_theme_stylebox_override("focus", focus)
	button.add_theme_font_override("font", display_font)
	button.add_theme_font_size_override("font_size", 19)
	for key in ["font_color", "font_focus_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
		button.add_theme_color_override(key, fg)

func _button(caption: String, box: Rect2, callback: Callable, primary := false, selected := false, container: Container = null) -> Button:
	var button := Button.new()
	button.add_to_group("fitting_action")
	button.text = word(caption)
	_style_button(button,primary,selected)
	button.set_meta("fitting_caption",caption)
	button.pressed.connect(callback)
	if container:
		button.custom_minimum_size = box.size
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		container.add_child(button)
	else:
		_place(button, box)
	return button

func _focus_button(caption: String) -> void:
	for child in stage.get_children():
		if child is Button and child.get_meta("fitting_caption","") == caption:
			child.grab_focus()
			return

func _sheet(title: String, context := "") -> void:
	_rect(0, 0, BASE.x, BASE.y, Color("#09131fbb"))
	_rect(90, 58, 1100, 604, NAVY)
	_rect(90, 58, 1100, 3, MINT)
	if not context.is_empty():
		_trim_label(_text(context,132,83,1016,26,16,MINT,"mono"),1016)
	var natural_width := display_font.get_string_size(word(title),HORIZONTAL_ALIGNMENT_LEFT,-1,54).x
	var heading_size := clampi(floori(54.0*1016.0/maxf(1.0,natural_width)),22,54)
	_trim_label(_text(title,130,92 if context.is_empty() else 113,1016,69,heading_size,INK,"display"),1016)
	_rect(132, 193, 1016, 1, LINE)

func _translated_list(values: PackedStringArray, separator: String) -> String:
	var captions := PackedStringArray()
	for value in values: captions.append(word(value))
	return separator.join(captions)

func _set_warnings(explain_defense: bool) -> PackedStringArray:
	var warnings := PackedStringArray()
	var missing := Catalog.standard_set_issues(main_slots,sub_slots)
	for bank: String in ["Main","Sub"]:
		if bank+" Tag clearance" in missing:
			warnings.append(word("Clear the other three %s slots for Bagworm Tag.")%word(bank))
			missing.remove_at(missing.find(bank+" Tag clearance"))
	if "Free defensive bank" in missing:
		warnings.append("Fit only one Bagworm Tag. The other bank needs a defense.")
		missing.remove_at(missing.find("Free defensive bank"))
	if not missing.is_empty():
		warnings.append(word("Missing: %s.")%_translated_list(missing,word(", ")))
		if explain_defense and ("Main defense" in missing or "Sub defense" in missing):
			warnings.append("Defense: Shield, Escudo or Raygust.")
	var bad_banks := PackedStringArray()
	if not Gunner.slots_issue(main_gun,main_slots,gun_slots("main")).is_empty(): bad_banks.append("Main")
	if not Gunner.slots_issue(sub_gun,sub_slots,gun_slots("sub")).is_empty(): bad_banks.append("Sub")
	if not bad_banks.is_empty(): warnings.append(word("Check %s gunner slots.")%_translated_list(bad_banks,word(" and ")))
	for hand: String in ["main","sub"]:
		if gun_composite[hand]:
			var needs := _composite_fit_warning(hand,gun_composite_recipe[hand])
			if not needs.is_empty(): warnings.append(needs)
	var reserve := _reserve_warning()
	if not reserve.is_empty(): warnings.append(reserve)
	return PackedStringArray(Array(warnings).map(func(w: String): return word(w)))

func _reserve_warning() -> String:
	if not Readout.can_fit(parameters.trion,main_slots,sub_slots):
		return "Remove chips or raise Trion to deploy."
	if Readout.low_reserve(parameters.trion,main_slots,sub_slots):
		return "Low field trion. Remove a chip to free more."
	return ""

func _open_trigger_set() -> void:
	selected_side = 0
	selected_slot = 0
	chip_family = "All categories"
	chip_query = ""
	_draw_trigger_set()

func _gun_guidance(form: String,chip: String) -> String:
	var detail: String = word(GUN_GUIDE[form])
	match chip:
		"Viper": detail += word(" Uses this slot's fixed path.")
		"Hound": detail += word(" Seeks a radar target.")
		"Meteor":
			if form!="Grenade Gun": detail += word(" Meteor explodes on impact.")
	return word(form)+" · "+detail

func gun_slots(hand: String) -> Array:
	if gun_slot_presets.has(hand): return gun_slot_presets[hand]
	return Gunner.migrate_slots(main_gun if hand=="main" else sub_gun,main_slots if hand=="main" else sub_slots)

func gun_ammo(hand: String) -> Array:
	var slots := main_slots if hand=="main" else sub_slots
	var presets := gun_slots(hand)
	var bullets := []
	for index in slots.size():
		if presets[index]!=null: bullets.append(slots[index])
	return bullets

func _composite_fit_warning(hand: String,recipe: Array) -> String:
	var remaining := gun_ammo(hand)
	for chip: String in recipe:
		if chip not in remaining:
			return word("Fit %s in a separate slot on this gun.")%word(chip)
		remaining.erase(chip)
	return ""

func _open_gun_composite() -> void:
	var hand := _selected_hand()
	var slots := main_slots if selected_side==0 else sub_slots
	var rounds := gun_ammo(hand)
	draft_composite = gun_composite[hand]
	draft_recipe = gun_composite_recipe[hand].duplicate()
	if draft_recipe.is_empty():
		rounds.erase(slots[selected_slot])
		draft_recipe = [slots[selected_slot],rounds[0] if not rounds.is_empty() else slots[selected_slot]]
	_draw_gun_composite()

func _draw_gun_composite(focus := "") -> void:
	var hand := _selected_hand()
	var arm := Readout.index_for(hand,main_on_left)
	var gun := main_gun if selected_side==0 else sub_gun
	var gun_side := "Left" if arm==0 else "Right"
	var rounds := gun_ammo(hand)
	_begin("gun_composite")
	_sheet("Gun ammunition")
	_text(word(gun_side.to_upper())+"   /   "+word(gun),134,207,465,37,22,MINT,"display")
	_button("Standard rounds",Rect2(134,253,225,44),func():
		draft_composite = false
		_draw_gun_composite("Standard rounds"),false,not draft_composite)
	_button("Composite only",Rect2(370,253,225,44),func():
		draft_composite = true
		_draw_gun_composite("Composite only"),false,draft_composite)
	if draft_composite:
		_text("First round",134,323,205,37,19,INK,"display")
		_text("Second round",134,372,205,37,19,INK,"display")
		for side in 2:
			for i in Composite.BASES.size():
				var chip: String = Composite.BASES[i]
				var button := _button(chip,Rect2(353+i*181,322+side*49,171,39),_choose_constituent.bind(side,chip),false,draft_recipe[side]==chip)
				button.name = "Round%d%s"%[side,chip]
				if chip not in rounds or (side==1 and chip==draft_recipe[0] and rounds.count(chip)<2):
					button.disabled = true
					button.tooltip_text = word("Fit %s in a separate slot on this gun.")%word(chip)
				if focus==button.name and not button.disabled: button.grab_focus()
		_text(Composite.label(draft_recipe[0],draft_recipe[1]),134,430,980,33,24,MINT,"display")
		var warning := _composite_fit_warning(hand,draft_recipe)
		var detail := word("Select either fitted round on the %s gun. The other hand stays free.")%word(gun_side)
		_text(detail,134,471,980,29,18,MUTED)
		if not warning.is_empty(): _text(warning,134,501,980,27,17,Color("#ffc1a1"))
	else:
		_text("Fire each fitted round independently.",134,323,921,43,21,MUTED)
	_rect(134,540,984,1,LINE)
	_button("Cancel",Rect2(787,557,152,51),_draw_trigger_set.bind("composite"))
	var apply := _button("Apply",Rect2(953,557,165,51),func():
		gun_composite[hand] = draft_composite
		gun_composite_recipe[hand] = draft_recipe.duplicate() if draft_composite else []
		_remember_fit()
		_draw_trigger_set("composite"),true)
	apply.disabled = draft_composite and not _composite_fit_warning(hand,draft_recipe).is_empty()
	if focus.is_empty(): _focus_button("Composite only" if draft_composite else "Standard rounds")
	elif focus in ["Composite only","Standard rounds"]: _focus_button(focus)

func _choose_constituent(side: int,chip: String) -> void:
	if side==0 and chip==draft_recipe[1] and gun_ammo(_selected_hand()).count(chip)<2:
		draft_recipe[1] = draft_recipe[0]
	draft_recipe[side] = chip
	_draw_gun_composite("Round%d%s"%[side,chip])

func _selected_hand() -> String:
	return "main" if selected_side==0 else "sub"

func _gun_choices(chip: String) -> Array:
	var slots := main_slots if selected_side==0 else sub_slots
	var presets := gun_slots(_selected_hand())
	var rounds := [chip]
	for index in slots.size():
		if index!=selected_slot and presets[index]!=null and slots[index] not in rounds: rounds.append(slots[index])
	var forms := []
	if rounds.size()>2: return forms
	for form: String in rules.gun_ammo:
		if rounds.all(func(round_: String): return round_ in rules.gun_ammo[form]): forms.append(form)
	return forms

func _choose_gun(chip: String) -> void:
	_begin("gun_type")
	_sheet("Choose gun")
	var arm := Readout.index_for(_selected_hand(),main_on_left)
	var slots := main_slots if selected_side==0 else sub_slots
	_text("%s   /   %s %02d   ·   %s"%[word("LEFT" if arm==0 else "RIGHT"),word(_selected_hand().to_upper()),selected_slot+1,word(chip)],134,204,965,39,21,MINT,"mono")
	var forms := _gun_choices(chip)
	var current := main_gun if selected_side==0 else sub_gun
	var presets := gun_slots(_selected_hand())
	var other_rounds := PackedStringArray()
	for i in slots.size():
		if i!=selected_slot and presets[i]!=null and slots[i] not in other_rounds: other_rounds.append(slots[i])
	var hint := word("Also fitted to this gun: %s")%_translated_list(other_rounds,word(", ")) if not other_rounds.is_empty() else "This hand uses one gun for up to two bullet types."
	_text(hint,134,247,990,35,20,INK)
	for i in forms.size():
		var form: String = forms[i]
		var y := 297+i*51
		_button(form,Rect2(134,y,230,43),_fit_gun.bind(chip,form),false,current==form)
		_text(GUN_GUIDE[form],388,y,716,43,18,MUTED)
	_button("Cancel",Rect2(916,563,202,49),_draw_trigger_set.bind("slot"))
	_focus_button(current if current in forms else ("Cancel" if forms.is_empty() else forms[0]))

func _fit_gun(chip: String,form: String) -> void:
	var slots := main_slots if selected_side==0 else sub_slots
	var presets := gun_slots(_selected_hand()).duplicate(true)
	if slots[selected_slot]!=chip or presets[selected_slot]==null:
		presets[selected_slot] = [4,4,4]
		_reset_shooter_slot()
	slots[selected_slot] = chip
	if selected_side==0: main_gun = form
	else: sub_gun = form
	gun_slot_presets[_selected_hand()] = presets
	_check_gun_recipe(_selected_hand())
	_remember_fit()
	_draw_trigger_set("equip")

func _open_round_settings(side: int, index: int) -> void:
	selected_side = side
	selected_slot = index
	var hand := _selected_hand()
	var preset: Variant = gun_slots(hand)[index]
	if preset!=null:
		gun_draft = Gunner.preset_value(preset)
		_draw_gun_tuning()
	else:
		var id := viper_paths.slot_id(Readout.index_for(hand,main_on_left),index)
		shooter_preset = 0
		shooter_drafts = [shooter_defaults[id].duplicate(true)]+shooter_presets.pair(agent_id,id,shooter_defaults[id].tracking)
		for draft: Dictionary in shooter_drafts: draft.allocation = ShooterAllocation.starting_values(draft)
		_draw_shooter_settings()

func _leave_round_settings() -> void:
	var chip: String = (main_slots if selected_side==0 else sub_slots)[selected_slot]
	if chip=="Viper":
		_list_paths(_saved_viper_path(),true)
	else:
		_draw_trigger_set("bullet")

func _draw_shooter_settings(focus := "") -> void:
	var arm := Readout.index_for(_selected_hand(),main_on_left)
	var id := viper_paths.slot_id(arm,selected_slot)
	var chip: String = (main_slots if selected_side==0 else sub_slots)[selected_slot]
	var draft: Dictionary = shooter_drafts[shooter_preset]
	_begin("shooter_settings")
	_sheet("Shooter settings",word("%s HAND   /   SLOT %02d")%[word("LEFT" if arm==0 else "RIGHT"),selected_slot+1])
	_text(word(chip),134,207,380,43,30,INK,"display")
	for i in 3:
		var tab := _button("",Rect2(538+i*195,207,185,43),func():
			shooter_preset = i
			_draw_shooter_settings("Preset%d"%i),false,i==shooter_preset)
		tab.name = "Preset%d"%i
		tab.text = "%d %s"%[i+1,word(ShooterDot.caption(shooter_drafts[i].allocation))]
		if focus==tab.name: tab.grab_focus()
	var dot := ShooterDot.new()
	dot.name = "ShooterDot"
	dot.accessibility_name = word("Distribute 12 points among power, speed and range.")
	dot.font = mono_font
	dot.shares = draft.allocation
	dot.pieces = draft.pieces
	dot.edit_here()
	_place(dot,Rect2(134,262,560,170))
	_text("Distribute 12 points among power, speed and range.",720,262,398,56,18,MUTED,"body",HORIZONTAL_ALIGNMENT_LEFT,true)
	_text("Pieces",720,326,398,33,21,INK,"display")
	var cuts := _shooter_choices(Rect2(720,364,72,42),"Default cube pieces","Pieces",ShooterAllocation.PIECES,draft.pieces,
		func(value: int):
			draft.pieces = value
			dot.pieces = value)
	dot.changed.connect(func():
		draft.allocation = dot.shares
		draft.pieces = dot.pieces
		cuts[ShooterAllocation.PIECES.find(dot.pieces)].set_pressed_no_signal(true)
		stage.get_node("Preset%d"%shooter_preset).text = "%d %s"%[shooter_preset+1,word(ShooterDot.caption(dot.shares))])
	if chip=="Hound":
		_text("Tracking",134,440,250,42,21,INK,"display")
		_shooter_choices(Rect2(399,440,72,42),"Tracking","Tracking",range(ShooterAllocation.HOUND_TRACKING_MAX+1),draft.tracking,
			func(level: int): draft.tracking = level)
		_text("0 or Straight disables tracking.",810,440,310,42,16,MUTED)
		_text("Default pattern",134,488,250,42,21,INK,"display")
		_shooter_choices(Rect2(399,488,151,42),"Default pattern","Pattern",Catalog.HOUND_MODES,shooter_drafts[0].pattern,
			func(mode: int): shooter_drafts[0].pattern = mode)
	_text(word("Adjust in battle with %s.")%("Ctrl+Z" if arm==0 else "Ctrl+C"),134,557,620,51,18,MUTED)
	_rect(134,539,984,1,LINE)
	_button("Cancel",Rect2(787,557,152,51),_leave_round_settings)
	_button("Apply",Rect2(953,557,165,51),_apply_shooter.bind(id,chip),true)
	if focus.is_empty(): dot.grab_focus()

func _apply_shooter(id: int, chip: String) -> void:
	var before: Array = shooter_presets.pair(agent_id,id,shooter_defaults[id].tracking)
	var plain := shooter_drafts.map(func(draft: Dictionary) -> Dictionary:
		return draft.merged({"allocation":[draft.allocation.x,draft.allocation.y,draft.allocation.z]},true))
	for key: String in ["allocation","pieces"]+(["tracking","pattern"] if chip=="Hound" else []):
		shooter_defaults[id][key] = plain[0][key]
	if plain.slice(1)!=before: shooter_presets.keep(agent_id,id,plain.slice(1))
	_remember_fit()
	_leave_round_settings()

func _shooter_choices(first: Rect2, label: String, prefix: String, values: Array, selected: int, choose: Callable) -> Array[Button]:
	var group := ButtonGroup.new()
	var options: Array[Button] = []
	var named := values[0] is String
	for i in values.size():
		var value: int = i if named else values[i]
		var caption := word(str(values[i]))
		var option := _button(caption,Rect2(first.position+Vector2(i*(first.size.x+8),0),first.size),choose.bind(value))
		option.name = prefix+str(value)
		option.accessibility_name = "%s · %s"%[word(label),caption]
		option.toggle_mode = true
		option.button_group = group
		option.add_theme_stylebox_override("pressed",Style.box(MINT.darkened(0.55),MINT))
		option.set_pressed_no_signal(value==selected)
		options.append(option)
	return options

func _draw_gun_tuning(focus := "") -> void:
	_begin("gun_tuning")
	_sheet("Tune bullet")
	var chip: String = (main_slots if selected_side==0 else sub_slots)[selected_slot]
	var form := main_gun if selected_side==0 else sub_gun
	var arm := Readout.index_for(_selected_hand(),main_on_left)
	_text(word(chip+" ("+form+")"),134,216,450,57,32,INK,"display")
	_text("%s   /   %s %02d"%[word("LEFT" if arm==0 else "RIGHT"),word(_selected_hand().to_upper()),selected_slot+1],134,273,440,36,18,MINT,"mono")
	_text("Share 12 points among the three settings.\nThis bullet keeps its preset in battle.",134,317,416,100,22,MUTED,"body",HORIZONTAL_ALIGNMENT_LEFT,true)
	var hand := _selected_hand()
	var agent := {"stats":parameters}
	agent[hand+"_slots"] = main_slots if selected_side==0 else sub_slots
	var presets := gun_slots(hand).duplicate(true)
	presets[selected_slot] = [gun_draft.x,gun_draft.y,gun_draft.z]
	agent[hand+"_gun_slots"] = presets
	agent[hand+"_gun"] = form
	var actual := [word("%.1f per pellet" if form=="Shotgun" else "%.1f base power")%Gunner.power(form,chip,agent,hand,selected_slot),
		"%.1f m/s"%Gunner.speed(form,chip,agent,hand,selected_slot),"%.1f m"%Gunner.reach(form,chip,agent,hand,selected_slot)]
	for axis in 3:
		var y := 227+axis*82
		var label: String = ["Power","Speed","Range"][axis]
		_text(label,593,y,155,39,23,INK,"display")
		_text(actual[axis],593,y+38,165,28,16,MUTED)
		var lower := _button("−",Rect2(791,y,54,46),_adjust_gun.bind(axis,-1))
		lower.name = "Less%d"%axis
		lower.accessibility_name = word("Decrease %s")%word(label)
		lower.disabled = gun_draft[axis]<=ShooterAllocation.MIN_SHARE
		_text(str(gun_draft[axis]),850,y,75,46,30,MINT,"mono",HORIZONTAL_ALIGNMENT_CENTER)
		var higher := _button("+",Rect2(930,y,54,46),_adjust_gun.bind(axis,1))
		higher.name = "More%d"%axis
		higher.accessibility_name = word("Increase %s")%word(label)
		higher.disabled = gun_draft[axis]>=ShooterAllocation.MAX_SHARE
		if lower.name==focus: (higher if lower.disabled else lower).grab_focus()
		if higher.name==focus: (lower if higher.disabled else higher).grab_focus()
	_rect(134,523,984,1,LINE)
	_button("Even split",Rect2(134,557,186,51),func():
		gun_draft = ShooterAllocation.BALANCED
		_draw_gun_tuning()
		_focus_button("Even split"))
	_button("Cancel",Rect2(787,557,152,51),_leave_round_settings)
	_button("Apply",Rect2(953,557,165,51),func():
		gun_slot_presets[_selected_hand()] = presets
		_remember_fit()
		_leave_round_settings(),true)
	if focus.is_empty(): _focus_button("Apply")

func _adjust_gun(axis: int,delta: int) -> void:
	gun_draft = ShooterAllocation.shifted(gun_draft,axis,delta)
	_draw_gun_tuning(("More" if delta>0 else "Less")+str(axis))

func _equip_categories() -> Array:
	var categories := Catalog.FAMILIES.keys()
	categories.insert(categories.find("Shooter")+1,"Gunner")
	return categories

func _draw_trigger_set(focus_target := "slot") -> void:
	_begin("trigger_set")
	_sheet("Trigger Loadout")
	_text("Fit a defense per bank and Bagworm, or dedicate one bank to its Tag.",134,161,565,30,16,MUTED)
	var agent := {"stats":parameters,"main_slots":main_slots,"sub_slots":sub_slots,"main_gun":main_gun,"sub_gun":sub_gun,
		"main_gun_slots":gun_slots("main"),"sub_gun_slots":gun_slots("sub"),"main_slot_index":selected_slot,"sub_slot_index":selected_slot}
	var budget := Readout.allocation(agent)
	var available := Readout.available(agent)
	_text(word("Field trion %.2f   ·   Bail Out %.2f   ·   Standard gear %.2f   ·   Fitted triggers %.2f")%[available,budget.x,budget.y,budget.z],134,632,985,27,16,MUTED)
	_text("Dominant hand",714,128,165,43,20,MUTED)
	for option in ["Left","Right"]:
		var left: bool = option=="Left"
		var hand_button := _button(option,Rect2(882 if left else 1006,125,112,48),
			_set_dominant_hand.bind(left),left==main_on_left)
		if focus_target=="hand" and left==main_on_left:
			hand_button.grab_focus()
	_draw_slots(false,focus_target)
	_rect(684,203,1,345,LINE)
	_equip_heading(false)
	var selected: String = (main_slots if selected_side==0 else sub_slots)[selected_slot]
	var clear_button := _button("Empty slot",Rect2(990,197,128,32),_equip.bind(""))
	clear_button.add_theme_font_size_override("font_size",15)
	clear_button.tooltip_text = word(_equip_blocked(""))
	clear_button.disabled = not clear_button.tooltip_text.is_empty()
	var search := LineEdit.new()
	search.name = "ChipSearch"
	search.theme = ThemeDB.get_default_theme()
	search.placeholder_text = word("Find a Trigger")
	search.clear_button_enabled = true
	search.text = chip_query
	search.add_theme_font_override("font",regular_font)
	search.add_theme_font_size_override("font_size",17)
	_place(search,Rect2(704,239,240,39))
	var family := OptionButton.new()
	family.name = "ChipFamily"
	family.theme = ThemeDB.get_default_theme()
	family.add_theme_font_override("font",regular_font)
	family.add_theme_font_size_override("font_size",16)
	family.add_item(word("All categories"))
	family.set_item_metadata(0,"All categories")
	for group: String in _equip_categories():
		family.add_item(word(group))
		family.set_item_metadata(family.item_count-1,group)
	for i in family.item_count:
		if family.get_item_metadata(i)==chip_family: family.select(i)
	_place(family,Rect2(953,239,165,39))
	var scroll := ScrollContainer.new()
	scroll.name = "ChipScroll"
	scroll.follow_focus = true
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_place(scroll,Rect2(704,286,414,254))
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation",5)
	scroll.add_child(list)
	search.text_changed.connect(func(value: String):
		chip_query = value
		_fill_chip_list(list,scroll))
	family.item_selected.connect(func(i: int):
		chip_family = family.get_item_metadata(i)
		_fill_chip_list(list,scroll))
	_fill_chip_list(list,scroll,focus_target)
	if focus_target=="equip" and selected=="": clear_button.grab_focus()
	var guidance: String = Catalog.HELP.get(selected,"Choose a trigger for this slot.")
	if selected=="Scorpion":
		guidance = "Click cuts. Ctrl+click uses the long blade, which splits up close (Skill 4, 8). Ctrl+Z (left) or Ctrl+C (right) sends a Mole Claw. Z/C covers a wound or lost leg. Two free Scorpions can use Mantis."
	var form := main_gun if selected_side==0 else sub_gun
	var is_gun_round := gun_slots(_selected_hand())[selected_slot]!=null
	if is_gun_round:
		var preset := Gunner.preset_value(gun_slots(_selected_hand())[selected_slot])
		guidance = word("Power %d    ·    Speed %d    ·    Range %d")%[preset.x,preset.y,preset.z]
		if gun_composite[_selected_hand()]:
			var pair: Array = gun_composite_recipe[_selected_hand()]
			guidance = word("Composite only")+"   ·   "+word(Composite.label(pair[0],pair[1]))
	_text(word(guidance).replace("\n"," "),134,436,525,41 if is_gun_round else 75,16,MUTED,"body",HORIZONTAL_ALIGNMENT_LEFT,true)
	if is_gun_round:
		var left_hand := Readout.index_for(_selected_hand(),main_on_left)==0
		_text("Left-hand gun" if left_hand else "Right-hand gun",134,480,165,32,17,MINT,"display")
		var type_button := _button("Gun type",Rect2(305,480,145,32),_choose_gun.bind(selected))
		type_button.add_theme_font_size_override("font_size",16)
		var ammunition := _button("Ammunition",Rect2(459,480,180,32),_open_gun_composite)
		ammunition.add_theme_font_size_override("font_size",16)
		ammunition.tooltip_text = word("Choose standard rounds or one dedicated composite recipe for this gun.")
		if focus_target=="composite": ammunition.grab_focus()
	if selected!="":
		var scale := 1.0/Readout.RAW_PER_POINT
		var fee := Readout.cost_text(Readout.price(agent,selected,false,true,selected=="Senku"),scale)
		var price := word("%s trion per use")%fee
		if is_gun_round:
			var hand := "main" if selected_side==0 else "sub"
			fee = Readout.cost_text((Readout.CAST_COST[selected]*float(Gunner.PROFILES[form].charge)),scale)
			price = word("%.0f m range · %s trion per shot · %s to form the gun")%[Gunner.reach(form,selected,agent,hand,selected_slot),fee,Readout.cost_text(Gunner.form_cost(form),scale)]
			if gun_composite[hand]:
				price = word("Both rounds spend trion   ·   %s to form the gun")%Readout.cost_text(Gunner.form_cost(form),scale)
		elif selected in ["Bagworm","Bagworm Tag"]:
			price = word("Drain %.3f trion/min")%[60.0*Readout.upkeep(agent,selected)*scale]
			if selected=="Bagworm": price = word("Start %s trion · ")%fee+price
		elif selected=="Shield":
			price = word("Panel / Fixed %.4f + %.4f/s")%[Readout.price(agent,selected,false,true,false)*scale,Readout.upkeep(agent,selected)*scale]
			price += "\n"+word("Wide %.4f + %.4f/s · Ally %.4f/s")%[Readout.price(agent,selected,true,true,false)*scale,Readout.upkeep(agent,selected,true)*scale,Readout.upkeep(agent,selected,false,true)*scale]
		elif selected=="Chameleon":
			price = word("Start %s trion · Drain %s/s")%[fee,Readout.cost_text(Readout.upkeep(agent,selected),scale)]
		elif selected=="Kogetsu":
			price = word("Ordinary draws and cuts cost no trion")
		elif selected=="Scorpion":
			price = word("Form %s once · Support or kick %s · Mantis %s")%[fee,fee,Readout.cost_text(2.0*Readout.CAST_COST.Scorpion,scale)]
		elif selected in Catalog.SNIPERS:
			var rifle := Readout.rifle(agent,selected)
			var arm := Readout.index_for(_selected_hand(),main_on_left)
			var optic_label := word("Fixed zoom %d×") if SniperOptics.LEVELS[selected].size()==1 else word("Default zoom %d×")
			price = word("Max range %d m")%floori(rifle.reach)+"   ·   "+optic_label%scope_defaults[arm][selected]+"\n"
			price += word("%s trion per shot · %s to form the rifle")%[fee,Readout.cost_text(Readout.formation_cost("",selected),scale)]
		elif selected=="Asteroid":
			price = word("%s trion per shot · Split volley %s")%[fee,Readout.cost_text(Readout.price(agent,selected,true,true,false),scale)]
		elif selected=="Grasshopper":
			var air_price := Readout.price(agent.merged({"air_height":1.0}),selected,false,true,false)
			price = word("Launch %s trion · First redirect %s · +%s each redirect")%[fee,Readout.cost_text(air_price,scale),Readout.cost_text(air_price-Readout.CAST_COST.Grasshopper,scale)]
		elif selected=="Thruster":
			price = word("%s extra trion per boost")%Readout.cost_text(Readout.THRUSTER_COST,scale)
		elif selected=="Genyo":
			price = word("Bend left or right   ·   %s trion per cut")%fee
		elif selected=="Lead Bullet":
			price = word("+%s trion per weighted shot")%Readout.cost_text(Readout.LEAD_COST,scale)
		elif selected=="Starmaker":
			price = word("+%s trion per marked volley")%Readout.cost_text(Readout.STARMAKER_COST,scale)
		elif selected=="Raygust":
			price = word("Form once for %s trion · No shield upkeep")%fee
		_text(price,134,540,525,48,16 if is_gun_round else 14,MINT,"body" if is_gun_round else "mono",HORIZONTAL_ALIGNMENT_LEFT,true)
	_button("Position presets",Rect2(134,592,220,40),_open_presets)
	var warnings := _set_warnings(false)
	if not warnings.is_empty():
		var warning_scroll := ScrollContainer.new()
		warning_scroll.name = "TriggerWarnings"
		warning_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		_place(warning_scroll,Rect2(371,592,519,40))
		var message := _label("\n".join(warnings),14 if warnings.size()>1 else 16,Color("#ffc1a1"),"body")
		message.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		message.size_flags_vertical = Control.SIZE_EXPAND_FILL
		message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		warning_scroll.add_child(message)
	var ready_to_deploy := can_deploy()
	if not ready_to_deploy:
		var cancel := _button("Cancel",Rect2(902,592,106,40),_leave_fitting)
		cancel.tooltip_text = word("Discard incomplete equipment changes.")
	var done_x := 1018 if not ready_to_deploy else 916
	var done := _button("Done",Rect2(done_x,592,1118-done_x,40),_confirm,true)
	done.disabled = not ready_to_deploy
	if focus_target=="presets":
		_focus_button("Position presets")

func _draw_slots(paused: bool, focus_target: String) -> void:
	for side in 2:
		var arm := Readout.index_for("main" if side==0 else "sub",main_on_left)
		var base_x := 134+277*arm
		var hand_label := "LEFT" if arm==0 else "RIGHT"
		var controls := "LMB / Q" if arm==0 else "RMB / E"
		var form := main_gun if side==0 else sub_gun
		_text(word(hand_label)+"   "+word("MAIN" if side==0 else "SUB")+" · "+controls,base_x,209,252,33,17,MINT,"mono")
		var slots: Array = main_slots if side==0 else sub_slots
		var presets := gun_slots("main" if side==0 else "sub")
		for index in 4:
			var reserved: bool = slots[index]=="" and "Bagworm Tag" in slots
			var caption: String = slots[index] if slots[index]!="" else ("Reserved" if reserved else "Empty")
			if presets[index]!=null: caption += " ("+form+")"
			var selected := side==selected_side and index==selected_slot
			var id := viper_paths.slot_id(arm,index)
			var row_y := 246+index*48
			var scope_controls: bool = not paused and slots[index] in Catalog.SNIPERS
			var viper_controls: bool = slots[index]=="Viper" and (not paused or presets[index]==null)
			var bullet_controls: bool = not paused and slots[index] in Catalog.SHOOTERS
			var has_gear := scope_controls or viper_controls or bullet_controls
			var width := 212 if has_gear else 252
			var slot_format := "%02d  %s" if has_gear else "%02d    %s"
			var button := _button(slot_format%[index+1,word(caption)],Rect2(base_x,row_y,width,40),_select_slot.bind(side,index),false,selected)
			button.name = "Fitted%d"%id
			button.alignment = HORIZONTAL_ALIGNMENT_LEFT
			button.disabled = reserved
			if reserved: button.tooltip_text = word("Bagworm Tag reserves this bank.")
			var padding := 12
			if has_gear:
				padding = 4
				_slot_button_padding(button,padding)
			if display_font.get_string_size(button.text,HORIZONTAL_ALIGNMENT_LEFT,-1,19).x>width-2*padding:
				button.add_theme_font_size_override("font_size",15)
				button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
				button.tooltip_text = word(caption)
			button.size.x = width
			if paused: button.tooltip_text = word("Inspect this fitted slot")
			if focus_target=="slot" and selected: button.grab_focus()
			if has_gear:
				var open_settings := _open_round_settings.bind(side,index)
				if viper_controls: open_settings = _open_paths.bind(id,paused)
				elif scope_controls: open_settings = _open_scope_preview.bind(side,index)
				var gear := _button("⚙",Rect2(base_x+216,row_y,36,40),open_settings)
				_slot_button_padding(gear,4)
				gear.size.x = 36
				if viper_controls:
					gear.name = "ViperGear%d"%id
					var hint := "Configure Viper paths · %s slot %d" if paused else "Viper paths and bullet settings · %s slot %d"
					gear.tooltip_text = word(hint)%[word("Left" if arm==0 else "Right"),index+1]
				elif scope_controls:
					gear.name = "PreviewScope%d"%id
					gear.tooltip_text = "%s · %s (%s)"%[word("Scope settings"),word(slots[index]),word(hand_label)]
				else:
					gear.name = "BulletGear%d"%id
					var hint := "Tune bullet" if presets[index]!=null else "Shooter settings"
					gear.tooltip_text = "%s · %s (%s)"%[word(hint),word(slots[index]),word(hand_label)]
				gear.accessibility_name = gear.tooltip_text
				if selected and focus_target in ["route","preview","bullet"]: gear.grab_focus()

func _slot_button_padding(button: Button, padding: float) -> void:
	for state: String in ["normal","hover","pressed","focus"]:
		var style := button.get_theme_stylebox(state)
		style.content_margin_left = padding
		style.content_margin_right = padding

func _equip_heading(paused: bool) -> void:
	var role := "MAIN" if selected_side==0 else "SUB"
	_text("%s / %s %02d"%[word("FITTED" if paused else "EQUIP"),word(role),selected_slot+1],704,197,152,34,17,MINT,"mono")

func _open_scope_preview(side: int, index: int) -> void:
	selected_side = side
	selected_slot = index
	var rifle: String = (main_slots if side==0 else sub_slots)[index]
	var arm := Readout.index_for(_selected_hand(),main_on_left)
	var reach: float = Readout.rifle({"stats":parameters},rifle).reach
	var levels: Array = SniperOptics.LEVELS[rifle]
	_begin("scope_preview")
	_sheet("Scope preview",word("Trigger Loadout")+"   /   "+word("Left" if arm==0 else "Right"))
	var preview := preload("res://client/fitting_scope_preview.gd").new()
	preview.japanese = japanese
	preview.name = "ScopePreview"
	_place(preview,Rect2(132,212,720,405))
	if not preview.drawn_before:
		var cover := _rect(132,212,720,405,NAVY)
		var notice := _text("Preparing test range",132,212,720,405,20,MUTED,"body",HORIZONTAL_ALIGNMENT_CENTER)
		cover.name = "ScopeCover"
		preview.range_drawn.connect(func():
			cover.hide()
			notice.hide())
	_text(word(rifle),882,211,266,46,33,INK,"display")
	_text("Default zoom" if levels.size()>1 else "Fixed zoom",882,277,266,30,18,MUTED)
	var slider := HSlider.new()
	slider.name = "TargetDistance"
	slider.min_value = 5
	slider.max_value = ceilf(reach*1.25)
	slider.step = 1
	slider.value = 30
	slider.accessibility_name = word("Target distance")
	var refresh := func(): preview.configure(rifle,parameters,arm,scope_defaults[arm][rifle],slider.value)
	if levels.size()==1:
		_text("%d×"%levels[0],882,310,266,42,26,INK,"mono").name = "FixedZoom"
	else:
		var group := ButtonGroup.new()
		var x := 882
		for power: int in levels:
			var choose := func():
				scope_defaults[arm][rifle] = power
				_remember_fit()
				refresh.call()
			var option := _button("%d×"%power,Rect2(x,310,60,42),choose)
			option.name = "Zoom%d"%power
			option.toggle_mode = true
			option.button_group = group
			option.add_theme_stylebox_override("pressed",Style.box(MINT.darkened(0.55),MINT))
			option.set_pressed_no_signal(power==scope_defaults[arm][rifle])
			if option.button_pressed: option.grab_focus()
			x += 65
	_rect(882,373,255,1,LINE)
	_text("Target distance",882,391,266,31,18,MUTED)
	var metres := SpinBox.new()
	metres.name = "TargetMetres"
	metres.theme = ThemeDB.get_default_theme()
	metres.suffix = "m"
	metres.accessibility_name = word("Target distance")
	metres.get_line_edit().add_theme_font_override("font",mono_font)
	metres.get_line_edit().add_theme_font_size_override("font_size",20)
	_place(metres,Rect2(882,429,255,38))
	_place(slider,Rect2(882,477,255,28))
	slider.share(metres)
	slider.value_changed.connect(func(_value: float): refresh.call())
	if levels.size()==1: slider.grab_focus()
	_text(word("Max range %d m")%floori(reach),882,510,260,28,16,MUTED,"mono")
	var back := _button("Back",Rect2(882,563,255,54),_draw_trigger_set.bind("preview"))
	back.name = "ScopePreviewBack"
	refresh.call()

func _equip_search_matches(term: String, query: String) -> bool:
	if query in term.to_lower(): return true
	if not japanese: return false
	return query in LocalText.fold_kana(word(term)) or query in String(LocalText.SEARCH_READINGS.get(term,""))

func _fill_chip_list(list: VBoxContainer, scroll: ScrollContainer, focus_target := "") -> void:
	for child in list.get_children():
		list.remove_child(child)
		child.queue_free()
	scroll.scroll_vertical = 0
	var slots: Array = main_slots if selected_side==0 else sub_slots
	var query := LocalText.fold_kana(chip_query.strip_edges())
	var defense_query := query.length()>=3 and ("defense".begins_with(query) or "defence".begins_with(query) or "defensive".begins_with(query))
	if japanese and not query.is_empty():
		defense_query = defense_query or query in word("Defense")
	var focus_choice: Button
	var active_gun: bool = gun_slots(_selected_hand())[selected_slot]!=null
	for family: String in _equip_categories():
		if chip_family!="All categories" and chip_family!=family: continue
		var grid: GridContainer
		var gun_row := family=="Gunner"
		var choices: Array = Catalog.SHOOTERS if gun_row else Catalog.FAMILIES[family]
		if family=="Defense" and (chip_family=="Defense" or defense_query): choices = Catalog.DEFENSIVE
		for chip: String in choices:
			if chip not in rules.chips: continue
			var caption := chip+" (Gunner)" if gun_row else chip
			var matches := query.is_empty() or _equip_search_matches(chip,query) or _equip_search_matches(caption,query) or _equip_search_matches(family,query) or (defense_query and family=="Defense")
			if not matches:
				if family=="Weapon options" and (_equip_search_matches("Optional",query)):
					matches = true
				for host: String in Catalog.OPTION_HOSTS:
					if chip in Catalog.OPTION_HOSTS[host] and _equip_search_matches(host,query): matches = true
			if not matches: continue
			if not grid:
				var heading := Label.new()
				heading.text = word(family)
				heading.add_theme_font_override("font",display_font)
				heading.add_theme_color_override("font_color",MINT)
				heading.add_theme_font_size_override("font_size",15)
				list.add_child(heading)
				grid = GridContainer.new()
				grid.columns = 2
				grid.add_theme_constant_override("h_separation",6)
				grid.add_theme_constant_override("v_separation",4)
				list.add_child(grid)
			var equipped: bool = chip==slots[selected_slot] and gun_row==active_gun
			var choice := _button(caption,Rect2(0,0,170,34),_equip.bind(chip,gun_row),false,equipped,grid)
			choice.add_theme_font_size_override("font_size",16)
			var reason := _equip_blocked(chip,gun_row)
			choice.disabled = not reason.is_empty()
			choice.tooltip_text = word(Catalog.HELP[chip] if reason.is_empty() else reason)
			if gun_row and reason.is_empty():
				var form := main_gun if selected_side==0 else sub_gun
				choice.tooltip_text = word("Choose a gun for this hand.") if form.is_empty() else _gun_guidance(form,chip)
			if not choice.disabled and (not focus_choice or equipped): focus_choice = choice
	if list.get_child_count()==0:
		var empty := Label.new()
		empty.name = "NoChips"
		empty.text = word("No matching Triggers")
		empty.add_theme_color_override("font_color",MUTED)
		list.add_child(empty)
	if focus_target=="equip":
		if focus_choice: focus_choice.grab_focus()
		else: stage.get_node("ChipSearch").grab_focus()

func _open_presets() -> void:
	_begin("presets")
	_sheet("Position presets")
	var descriptions := {
		"Attacker":"Close with Grasshopper. Extend Kogetsu with Senku.",
		"All-Rounder":"Fire Asteroid at range. Switch to Kogetsu up close.",
		"Gunner":"Switch between Asteroid and Hound in an Assault Rifle.",
		"Shooter":"Choose straight, guided, curved or explosive shots.",
		"Sniper":"Scout with Bagworm and switch between three rifles."}
	var first_available := "Back"
	var y := 215
	for role: String in descriptions:
		if not rules.presets.has(role): continue
		var kit := [rules.presets[role].main,rules.presets[role].sub]
		var warning := _preset_warning(kit)
		var preset := _button(role,Rect2(134,y,222,52),_equip_preset.bind(role))
		preset.disabled = not warning.is_empty()
		if not preset.disabled and first_available=="Back": first_available = role
		_text(warning if preset.disabled else descriptions[role],381,y,710,52,19,MUTED)
		y += 60
	_text("Selecting a preset replaces both banks and their gun forms.",134,515,1000,38,18,MUTED)
	_button("Back",Rect2(134,570,211,52),_draw_trigger_set.bind("presets"))
	_focus_button(first_available)

func _equip_preset(role: String) -> void:
	var kit := [rules.presets[role].main,rules.presets[role].sub]
	if not _preset_warning(kit).is_empty(): return
	main_slots = kit[0].duplicate()
	sub_slots = kit[1].duplicate()
	shooter_defaults = ShooterAllocation.read_defaults(null)
	main_gun = "Assault Rifle" if role=="Gunner" else ""
	sub_gun = ""
	gun_slot_presets = {"main":Gunner.migrate_slots(main_gun,main_slots,["Asteroid","Hound"]),"sub":[null,null,null,null]}
	gun_composite = {"main":false,"sub":false}
	gun_composite_recipe = {"main":[],"sub":[]}
	_remember_fit()
	_draw_trigger_set("presets")

func _preset_warning(kit: Array) -> String:
	var missing := Catalog.standard_set_issues(kit[0],kit[1])
	if not missing.is_empty(): return word("Missing: %s.")%_translated_list(missing,word(", "))
	if not Readout.can_fit(parameters.trion,kit[0],kit[1]): return "Needs more Trion."
	return ""

func _set_dominant_hand(left: bool) -> void:
	if left!=main_on_left:
		# Relabel the banks while keeping each chip and selection on its physical hand.
		gun_slot_presets = {"main":gun_slots("sub").duplicate(true),"sub":gun_slots("main").duplicate(true)}
		gun_composite = {"main":gun_composite.sub,"sub":gun_composite.main}
		gun_composite_recipe = {"main":gun_composite_recipe.sub,"sub":gun_composite_recipe.main}
		var previous_main := main_slots
		main_slots = sub_slots
		sub_slots = previous_main
		var previous_gun := main_gun
		main_gun = sub_gun
		sub_gun = previous_gun
		selected_side = 1-selected_side
		main_on_left = left
		_remember_fit()
	_draw_trigger_set("hand")

func _select_slot(side: int, index: int) -> void:
	selected_side = side
	selected_slot = index
	if in_match: _draw_match_set("slot")
	else: _draw_trigger_set("equip")

func _draw_match_set(focus_target:String) -> void:
	_begin("pause_set")
	_sheet("Trigger Loadout")
	_draw_slots(true,focus_target)
	_rect(684,203,1,345,LINE)
	_equip_heading(true)
	var hand := _selected_hand()
	var chip:String = (main_slots if selected_side==0 else sub_slots)[selected_slot]
	var form := main_gun if selected_side==0 else sub_gun
	var preset:Variant = gun_slots(hand)[selected_slot]
	var caption := "%s (%s)" % [chip,form] if preset!=null else chip
	_text(caption if not caption.is_empty() else "Empty slot",704,256,414,45,26,INK,"display")
	var detail:String = word(Catalog.HELP.get(chip,""))
	if chip in SniperOptics.LEVELS:
		var arm := Readout.index_for(hand,main_on_left)
		var label := word("Fixed zoom %d×" if SniperOptics.LEVELS[chip].size()==1 else "Default zoom %d×")
		detail += "\n"+label%int(scope_defaults[arm][chip])
	if preset!=null:
		detail = _gun_guidance(form,chip)
		if chip=="Viper": detail += word(" Set this path before deployment.")
		var shares := Gunner.preset_value(preset)
		detail += "\n"+word("Power %d   ·   Speed %d   ·   Range %d")%[shares.x,shares.y,shares.z]
		if gun_composite[hand]:
			var recipe:Array = gun_composite_recipe[hand]
			detail = word("Composite only")+"\n"+word(Composite.label(recipe[0],recipe[1]))+"\n"+word("Select either round to fire.")
	_text(detail,704,312,414,130,18,MUTED,"body",HORIZONTAL_ALIGNMENT_LEFT,true)
	_button("Back",Rect2(916,556,202,53),closed.emit)
	if focus_target.is_empty(): _focus_button("Back")

func _equip_blocked(chip: String,gun_round := false) -> String:
	var slots: Array = main_slots if selected_side == 0 else sub_slots
	var available := slots.duplicate()
	available[selected_slot] = chip
	if "Bagworm Tag" in available and chip!="" and available.size()-available.count("")!=1:
		return "Bagworm Tag needs this whole bank. Clear the other three slots."
	var opposite: Array = sub_slots if selected_side==0 else main_slots
	if (chip=="Bagworm" and "Bagworm Tag" in opposite) or (chip=="Bagworm Tag" and "Bagworm" in opposite):
		return "Choose Bagworm or Bagworm Tag. The Tag disables the coat."
	if chip=="Bagworm Tag" and "Bagworm Tag" in opposite:
		return "Keep the opposite bank free for a defense."
	var missing := Catalog.missing_blade_hosts(available)
	for option: String in missing:
		var blade: String = missing[option]
		# An older set may already lack a blade. Allow its options to be removed one at a time.
		if chip==option or slots[selected_slot]==blade:
			return word("%s needs %s in this hand.")%[word(option),word(blade)]
	if not available.any(func(item): return Catalog.active_chip(item)):
		return "Keep an active Trigger in this hand."
	if gun_round:
		var form := main_gun if selected_side==0 else sub_gun
		if not form.is_empty() and chip not in rules.gun_ammo[form]:
			return word("%s cannot fire %s. Select a fitted round to change Gun type.") % [word(form),word(chip)]
		if _gun_choices(chip).is_empty(): return "One gun can load up to two bullet types."
	if chip!="" and slots[selected_slot]=="":
		var other: Array = sub_slots if selected_side==0 else main_slots
		if not Readout.can_fit(parameters.trion,available,other):
			return "Remove a chip or raise Trion to equip this trigger."
	return ""

func _equip(chip: String,gun_round := false) -> void:
	if not _equip_blocked(chip,gun_round).is_empty(): return
	var slots: Array = main_slots if selected_side == 0 else sub_slots
	var hand := _selected_hand()
	var form := main_gun if selected_side==0 else sub_gun
	if gun_round:
		if form.is_empty(): _choose_gun(chip)
		else: _fit_gun(chip,form)
		return
	var presets := gun_slots(hand).duplicate(true)
	if slots[selected_slot]!=chip or presets[selected_slot]!=null: _reset_shooter_slot()
	presets[selected_slot] = null
	gun_slot_presets[hand] = presets
	slots[selected_slot] = chip
	if presets.count(null)==presets.size():
		if selected_side==0: main_gun = ""
		else: sub_gun = ""
	_check_gun_recipe(hand)
	_remember_fit()
	_draw_trigger_set("equip" if chip=="Viper" else "slot")

func _check_gun_recipe(hand: String) -> void:
	if gun_composite[hand] and not _composite_fit_warning(hand,gun_composite_recipe[hand]).is_empty():
		gun_composite[hand] = false
		gun_composite_recipe[hand] = []

func _reset_shooter_slot() -> void:
	var arm := Readout.index_for(_selected_hand(),main_on_left)
	shooter_defaults[viper_paths.slot_id(arm,selected_slot)] = ShooterAllocation.FACTORY.duplicate(true)

func _saved_viper_path() -> int:
	return viper_paths.fixed[route_id] if gun_slots(_selected_hand())[selected_slot]!=null else viper_paths.defaults[route_id]

func _open_paths(id: int, paused: bool) -> void:
	route_id = id
	route_parent = "pause" if paused else "trigger_set"
	selected_slot = id%4
	selected_side = int(Readout.role_at(floori(id/4.0),main_on_left)=="sub")
	_list_paths(viper_paths.selected[id] if paused else _saved_viper_path())

func _list_paths(focus_index: int, focus_settings := false) -> void:
	_begin("viper_paths")
	var left := route_id<4
	var paths: Array = viper_paths.slots[route_id]
	_sheet("Viper flight paths",word("%s HAND   /   SLOT %02d")%[word("LEFT" if left else "RIGHT"),route_id%4+1])
	var is_gun_round := gun_slots(_selected_hand())[selected_slot]!=null
	var can_choose := route_parent!="pause"
	var route_hint := "Locked during battle." if is_gun_round else word("Press %s to cycle paths in battle.")%("Z" if left else "C")
	if can_choose: _text("Fixed path" if is_gun_round else "Default",132,205,92,44,18,INK,"display",HORIZONTAL_ALIGNMENT_CENTER)
	var hint_x := 236 if can_choose else 132
	_text(route_hint,hint_x,205,742-hint_x,44,19,MUTED)
	_text("Horizontal",779,213,155,34,16,MUTED,"body",HORIZONTAL_ALIGNMENT_CENTER)
	_text("Vertical",954,213,155,34,16,MUTED,"body",HORIZONTAL_ALIGNMENT_CENTER)
	var scroll := ScrollContainer.new()
	scroll.name = "PathScroll"
	scroll.follow_focus = true
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_place(scroll,Rect2(132,263,1016,268))
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation",5)
	scroll.add_child(list)
	var choices := ButtonGroup.new()
	var saved := _saved_viper_path()
	for i in paths.size():
		var path: Dictionary = paths[i]
		var item: Container = list
		if can_choose:
			item = HBoxContainer.new()
			item.add_theme_constant_override("separation",8)
			list.add_child(item)
			var radio := CheckBox.new()
			radio.add_to_group("fitting_action")
			radio.name = ("FixedPath%d" if is_gun_round else "DefaultPath%d")%i
			radio.button_group = choices
			radio.set_pressed_no_signal(i==saved)
			radio.custom_minimum_size = Vector2(92,44)
			_style_button(radio)
			radio.add_theme_stylebox_override("pressed",Style.box(MINT.darkened(0.52),MINT))
			radio.add_theme_stylebox_override("hover_pressed",Style.box(MINT.darkened(0.43),MINT))
			for state: String in ["normal","hover","pressed","hover_pressed"]:
				radio.get_theme_stylebox(state).content_margin_left = 35
			radio.accessibility_name = word("Use %s as fixed path" if is_gun_round else "Use %s as default")%path.name
			radio.tooltip_text = radio.accessibility_name
			radio.set_meta("fitting_caption",radio.name)
			radio.pressed.connect(func():
				if is_gun_round: viper_paths.set_fixed(route_id,i)
				else: viper_paths.set_default(route_id,i)
				_remember_fit())
			item.add_child(radio)
		var caption: String = word("Default · %s")%path.name if i==saved and not can_choose else path.name
		var row := _button("%02d    %s"%[i+1,caption],Rect2(0,0,0,44),_edit_route.bind(i),false,false,item)
		row.name = "EditPath%d"%i
		row.alignment = HORIZONTAL_ALIGNMENT_LEFT
		row.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		for state: String in ["normal","hover","pressed"]:
			row.get_theme_stylebox(state).content_margin_right = 376
		row.tooltip_text = path.name
		_path_thumbnail(row,path.horizontal if not path.horizontal.is_empty() else Readout.VIPER_PRESET,-363)
		_path_thumbnail(row,path.vertical,-188)
		if i==focus_index:
			row.grab_focus()
			scroll.ensure_control_visible.call_deferred(row)
	var add := _button("Add path",Rect2(132,556,202,53),_edit_route.bind(paths.size()),true)
	add.disabled = paths.size()>=viper_paths.MAX_PATHS
	_text(word("%d / %d paths")%[paths.size(),viper_paths.MAX_PATHS],355,556,280,53,16,MUTED,"mono")
	if route_parent!="pause":
		var caption := "Tune bullet" if is_gun_round else "Shooter settings"
		var settings_button := _button(caption,Rect2(661,556,238,53),_open_round_settings.bind(selected_side,selected_slot))
		settings_button.name = "RoundSettings"
		if focus_settings: settings_button.grab_focus()
	_button("Back",Rect2(916,556,232,53),_leave_paths)

func _path_thumbnail(row: Button, pattern: Array, x: int) -> void:
	var preview := Control.new()
	preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(preview)
	preview.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	preview.position = Vector2(row.size.x+x,5)
	preview.size = Vector2(155,34)
	var points := PackedVector2Array([Vector2(2,17)])
	for pt: Vector2 in Readout.flight_path(pattern,parameters.skill):
		points.append(Vector2(2+151*pt.x,17+30*pt.y))
	if points.size()==1: points.append(Vector2(153,17))
	preview.draw.connect(func():
		preview.draw_line(Vector2(2,17),Vector2(153,17),LINE,1.0)
		preview.draw_polyline(points,MINT,2.0,true)
	)

func _edit_route(index: int) -> void:
	var paths: Array = viper_paths.slots[route_id]
	route_index = index
	var entry: Dictionary = paths[index] if index<paths.size() else {"name":"Path %d"%(index+1),"horizontal":[],"vertical":[]}
	route_name = entry.name
	route_drafts = [(Readout.VIPER_PRESET if entry.horizontal.is_empty() else entry.horizontal).duplicate(),entry.vertical.duplicate()]
	route_plane = 0
	_draw_route()

func _switch_plane(plane: int) -> void:
	_capture_visible_route()
	route_plane = plane
	_draw_route()

func _capture_visible_route() -> void:
	var active := Readout.flight_path(route_drafts[route_plane],parameters.skill)
	if pad.points!=active.slice(0,maxi(0,active.size()-1)):
		route_drafts[route_plane] = pad.points.duplicate()+[Vector2.RIGHT]

func _draw_route() -> void:
	_begin("route")
	_sheet("Edit flight path",word("%s HAND   /   SLOT %02d   /   PATH %02d")%[word("LEFT" if route_id<4 else "RIGHT"),route_id%4+1,route_index+1])
	_text("Name",678,130,78,45,18,MUTED)
	var title := LineEdit.new()
	title.name = "PathName"
	title.theme = ThemeDB.get_default_theme()
	title.text = route_name
	title.max_length = viper_paths.MAX_NAME
	title.accessibility_name = word("Path name")
	title.add_theme_font_override("font",regular_font)
	title.add_theme_font_size_override("font_size",20)
	_place(title,Rect2(754,130,394,45))
	title.text_changed.connect(func(value: String): route_name=value)
	_button("Horizontal",Rect2(132,202,168,44),_switch_plane.bind(0),route_plane==0)
	_button("Vertical",Rect2(308,202,158,44),_switch_plane.bind(1),route_plane==1)
	_text("Click to add a bend. Drag to adjust it." if route_plane==0 else "Click to add a bend. Drag up to climb or down to dive.",488,202,660,44,19,MUTED)
	pad = ViperPad.new()
	pad.bend_limit = Readout.bends(parameters.skill)
	var path: Array = Readout.flight_path(route_drafts[route_plane],parameters.skill)
	pad.points = path.slice(0,maxi(0,path.size()-1))
	pad.by_depth = route_plane==1
	_place(pad, Rect2(132, 263, 1016, 229))
	pad.grab_focus()
	_text(word("Skill %d · %d bends max     Insert to add · Arrows to move · Space to select · Delete to remove")%[parameters.skill,pad.bend_limit],132,492,1016,38,18,MUTED)
	if route_plane==0 and parameters.skill>=8:
		_button("Double hook",Rect2(132,612,170,36),_set_preset.bind([Vector2(0.15,0.16),Vector2(0.40,0.30),Vector2(0.56,-0.17),Vector2(0.83,-0.19),Vector2.RIGHT]))
	if route_plane==0 and parameters.skill>=12:
		_button("Switchback",Rect2(316,612,180,36),_set_preset.bind([Vector2(0.11,-0.13),Vector2(0.25,-0.35),Vector2(0.38,-0.26),Vector2(0.51,0.08),Vector2(0.71,0.30),Vector2(0.91,0.12),Vector2.RIGHT]))
	if route_plane==0:
		_button("Side hook", Rect2(132,554,170,54), _set_preset.bind(Readout.VIPER_PRESET))
		_button("Wide sweep", Rect2(316,554,182,54), _set_preset.bind([Vector2(0.22,0.44),Vector2(0.80,0.44),Vector2.RIGHT]))
	else:
		_button("Rise and dive",Rect2(132,554,170,54),_set_preset.bind([Vector2(0.28,-0.24),Vector2(0.70,-0.24),Vector2.RIGHT]))
		_button("Level flight",Rect2(316,554,182,54),_set_preset.bind([Vector2.RIGHT]))
	_button("Undo bend", Rect2(512,554,165,54), _undo_bend)
	_button("Cancel", Rect2(757, 554, 143, 54), _leave_route)
	_button("Save path", Rect2(917, 554, 231, 54), _store_route, true)
	var paths: Array = viper_paths.slots[route_id]
	if route_index<paths.size():
		var remove := _button("Remove path",Rect2(917,614,231,35),_remove_route)
		remove.add_theme_font_size_override("font_size",16)
		remove.disabled = paths.size()==1
		if remove.disabled: remove.tooltip_text = word("Keep at least one flight path.")

func _undo_bend() -> void:
	if not pad.points.is_empty():
		pad.points.pop_back()
		pad.selected = clampi(pad.selected,0,maxi(0,pad.points.size()-1))
		pad.queue_redraw()

func _set_preset(pattern: Array) -> void:
	pad.points = pattern.slice(0,pattern.size()-1)
	pad.selected = 0
	pad.queue_redraw()

func _store_route() -> void:
	_capture_visible_route()
	var title := route_name.strip_edges()
	var entry := {"name":title if not title.is_empty() else "Path %d"%(route_index+1),
		"horizontal":route_drafts[0],"vertical":route_drafts[1] if route_drafts[1].size()>1 else []}
	var paths: Array = viper_paths.slots[route_id]
	if route_index==paths.size(): paths.append(entry)
	else: paths[route_index] = entry
	if in_match:
		var encoded:Dictionary=viper_paths.encode()[route_id][route_index]
		match_path_edited.emit({"slot":route_id,"index":route_index,"path":{
			"name":encoded.name,"horizontal":encoded.horizontal,"vertical":encoded.vertical}})

	_remember_fit()
	_leave_route()

func _remove_route() -> void:
	viper_paths.remove(route_id,route_index)
	if in_match: match_path_edited.emit({"slot":route_id,"index":route_index,"remove":true})

	_remember_fit()
	_leave_route()

func _leave_route() -> void:
	_list_paths(mini(route_index,viper_paths.slots[route_id].size()-1))

func _leave_paths() -> void:
	if in_match: _draw_match_set("route")
	else: _draw_trigger_set("route")

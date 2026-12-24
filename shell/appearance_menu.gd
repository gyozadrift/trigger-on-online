# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const Appearance := preload("res://shell/wardrobe_options.gd")
const WardrobePreview := preload("res://shell/wardrobe_preview.gd")

var owner_ref: WeakRef
var session: Variant:
	get: return owner_ref.get_ref()
var ui: Variant:
	get: return session.ui
var draft_appearance := {}
var draft_vibe := ""

func _init(connection: Node) -> void:
	owner_ref = weakref(connection)

func back() -> void:
	draft_appearance.clear()
	draft_vibe = ""
	session.menu.show_design("Appearance")

func open() -> void:
	ui._begin("appearance")
	draft_appearance = session.design.appearance.duplicate()
	for key: String in Appearance.PERSONAL:
		draft_appearance[key] = int(draft_appearance[key])
	draft_vibe = session.design.vibe
	ui._sheet("Appearance")
	var preview := WardrobePreview.new()
	preview.name = "WardrobePreview"
	ui._place(preview,Rect2(132,206,420,363))
	preview.dress(draft_appearance,draft_vibe)
	ui._button("Turn",Rect2(132,578,130,41),func():
		preview.turn())
	ui._button("Portrait",Rect2(273,578,140,41),_zoom_appearance.bind(preview))
	ui._text("Vibe",590,210,165,36,19)
	var picker: OptionButton = session.squads.picker("AgentVibe","Vibe",Rect2(762,210,316,36))
	for value: String in Appearance.VIBES:
		session.squads.item(picker,value,value,value==draft_vibe)
	picker.item_selected.connect(func(index: int):
		draft_vibe = picker.get_item_metadata(index)
		picker.tooltip_text = draft_vibe
		preview.dress(draft_appearance,draft_vibe))
	var labels := ["Face","Body type","Skin tone","Hair","Hair color","Eye color","Eyewear"]
	for row in Appearance.PERSONAL.size():
		var key: String = Appearance.PERSONAL[row]
		var y := 252+row*46
		ui._text(labels[row],590,y,165,36,19)
		var value: Label = ui._text(Appearance.OPTIONS[key][draft_appearance[key]],815,y,210,36,18,ui.INK,"display",HORIZONTAL_ALIGNMENT_CENTER)
		for step: int in [-1,1]:
			var choice: Button = ui._button("‹" if step<0 else "›",Rect2(762 if step<0 else 1028,y,50,36),_change_appearance.bind(key,step,value,preview))
			choice.name = ("Previous_" if step<0 else "Next_")+key
			choice.tooltip_text = ("Previous " if step<0 else "Next ")+labels[row].to_lower()
	ui._button("Cancel",Rect2(765,578,140,43),back).name = "CancelLook"
	ui._button("Save look",Rect2(920,578,158,43),func():
		session.design.appearance = draft_appearance.duplicate()
		session.design.vibe = draft_vibe
		back(),true)
	ui._focus_button("Portrait")

func _zoom_appearance(preview: WardrobePreview) -> void:
	preview.zoom()
	for button in ui.stage.get_children():
		if button is Button and button.text in ["Portrait","Full body"]:
			button.text = "Full body" if preview.portrait else "Portrait"

func _change_appearance(key: String,step: int,label: Label,preview: WardrobePreview) -> void:
	if key=="face":
		var step_index := Appearance.FACE_ORDER.find(draft_appearance.face)
		draft_appearance.face = Appearance.FACE_ORDER[wrapi(step_index+step,0,Appearance.FACE_ORDER.size())]
	else:
		draft_appearance[key] = wrapi(int(draft_appearance[key])+step,0,Appearance.OPTIONS[key].size())
	label.text = Appearance.OPTIONS[key][draft_appearance[key]]
	preview.dress(draft_appearance,draft_vibe)

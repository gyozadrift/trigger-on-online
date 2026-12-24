# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

var ui

func _init(interface) -> void:
	ui = interface

# Frozen settings_screen.gd: the field's pause sheet and the title both open it.
var origin := "menu"

# Watch passes what to say again: the language may change under its menu.
var on_back := Callable()

func open(from_page := "menu", returned := Callable()) -> void:
	origin = from_page
	on_back = returned
	ui._begin("settings")
	ui._sheet("Settings")
	ui._text("General",132,212,462,40,26,ui.INK,"display")
	ui._text("Audio",690,212,458,40,26,ui.INK,"display")
	ui._rect(638,222,1,323,ui.LINE)
	choice("LanguageSetting","Language",264,["English","日本語"],int(ui.language=="ja"),func(index: int):
		ui.set_language("ja" if index==1 else "en"))
	choice("WindowSetting","Window mode",316,["Windowed","Fullscreen"],int(ui.fullscreen),func(index: int):
		ui.set_fullscreen(index==1))
	choice("DetailsSetting","Detailed HUD",368,["On","Off"],int(not ui.field_details),func(index: int):
		ui.field_details = index==0)
	# Read when a field opens.
	choice("GraphicsSetting","Graphics",420,["Full","Light"],int(ui.graphics=="light"),func(index: int):
		ui.graphics = "light" if index==1 else "full")
	slider("SensitivitySetting","Mouse sensitivity",Rect2(132,473,461,66),0.4,2.0,0.1,ui.look_sensitivity,func(level: float):
		ui.look_sensitivity=level)
	slider("MasterSetting","Master volume",Rect2(690,264,458,66),0.0,1.0,0.05,ui.volume,func(level: float):
		ui.volume=level
		ui.volume_changed.emit(level))
	slider("EffectsSetting","Sound effects",Rect2(690,337,458,66),0.0,1.0,0.05,ui.effects_volume,func(level: float):
		ui.effects_volume=level
		ui.mix_changed.emit(ui.effects_volume,ui.ambience_volume))
	slider("AmbienceSetting","Ambience",Rect2(690,410,458,66),0.0,1.0,0.05,ui.ambience_volume,func(level: float):
		ui.ambience_volume=level
		ui.mix_changed.emit(ui.effects_volume,ui.ambience_volume))
	slider("MusicSetting","Music",Rect2(690,483,458,66),0.0,1.0,0.05,ui.music_volume,func(level: float):
		ui.music_volume=level
		ui.music_level_changed.emit(level))
	ui._button("Back",Rect2(930,569,218,50),close,true).name="SettingsBack"
	ui.stage.get_node("LanguageSetting").grab_focus()

func choice(id: String, caption: String, y: float, options: Array, selected: int, change: Callable) -> void:
	ui._text(caption,132,y,199,40,20)
	var picker := OptionButton.new()
	picker.name=id
	picker.accessibility_name=caption
	if id=="LanguageSetting":
		picker.auto_translate_mode=Node.AUTO_TRANSLATE_MODE_DISABLED
	ui._style_button(picker)
	ui._style_popup(picker)
	for option: String in options:
		picker.add_item(option)
	picker.select(selected)
	picker.item_selected.connect(func(index: int):
		ui.button_activated.emit()
		change.call(index)
		ui.save_device_settings())
	ui._place(picker,Rect2(345,y,248,41))

func slider(id: String, caption: String, box: Rect2, low: float, high: float, step: float, current: float, change: Callable) -> HSlider:
	var y := box.position.y
	var x := box.position.x
	var width := box.size.x
	var read_value := func(level: float) -> String:
		return "%.1f×"%level if id=="SensitivitySetting" else "%d%%"%roundi(level*100.0)
	ui._text(caption,x,y,width-88,31,19)
	var readout: Label = ui._text(read_value.call(current),x+width-86,y,86,31,18,ui.MINT,"mono",HORIZONTAL_ALIGNMENT_RIGHT)
	var control := HSlider.new()
	control.name=id
	control.accessibility_name=caption
	control.min_value=low
	control.max_value=high
	control.step=step
	control.value=current
	ui._place(control,Rect2(x,y+32,width,box.size.y-32))
	control.value_changed.connect(func(level: float):
		change.call(level)
		readout.text=read_value.call(level)
		if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			ui.save_device_settings())
	control.drag_ended.connect(func(changed: bool):
		if changed: ui.save_device_settings())
	return control

func close() -> void:
	ui.save_device_settings()
	if origin == "pause":
		ui.show_pause("Settings")
	elif origin == "watch":
		# Watch's Esc menu stayed open under the sheet with the field.
		ui._begin("watch_menu")
		on_back.call()
	else:
		ui.show_menu("Settings")

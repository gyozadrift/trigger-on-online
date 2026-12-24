# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Node

# Frozen main.gd connected the same UI and audio signals to both the title
# and Battle. This entry owns only the local presentation side of that wiring.
var ui := preload("res://shell/ui.gd").new()
var view := preload("res://shell/title_field.gd").new()
var music := preload("res://client/menu_music.gd").new()
var menu_voice := AudioStreamPlayer.new()
var presentation_ready := false
var media_reader: Thread

func _ready() -> void:
	get_window().min_size = Vector2i(960,540)
	add_child(preload("res://shell/game_locale.gd").new())
	add_child(view)
	ui.transfer_chart = view.transfer_chart
	ui.field_chart = view.field_chart
	var device: Dictionary = ui.device.restore(ui.MAPS,ui.WEATHER,ui.TIMES)
	ui.set_fullscreen(device.fullscreen,get_window())
	await view.prepare_first_field(device.preview_field,device.preview_weather,device.preview_time)
	# A saved device can open on the same static field as a new device.
	# On both paths, spread presentation and font shaping over separate draws.
	var animated_load := DisplayServer.get_name() != "headless" and is_instance_valid(view.opening_layer)
	if animated_load:
		# Present the uploaded opening texture under the cube before shaping the UI fonts.
		await RenderingServer.frame_post_draw
	var overlay := CanvasLayer.new()
	add_child(overlay)
	# Title scenery and the original cube can draw while the authenticated
	# font is being read. Only the main thread installs controls and audio.
	if DisplayServer.get_name() != "headless":
		while media_reader.is_alive():
			await get_tree().process_frame
	var media: Array = media_reader.wait_to_finish() if media_reader.is_started() else []
	if media.size() != 2:
		push_error("Restore the original font and menu sound beside the Windows player.")
		get_tree().quit(2)
		return
	ui.japanese_font = media[0]
	menu_voice.stream = media[1]
	ui.initial_settings = device
	ui.animated_load = animated_load
	ui.title_field_selected.connect(_show_title_field)
	ui.title_preview_requested.connect(_preview_field)
	overlay.add_child(ui)
	menu_voice.bus = &"Effects"
	menu_voice.volume_db = -6.0
	add_child(menu_voice)
	music.unavailable.connect(func():
		push_error("Restore the pinned music beside the Windows player.")
		get_tree().quit(2))
	add_child(music)
	ui.music_cue.connect(music.select)
	ui.button_activated.connect(_menu_press)
	ui.volume_changed.connect(_set_bus.bind(&"Master"))
	ui.mix_changed.connect(_set_mix)
	ui.music_level_changed.connect(_set_bus.bind(&"Music"))
	_set_bus(ui.volume,&"Master")
	_set_bus(ui.music_volume,&"Music")
	_set_mix(ui.effects_volume,ui.ambience_volume)
	if not ui.title_ready:
		await ui.title_built
	presentation_ready = true

func _exit_tree() -> void:
	# A native close can interrupt _ready before the scene owns these nodes.
	for pending: Node in [ui, menu_voice, music]:
		if not pending.get_parent():
			pending.free()

func title_uncovered() -> void:
	music.select("title")
	var account := preload("res://shell/account.gd").new()
	account.name = "Account"
	ui.account = account
	account.status_changed.connect(ui.update_account)
	account.update_offered.connect(ui.show_update)
	add_child(account)
	ui.update_account(account.state, account.account_id, account.display_name)

func _show_title_field(field: String) -> void:
	view.show_title_field(field,ui.selected_weather,ui.selected_time)

func _preview_field(field: String) -> void:
	view.preview_field(field,ui)

func _menu_press() -> void:
	if menu_voice.stream and DisplayServer.get_name()!="headless":
		menu_voice.play()

func _set_bus(level: float, bus_name: StringName) -> void:
	var bus := AudioServer.get_bus_index(bus_name)
	AudioServer.set_bus_mute(bus,level<=0.0)
	AudioServer.set_bus_volume_db(bus,linear_to_db(maxf(0.0001 if bus_name==&"Music" else 0.001,level)))

func _set_mix(effects: float, ambience: float) -> void:
	_set_bus(effects,&"Effects")
	_set_bus(ambience,&"Ambience")

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode==KEY_ESCAPE:
		if ui.close_subpanel():
			get_viewport().set_input_as_handled()

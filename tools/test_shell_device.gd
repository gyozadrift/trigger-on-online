# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends SceneTree

const Device := preload("res://shell/device_settings.gd")
const UI := preload("res://shell/ui.gd")

func _init() -> void:
	if not "--fresh-device-test" in OS.get_cmdline_user_args() or DirAccess.get_files_at("user://").size()>0:
		printerr("Run in a new isolated Windows device profile with -- --fresh-device-test.")
		quit(2)
		return
	var old := FileAccess.open("user://preferences-1.json",FileAccess.WRITE)
	old.store_string(JSON.stringify({"revision":3,"locale":"ja","fullscreen":false,"shortcut":1,
		"sensitivity":18,"title_field":3,"volume":35,"mmr":9999}))
	old.close()
	var partial := FileAccess.open("user://preferences-0.json",FileAccess.WRITE)
	partial.store_string("{")
	partial.close()
	var offline := FileAccess.open("user://branch_profile.json",FileAccess.WRITE)
	offline.store_string('{"language":"en","volume":1,"branch":{"agents":["private-agent"]}}')
	offline.close()
	var device := Device.new()
	var values: Dictionary = device.restore(UI.MAPS,UI.WEATHER,UI.TIMES)
	if values.language!="ja" or values.volume!=0.35 or values.look_sensitivity!=1.8 or values.preview_field!="Cityscape D":
		printerr("The previous complete device revision did not migrate.")
		quit(1)
		return
	partial = FileAccess.open("user://preferences-0.json",FileAccess.WRITE)
	partial.store_string('{"revision":4,"locale":"en"}')
	partial.close()
	if device.restore(UI.MAPS,UI.WEATHER,UI.TIMES).language!="ja":
		printerr("An incomplete newer device record displaced a complete revision.")
		quit(1)
		return
	# A record from before the Graphics setting opens with the full look.
	if values.graphics!="full":
		printerr("A record without a Graphics choice did not open with Full.")
		quit(1)
		return
	values.graphics = "light"
	values.music_volume=0.15
	values.mmr=9999
	device.save(values)
	var saved := FileAccess.get_file_as_string("user://device-settings.json")
	if "mmr" in saved or "branch" in saved or "shortcut" in saved or "private-agent" in saved:
		printerr("The device writer persisted an unrelated field.")
		quit(1)
		return
	if Device.new().restore(UI.MAPS,UI.WEATHER,UI.TIMES).graphics!="light":
		printerr("The Graphics choice did not survive a restart.")
		quit(1)
		return
	if device.restore(UI.MAPS,UI.WEATHER,UI.TIMES).music_volume!=0.15:
		printerr("The new device file did not win over the older device revision.")
		quit(1)
		return
	values.preview_field = "retired field"
	values.graphics = "ultra"
	values.preview_weather = "bad weather"
	values.preview_time = "other"
	device.save(values)
	# Leaving Settings can persist the same choices immediately after a slider save.
	device.save(values)
	if FileAccess.get_file_as_string(Device.PREVIOUS) != saved:
		printerr("An unchanged save replaced the last distinct device record.")
		quit(1)
		return
	var restored: Dictionary = device.restore(UI.MAPS,UI.WEATHER,UI.TIMES)
	if [restored.preview_field,restored.preview_weather,restored.preview_time,restored.graphics] != ["Cityscape A","Clear","Day","full"]:
		printerr("An invalid saved selection reached the title renderer.")
		quit(1)
		return
	# The process can exit after preserving the old record and before publishing the new one.
	DirAccess.remove_absolute("user://device-settings.json")
	restored = device.restore(UI.MAPS,UI.WEATHER,UI.TIMES)
	if restored.music_volume!=0.15 or restored.preview_field!="Cityscape D":
		printerr("An interrupted save lost the last settled device settings.")
		quit(1)
		return
	print("Device settings migrated and kept only the local presentation fields.")
	quit()

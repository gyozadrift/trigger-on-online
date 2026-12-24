# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends SceneTree

# Exercise ResourceLoader against the exported pack, from outside the project.
func _initialize() -> void:
	var pin: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://shell/title_fields.json"))
	var digest := str(pin.get("sha256", "")) if pin is Dictionary else ""
	if digest.length() != 64 or not digest.is_valid_hex_number(false) or pin.get("size_bytes", 0) <= 0:
		printerr("Missing or invalid authored field pin")
		quit(1)
		return
	if FileAccess.file_exists("res://client/studio/group_studio.bin") and FileAccess.get_sha256("res://client/studio/group_studio.bin") != preload("res://client/studio/group_studio_pin.gd").SHA256:
		printerr("Unexpected squad studio contents")
		quit(1)
		return
	if not FileAccess.file_exists("res://client/portrait_depth.gdshaderinc"):
		printerr("Missing the recruit portrait depth shader include")
		quit(1)
		return
	if not load("res://shell/branch_session.gd").can_instantiate():
		quit(1)
		return
	for path in ["res://shell/entry.tscn", "res://shell/main.tscn"]:
		if not load(path) is PackedScene:
			printerr("Missing shell scene ", path)
			quit(1)
			return
	if ProjectSettings.get_setting("application/run/main_scene") != "res://shell/entry.tscn":
		printerr("Unexpected startup scene")
		quit(1)
		return
	for path in ["client/main.tscn", "client/device_menu.gd", "client/entry.tscn",
			"client/squads.gd", "client/squad_management.gd", "client/build_editor.gd", "client/training_room.gd", "client/fixture_view.gd",
			"client/lobby_connection.gd", "client/preferences.gd", "game/main.tscn"]:
		if ResourceLoader.exists("res://" + path):
			printerr("Unexpected player resource ", path)
			quit(1)
			return
	print("Verified player shell")
	quit(0)

# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const Pin := preload("res://client/studio/group_studio_pin.gd")
const ART := "res://client/studio/group_studio.bin"
const PHOTO := "res://game/roster_photo.gd"
const TEXTURE_UIDS := "res://game/studio_texture_uids.json"
# The frozen scripts preload these imported scenes and pose libraries. Their
# resource data can be decoded concurrently once the studio has been verified.
const MODELS := [
	"cast/bob.gltf", "cast/crew_cut.gltf", "cast/cropped.gltf", "cast/glove.gltf",
	"cast/long.gltf", "cast/low_ponytail.gltf", "cast/pixie.gltf", "cast/ren.gltf",
	"cast/short.gltf", "cast/shoulder_length.gltf", "cast/side_part.gltf", "cast/swept.gltf",
	"field_kit/field_kit.gltf", "field_kit/squad_cuts.res", "portrait_hand_fits.res", "portrait_poses.res",
]
static var verified_file: FileAccess
static var photographer: Script

static func mount() -> bool:
	if verified_file: return true
	if not FileAccess.file_exists(ART): return false
	var file := FileAccess.open(ART,FileAccess.READ)
	if not file or file.get_length()!=Pin.SIZE: return false
	var hash := HashingContext.new()
	if hash.start(HashingContext.HASH_SHA256)!=OK: return false
	while file.get_position()<Pin.SIZE:
		var count := mini(1024*1024,Pin.SIZE-file.get_position())
		var chunk := file.get_buffer(count)
		if chunk.size()!=count or hash.update(chunk)!=OK: return false
	if hash.finish().hex_encode()!=Pin.SHA256: return false
	# The release carries the verified pack inside the running executable.
	# Its private studio paths must never override a client resource.
	if not ProjectSettings.load_resource_pack(ART,false): return false
	# Imported Godot scenes reference textures by UID. Keep the online
	# project's UID table and add just the studio's original texture paths.
	var textures: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(TEXTURE_UIDS))
	for key: String in textures:
		var uid := ResourceUID.text_to_id(key)
		if ResourceUID.has_id(uid):
			if ResourceUID.get_id_path(uid)!=textures[key]: return false
		else:
			ResourceUID.add_id(uid,textures[key])
	verified_file = file
	return true

static func open(in_worker := false) -> Script:
	if photographer: return photographer
	if not mount(): return null
	var textures: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(TEXTURE_UIDS))
	var pending := PackedStringArray()
	if in_worker:
		var assets := textures.values()
		for model: String in MODELS:
			assets.append("res://game/art/"+model)
		# Queue the frozen studio materials with their textures. Loading their
		# scripts first serializes part of the rig's first exposure.
		for name: String in ResourceLoader.list_directory("res://game/"):
			if name.ends_with(".gdshader"): assets.append("res://game/"+name)
		for path: String in assets:
			if ResourceLoader.load_threaded_request(path)==OK:
				pending.append(path)
	photographer = ResourceLoader.load(PHOTO,"Script")
	for path in pending:
		ResourceLoader.load_threaded_get(path)
	return photographer

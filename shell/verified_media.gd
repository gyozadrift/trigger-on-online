# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const MenuSound := preload("res://client/menu_sound_pin.gd")

static func read_shell(directory: String) -> Array:
	var data := read_bytes(directory.path_join("NotoSansJP.ttf"),9590844,"5113756f8a3b5d01b2211025e267c50121e3b36f465b7bbaf3cdaf4c3430bfd0")
	if data.is_empty(): return []
	var font := FontFile.new()
	font.data = data
	data = read_part(directory,"ui_press.wav")
	if data.is_empty(): return []
	var sound := AudioStreamWAV.load_from_buffer(data)
	return [font,sound] if sound else []

# A song or the button's press, from the one file that holds them.
static func read_part(directory: String, name: String) -> PackedByteArray:
	var pin: Array = MenuSound.PARTS[name]
	var file := FileAccess.open(directory.path_join(MenuSound.FILE),FileAccess.READ)
	if not file or file.get_length() < pin[0]+pin[1]: return PackedByteArray()
	file.seek(pin[0])
	return checked(file.get_buffer(pin[1]),pin[1],pin[2])

static func read_bytes(path: String, size: int, digest: String) -> PackedByteArray:
	var file := FileAccess.open(path,FileAccess.READ)
	if not file or file.get_length() != size: return PackedByteArray()
	return checked(file.get_buffer(size),size,digest)

static func checked(bytes: PackedByteArray, size: int, digest: String) -> PackedByteArray:
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(bytes)
	return bytes if bytes.size() == size and hash.finish().hex_encode() == digest else PackedByteArray()

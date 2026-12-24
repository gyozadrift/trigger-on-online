# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

static func read_shell(directory: String) -> Array:
	var data := read_bytes(directory.path_join("NotoSansJP.ttf"),9590844,"5113756f8a3b5d01b2211025e267c50121e3b36f465b7bbaf3cdaf4c3430bfd0")
	if data.is_empty(): return []
	var font := FontFile.new()
	font.data = data
	data = read_bytes(directory.path_join("ui_press.wav"),6380,"9e2b7d0ef63859ebc60459de4e6fdd104e3595d9465738b9b02255cc9a2984a0")
	if data.is_empty(): return []
	var sound := AudioStreamWAV.load_from_buffer(data)
	return [font,sound] if sound else []

static func read_bytes(path: String, size: int, digest: String) -> PackedByteArray:
	var file := FileAccess.open(path,FileAccess.READ)
	if not file or file.get_length() != size: return PackedByteArray()
	var bytes := file.get_buffer(size)
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(bytes)
	return bytes if bytes.size() == size and hash.finish().hex_encode() == digest else PackedByteArray()

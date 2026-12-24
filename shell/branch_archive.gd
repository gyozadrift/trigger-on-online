# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const SIZE := 25089698
const SHA256 := "41656e409f430245c0e0089c12d3934678adc9c6e7117d520535b49f1b73b5c6"
const MAX_IMAGE := 8*1024*1024
const MAX_TEXTURES := 96
static var file: FileAccess
static var directory := []
static var indices := {}
static var pages := {}
static var textures := {}
static var reader := Thread.new()
static var attempted := false

static func prepare() -> void:
	if attempted: return
	attempted = true
	reader.start(_read_verified,Thread.PRIORITY_LOW)

static func open() -> bool:
	if file: return true
	prepare()
	if reader.is_started() and not reader.is_alive(): finish()
	return file != null

static func finish() -> void:
	if reader.is_started():
		var result: Dictionary = reader.wait_to_finish()
		if not result.is_empty():
			directory = result.directory
			file = result.file

static func _read_verified() -> Dictionary:
	var path := OS.get_executable_path().get_base_dir().path_join("shell-media/branch-portraits.bin")
	var candidate := FileAccess.open(path, FileAccess.READ)
	if not candidate or candidate.get_length()!=SIZE: return {}
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	while candidate.get_position()<SIZE:
		var chunk := candidate.get_buffer(mini(1024*1024,SIZE-candidate.get_position()))
		if chunk.is_empty() or hash.update(chunk)!=OK: return {}
	if hash.finish().hex_encode()!=SHA256: return {}
	candidate.seek(0)
	if candidate.get_buffer(8).get_string_from_ascii()!="TOSTUD03": return {}
	var offsets := []
	for i in 11:
		var start := candidate.get_64()
		var length := candidate.get_32()
		if start<140 or length<1 or length>MAX_IMAGE or start+length>candidate.get_length(): return {}
		offsets.append([start,length])
	return {"directory":offsets,"file":candidate}

static func index(vibe: int, section := "casual") -> Dictionary:
	if not indices.has(vibe) and open():
		var entry: Array = directory[vibe+1]
		file.seek(int(entry[0]))
		var decoded: Variant = JSON.parse_string(file.get_buffer(int(entry[1])).get_string_from_utf8())
		if decoded is Dictionary: indices[vibe] = decoded
	var catalog: Dictionary = indices.get(vibe,{})
	if not catalog.has("pages"): return catalog
	var page_key := "%s/%s"%[vibe,section]
	if pages.has(page_key): return pages[page_key]
	var range_: Array = catalog.pages.get(section,[])
	if range_.size()!=2: return {}
	var offset := int(range_[0])
	var length := int(range_[1])
	if offset<140 or length<2 or length>1024*1024 or offset+length>file.get_length(): return {}
	file.seek(offset)
	var data: Variant = JSON.parse_string(file.get_buffer(length).get_string_from_utf8())
	if not data is Dictionary: return {}
	if pages.size()>=128: pages.erase(pages.keys()[0])
	pages[page_key] = data
	return data

static func texture(entry: Array) -> ImageTexture:
	if entry.size()<2 or not file: return null
	var start := int(entry[0])
	var length := int(entry[1])
	if textures.has(start): return textures[start]
	if start<140 or length<25 or length>MAX_IMAGE or start+length>file.get_length(): return null
	file.seek(start)
	var bytes := file.get_buffer(length)
	var img := Image.new()
	match bytes.slice(8,16).get_string_from_ascii():
		"WEBPVP8L":
			if bytes[20]!=0x2f: return null
			var dims := bytes.decode_u32(21)
			if (dims & 0x3fff)>=2048 or ((dims>>14)&0x3fff)>=2048: return null
		"WEBPVP8X":
			if bytes.size()<30 or bytes[26] or bytes[29]: return null
			if bytes.decode_u16(24)>=2048 or bytes.decode_u16(27)>=2048: return null
		_: return null
	if img.load_webp_from_buffer(bytes)!=OK: return null
	var result := ImageTexture.create_from_image(img)
	if textures.size()>=MAX_TEXTURES:
		textures.erase(textures.keys()[0])
	textures[start] = result
	return result

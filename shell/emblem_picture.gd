# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const Emblem := preload("res://shell/emblem.gd")
const MAX_BYTES := 8*1024*1024
const SIZE := Vector2i(64,58)
const BAYER := [0,8,2,10,12,4,14,6,3,11,1,9,15,7,13,5]


# libjpeg can return OK after filling in missing pixels. Keep only the warning flag.
class DecodeWarnings extends Logger:
	var damaged := false

	func _log_error(_function: String,file: String,_line: int,_code: String,_reason: String,
			_notify: bool,_type: int,_traces: Array[ScriptBacktrace]) -> void:
		if file.ends_with("image_loader_libjpeg_turbo.cpp"): damaged = true


static func read(path: String) -> PackedByteArray:
	var empty := PackedByteArray()
	# A network share or device is not a local picture.
	if path.replace("\\","/").begins_with("//"): return empty
	var file := FileAccess.open(path,FileAccess.READ)
	if not file: return empty
	var length := file.get_length()
	if length<33 or length>MAX_BYTES: return empty
	var bytes := file.get_buffer(length)
	if bytes.size()!=length: return empty
	var png := bytes.slice(0,16)==PackedByteArray([137,80,78,71,13,10,26,10,0,0,0,13,73,72,68,82])
	var size := Vector2i.ZERO
	if png:
		if bytes.slice(-12)!=PackedByteArray([0,0,0,0,73,69,78,68,174,66,96,130]): return empty
		if _word(bytes,16) or _word(bytes,20): return empty
		size = Vector2i(_word(bytes,18),_word(bytes,22))
	else:
		size = _jpeg_size(bytes)
	if size.x<1 or size.y<1 or size.x>4096 or size.y>4096 or size.x*size.y>12000000: return empty
	var image := Image.new()
	if png:
		if image.load_png_from_buffer(bytes)!=OK: return empty
	else:
		var warnings := DecodeWarnings.new()
		OS.add_logger(warnings)
		var error := image.load_jpg_from_buffer(bytes)
		OS.remove_logger(warnings)
		if error!=OK or warnings.damaged: return empty
	if image.get_size()!=size: return empty
	return _crop(image)


static func _word(bytes: PackedByteArray,i: int) -> int:
	return (bytes[i]<<8) | bytes[i+1]


# Skip whole segments. An EXIF thumbnail can contain its own, much smaller frame.
static func _jpeg_size(bytes: PackedByteArray) -> Vector2i:
	if _word(bytes,0)!=0xffd8 or _word(bytes,bytes.size()-2)!=0xffd9: return Vector2i.ZERO
	var i := 2
	var size := Vector2i.ZERO
	while i+4<=bytes.size():
		if bytes[i]!=255: break
		i += 1
		while i<bytes.size() and bytes[i]==255: i += 1
		if i+3>bytes.size(): break
		var marker := bytes[i]
		i += 1
		var length := _word(bytes,i)
		if length<2 or i+length>bytes.size()-2: break
		if marker==0xda:
			if length>=8: return size
			break
		if marker in [0xc0,0xc1,0xc2]:
			if size!=Vector2i.ZERO or length<11 or bytes[i+2]!=8 or length!=8+3*bytes[i+7]: break
			size = Vector2i(_word(bytes,i+5),_word(bytes,i+3))
		elif marker not in [0xc4,0xdb,0xdd,0xfe] and not (marker>=0xe0 and marker<=0xef):
			break
		i += length
	return Vector2i.ZERO


static func _crop(image: Image) -> PackedByteArray:
	var size := image.get_size()
	var crop := Vector2i(mini(size.x,maxi(1,roundi(size.y*64.0/58))),mini(size.y,maxi(1,roundi(size.x*58.0/64))))
	if crop!=size: image = image.get_region(Rect2i((size-crop)/2,crop))
	image.convert(Image.FORMAT_L8)
	while image.get_width()>=128 and image.get_height()>=116:
		image.shrink_x2()
	if image.get_size()!=SIZE: image.resize(64,58,Image.INTERPOLATE_BILINEAR)
	return image.get_data()


# Only the cropped luminance samples stay in memory while the player adjusts the preview.
static func snap(samples: PackedByteArray,brightness: int,contrast: int,dither: bool) -> PackedByteArray:
	var data := PackedByteArray()
	data.resize(Emblem.BYTES)
	for i in samples.size():
		var value := (samples[i]-127.5)*(1.0+contrast/100.0)+127.5+brightness
		if dither: value += (BAYER[(i&3)+4*((i>>6)&3)]-7.5)*85.0/16
		var ink := clampi(roundi(value/85.0),0,3)
		data[i>>2] |= (ink << (6-2*(i&3))) & Emblem.mask[i>>2]
	return data

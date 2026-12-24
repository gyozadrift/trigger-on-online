# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

# A short, bounded AVI 1.0 file. Interleave one stereo sample block per
# Motion JPEG frame. The media chunks stay in memory until authorization.
const FPS := 30
const MAX_FRAMES := 30*FPS
const MAX_SIZE := 128*1024*1024
const DIRECTORY := "user://clips"
const SAMPLE_BYTES := 8 # Two little-endian float32 channels from the game mix.

var tap: AudioEffectCapture
var rate := 0
var frames := []
var media_size := 0
var peak := 0
var picture_size: Vector2i
var stream := StreamPeerBuffer.new()

func start() -> void:
	rate = int(AudioServer.get_mix_rate())
	tap = AudioEffectCapture.new()
	tap.buffer_length = 2.0
	AudioServer.add_bus_effect(0,tap)

func stop() -> void:
	if not tap: return
	for index in AudioServer.get_bus_effect_count(0):
		if AudioServer.get_bus_effect(0,index)==tap:
			AudioServer.remove_bus_effect(0,index)
			break
	tap = null

static func picture(views) -> Image:
	var shot: Image = views.cameras[0].get_viewport().get_texture().get_image()
	if not views.four: return shot
	var result := Image.create_empty(1280,int(views.area.size.y),false,shot.get_format())
	for i in 4:
		if i: shot = views.cameras[i].get_viewport().get_texture().get_image()
		var origin := Vector2i(views.surfaces[i].position-views.area.position)
		result.blit_rect(shot,Rect2i(Vector2i.ZERO,shot.get_size()),origin)
	return result

func samples(index: int) -> int:
	return floori((index+1)*rate/float(FPS))-floori(index*rate/float(FPS))

func push(image: Image, sound: PackedVector2Array) -> bool:
	if image.is_empty() or frames.size()>=MAX_FRAMES: return false
	if frames.is_empty(): picture_size = image.get_size()
	if image.get_size()!=picture_size: return false
	var jpeg := image.save_jpg_to_buffer(0.91)
	if jpeg.is_empty(): return false
	var bytes := sound.to_byte_array()
	var amount := 16+jpeg.size()+jpeg.size()%2+bytes.size()
	if media_size+amount+32*(frames.size()+1)+1024>MAX_SIZE: return false
	media_size += amount
	peak = maxi(peak,jpeg.size())
	frames.append([jpeg,bytes])
	return true

func tag(value: String) -> void:
	stream.put_data(value.to_ascii_buffer())

func chunk(code: String) -> int:
	tag(code)
	var offset := stream.get_position()
	stream.put_u32(0)
	return offset

func end(offset: int, extra := 0) -> void:
	var at := stream.get_position()
	stream.seek(offset)
	stream.put_u32(at-offset-4+extra)
	stream.seek(at)

func words(values: Array) -> void:
	for value in values: stream.put_u32(value)

func header() -> PackedByteArray:
	var width := picture_size.x
	var height := picture_size.y
	var riff := chunk("RIFF")
	tag("AVI ")
	var hdrl := chunk("LIST")
	tag("hdrl")
	var avih := chunk("avih")
	words([roundi(1000000.0/FPS),peak*FPS+rate*SAMPLE_BYTES,0,0x110,frames.size(),0,2,peak,width,height,0,0,0,0])
	end(avih)
	var video := chunk("LIST")
	tag("strl")
	var head := chunk("strh")
	tag("vidsMJPG")
	words([0,0,0,1,FPS,0,frames.size(),peak,0xffffffff,0,0])
	stream.put_u16(width)
	stream.put_u16(height)
	end(head)
	var format := chunk("strf")
	words([40,width,height])
	stream.put_u16(1)
	stream.put_u16(24)
	tag("MJPG")
	words([width*height*3,0,0,0,0])
	end(format)
	end(video)
	var audio := chunk("LIST")
	tag("strl")
	head = chunk("strh")
	tag("auds")
	var length := 0
	for frame: Array in frames: length += frame[1].size()
	words([0,0,0,0,SAMPLE_BYTES,rate*SAMPLE_BYTES,0,int(length/float(SAMPLE_BYTES)),ceili(rate/float(FPS))*SAMPLE_BYTES,0xffffffff,SAMPLE_BYTES,0,0])
	end(head)
	format = chunk("strf")
	stream.put_u16(3)
	stream.put_u16(2)
	words([rate,rate*SAMPLE_BYTES])
	stream.put_u16(SAMPLE_BYTES)
	stream.put_u16(32)
	stream.put_u16(0)
	end(format)
	end(audio)
	end(hdrl)
	tag("LIST")
	words([media_size+4])
	tag("movi")
	end(riff,media_size+8+32*frames.size())
	return stream.data_array

func save() -> String:
	if frames.is_empty() or DirAccess.make_dir_recursive_absolute(DIRECTORY)!=OK: return ""
	var path := DIRECTORY+"/clip-"+Crypto.new().generate_random_bytes(12).hex_encode()+".avi"
	var file := FileAccess.open(path+".part",FileAccess.WRITE)
	if not file: return ""
	file.store_buffer(header())
	stream = StreamPeerBuffer.new()
	var idx := chunk("idx1")
	var offset := 4
	for frame: Array in frames:
		for channel in 2:
			var code := "00dc" if channel==0 else "01wb"
			var data: PackedByteArray = frame[channel]
			file.store_buffer(code.to_ascii_buffer())
			file.store_32(data.size())
			file.store_buffer(data)
			if data.size()%2: file.store_8(0)
			tag(code)
			words([16,offset,data.size()])
			offset += 8+data.size()+data.size()%2
	end(idx)
	file.store_buffer(stream.data_array)
	file.flush()
	var success := file.get_error()==OK
	file.close()
	if success and DirAccess.rename_absolute(path+".part",path)==OK: return path
	DirAccess.remove_absolute(path+".part")
	return ""

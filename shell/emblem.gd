# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const WIDTH := 64
const HEIGHT := 58
const BYTES := WIDTH*HEIGHT/4
static var mask := _shield()
static var standard := texture(_three_bars())    # What a squad without a drawing shows on a page.

var data := mask.duplicate()
var history: Array[PackedByteArray] = []


# The service measures pixel centres in doubled coordinates. Both arcs must contain the point.
static func _shield() -> PackedByteArray:
	var result := PackedByteArray()
	result.resize(BYTES)
	var radius := WIDTH*WIDTH+(2*HEIGHT-40)*(2*HEIGHT-40)
	var offset := radius-2*WIDTH*WIDTH
	for y in HEIGHT:
		var depth := 2*WIDTH*maxi(0,2*y+1-40)
		for x in WIDTH:
			var side := 2*WIDTH*absi(2*x+1-WIDTH)+offset
			if side*side+depth*depth <= radius*radius:
				var i := y*WIDTH+x
				result[i>>2] |= 3 << (6-2*(i&3))
	return result


# Frozen's three-bar jacket mark (field_kit.gdshader), as seen by someone facing it.
static func _three_bars() -> PackedByteArray:
	var result := PackedByteArray()
	result.resize(BYTES)
	for y in HEIGHT:
		for x in WIDTH:
			var i := y*WIDTH+x
			var crest := Vector2((x+.5-WIDTH/2.0)/23.0,(24.5-y)/23.0)
			var bar := absf(crest.x)<=.88 and absf(crest.y)<=.84 and fposmod((crest.y+crest.x*.32+1.0)*1.65,1.0)>=.47
			result[i>>2] |= ((3 if bar else 1) << (6-2*(i&3))) & mask[i>>2]
	return result


static func inside(point: Vector2i) -> bool:
	if point.x<0 or point.x>=WIDTH or point.y<0 or point.y>=HEIGHT: return false
	var i := point.y*WIDTH+point.x
	return (mask[i>>2] & (3 << (6-2*(i&3)))) != 0


static func texture(bytes: PackedByteArray) -> ImageTexture:
	if bytes.size()!=BYTES: return null
	var pixels := PackedByteArray()
	pixels.resize(WIDTH*HEIGHT*2)
	for i in WIDTH*HEIGHT:
		var shift := 6-2*(i&3)
		pixels[i*2] = ((bytes[i>>2] >> shift)&3)*85
		pixels[i*2+1] = ((mask[i>>2] >> shift)&3)*85
	var image := Image.create_from_data(WIDTH,HEIGHT,false,Image.FORMAT_LA8,pixels)
	# On a jacket across a street it is a few pixels wide.
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


func level(point: Vector2i) -> int:
	var i := point.y*WIDTH+point.x
	return (data[i>>2] >> (6-2*(i&3))) & 3


func _put(point: Vector2i,ink: int) -> void:
	if not inside(point): return
	var i := point.y*WIDTH+point.x
	var shift := 6-2*(i&3)
	data[i>>2] = (data[i>>2] & ~(3 << shift)) | (ink << shift)


func remember(previous: PackedByteArray) -> void:
	if data==previous: return
	if history.size()==64: history.pop_front()
	history.append(previous)


func undo() -> void:
	if not history.is_empty(): data = history.pop_back()


func line(start: Vector2i,end: Vector2i,ink: int,mirror: bool) -> void:
	var previous := data.duplicate()
	stroke(start,end,ink,mirror)
	remember(previous)


func stroke(start: Vector2i,end: Vector2i,ink: int,mirror: bool) -> void:
	var delta := (end-start).abs()
	var steps := maxi(delta.x,delta.y)
	for i in steps+1:
		var point := Vector2i(Vector2(start).lerp(Vector2(end),float(i)/maxi(steps,1)).round())
		_put(point,ink)
		if mirror: _put(Vector2i(WIDTH-1-point.x,point.y),ink)


func fill(start: Vector2i,ink: int,mirror: bool) -> void:
	if not inside(start): return
	var previous := data.duplicate()
	_flood(start,ink)
	if mirror: _flood(Vector2i(WIDTH-1-start.x,start.y),ink)
	remember(previous)


func _flood(start: Vector2i,ink: int) -> void:
	var old := level(start)
	if ink==old: return
	var pending: Array[Vector2i] = [start]
	_put(start,ink)
	while not pending.is_empty():
		var point: Vector2i = pending.pop_back()
		for step: Vector2i in [Vector2i.UP,Vector2i.DOWN,Vector2i.LEFT,Vector2i.RIGHT]:
			var next := point+step
			if inside(next) and level(next)==old:
				_put(next,ink)
				pending.append(next)

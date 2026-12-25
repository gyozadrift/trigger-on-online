# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const WIDTH := 64
const HEIGHT := 58
const BYTES := WIDTH*HEIGHT/4
# What stands over every squad until actual Rank War gives it a rank and a place. No page writes its own.
const RANK := "B"
const PLACE := "00"
# The color that leaves the left half of the top to a jacket's shader (jacket_emblem.gd).
const CLOTH := Color(1,1,0)
# The canon's shield, 73 by 100 pixels of the drawing, whose own top left is 0,0: a black edge, a white line inside it
# and, over the drawing, a band cut in two. The strokes lie half under what is drawn after them.
const CREST := """<svg xmlns="http://www.w3.org/2000/svg" viewBox="-4.5 -37.5 73 100"><defs>
<path id="s" d="M0 -29Q18 -23 32 -32.6Q46 -23 64 -29V20A38.5625 38.5625 0 0 1 32 58A38.5625 38.5625 0 0 1 0 20Z"/></defs>
<g stroke-miterlimit="8"><use href="#s" stroke="#000" stroke-width="8"/><use href="#s" fill="#fff" stroke="#fff" stroke-width="3"/></g>
<path d="M0 -29Q18 -23 32 -32.6V-1.5H0Z" fill="#%s"/><path d="M64 -29Q46 -23 32 -32.6V-1.5H64Z"/>
<g fill="none" stroke-width="3.2">%s</g></svg>"""
# Stencil letters in a box 10 wide and 14 high, each part a stroke of its own.
const STENCIL := {
	"A":"M4.7 0L1.3 14M5.3 0L8.7 14M3 10H4.4M5.6 10H7",
	"B":"M1.6 0V14M4.2 1.6H5.6Q8 1.6 8 4.1T5.6 6.6H4.2M4.2 7.4H5.8Q8.4 7.4 8.4 9.9T5.8 12.4H4.2",
	"0":"M4.1 1.6Q1.6 1.6 1.6 4.6V9.4Q1.6 12.4 4.1 12.4M5.9 1.6Q8.4 1.6 8.4 4.6V9.4Q8.4 12.4 5.9 12.4",
	"1":"M5.6 0V14M1.6 3.6L4 1.4",
	"2":"M1.6 4.8Q1.6 1.6 5 1.6T8.4 4.6Q8.4 6.4 6.6 7.8L2.4 10.6M0 12.4H10",
	"3":"M1.6 4.4Q1.8 1.6 5 1.6T8.2 4.1Q8.2 6.2 5.8 6.2M5.8 7.8Q8.4 7.8 8.4 9.9Q8.4 12.4 5 12.4T1.6 9.6",
	"4":"M7 0V8.4M7 11.6V14M4.7 0L1.2 8.4M0 10H10",
	"5":"M9.4 1.6H4.4M2 0V7.2M4.4 6.4Q8.4 5.8 8.4 9.2T5 12.4Q2 12.4 1.5 10",
	"6":"M7.6 1.4Q1.6 1.4 1.6 7V9.4Q1.6 12.4 4.1 12.4M5.9 12.4Q8.4 12.4 8.4 9.7T5.9 7H4.6",
	"7":"M0 1.6H10M8.2 4.2L4 14",
	"8":"M4.1 1.6Q1.8 1.6 1.8 4.1T4.1 6.6M4.1 7.4Q1.6 7.4 1.6 9.9T4.1 12.4M5.9 1.6Q8.2 1.6 8.2 4.1T5.9 6.6M5.9 7.4Q8.4 7.4 8.4 9.9T5.9 12.4",
	"9":"M2.4 12.6Q8.4 12.6 8.4 7V4.6Q8.4 1.6 5.9 1.6M4.1 1.6Q1.6 1.6 1.6 4.3T4.1 7H5.4"}
static var mask := _shield()
static var standard := _three_bars()    # What a squad without a drawing shows on a page.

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


# The drawing alone, as the editor's grid shows it.
static func texture(bytes: PackedByteArray) -> ImageTexture:
	if bytes.size()!=BYTES: return null
	return ImageTexture.create_from_image(_picture(bytes))


# A squad's whole emblem: its drawing inside the canon's shield, under its rank on its color and its place on black.
# Without letters the two halves stay plain.
static func crest(bytes: PackedByteArray,color: Color,rank := RANK,place := PLACE) -> ImageTexture:
	if bytes.size()!=BYTES: return null
	# Pixels for each one of the drawing. A jacket's emblem is made during play, up to four in one frame, and stays small.
	var fine := 2 if color==CLOTH else 4
	var letters := _stencil(rank,16,"#000")+_stencil(place,48,"#fff")
	var image := Image.new()
	image.load_svg_from_string(CREST % [color.to_html(false),letters],fine)
	var drawing := _picture(bytes)
	drawing.convert(Image.FORMAT_RGBA8)
	drawing.resize(WIDTH*fine,HEIGHT*fine,Image.INTERPOLATE_NEAREST)
	image.blend_rect(drawing,Rect2i(Vector2i.ZERO,drawing.get_size()),Vector2i(Vector2(4.5,37.5)*fine))
	# On a jacket across a street it is a few pixels wide.
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


static func _stencil(text: String,middle: float,ink: String) -> String:
	var parts := ""
	var wide := 1.6 if text.length()==1 else 1.3
	for i in text.length():
		parts += '<path stroke="%s" transform="translate(%s -22)scale(%s 1.35)" d="%s"/>' % [ink,middle-5*wide+14.2*(i-(text.length()-1)/2.0),wide,STENCIL[text[i]]]
	return parts


static func _picture(bytes: PackedByteArray) -> Image:
	var pixels := PackedByteArray()
	pixels.resize(WIDTH*HEIGHT*2)
	for i in WIDTH*HEIGHT:
		var shift := 6-2*(i&3)
		pixels[i*2] = ((bytes[i>>2] >> shift)&3)*85
		pixels[i*2+1] = ((mask[i>>2] >> shift)&3)*85
	return Image.create_from_data(WIDTH,HEIGHT,false,Image.FORMAT_LA8,pixels)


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

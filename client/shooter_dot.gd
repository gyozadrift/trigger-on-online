# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Control

# A Shooter's bullet settings in one picture: a dot on a triangle of power, speed and range,
# cut at the corners where a share would pass 8, and the pieces a cube is cut into. Each corner's
# sign grows with its share. Small on the hand, larger while the hand is adjusted and in the loadout.
signal changed

const Allocation := preload("res://client/fitting_allocation.gd")
const TOTAL := 12
const SPAN := 9.0 # A share runs from its edge to the uncut corner in this many steps.
const PANEL := Color("#101c2af1") # The HUD's own panel.
const INK := Color("#f1f4e9")
const MUTED := Color("#b1c3c9")
const LINES := Color("#395263")
const MINT := Color("#78e9be")
const AXES: Array[Color] = [Color("#ffb471"),Color("#8fdcff"),Color("#d6c4ff")] # Power, speed, range.

static var _splits: Array[Vector3i] = []

var shares := Allocation.BALANCED:
	set(value):
		if shares==value: return
		shares = value
		queue_redraw()
var pieces := 27:
	set(value):
		if pieces==value: return
		pieces = value
		queue_redraw()
var small := false
var font: Font
var held := Vector2.INF # Where the mouse has taken the dot, between two legal splits.
var dragging := false

# Every split of the 12 points with 1 to 8 on each.
static func splits() -> Array[Vector3i]:
	if _splits.is_empty():
		for power in range(Allocation.MIN_SHARE,Allocation.MAX_SHARE+1):
			for speed in range(Allocation.MIN_SHARE,Allocation.MAX_SHARE+1):
				var reach := TOTAL-power-speed
				if reach>=Allocation.MIN_SHARE and reach<=Allocation.MAX_SHARE: _splits.append(Vector3i(power,speed,reach))
	return _splits

# The largest share names the split, in words the HUD and the loadout each translate.
static func caption(split: Vector3i) -> String:
	var most := maxi(split.x,maxi(split.y,split.z))
	if most<6: return "Balanced"
	return "Heavy" if split.x==most else ("Fast" if split.y==most else "Long")

# The uncut triangle's corners in `box`, power on top, as large as the cut one lets it be.
static func corners(box: Rect2) -> Array[Vector2]:
	var cut := 1.0-2.0/SPAN
	var side := minf(box.size.x*SPAN/8.0,box.size.y/(cut*sqrt(3.0)*0.5))
	var tall := side*sqrt(3.0)*0.5
	var foot := box.get_center().y+tall*cut*0.5
	var middle := box.get_center().x
	return [Vector2(middle,foot-tall),Vector2(middle-side*0.5,foot),Vector2(middle+side*0.5,foot)]

static func place(split: Vector3i, box: Rect2) -> Vector2:
	var at := Vector2.ZERO
	var ends := corners(box)
	for axis in 3: at += ends[axis]*(split[axis]-Allocation.MIN_SHARE)/SPAN
	return at

static func nearest(at: Vector2, box: Rect2) -> Vector3i:
	var best := Allocation.BALANCED
	for split in splits():
		if place(split,box).distance_squared_to(at)<place(best,box).distance_squared_to(at): best = split
	return best

static func grip(box: Rect2) -> float:
	var ends := corners(box)
	return ends[1].distance_to(ends[2])/SPAN

func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE

func _ready() -> void:
	focus_entered.connect(queue_redraw)
	focus_exited.connect(queue_redraw)

# In the loadout the triangle is a control of its own.
func edit_here() -> void:
	mouse_filter = MOUSE_FILTER_STOP
	focus_mode = FOCUS_ALL
	mouse_default_cursor_shape = CURSOR_POINTING_HAND

func area() -> Rect2:
	if small: return Rect2(7,8,size.y-14,size.y-17)
	return Rect2(96,41,size.x-268,size.y-53)

# The field's mouse moves the dot by steps of its own, with the pointer captured.
func nudge(step: Vector2) -> void:
	if not held.is_finite(): held = place(shares,area())
	_hold(held+step)

func _hold(at: Vector2) -> void:
	shares = nearest(at,area())
	var near := place(shares,area())
	# Past the edge the dot does not run on: turning back answers at once.
	held = near+(at-near).limit_length(grip(area())*0.7)
	queue_redraw()

func cut(step: int) -> void:
	pieces = Allocation.PIECES[clampi(Allocation.PIECES.find(pieces)+step,0,2)]

func _gui_input(event: InputEvent) -> void:
	var before := [shares,pieces]
	if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
		dragging = event.pressed
		if dragging:
			grab_focus()
			_hold(event.position)
		else: held = Vector2.INF
		queue_redraw()
	elif event is InputEventMouseMotion and dragging: _hold(event.position)
	elif event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
		cut(1 if event.button_index==MOUSE_BUTTON_WHEEL_UP else -1)
	elif event is InputEventKey and event.pressed and event.keycode in [KEY_UP,KEY_DOWN,KEY_LEFT,KEY_RIGHT,KEY_MINUS,KEY_EQUAL]:
		match event.keycode:
			KEY_UP: shares = Allocation.shifted(shares,0,1)
			KEY_DOWN: shares = Allocation.shifted(shares,0,-1)
			KEY_LEFT: shares = Allocation.shifted(shares,1,1)
			KEY_RIGHT: shares = Allocation.shifted(shares,2,1)
			KEY_MINUS: cut(-1)
			KEY_EQUAL: cut(1)
	else: return
	accept_event()
	if before!=[shares,pieces]: changed.emit()

func _draw() -> void:
	var box := area()
	if small:
		_triangle(box,false)
		var row := size.y-6.0
		var from := size.y+8.0
		power_sign(self,Vector2(from+5.0,row),6.0,shares.x)
		speed_sign(self,Vector2(from+18.0,row),8.0,shares.y)
		range_sign(self,Vector2(from+54.0,row),34.0,shares.z)
		pieces_sign(self,Vector2(from+103.0,row),10.0,pieces,MINT)
		return
	draw_rect(Rect2(Vector2.ZERO,size),PANEL)
	if has_focus(): draw_rect(Rect2(Vector2.ONE,size-Vector2.ONE*2),MUTED,false,2)
	_triangle(box,true)
	# Beside each corner its sign, as large as its share, and the share.
	var ends := corners(box)
	var tip := Vector2(ends[0].x,box.position.y)
	var low := ends[1].y
	var left := ends[1].x+(ends[2].x-ends[1].x)/SPAN-10.0
	var right := ends[2].x-(ends[2].x-ends[1].x)/SPAN+10.0
	power_sign(self,tip-Vector2(0,23),15.0,shares.x)
	speed_sign(self,Vector2(left-speed_width(17.0,shares.y),low-9.0),17.0,shares.y)
	range_sign(self,Vector2(right,low-9.0),66.0,shares.z)
	if font:
		draw_string(font,tip+Vector2(22,-16),str(shares.x),HORIZONTAL_ALIGNMENT_LEFT,-1,20,AXES[0])
		draw_string(font,Vector2(left-40.0,low-25.0),str(shares.y),HORIZONTAL_ALIGNMENT_RIGHT,40,20,AXES[1])
		draw_string(font,Vector2(right,low-25.0),str(shares.z),HORIZONTAL_ALIGNMENT_LEFT,-1,20,AXES[2])
	# The wheel goes up to more pieces, and so does the row.
	for i in 3:
		var chosen: bool = Allocation.PIECES[i]==pieces
		var middle := Vector2(size.x-38.0,size.y*0.5+(1-i)*42.0)
		if chosen: draw_rect(Rect2(middle-Vector2(17,17),Vector2(34,34)),MINT,false,2.0)
		pieces_sign(self,middle,20.0,Allocation.PIECES[i],MINT if chosen else LINES)

func _triangle(box: Rect2, marks: bool) -> void:
	var ends := corners(box)
	var edge := PackedVector2Array()
	for i in 3:
		for other in [(i+2)%3,(i+1)%3]: edge.append(ends[i].lerp(ends[other],2.0/SPAN))
	draw_colored_polygon(edge,Color(LINES,0.45))
	edge.append(edge[0])
	draw_polyline(edge,LINES if marks else MUTED,1.5,true)
	if marks:
		for split in splits(): draw_circle(place(split,box),1.6,LINES.lightened(0.25))
	var dot := place(shares,box)
	var middle := place(Allocation.BALANCED,box)
	if marks and held.is_finite(): draw_line(dot,held,Color(INK,0.35),2.0,true)
	draw_line(middle,dot,Color(MINT,0.6),2.0 if marks else 1.5,true)
	draw_circle(dot,8.0 if marks else 3.6,Color("#101c2a"))
	draw_circle(dot,6.0 if marks else 2.8,MINT)

# Power is a burst that grows, speed one to five arrowheads, range an arrow that lengthens.
static func power_sign(on: CanvasItem, middle: Vector2, radius: float, share: int) -> void:
	var reach := radius*lerpf(0.42,1.0,(share-1)/7.0)
	var star := PackedVector2Array()
	for i in 16: star.append(middle+Vector2.UP.rotated(i*TAU/16.0)*reach*(1.0 if i%2==0 else 0.48))
	on.draw_colored_polygon(star,AXES[0])

static func heads(share: int) -> int:
	return 1+roundi((share-1)*4.0/7.0)

static func speed_width(tall: float, share: int) -> float:
	return ((heads(share)-1)*0.62+0.42)*tall

static func speed_sign(on: CanvasItem, from: Vector2, tall: float, share: int) -> void:
	for i in heads(share):
		var x := from.x+i*tall*0.62
		on.draw_polyline(PackedVector2Array([Vector2(x,from.y-tall*0.5),Vector2(x+tall*0.42,from.y),Vector2(x,from.y+tall*0.5)]),AXES[1],maxf(1.5,tall*0.16),true)

static func range_sign(on: CanvasItem, from: Vector2, longest: float, share: int) -> void:
	var tip := from+Vector2(longest*lerpf(0.25,1.0,(share-1)/7.0),0)
	var barb := clampf(longest*0.09,3.0,6.0)
	on.draw_line(from,tip,AXES[2],2.0,true)
	on.draw_polyline(PackedVector2Array([tip+Vector2(-barb,-barb),tip,tip+Vector2(-barb,barb)]),AXES[2],2.0,true)

static func pieces_sign(on: CanvasItem, middle: Vector2, wide: float, count: int, tint: Color) -> void:
	var across: int = [1,2,3][Allocation.PIECES.find(count)]
	var gap := 1.0 if wide<14.0 else 2.0
	var each := (wide-gap*(across-1))/across
	for x in across:
		for y in across: on.draw_rect(Rect2(middle-Vector2.ONE*wide*0.5+Vector2(x,y)*(each+gap),Vector2.ONE*each),tint)

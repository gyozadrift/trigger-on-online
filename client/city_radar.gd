# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Control

# Draw-only rank-chart adapter. No battle, survey, scene query, or sight feed.
const PANEL := Color("#12242ee6")
const WALL := Color("#506371")
const CHANNEL := Color("#24495e")
const GRID := Color("#67818d55")
const DECK := Color("#767f83")
const BAND_FONT_SIZE := 13
const RIVAL := Color("#f2d59a")
const ORDER := Color("#83e7bd")  # As its flag on the Operator's map.
const Radio = preload("res://shell/operator_radio.gd")
var chart := {}
var origin := Vector2.ZERO
var forward := Vector2.UP
var reach := 0.0
var contacts:Array[Dictionary] = []
var team_color:Color
var previous_grants := []
var squad_mark := Vector2.INF
var operator_mark := Vector2.INF
var guide := PackedVector2Array()
var guess := false
var order := []  # The Operator's order to this fighter: its kind and its place.
var mark_seen := false
var asked := ""  # The key that answers the Operator's request for a scan.

func read_eye(eye:Camera3D, feet:Vector3, radar_range:float, grants:Array, mark:Vector2) -> void:
	var axis := -eye.global_transform.basis.z
	var next_forward := Vector2(axis.x,axis.z).normalized()
	var next_origin := Vector2(feet.x,feet.z)
	if eye.current and visible and next_forward.is_equal_approx(forward) and next_origin==origin and radar_range==reach and previous_grants==grants and mark==squad_mark: return
	squad_mark = mark
	previous_grants = grants.duplicate(true)
	contacts.clear()
	forward = next_forward
	origin = next_origin
	reach = radar_range
	visible = eye.current and origin.is_finite() and forward.is_finite() and not forward.is_zero_approx() and is_finite(reach) and reach>0.0
	if not visible: return
	for grant in grants:
		if not grant is Dictionary or not grant.get("ally") is bool: continue
		var mm:Variant = grant.get("pos_mm")
		if not mm is Array or mm.size()!=2: continue
		if typeof(mm[0]) not in [TYPE_FLOAT,TYPE_INT] or typeof(mm[1]) not in [TYPE_FLOAT,TYPE_INT]: continue
		var pos := Vector2(mm[0],mm[1])/1000.0
		if pos.is_finite() and origin.distance_squared_to(pos)<=reach*reach:
			contacts.append({"pos":pos,"ally":grant.ally,"marked":grant.get("marked",false)==true,"band":str(grant.get("band",""))})
	queue_redraw()

# In a corner, farther off than anything the fighter is about to meet: above the middle it hid who is straight ahead.
func _request_box() -> Rect2:
	return Rect2(6,size.y-30,26,24)

func _plot(point: Vector2) -> Vector2:
	var diff := point - origin
	var right := Vector2(-forward.y, forward.x)
	return size * 0.5 + Vector2(diff.dot(right), -diff.dot(forward)) * size.x / (2.0 * reach)

func _draw_regions(regions: Array, ink: Color) -> void:
	for rect: Rect2 in regions:
		if not rect.has_area() or not rect.grow(reach * 1.5).has_point(origin):
			continue
		draw_rect(rect,ink)

func _draw() -> void:
	if reach<=0.0: return
	draw_rect(Rect2(Vector2.ZERO, size), PANEL)
	var center := size * 0.5
	draw_set_transform(_plot(Vector2.ZERO),atan2(-forward.x,-forward.y),Vector2.ONE*size.x/(2.0*reach))
	var outline:PackedVector2Array = chart.get("outline",PackedVector2Array())
	if outline.is_empty(): _draw_regions(chart.get("water",[]), CHANNEL)
	else:
		draw_colored_polygon(outline,CHANNEL)
		draw_rect(chart.deck,DECK)
	_draw_regions(chart.get("walls",[]), WALL)
	draw_set_transform(Vector2.ZERO,0.0,Vector2.ONE)
	for i in [0.5, 1.0]:
		draw_arc(center, center.x * i, 0, TAU, 48, GRID, 1.0, true)
	if squad_mark.is_finite():
		var mark := _plot(squad_mark)
		draw_arc(mark,8,0,TAU,20,Color("#83ffcc"),1.8,true)
		draw_line(mark+Vector2(-10,0),mark+Vector2(-5,0),Color.WHITE,1.5)
		draw_line(mark+Vector2(5,0),mark+Vector2(10,0),Color.WHITE,1.5)
		# A teammate has this place in sight: an eye over the fighter's own mark.
		if mark_seen:
			var eye := mark+Vector2(0,-14)
			draw_colored_polygon(PackedVector2Array([eye+Vector2(-7,0),eye+Vector2(-3,-4),eye+Vector2(3,-4),eye+Vector2(7,0),eye+Vector2(3,4),eye+Vector2(-3,4)]),Color("#83ffcc"))
			draw_circle(eye,2.2,Color("#0b1824"))
	draw_line(Vector2(center.x,0), Vector2(center.x,size.y), GRID, 1.0, true)
	draw_line(Vector2(0,center.y), Vector2(size.x,center.y), GRID, 1.0, true)
	var segment:=_guide_segment()
	if not segment.is_empty():
		Radio.draw_guide(self,segment[0],segment[-1],0.8,RIVAL if guess else Color.TRANSPARENT)
	for contact: Dictionary in contacts:
		var point := _plot(contact.pos)
		var ink := Color("#0b1824")
		var color: Color = team_color if contact.ally else RIVAL
		if contact.ally:
			draw_circle(point,6.0,ink)
			draw_circle(point,4.5,color)
			draw_circle(point,2.1,ink)
		else:
			var diamond := PackedVector2Array([point+Vector2.UP*6.0,point+Vector2.RIGHT*5.0,
				point+Vector2.DOWN*6.0,point+Vector2.LEFT*5.0])
			draw_colored_polygon(diamond,color)
			diamond.append(diamond[0])
			draw_polyline(diamond,ink,1.6,true)
			if contact.marked:
				draw_arc(point,8.5,0,TAU,32,Color("#fff5bb"),1.5,true)
	if operator_mark.is_finite():
		var where:=_plot(operator_mark)
		draw_arc(where,9.5,0,TAU,32,Color("#ffb970"),2.0,true)
		draw_arc(where,12.0,0,TAU,32,Color("#ffdeb488"),1.0,true)
	if not order.is_empty():
		var flag := _flag()
		draw_circle(flag,10.0,Color("#0b1824"))
		draw_arc(flag,10.0,0,TAU,32,ORDER,1.8,true)
		Radio.draw_icon(self,order[0],flag,0.55,ORDER)
	var arrow := PackedVector2Array([center+Vector2(0,-6), center+Vector2(5,5), center+Vector2(0,3), center+Vector2(-5,5)])
	draw_colored_polygon(arrow, Color.WHITE)
	for label: Dictionary in altitude_labels(segment):
		var bounds: Rect2 = label.bounds
		draw_rect(bounds,Color("#18232cf2"))
		draw_string(ThemeDB.fallback_font,bounds.position+Vector2(2,13),label.band,HORIZONTAL_ALIGNMENT_LEFT,-1,BAND_FONT_SIZE,Color("#ffe6ae"))
	if asked!="":
		var box := _request_box()
		draw_rect(box,Color("#18232cf2"))
		draw_rect(box,Color("#ffb970"),false,2.0)
		draw_string(ThemeDB.fallback_font,box.position+Vector2(0,18),asked,HORIZONTAL_ALIGNMENT_CENTER,box.size.x,17,Color.WHITE)

# Off the radar, the flag stands at its edge.
func _flag() -> Vector2:
	return _plot(order[1]).clamp(Vector2(12,12),size-Vector2(12,12))

func _guide_segment() -> PackedVector2Array:
	if guide.is_empty() or reach<=0.0: return PackedVector2Array()
	var start:=_plot(guide[0])
	var tip:=_plot(guide[1])
	var area:=Rect2(Vector2(5,5),size-Vector2(10,10))
	var line:=PackedVector2Array([start,tip])
	if area.has_point(start) and area.has_point(tip): return line
	var edge:=PackedVector2Array([area.position,Vector2(area.end.x,area.position.y),area.end,Vector2(area.position.x,area.end.y)])
	for segment:PackedVector2Array in Geometry2D.intersect_polyline_with_polygon(line,edge):
		if segment[0].distance_squared_to(start)>segment[-1].distance_squared_to(start): segment.reverse()
		return segment
	return PackedVector2Array()

# Frozen radar.gd::altitude_labels: a return's height band beside its dot, where
# there is room; a change of level is placed before a level one.
func altitude_labels(segment:=_guide_segment()) -> Array[Dictionary]:
	var dots: Array[Vector2] = []
	var occupied: Array[Rect2] = [Rect2(size*0.5-Vector2(6,7),Vector2(12,14))]
	if squad_mark.is_finite(): occupied.append(Rect2(_plot(squad_mark)-Vector2(13,13),Vector2(26,26)))
	if asked!="": occupied.append(_request_box())
	if not order.is_empty(): occupied.append(Rect2(_flag()-Vector2(11,11),Vector2(22,22)))
	if operator_mark.is_finite(): occupied.append(Rect2(_plot(operator_mark)-Vector2(13,13),Vector2(26,26)))
	if not segment.is_empty():
		var tip:Vector2=segment[-1]
		occupied.append(Rect2(tip-Vector2(10,10),Vector2(20,20)))
	var candidates: Array[Dictionary] = []
	for contact: Dictionary in contacts:
		var dot := _plot(contact.pos).round()
		var radius := 9.0 if contact.marked else 6.0
		occupied.append(Rect2(dot-Vector2.ONE*radius,Vector2.ONE*radius*2.0))
		dots.append(dot)
		if contact.band!="": candidates.append({"point":dot,"band":contact.band})
	candidates.sort_custom(func(a,b):
		if (a.band=="FLAT")!=(b.band=="FLAT"): return b.band=="FLAT"
		return a.point<b.point)
	var labels: Array[Dictionary] = []
	for c: Dictionary in candidates:
		var dot: Vector2 = c.point
		if dots.filter(func(p): return dot.distance_squared_to(p)<12.0*12.0).size()>1: continue
		var width := ceilf(ThemeDB.fallback_font.get_string_size(c.band,HORIZONTAL_ALIGNMENT_LEFT,-1,BAND_FONT_SIZE).x)
		var extent := Vector2(width+4,17)
		for offset: Vector2 in [Vector2(8,-8),Vector2(-extent.x-8,-8),Vector2(-extent.x/2,-25),Vector2(-extent.x/2,9),Vector2(15,-8),Vector2(-extent.x-15,-8)]:
			var bounds := Rect2((dot+offset).round(),extent)
			if not Rect2(Vector2.ONE,size-Vector2(2,2)).encloses(bounds): continue
			if occupied.any(func(box): return box.intersects(bounds)): continue
			occupied.append(bounds.grow(3.0))
			labels.append({"bounds":bounds,"band":c.band})
			break
	return labels

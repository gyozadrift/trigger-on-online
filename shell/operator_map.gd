# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Control

signal clicked(kind: String, id: int)
signal context(kind: String, id: int, point: Vector2, screen: Vector2)
signal hover_changed(kind: String, id: int)
signal landed(act: Dictionary)  # What was let go does this: see landing().
signal guided(start: Vector2, tip: Vector2, to: int)
signal rerouted(kind: String, ways: Dictionary)  # Teammate -> the places its order now goes by.
signal preview_changed

const Radio = preload("res://shell/operator_radio.gd")
const DRAG_PIXELS := 13.0
const AREA := Rect2(8,62,1264,584)  # The chart's part of the page. The clock, the radio and the keys lie around it.
# How far the pointer reaches: anyone this close, or farther when no other could be meant.
const TIGHT := 40.0
const REACH := 110.0
const ALLY_REACH := 60.0  # To start on a teammate, which leaves the streets free.
const ARROW_REACH := 26.0
const PAUSE := 0.2        # Resting this long on a teammate adds it to those a held contact goes to, or takes it off.
const FLAG := Vector2(0,-32)   # An order's flag stands over its place.
const FLAG_REACH := 17.0
const STOP_REACH := 13.0
const LINE_REACH := 7.0
const DROP := 32.0        # Letting go this near to somebody means them.
const MISS := 46.0        # Farther than that but this near, it means nothing: neither them nor the ground.
const CLEAR := 24.0       # A line begins this far from a teammate.
const JOINED := 14.0      # A stop let go this close to the next one is taken off.
const MOST_PLACES := 3    # One order's (the server's rank_walk_session.py desk_item).
const REST := 6.0         # A pointer that stays within this many pixels rests.

const BASE := Color("#101f2b")
const LAND := Color("#172b36")
const ROAD := Color("#2a424e")
const WATER := Color("#285569")
const GRID := Color("#83acb622")
const INK := Color("#e6f0eb")
const MUTED := Color("#a4b9bd")
const ALLY := Color("#83e7bd")
const RADAR := Color("#f1c983")
const SIGHT := Color("#f79883")
const LOST := Color("#abb7bc")
const STRANGER := Color("#dfe8ee")  # A contact of a squad that nobody knows yet.
const GOLD := Color("#ffd65c")      # The captain in the field.
const RIM := Color("#36525f")
const TAG_FONT_SIZE := 16
const SOURCES := {"radar":"Radar","visual":"Sight","last_seen":"Last seen","mark":"Mark","activity":"Activity","shot":"Shot"}
const KEYS := ["A","B","C","D","E","F"]
# How long each sign stays, in seconds.
const SIGNS := {"sent":0.5,"beat":0.5,"turned":0.6,"facing":0.6,"busy":0.45,"known":0.5,"seen":0.8,"nothing":0.9,"lost":0.9,"hit":0.35,"struck":0.9,
	"covered":0.5,"assist":0.9,"crowd":0.9,"out":1.1,"fallen":0.6,"scan":1.0,"crossfire":0.7}
const HAZE := 12  # How many steps it fades in.
var bounds := Rect2()
var terrain := Node2D.new()
var traversed_cells:Array=[]
const PASSAGE := Color("#70bbb1")
var blocks: Array = []
var covered_ground: Array[Rect2] = []
var roads: Array = []
var street_lines: Array = []
var water_outline:=PackedVector2Array()
var lawns: Array = []
var landmarks := {}
var water: Array = []
var allies: Array = []
var contacts: Array = []
var inspect_only := false
var squads := {}  # Contact -> the color of its squad.
var crest: Callable  # Contact -> the emblem of its squad, or null.
var rally := Vector2.INF
var signs: RefCounted  # operator_signs.gd
var assessed_labels := {}
var recipient := -1
var pinned := -1  # The contact that the buttons are for, once clicked.
var observed_now := 0.0
var camera_center := Vector2.ZERO
var zoom := 1.0
var mono: Font
var hover := {"kind":"","id":-1}
var pointer := Vector2(-100,-100)
var drag := {}    # What a held button has: kind (contact, ally, all, map, arrow, flag or line), id, from, button, start, moved.
                  # A flag or a line also has the place of its order that it holds (stop) and the orders as they were (rows).
                  # A contact also has the teammates it paused on (passed), an ally taken by its card that card.
var docks: Array = []  # Where else a contact can be dropped: {kind (ally or all), id, rect}, the keys under the map.
var panning := false
var markers := {}
var effects: Array[Dictionary] = []
var beat := 0.0   # How many calls in a row were on the beat, 0 to 1: the map's edge glows with it.
var still := DisplayServer.accessibility_should_reduce_animation()==1
var _glow := 0.0
var _alarm := 0.0
var _time := 0.0
var _spots := {}  # Where each symbol is drawn, on its way to its latest place, and which way it faces.

func _ready() -> void:
	clip_contents=true
	mouse_filter=Control.MOUSE_FILTER_STOP
	texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS  # An emblem is drawn far smaller than it is.
	terrain.show_behind_parent=true
	add_child(terrain)
	terrain.draw.connect(_draw_terrain)
	resized.connect(_redraw_map)
	mouse_exited.connect(func():
		if not drag.is_empty(): return
		pointer=Vector2(-100,-100)
		_set_hover({"kind":"","id":-1}))
	visibility_changed.connect(func():
		if not is_visible_in_tree(): reset_gesture())

func configure(plan:Dictionary, font:Font) -> void:
	mono=font
	for key:String in ["bounds","blocks","covered_ground","roads","street_lines","water_outline","lawns","landmarks","water"]:
		set(key,plan[key])
	camera_center=bounds.get_center()
	_redraw_map()

func _redraw_map() -> void:
	terrain.queue_redraw()
	project_markers()

func _scale() -> float:
	return minf((AREA.size.x-54)/maxf(bounds.size.x,1),(AREA.size.y-32)/maxf(bounds.size.y,1))*zoom

func plot(point:Vector2) -> Vector2:
	return AREA.get_center()+(point-camera_center)*_scale()

func grid_reference(point:Vector2) -> String:
	var cell:Vector2=(point-bounds.position)/bounds.size*6.0
	return KEYS[clampi(floori(cell.x),0,5)]+str(clampi(floori(cell.y),0,5)+1)

func world_at(point:Vector2) -> Vector2:
	return camera_center+(point-AREA.get_center())/_scale()

func _screen_rect(rect:Rect2) -> Rect2:
	return Rect2(plot(rect.position),rect.size*_scale())

func _draw_terrain() -> void:
	terrain.draw_rect(Rect2(Vector2.ZERO,size),BASE)
	if not bounds.has_area(): return
	var field:=_screen_rect(bounds)
	terrain.draw_rect(field,LAND)
	for lawn:Rect2 in lawns:
		terrain.draw_rect(_screen_rect(lawn),Color("#285045"))
	for floor_rect:Rect2 in covered_ground:
		terrain.draw_rect(_screen_rect(floor_rect),Color("#223441"))
	for road:Rect2 in roads:
		var inside:=road.intersection(bounds)
		if inside.has_area(): terrain.draw_rect(_screen_rect(inside),ROAD)
	for street:Array in street_lines:
		var points:=PackedVector2Array()
		for point:Vector2 in street[0]: points.append(plot(point))
		terrain.draw_polyline(points,ROAD,maxf(1.0,street[1]*_scale()),true)
	if water_outline.is_empty():
		for rect:Rect2 in water: terrain.draw_rect(_screen_rect(rect),WATER)
	else:
		var river:=PackedVector2Array()
		for point:Vector2 in water_outline: river.append(plot(point))
		terrain.draw_colored_polygon(river,WATER)
	for entry:Array in blocks:
		if entry[0] is Vector2:
			terrain.draw_circle(plot(entry[0]),maxf(1.3,1.1*_scale()),entry[1])
		else:
			terrain.draw_rect(_screen_rect(entry[0]),entry[1])
	for cell:Vector2i in traversed_cells:
		terrain.draw_rect(_screen_rect(Rect2(Vector2(cell)-Vector2.ONE*0.5,Vector2.ONE)),PASSAGE)
	# Six grid columns and rows give calls usable references on any field.
	for i in range(1,6):
		var frac:=i/6.0
		var v:Vector2=field.position+field.size*frac
		terrain.draw_line(Vector2(v.x,field.position.y),Vector2(v.x,field.end.y),GRID,1)
		terrain.draw_line(Vector2(field.position.x,v.y),Vector2(field.end.x,v.y),GRID,1)
	terrain.draw_rect(field,Color("#74998f"),false,1)
	if mono:
		for i in 6:
			var pc:=field.position+field.size*((i+0.50)/6.0)
			terrain.draw_string(mono,Vector2(pc.x-4,field.position.y-3),KEYS[i],HORIZONTAL_ALIGNMENT_LEFT,-1,12,MUTED)
			terrain.draw_string(mono,Vector2(field.position.x-13,pc.y+4),str(i+1),HORIZONTAL_ALIGNMENT_LEFT,-1,12,MUTED)
		var corner:=AREA.position+Vector2(14,AREA.size.y-40)
		terrain.draw_string(mono,corner+Vector2(-5,-5),"N",HORIZONTAL_ALIGNMENT_LEFT,-1,14,MUTED)
		terrain.draw_line(corner,corner+Vector2(0,17),MUTED,1.5)
		terrain.draw_line(corner,corner+Vector2(-4,6),MUTED,1.5)
		terrain.draw_line(corner,corner+Vector2(4,6),MUTED,1.5)

func source_name(key:String) -> String:
	return tr(SOURCES.get(key,key.capitalize()))

func reading_name(c:Dictionary) -> String:
	if c.source=="last_seen": return tr("Last %s")%source_name(c.last_source).to_lower()
	return source_name(c.source)

func _contact_color(contact:Dictionary) -> Color:
	return squads.get(contact.id,LOST if contact.source=="last_seen" else STRANGER)

# Separate symbols that overlap on a two-dimensional chart. A leader points
# back to the reported ground position. The pointer takes the visible symbol.
func project_markers() -> void:
	markers.clear()
	var kept := {}
	for ally:Dictionary in allies:
		if ally.alive: _place_marker("ally",ally,kept)
	for current in [true,false]:
		for c:Dictionary in contacts:
			if c.current==current: _place_marker("contact",c,kept)
	_spots=kept
	queue_redraw()

func _place_marker(kind:String,row:Dictionary,kept:Dictionary) -> void:
	var key:=Vector2i(0 if kind=="ally" else 1,row.id)
	kept[key]=_spots.get(key,[row.pos,row.get("facing",Vector2.ZERO)])
	var anchor:=plot(kept[key][0])
	var candidate:=anchor
	for i in 55:
		if i>0:
			var spoke:=posmod(i-1,8)
			var ring:=1+floori((i-1)/8.0)
			candidate=anchor+Vector2.RIGHT.rotated(spoke*TAU/8+ring*0.30)*26.0*ring
		if markers.values().all(func(p): return candidate.distance_squared_to(p)>=24.0*24.0): break
	markers[key]=candidate

func marker(kind:String,id:int) -> Vector2:
	return markers.get(Vector2i(0 if kind=="ally" else 1,id),Vector2.INF)

# The place its symbol stands for just now, between two pages.
func spot(kind:String,id:int) -> Vector2:
	return _spots[Vector2i(0 if kind=="ally" else 1,id)][0]

func _row(kind:String,id:int) -> Dictionary:
	for row:Dictionary in (allies if kind=="ally" else contacts):
		if row.id==id and row.get("alive",true): return row
	return {}

func _process(dt:float) -> void:
	if not is_visible_in_tree(): return
	_time+=dt
	for kind:String in ["ally","contact"]:
		for row:Dictionary in (allies if kind=="ally" else contacts):
			var key:=Vector2i(0 if kind=="ally" else 1,row.id)
			if not _spots.has(key): continue
			# A radar return jumps between squares; let it glide.
			var follow:=1.0-pow(0.08 if row.get("source","")=="radar" else 0.0005,dt)
			var spot_:Array=_spots[key]
			var facing:Vector2=row.get("facing",Vector2.ZERO)
			_spots[key]=[spot_[0].lerp(row.pos,follow),facing if facing.is_zero_approx() or spot_[1].is_zero_approx() else Vector2.from_angle(lerp_angle(spot_[1].angle(),facing.angle(),follow))]
	effects=effects.filter(func(e): return _time-e.start<SIGNS[e.kind])
	_glow=lerpf(_glow,beat,minf(1.0,dt*4.0))
	_alarm=maxf(0.0,_alarm-dt)
	project_markers()
	if drag.get("kind","") in ["contact","ally"] and _row(drag.kind,drag.id).is_empty(): reset_gesture()
	if drag.get("kind","")=="contact" and drag.moved: _pause(dt)
	if drag.get("kind","") in ["flag","line"] and _bent().is_empty(): reset_gesture()  # They are past it, or have no such order any more.
	# A pointer that rests keeps what it took hold of, wherever that goes.
	if drag.is_empty() and (hover.kind not in ["contact","ally"] or _row(hover.kind,hover.id).is_empty()): _set_hover(pick(pointer))

func show_sign(sign_:Dictionary) -> void:
	if not SIGNS.has(sign_.kind): return
	effects.append(sign_.merged({"start":_time}))
	if sign_.kind=="out" and not still: _alarm=0.5

func _chart_label(caption:String,point:Vector2,tint:Color,used:Array[Rect2],landmark:bool) -> void:
	var width:=mono.get_string_size(caption,HORIZONTAL_ALIGNMENT_LEFT,-1,TAG_FONT_SIZE).x+8
	var height:=ceilf(mono.get_height(TAG_FONT_SIZE))+3
	var gap:=11.0 if landmark else 20.0
	var left:=-width-gap
	var top:=-height-3
	var offsets: Array[Vector2]=[Vector2(gap,top),Vector2(gap,3),Vector2(left,top),Vector2(left,3)]
	var above:=Vector2(-width/2,-height-gap-1)
	var below:=Vector2(-width/2,gap+1)
	if landmark:
		offsets.push_front(below)
		offsets.push_front(above)
	else:
		offsets.append(above)
		offsets.append(below)
	for offset:Vector2 in offsets:
		var box:=Rect2((point+offset).round(),Vector2(width,height))
		if not AREA.encloses(box) or used.any(func(existing): return box.intersects(existing)): continue
		draw_rect(box,Color("#142832f5") if landmark else Color("#10202bf2"))
		draw_string(mono,box.position+Vector2(4,mono.get_ascent(TAG_FONT_SIZE)+1),caption,HORIZONTAL_ALIGNMENT_LEFT,-1,TAG_FONT_SIZE,tint)
		used.append(box.grow(1))
		return

func _draw_arrow(start:Vector2,tip:Vector2,used:Array[Rect2],scale:float,guess:=Color.TRANSPARENT) -> void:
	Radio.draw_guide(self,start,tip,scale,guess)
	# Keep labels away from the shaft as well as the arrowhead.
	var steps:=maxi(1,ceili(start.distance_to(tip)/16.0))
	for i in range(steps+1):
		var p:=start.lerp(tip,float(i)/steps)
		used.append(Rect2(p-Vector2(8,8),Vector2(16,16)))

func _draw_guides(used:Array[Rect2]) -> void:
	# The server replaces each member's arrow independently. Draw a
	# broadcast just once, including when a later call splits the group.
	var groups := {}
	var guesses := {}
	for ally:Dictionary in allies:
		if not ally.has("guide"): continue
		var line:PackedVector2Array=ally.guide
		if ally.get("guess",false): guesses[line]=true
		if not groups.has(line): groups[line]=PackedStringArray()
		groups[line].append(str(ally.member+1))
	for line:PackedVector2Array in groups:
		var tip:=plot(line[1])
		if guesses.has(line):
			_draw_arrow(plot(line[0]),tip,used,1.0,_guess_color(line[0]))
			continue
		_draw_arrow(plot(line[0]),tip,used,1.0)
		_chart_label("·".join(groups[line]),tip,Radio.GUIDE,used,false)
	if guiding() and valid_tip():
		_draw_arrow(plot(drag.from),pointer,used,1.1)

# The color of the contact that an arrow for where it is going began at.
func _guess_color(from:Vector2) -> Color:
	var near:=contacts.filter(func(c): return c.pos.distance_to(from)<=signs.SAME)
	near.sort_custom(func(a,b): return a.pos.distance_squared_to(from)<b.pos.distance_squared_to(from))
	return STRANGER if near.is_empty() else _contact_color(near[0])

func _path(points:Array, tint:Color, width:float, origin:=Vector2.ZERO, turn:=0.0) -> void:
	var line:=PackedVector2Array()
	for p:Vector2 in points: line.append(origin+p.rotated(turn))
	draw_polyline(line,tint,width,true)

func _brackets(at:Vector2, reach:float, arm:float, tint:Color, width:float) -> void:
	for corner:Vector2 in [Vector2(1,1),Vector2(-1,1),Vector2(1,-1),Vector2(-1,-1)]:
		_path([corner*Vector2(reach,reach-arm),corner*reach,corner*Vector2(reach-arm,reach)],tint,width,at)

func _cross(at:Vector2, reach:float, tint:Color, width:float) -> void:
	_path([Vector2(-reach,-reach),Vector2(reach,reach)],tint,width,at)
	_path([Vector2(reach,-reach),Vector2(-reach,reach)],tint,width,at)

# What somebody saw it hold, or what the Operator tagged it as.
func _weapon_sign(contact:Dictionary, at:Vector2, tint:Color) -> void:
	if signs.sniper(contact):
		draw_arc(at,5,0,TAU,16,tint,1.6,true)
		draw_line(at-Vector2(8,0),at+Vector2(8,0),tint,1.4,true)
		draw_line(at-Vector2(0,8),at+Vector2(0,8),tint,1.4,true)
	elif contact.weapon=="Blade" or contact.assessment in ["attacker","blade"]:
		_path([Vector2(-5,5),Vector2(6,-6)],tint,2.6,at)
		_path([Vector2(-5,0),Vector2(0,5)],tint,2.2,at)
	elif not contact.weapon.is_empty():
		for i in 3: draw_circle(at+Vector2(5*(i-1),0),2.1,tint)

# Filled while somebody sees it, an outline on radar, a broken one once it is lost.
static func gem(on:CanvasItem, at:Vector2, reach:float, edge:Color, fill:Color, whole:bool, width:float) -> void:
	var shape:=PackedVector2Array([at+Vector2(0,-reach),at+Vector2(reach,0),at+Vector2(0,reach),at+Vector2(-reach,0)])
	on.draw_colored_polygon(shape,fill)
	shape.append(shape[0])
	if whole: on.draw_polyline(shape,edge,width,true)
	else:
		for i in 4: on.draw_dashed_line(shape[i],shape[i+1],edge,2.0,reach*0.29)

func _draw_contact(contact:Dictionary) -> void:
	var at:=marker("contact",contact.id)
	var tint:=_contact_color(contact)
	var ready:bool=not inspect_only and signs.ready(contact,observed_now)
	var age:float=observed_now-contact.observed_at
	var fade:=1.0 if ready else clampf(1.1-age/9.0,0.2,1.0)
	var reach:=14.0*(1.3 if ready else 1.0)
	if not still: reach*=1.0+0.7*maxf(0.0,1.0-(observed_now-signs.born.get(contact.id,-1.0))*4.0)
	var solid:bool=ready or contact.source in ["visual","mark"]
	gem(self,at,reach,Color(tint,fade),INK if ready else Color(tint if solid else BASE,fade),contact.current or ready,4.0 if ready else 2.5)
	if contact.source in ["activity","shot"]: draw_arc(at,reach+4.0,0,TAU,24,Color(tint,fade),1.2,true)
	_weapon_sign(contact,at,Color(BASE if solid else tint,fade))
	if pinned==contact.id: draw_arc(at,reach+8.0,0,TAU,28,ALLY,2.2,true)

# The emblem of the squad pointed at, beside its contact.
func _draw_crest() -> void:
	if not drag.is_empty() or hover.kind!="contact" or not crest.is_valid(): return
	var emblem:Texture2D=crest.call(hover.id)
	if not emblem: return
	var at:=marker("contact",hover.id)
	var box:=Rect2(at+Vector2(34,-104),Vector2(66,86))
	if box.end.x>AREA.end.x: box.position.x=at.x-34-box.size.x
	if box.position.y<AREA.position.y: box.position.y=at.y+18
	draw_rect(box,Color(BASE,0.94))
	draw_rect(box,squads.get(hover.id,INK),false,2.0)
	draw_texture_rect(emblem,Rect2(box.position+Vector2(6,6),box.size-Vector2(12,12)),false)

func _draw_ally(ally:Dictionary, target:Dictionary) -> void:
	var at:=marker("ally",ally.id)
	var fraction:=clampf(float(ally.trion)/maxf(0.0001,ally.max_trion),0,1)
	var low:bool=ally.leaking or fraction<0.35
	var hurt:bool=ally.has("struck") and observed_now-ally.struck[0]<0.8
	if low:
		for i in 5:
			var k:=(i+0.5)/5.0 if still else fposmod(_time/0.9+i/5.0,1.0)
			draw_circle(at+Vector2(sin(i*7.0+k*5.0)*12.0,-14.0-k*34.0),3.0*(1.0-k)+1.0,Color(ALLY,(1.0-k)*0.9))
	var facing:Vector2=_spots[Vector2i(0,ally.id)][1]
	if not facing.is_zero_approx():
		var wing:=facing.orthogonal()*7.0
		draw_colored_polygon(PackedVector2Array([at+facing*17.0+wing,at+facing*26.0,at+facing*17.0-wing]),ALLY)
	var state:String="" if target.is_empty() else signs.state(ally,target,observed_now)
	draw_circle(at,16,Color("#2f7a61") if state=="free" else BASE)
	draw_arc(at,16,0,TAU,40,RIM,4,true)
	if fraction>0.0: draw_arc(at,16,-PI/2,-PI/2+TAU*fraction,40,SIGHT if low or hurt else ALLY,4,true)
	draw_string(mono,at+Vector2(-5,6),str(ally.member+1),HORIZONTAL_ALIGNMENT_LEFT,-1,18,INK)
	if ally.get("role","")!="":
		draw_circle(at+Vector2(15,14),10.5,BASE)
		draw_arc(at+Vector2(15,14),10.5,0,TAU,24,RIM,1.5,true)
		Radio.draw_role(self,ally.role,at+Vector2(15,14),0.68,ALLY)
	if ally.get("order",{}).get("aside","")=="danger":
		draw_circle(at+Vector2(-15,14),10.5,BASE)
		Radio.draw_icon(self,"danger",at+Vector2(-15,14),0.8,RADAR)
	if ally.id==recipient: draw_arc(at,21,0,TAU,40,INK,1.6,true)
	if signs.fighting(ally,observed_now): _cross(at+Vector2(0,-28),7.0 if still else 7.0+sin(_time*14.0)*0.8,RADAR,3)
	match state:
		"knows": _path([Vector2(13,-17),Vector2(18,-12),Vector2(27,-24)],MUTED,3.5,at)
		"closer":
			_path([Vector2(32,-8),Vector2(43,0),Vector2(32,8)],SIGHT,5,at,(signs.watching(ally,observed_now).pos-ally.pos).angle())

# Shape and motion tell each sign apart. With reduced motion only its shape stays, for as long.
func _draw_sign(sign_:Dictionary) -> void:
	var k:float=(_time-sign_.start)/SIGNS[sign_.kind]
	var move:=0.5 if still else k
	var fade:=1.0 if still else 1.0-k
	var at:=plot(sign_.pos) if sign_.has("pos") else Vector2.ZERO
	if sign_.has("ally") and not sign_.has("pos"):
		at=marker("ally",sign_.ally)
		if not at.is_finite(): return
	match sign_.kind:
		"sent": draw_circle(at,14.0+20.0*sqrt(move),Color(ALLY,0.6*fade))
		"beat":
			draw_circle(at,14.0+34.0*sqrt(move),Color(ALLY,0.6*fade))
			draw_circle(at,14.0+18.0*sqrt(move),Color(INK,0.7*fade))
		"turned","facing":
			var turn:float=_spots[Vector2i(0,sign_.ally)][1].angle()
			for i in (3 if sign_.kind=="turned" else 2):
				_path([Vector2(0,-9),Vector2(8,0),Vector2(0,9)],Color(INK if sign_.kind=="turned" else ALLY,fade*(1.0-i*0.2)),4,at+Vector2.from_angle(turn)*(26.0+i*13.0+move*26.0),turn)
		"busy": _cross(at+Vector2(0,-28),7.0*(1.0+0.7*(1.0-move)),RADAR,5)
		"known": _path([Vector2(13,-17),Vector2(18,-12),Vector2(27,-24)],Color(MUTED,fade),3.5,at)
		"seen":
			var ally:=marker("ally",sign_.ally)
			if ally.is_finite(): draw_line(ally,at,Color(ALLY,0.8*fade),4,true)
			_brackets(at,18.0+(0.0 if still else 34.0*pow(1.0-minf(k*3.0,1.0),2)),9,Color(ALLY,minf(1.0,fade*3.0)),3.5)
		"nothing","lost": _cross(at,8,Color(LOST,fade),3)
		"hit":
			for i in 4: _path([Vector2(16.0+14.0*move,0),Vector2(24.0+14.0*move,0)],Color(ALLY,fade),3,at,PI/4+i*TAU/4)
		"struck": draw_arc(at,27,sign_.toward.angle()-0.5,sign_.toward.angle()+0.5,12,Color(SIGHT,fade),9,true)
		"covered":
			_path([Vector2(22,-22),Vector2(32,-11),Vector2(32,11),Vector2(22,22)],Color(ALLY,fade),5,at,sign_.toward.angle())
		"assist":
			for i in 8: _path([Vector2(20.0+16.0*sqrt(move),0),Vector2(30.0+16.0*sqrt(move),0)],Color(ALLY,fade),4,at,i*TAU/8)
		"crowd":
			var ring:=40.0-10.0*(1.0 if still else minf(1.0,k*3.0))
			for i in 8: _path([Vector2(ring+11.0,0),Vector2(ring,0)],Color(SIGHT,fade),5,at,i*TAU/8)
		"out":
			draw_line(at,at-Vector2(0,(1.0 if still else minf(1.0,k*2.0))*size.y),Color(INK,fade),14.0*(1.0-move)+1.0,true)
			draw_circle(at,14.0+84.0*sqrt(move),Color(SIGHT,0.5*fade))
		"fallen":
			for i in 10: _path([Vector2(18.0+50.0*sqrt(move),0),Vector2(33.0+50.0*sqrt(move),0)],Color(ALLY,fade),5,at,i*TAU/10)
		"scan": draw_arc(at,20.0+move*240.0,0,TAU,64,Color(RADAR,fade),4,true)
		"crossfire":
			for id:int in sign_.allies:
				var from:=marker("ally",id)
				if from.is_finite(): draw_line(from.move_toward(at,20.0),at,Color(INK,fade),4,true)
			gem(self,at,22.0,Color(INK,fade),Color(INK,0.15*fade),true,3.5)

# Of the contact pointed at: dots where it was observed, and for a lost one a haze over where it can be by now.
# The haze has no edge, as it is no more than a guess: roofs, jumps and broken walls make other ways.
func _draw_movement() -> void:
	var contact:=_row("contact",hover.id if hover.kind=="contact" else (pinned if hover.kind=="" else -1))
	if contact.is_empty(): return
	var far:float=signs.strayed(contact,observed_now)*_scale()
	if far>0.0:
		var field:=_screen_rect(bounds)
		var ground:=PackedVector2Array([field.position,Vector2(field.end.x,field.position.y),field.end,Vector2(field.position.x,field.end.y)])
		for i in HAZE:
			var ring:=PackedVector2Array()
			for k in 40: ring.append(plot(contact.pos)+Vector2.from_angle(k*TAU/40)*far*(i+1.0)/HAZE)
			for part:PackedVector2Array in Geometry2D.intersect_polygons(ring,ground): draw_colored_polygon(part,Color(LOST,0.06*(1.0-i/float(HAZE))))
	for mark:Array in signs.paths.get(contact.id,[]):
		draw_circle(plot(mark[1]),3.0,Color(_contact_color(contact),clampf(1.0-(observed_now-mark[0])/signs.PATH_FOR,0.25,1.0)))

# A contact that the view has moved off: which way it is.
func _draw_beyond(at:Vector2, tint:Color) -> void:
	var edge:=at.clamp(AREA.position+Vector2(10,10),AREA.end-Vector2(10,10))
	var way:=(at-edge).normalized()
	draw_colored_polygon(PackedVector2Array([edge+way*8.0,edge+way.orthogonal()*7.0-way*5.0,edge-way.orthogonal()*7.0-way*5.0]),tint)

func _draw_pointer() -> void:
	if drag.get("kind","") in ["contact","ally","all"] and not inspect_only:
		# Whom the button holds, and what letting go now would do.
		var froms:Array=[marker(drag.kind,drag.id)] if drag.kind!="all" else _near("ally",0.0).map(func(row): return row.at)
		var act:=landing()
		var to:=targets()
		for middle:Vector2 in froms:
			_brackets(middle,27,13,INK,2.5)
			var from:=middle.move_toward(pointer,20.0)
			for end:Dictionary in to:
				var dock:=_dock_under(pointer)
				if not dock.is_empty() and dock.id==end.id: draw_line(from,Vector2(dock.rect.get_center().x,AREA.end.y),INK,5,true)
				elif end.kind!="all":
					var added:bool=end.id in drag.get("passed",[])
					draw_line(from,marker(end.kind,end.id),ALLY if added else INK,3 if added else 5,true)
			match act.get("act",""):
				"go": draw_dashed_line(from,pointer,INK,2.5,6)
				"join": draw_line(from,act.at,INK,4,true)
				"guess": Radio.draw_guide(self,from,pointer,1.2,_contact_color(_row("contact",drag.id)))
				_:
					if drag.moved and _onto(pointer).is_empty(): draw_dashed_line(from,pointer,MUTED,2,7)
		for end:Dictionary in to:
			if end.kind!="all" and _dock_under(pointer).is_empty(): _brackets(marker(end.kind,end.id),27,13,ALLY if end.id in drag.get("passed",[]) else INK,4)
		match act.get("act",""):
			"go": _draw_flag(pointer,pointer+FLAG,_going(),INK,true)
			"join": _brackets(act.at,24,11,INK,4)
			"cover": Radio.draw_icon(self,"cover",marker("ally",act.id)+Vector2(0,-40),1.0,INK)
		if drag.get("over",-1)>=0 and not drag.done and drag.get("rest",0.0)>0.0:
			draw_arc(marker("ally",drag.over),23,-PI/2,-PI/2+TAU*minf(1.0,drag.rest/PAUSE),32,INK,3,true)
	elif drag.is_empty() and hover.kind in ["contact","ally"]: _brackets(marker(hover.kind,hover.id),26,12,INK,2.5)
	elif drag.is_empty() and hover.kind=="map": _brackets(pointer,9,5,MUTED,2)
	elif drag.is_empty() and hover.kind=="line":
		# The stop that a drag from here would make.
		draw_circle(pointer,7,BASE)
		draw_arc(pointer,7,0,TAU,24,INK,2,true)
		draw_line(pointer-Vector2(3.5,0),pointer+Vector2(3.5,0),INK,2)
		draw_line(pointer-Vector2(0,3.5),pointer+Vector2(0,3.5),INK,2)

func _draw() -> void:
	if not bounds.has_area() or not mono: return
	_draw_movement()
	_draw_orders()
	var used: Array[Rect2]=[]
	var field:=_screen_rect(bounds)
	for i in 6:
		var cell:=field.position+field.size*((i+0.5)/6.0)
		used.append(Rect2(field.position.x-15,cell.y-8,12,16))
		used.append(Rect2(cell.x-6,field.position.y-16,12,15))
	for key:Vector2i in markers:
		var screen:Vector2=markers[key]
		var ground:=plot(_spots[key][0])
		if screen.distance_to(ground)>1.0: draw_line(ground,screen,MUTED,1.0,true)
		used.append(Rect2(screen-Vector2(18,18),Vector2(36,36)))
	for row:Dictionary in orders(): used.append(Rect2(_flag(row.way[-1])-Vector2(16,16),Vector2(32,32)))
	if rally.is_finite():
		# It is the captain's own, so the pointer doesn't take it.
		var star:=plot(rally)
		draw_circle(star,15.0,BASE)
		draw_arc(star,15.0,0,TAU,32,GOLD,2.5,true)
		Radio.draw_icon(self,"rally",star,1.1,GOLD)
		used.append(Rect2(star-Vector2(16,16),Vector2(32,32)))
	_draw_guides(used)
	for label:String in landmarks:
		_chart_label(tr(label),plot(landmarks[label]),Color("#ccdbd2"),used,true)
	for effect:Dictionary in effects:
		if effect.kind in ["sent","beat","fallen","scan"]: _draw_sign(effect)
	# The report each teammate still has on its radar.
	for ally:Dictionary in allies:
		if not ally.alive: continue
		var report:Dictionary=signs.watching(ally,observed_now)
		if report.is_empty(): continue
		var there:=marker("contact",report.id)
		draw_dashed_line(marker("ally",ally.id),there if there.is_finite() else plot(report.pos),Color(INK,clampf((report.at+signs.REPORT-observed_now)/signs.REPORT,0.15,1.0)),2.5,7)
	for contact:Dictionary in contacts:
		var point:=marker("contact",contact.id)
		if not AREA.has_point(point):
			_draw_beyond(point,_contact_color(contact))
			continue
		_draw_contact(contact)
		if assessed_labels.has(contact.id): _chart_label(assessed_labels[contact.id],point,_contact_color(contact),used,false)
	for ally:Dictionary in allies:
		if not ally.alive: continue
		if AREA.has_point(marker("ally",ally.id)): _draw_ally(ally,_row("contact",hover.id) if hover.kind=="contact" else {})
		else: _draw_beyond(marker("ally",ally.id),ALLY)
	for effect:Dictionary in effects:
		if effect.kind not in ["sent","beat","fallen","scan"]: _draw_sign(effect)
	_draw_pointer()
	_draw_crest()
	if _glow>0.02:
		var pulse:=0.75 if still else 0.7+0.3*cos(_time*TAU)
		draw_rect(field.intersection(AREA),Color(ALLY,_glow*pulse),false,3.0+7.0*_glow)
	if _alarm>0.0: draw_rect(AREA,Color(SIGHT,_alarm*0.6))

# --- The orders that the squad has ---

# Those who go to the same places by the same order, once: {kind, way (the places still ahead), ids, start}.
func orders() -> Array:
	var rows:=[]
	for ally:Dictionary in allies:
		var order:Dictionary=ally.get("order",{})
		if not ally.alive or order.is_empty(): continue
		var way:Array=order.get("route",[]).slice(order.get("leg",0))
		# What to keep away from, and whom to cover, is not where they go.
		if way.is_empty() or order.order_kind in ["avoid","cover"]: way=[order.pos]
		var same:=rows.filter(func(row): return row.kind==order.order_kind and row.way==way)
		if same.is_empty(): rows.append({"kind":order.order_kind,"way":way,"ids":[ally.id]})
		else: same[0].ids.append(ally.id)
	return rows

func _flag(place:Vector2) -> Vector2:
	var at:=plot(place)
	return at+FLAG if at.y+FLAG.y-FLAG_REACH>AREA.position.y else at-FLAG

# The flag or the stop under the pointer, and how far off, or {}.
func _sign_at(at:Vector2) -> Dictionary:
	var found:={}
	if inspect_only or not AREA.has_point(at): return found
	for row:Dictionary in orders():
		if row.kind=="cover": continue
		for i in row.way.size():
			var last:bool=i==row.way.size()-1
			var gap:=(_flag(row.way[i]) if last else plot(row.way[i])).distance_to(at)
			if gap<=(FLAG_REACH if last else STOP_REACH) and gap<found.get("gap",INF): found={"kind":"flag","id":row.ids[0],"stop":i,"gap":gap}
	return found

# The line under the pointer that can take one more stop, before the place it leads to.
func _line_at(at:Vector2) -> Dictionary:
	if inspect_only or not AREA.has_point(at): return {}
	for row:Dictionary in orders():
		if row.kind not in ["move","regroup","withdraw"] or row.way.size()>=MOST_PLACES: continue
		for id:int in row.ids:
			var from:=plot(spot("ally",id))
			for i in row.way.size():
				var to:=plot(row.way[i])
				if Geometry2D.get_closest_point_to_segment(at,from,to).distance_to(at)<=LINE_REACH: return {"kind":"line","id":id,"stop":i}
				from=to
	return {}

# Back where it was taken, a flag or a line stays as it was.
func rerouting() -> bool:
	return drag.get("kind","") in ["flag","line"] and drag.moved and drag.start.distance_to(pointer)>=CLEAR

# The orders as they would be if the button let go here: all that go by the held place move with it.
func _bent() -> Array:
	var rows:=[]
	var place:=world_at(pointer)
	for row:Dictionary in orders():
		# Counted from the end: they may have passed a stop since, and the server moves a place to the nearest street.
		var i:int=row.way.size()-drag.left.get(row.ids[0],MOST_PLACES+1)
		if row.kind!=drag.order or i<0: continue
		var way:Array=row.way.duplicate()
		if drag.kind=="line": way.insert(i,place)
		else: way[i]=place
		var joined_:=func(k:int) -> bool: return k>=0 and k<way.size()-1 and plot(way[k]).distance_to(plot(way[k+1]))<JOINED
		if i==way.size()-1:
			if joined_.call(i-1): way.remove_at(i-1)
		elif joined_.call(i) or joined_.call(i-1): way.remove_at(i)
		rows.append({"kind":row.kind,"way":way,"ids":row.ids})
	return rows

func _reroute() -> void:
	if not AREA.has_point(pointer) or not bounds.has_point(world_at(pointer)): return  # Off the map is the way out.
	var ways:={}
	for row:Dictionary in _bent():
		for id:int in row.ids:
			ways[id]=PackedVector2Array(row.way)
			# Until the next page shows where the server sends them.
			_row("ally",id).order.merge({"pos":row.way[-1],"route":row.way,"leg":0},true)
	if not ways.is_empty(): rerouted.emit(drag.order,ways)

func _draw_orders() -> void:
	var held:=rerouting() and _dock_under(pointer).is_empty()
	var bent:=_bent() if held else []
	for row:Dictionary in orders():
		var now_:=bent.filter(func(other): return other.ids==row.ids)
		var moving:bool=not now_.is_empty()
		if moving: row=now_[0]
		for id:int in row.ids:
			# One that sees to itself first, or that the captain called, goes there later.
			var tint:=INK if moving else Color(ALLY,0.6 if _row("ally",id).order.get("aside","")=="" else 0.2)
			var from:=plot(spot("ally",id))
			for place:Vector2 in (row.way if row.kind!="avoid" else _row("ally",id).order.get("route",[])):
				if not from.is_equal_approx(plot(place)): draw_dashed_line(from,plot(place),tint,2.5 if moving else 1.8,6.0)
				from=plot(place)
		if row.kind=="cover": continue
		for i in row.way.size():
			var at:=plot(row.way[i])
			var on:bool=hover.kind=="flag" and drag.is_empty() and hover.id==row.ids[0] and hover.stop==i
			var edge:=INK if on or moving else ALLY
			if i<row.way.size()-1:
				draw_circle(at,11.0 if on else 9.0,BASE)
				draw_arc(at,11.0 if on else 9.0,0,TAU,24,edge,2.0,true)
				draw_string(mono,at+Vector2(-3.5,4.5),str(i+1),HORIZONTAL_ALIGNMENT_LEFT,-1,13,INK)
				continue
			_draw_flag(at,_flag(row.way[i]),row.kind,edge,on,on or moving)

func _draw_flag(at:Vector2, top:Vector2, kind:String, edge:Color, large:bool, thick:=true) -> void:
	draw_line(at,top,edge,2.5,true)
	draw_circle(at,3.5,edge)
	draw_circle(top,16.0 if large else 13.5,BASE)
	draw_arc(top,16.0 if large else 13.5,0,TAU,32,edge,2.5 if thick else 1.8,true)
	Radio.draw_icon(self,kind,top,0.7,edge)

# --- What the pointer takes hold of ---

func _near(kind:String, reach:float) -> Array:
	var rows:=[]
	for row:Dictionary in (allies if kind=="ally" else contacts):
		var at:=marker(kind,row.id)
		if row.get("alive",true) and AREA.has_point(at): rows.append({"kind":kind,"id":int(row.id),"at":at,"reach":reach})
	return rows

# Generous when only one could be meant, tight when several are close together.
func _sure(rows:Array, at:Vector2) -> Dictionary:
	rows.sort_custom(func(a,b): return a.at.distance_to(at)<b.at.distance_to(at))
	if rows.is_empty() or not AREA.has_point(at): return {}
	var gap:float=rows[0].at.distance_to(at)
	var clear:bool=gap<=rows[0].reach and (rows.size()==1 or gap<rows[1].at.distance_to(at)*0.6)
	return {"kind":rows[0].kind,"id":rows[0].id} if gap<=TIGHT or clear else {}

func pick(at:Vector2) -> Dictionary:
	var people:=_near("contact",REACH)+_near("ally",ALLY_REACH)
	var found:=_sure(people,at)
	# An order takes the pointer only right on its flag, its stops and its line, and people come first.
	var gap:float=people.reduce(func(least,row): return minf(least,row.at.distance_to(at)),INF)
	var sign_:=_sign_at(at)
	if not sign_.is_empty() and sign_.gap<gap:
		sign_.erase("gap")
		return sign_
	if people.all(func(row): return row.at.distance_to(at)>(TIGHT if row.kind=="contact" else CLEAR)):
		var line:=_line_at(at)
		if not line.is_empty(): return line
	if not found.is_empty(): return found
	return {"kind":"map" if AREA.has_point(at) and bounds.has_point(world_at(at)) else "","id":-1}

# All that a held contact, teammate or Everyone can be let go on here, the nearest first: a contact goes to teammates,
# a teammate to contacts and to the others.
func _ends(at:Vector2, reach:float) -> Array:
	var rows:=_near("ally",0.0)+([] if drag.kind=="contact" else _near("contact",0.0))
	rows=rows.filter(func(row): return row.at.distance_to(at)<=reach and not (row.kind==drag.kind and row.id==drag.id))
	rows.sort_custom(func(a,b): return a.at.distance_to(at)<b.at.distance_to(at))
	return rows

# Whom letting go here would join with the one that the button holds.
func _onto(at:Vector2) -> Dictionary:
	var dock:=_dock_under(at)
	if not dock.is_empty(): return {"kind":dock.kind,"id":dock.id}
	var rows:=_ends(at,DROP) if AREA.has_point(at) else []
	return {} if rows.is_empty() else {"kind":rows[0].kind,"id":rows[0].id}

# A card or Everyone, where what the button holds can go there.
func _dock_under(at:Vector2) -> Dictionary:
	for dock:Dictionary in docks:
		if not dock.rect.has_point(at): continue
		match drag.get("kind",""):
			"contact","flag": return dock
			"ally": return dock if dock.kind=="ally" and dock.id!=drag.id else {}
	return {}

func _going() -> String:
	return "regroup" if drag.kind=="all" else "move"

func _order_of(id:int) -> Dictionary:
	var found:=orders().filter(func(row): return id in row.ids)
	return {} if found.is_empty() else found[0]

# Whether this teammate has that order already, however far along it is.
func has_order(order:Dictionary, id:int) -> bool:
	var own:=_order_of(id)
	return not own.is_empty() and own.kind==order.kind and own.way[-1]==order.way[-1]

func _has_all(order:Dictionary, id:int) -> bool:
	return allies.all(func(a): return not a.alive or id>=0 and a.id!=id or has_order(order,a.id))

# What letting go now does, or {}: a warning, cover for a teammate, an order to go here or to follow the order of a
# flag, or a guess of where a rival is going.
func landing() -> Dictionary:
	if inspect_only or not drag.get("moved",false): return {}
	if drag.kind=="flag":
		var dock:=_dock_under(pointer)
		var rows:=_bent()  # Whoever still has the order, if the first of them has not.
		if dock.is_empty() or rows.is_empty(): return {}
		var id:int=rows[0].ids[0]
		return {} if _has_all(_order_of(id),dock.id) else {"act":"join","id":id,"to":dock.id}
	# A page may have taken away the one that is held.
	if drag.kind not in ["contact","ally","all"] or drag.kind!="all" and _row(drag.kind,drag.id).is_empty(): return {}
	var to:=targets()
	if drag.kind=="contact" and not to.is_empty(): return {"act":"warn","id":drag.id,"to":to.map(func(end): return end.id)}
	if not AREA.has_point(pointer) and to.is_empty(): return {}
	if drag.kind!="contact":
		var sign_:=_sign_at(pointer)
		var near:=_ends(pointer,DROP)
		if not sign_.is_empty() and (near.is_empty() or sign_.gap<near[0].at.distance_to(pointer)):
			var row:=_order_of(sign_.id)
			return {} if _has_all(row,drag.id) else {"act":"join","id":sign_.id,"to":drag.id,"at":_flag(row.way[-1])}
		if not to.is_empty():
			if to[0].kind=="contact": return {"act":"warn","id":to[0].id,"to":[drag.id]}
			return {"act":"cover","id":to[0].id,"to":drag.id}
	if not _ends(pointer,MISS).is_empty() or not bounds.has_point(world_at(pointer)): return {}
	# Back where it began, or on the one that is held, is a change of mind.
	if drag.start.distance_to(pointer)<CLEAR or drag.kind!="all" and marker(drag.kind,drag.id).distance_to(pointer)<CLEAR: return {}
	if drag.kind=="contact":
		if not allies.any(func(a): return a.alive): return {}
		if _near("contact",0.0).any(func(row): return row.id!=drag.id and row.at.distance_to(pointer)<MISS): return {}
		return {"act":"guess","id":drag.id,"place":world_at(pointer)}
	return {"act":"go","kind":_going(),"to":drag.id,"place":world_at(pointer)}

# Everyone that letting go now would join with the one that the button holds.
func targets() -> Array:
	if not inspect_only and drag.get("kind","")=="flag" and drag.moved and not _dock_under(pointer).is_empty(): return [_onto(pointer)]
	if inspect_only or drag.get("kind","") not in ["contact","ally","all"] or not drag.moved: return []
	var to:=_onto(pointer)
	if to.get("kind","")=="all": return [to]
	if to.is_empty() and not AREA.has_point(pointer): return []  # Off the map is the way out.
	var ends:Array=drag.get("passed",[]).filter(func(id): return not _row("ally",id).is_empty()).map(func(id): return {"kind":"ally","id":id})
	if not to.is_empty() and to not in ends: ends.append(to)
	return ends

# Passing over a teammate means nothing. Resting on one adds it, and the contact goes on to the next.
# Coming back to rest on it again takes it off.
func _pause(dt:float) -> void:
	var on:=-1
	for row:Dictionary in _near("ally",0.0):
		if row.at.distance_to(pointer)<22.0: on=row.id
	if on!=drag.get("over",-1):
		drag.over=on
		drag.done=false
		drag.rest_at=Vector2.INF
	if on<0 or drag.done: return
	if not drag.rest_at.is_finite() or drag.rest_at.distance_to(pointer)>REST:
		drag.rest_at=pointer
		drag.rest=0.0
		return
	drag.rest+=dt
	if drag.rest<PAUSE: return
	drag.done=true
	var passed:Array=drag.get_or_add("passed",[])
	if on in passed: passed.erase(on)
	else: passed.append(on)
	preview_changed.emit()

# A teammate taken by its card under the map, or everyone (-1) by their button.
func hold_card(id:int, card:int, at:Vector2) -> void:
	reset_gesture()
	pointer=at
	drag={"kind":"ally" if id>=0 else "all","id":id,"card":card,"button":MOUSE_BUTTON_LEFT,"start":at,"moved":true}
	_set_hover({"kind":"ally" if id>=0 else "","id":id})
	preview_changed.emit()

# What the pointer is on, and the keys are for. It stays the same while the left button holds somebody.
func _set_hover(next:Dictionary) -> void:
	if hover==next: return
	hover=next
	hover_changed.emit(hover.kind,hover.id)

func _notification(what:int) -> void:
	if what==NOTIFICATION_WM_WINDOW_FOCUS_OUT: reset_gesture()

func guiding() -> bool:
	return drag.get("kind","")=="arrow" and drag.moved

func valid_tip() -> bool:
	return AREA.has_point(pointer) and bounds.has_point(world_at(pointer)) and bounds.has_point(drag.from) \
			and pointer.distance_to(drag.start)>=DRAG_PIXELS and plot(drag.from).distance_to(pointer)>=DRAG_PIXELS

func reset_gesture() -> void:
	panning=false
	if drag.is_empty(): return
	drag={}
	_set_hover(pick(pointer))
	preview_changed.emit()

func _press(button:int) -> void:
	if not drag.is_empty():
		reset_gesture()  # The other button lets go.
		return
	if panning or not AREA.has_point(pointer): return
	if hover.kind in ["flag","line"]: _set_hover(pick(pointer))  # A page may just have ended that order.
	if button==MOUSE_BUTTON_LEFT:
		drag=hover.duplicate()
		if drag.kind in ["flag","line"]:
			var rows:=orders()
			var held:Dictionary=rows.filter(func(row): return drag.id in row.ids)[0]
			var left:={}
			for row:Dictionary in rows:
				var i:int=row.way.find(held.way[drag.stop])
				if i>=0:
					for id:int in row.ids: left[id]=row.way.size()-i
			drag.merge({"order":held.kind,"left":left})
	else:
		if inspect_only: return
		var ally:=-1
		var nearest:=ARROW_REACH
		for row:Dictionary in _near("ally",ARROW_REACH):
			if row.at.distance_to(pointer)<nearest:
				nearest=row.at.distance_to(pointer)
				ally=row.id
		drag={"kind":"arrow","id":ally,"from":world_at(pointer) if ally<0 else _row("ally",ally).pos}
	drag.merge({"button":button,"start":pointer,"moved":false})

func _release() -> void:
	var held:=drag
	# Windows can coalesce the entire motion between press and release.
	var moved:bool=held.moved or held.start.distance_to(pointer)>=DRAG_PIXELS
	if held.kind=="arrow":
		var send_guide:=moved and valid_tip()
		var on:=hover  # A resting pointer keeps its target, which may have moved off since.
		reset_gesture()
		if send_guide: guided.emit(held.from,world_at(pointer),held.id)
		elif not moved: context.emit(on.kind,on.id,world_at(pointer),pointer+position)
		return
	held.moved=moved
	var act:=landing()
	if held.kind in ["flag","line"] and act.is_empty():
		if rerouting(): _reroute()
		reset_gesture()
		return
	reset_gesture()
	if not act.is_empty(): landed.emit(act)
	elif not moved and held.kind!="": clicked.emit(held.kind,held.id)

func _gui_input(event:InputEvent) -> void:
	if not event is InputEventMouse: return
	if event is InputEventMouseMotion or not event.position.is_equal_approx(pointer):
		pointer=event.position
		if drag.is_empty() or drag.kind=="map": _set_hover(pick(pointer))
	if event is InputEventMouseMotion:
		if panning:
			camera_center-=event.relative/_scale()
			_clamp_camera()
			_redraw_map()
		elif not drag.is_empty():
			if event.button_mask&(MOUSE_BUTTON_MASK_LEFT|MOUSE_BUTTON_MASK_RIGHT)==(MOUSE_BUTTON_MASK_LEFT|MOUSE_BUTTON_MASK_RIGHT): reset_gesture()
			elif drag.start.distance_to(pointer)>=DRAG_PIXELS: drag.moved=true
			preview_changed.emit()
		return
	accept_event()
	match event.button_index:
		MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN:
			if not event.pressed: return
			reset_gesture()
			var anchor:=world_at(pointer)
			zoom=clampf(zoom*(1.35 if event.button_index==MOUSE_BUTTON_WHEEL_UP else 1/1.35),1.0,5.0)
			camera_center+=anchor-world_at(pointer)
			_clamp_camera()
			_redraw_map()
		MOUSE_BUTTON_MIDDLE:
			reset_gesture()
			panning=event.pressed
		MOUSE_BUTTON_LEFT,MOUSE_BUTTON_RIGHT:
			if event.pressed: _press(event.button_index)
			elif drag.get("button",0)==event.button_index: _release()

func _clamp_camera() -> void:
	var half:=bounds.size/(2.0*zoom)
	camera_center=camera_center.clamp(bounds.position+half,bounds.end-half)

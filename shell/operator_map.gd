# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Control

signal clicked(kind: String, id: int, add_stop: bool)
signal context(kind: String, id: int, point: Vector2, screen: Vector2, identification: bool)
signal hover_changed(kind: String, id: int)
signal guided(start: Vector2, tip: Vector2, to: int)
signal preview_changed

const Radio = preload("res://shell/operator_radio.gd")
const DRAG_PIXELS := 13.0

const BASE := Color("#101f2b")
const LAND := Color("#172b36")
const ROAD := Color("#2a424e")
const WATER := Color("#285569")
const STRUCTURE := Color("#304755")
const HIGH := Color("#405866")
const TREE := Color("#34564d")
const GRID := Color("#83acb622")
const INK := Color("#e6f0eb")
const MUTED := Color("#a4b9bd")
const ALLY := Color("#83e7bd")
const RADAR := Color("#f1c983")
const SIGHT := Color("#f79883")
const LOST := Color("#abb7bc")
const TAG_FONT_SIZE := 16
const HOLD_SECONDS := 0.42
const SOURCES := {"radar":"Radar","visual":"Sight","last_seen":"Last seen","mark":"Mark","activity":"Activity","shot":"Shot"}
const KEYS := ["A","B","C","D","E","F"]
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
var assessed_labels := {}
var recipient := -1
var observed_now := 0.0
var camera_center := Vector2.ZERO
var review_id:=-1
var needs_relay:Dictionary={}
var zoom := 1.0
var mono: Font
var hover := {"kind":"","id":-1}
var pointer := Vector2(-100,-100)
var holding := false
var guiding := false
var guide_start := Vector2.ZERO
var guide_to := -1
var inspect_only := false
var has_held := false
var hold_time := 0.0
var pressed_target := {}
var press_point := Vector2.ZERO
var panning := false
var last_shared := {}
var draft := PackedVector2Array()
var markers := {}

func _ready() -> void:
	clip_contents=true
	mouse_filter=Control.MOUSE_FILTER_STOP
	terrain.show_behind_parent=true
	add_child(terrain)
	terrain.draw.connect(_draw_terrain)
	resized.connect(_redraw_map)
	mouse_exited.connect(func():
		reset_gesture()
		pointer=Vector2(-100,-100)
		_set_hover({"kind":"","id":-1})
		queue_redraw())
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
	return minf((size.x-54)/maxf(bounds.size.x,1),(size.y-32)/maxf(bounds.size.y,1))*zoom

func plot(point:Vector2) -> Vector2:
	return size*0.5+(point-camera_center)*_scale()

func grid_reference(point:Vector2) -> String:
	var cell:Vector2=(point-bounds.position)/bounds.size*6.0
	return KEYS[clampi(floori(cell.x),0,5)]+str(clampi(floori(cell.y),0,5)+1)

func locate(id:int,point:Vector2) -> void:
	review_id=id
	if not Rect2(Vector2.ZERO,size).grow(-18).has_point(marker("contact",id)):
		camera_center=point
		_clamp_camera()
		_redraw_map()
	queue_redraw()

func world_at(point:Vector2) -> Vector2:
	return camera_center+(point-size*0.5)/_scale()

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
		terrain.draw_string(mono,Vector2(9,21),"N",HORIZONTAL_ALIGNMENT_LEFT,-1,14,MUTED)
		terrain.draw_line(Vector2(14,26),Vector2(14,43),MUTED,1.5)
		terrain.draw_line(Vector2(14,26),Vector2(10,32),MUTED,1.5)
		terrain.draw_line(Vector2(14,26),Vector2(18,32),MUTED,1.5)

func source_name(key:String) -> String:
	return tr(SOURCES.get(key,key.capitalize()))

func reading_name(c:Dictionary) -> String:
	if c.source=="last_seen": return tr("Last %s")%source_name(c.last_source).to_lower()
	return source_name(c.source)

func _contact_color(source:String) -> Color:
	match source:
		"visual","mark": return SIGHT
		"last_seen": return LOST
		_: return RADAR

# Separate symbols that overlap on a two-dimensional chart. A leader points
# back to the reported ground position. Hit testing uses the visible symbol.
func project_markers() -> void:
	markers.clear()
	for ally:Dictionary in allies:
		if ally.alive: _place_marker("ally",ally.id,plot(ally.pos))
	for c:Dictionary in contacts:
		if c.current: _place_marker("contact",c.id,plot(c.pos))
	for c:Dictionary in contacts:
		if not c.current: _place_marker("contact",c.id,plot(c.pos))
	queue_redraw()

func _place_marker(kind:String,id:int,anchor:Vector2) -> void:
	var candidate:=anchor
	for i in 55:
		if i>0:
			var spoke:=posmod(i-1,8)
			var ring:=1+floori((i-1)/8.0)
			candidate=anchor+Vector2.RIGHT.rotated(spoke*TAU/8+ring*0.30)*19.0*ring
		if markers.values().all(func(p): return candidate.distance_squared_to(p)>=17.0*17.0): break
	markers[Vector2i(0 if kind=="ally" else 1,id)]=candidate

func marker(kind:String,id:int) -> Vector2:
	return markers.get(Vector2i(0 if kind=="ally" else 1,id),Vector2.INF)

func _chart_label(caption:String,point:Vector2,tint:Color,used:Array[Rect2],landmark:bool) -> void:
	var width:=mono.get_string_size(caption,HORIZONTAL_ALIGNMENT_LEFT,-1,TAG_FONT_SIZE).x+8
	var height:=ceilf(mono.get_height(TAG_FONT_SIZE))+3
	var left:=-width-11
	var top:=-height-3
	var offsets: Array[Vector2]=[Vector2(11,top),Vector2(11,3),Vector2(left,top),Vector2(left,3)]
	var above:=Vector2(-width/2,-height-12)
	var below:=Vector2(-width/2,12)
	if landmark:
		offsets.push_front(below)
		offsets.push_front(above)
	else:
		offsets.append(above)
		offsets.append(below)
	for offset:Vector2 in offsets:
		var box:=Rect2((point+offset).round(),Vector2(width,height))
		if not Rect2(Vector2.ZERO,size).encloses(box) or used.any(func(existing): return box.intersects(existing)): continue
		draw_rect(box,Color("#142832f5") if landmark else Color("#10202bf2"))
		draw_string(mono,box.position+Vector2(4,mono.get_ascent(TAG_FONT_SIZE)+1),caption,HORIZONTAL_ALIGNMENT_LEFT,-1,TAG_FONT_SIZE,tint)
		used.append(box.grow(1))
		return

func _draw_arrow(start:Vector2,tip:Vector2,used:Array[Rect2],scale:float) -> void:
	Radio.draw_guide(self,start,tip,scale)
	# Keep labels away from the shaft as well as the arrowhead.
	var steps:=maxi(1,ceili(start.distance_to(tip)/16.0))
	for i in range(steps+1):
		var p:=start.lerp(tip,float(i)/steps)
		used.append(Rect2(p-Vector2(8,8),Vector2(16,16)))

func _draw_guides(used:Array[Rect2]) -> void:
	# The server replaces each member's arrow independently. Draw a
	# broadcast just once, including when a later call splits the group.
	var groups := {}
	for ally:Dictionary in allies:
		if not ally.has("guide"): continue
		var line:PackedVector2Array=ally.guide
		if not groups.has(line): groups[line]=PackedStringArray()
		groups[line].append(str(ally.member+1))
	for line:PackedVector2Array in groups:
		var tip:=plot(line[1])
		_draw_arrow(plot(line[0]),tip,used,1.0)
		_chart_label("·".join(groups[line]),tip,Radio.GUIDE,used,false)
	if guiding and valid_tip():
		_draw_arrow(plot(guide_start),pointer,used,1.1)

func _draw() -> void:
	if not bounds.has_area() or not mono: return
	for ally:Dictionary in allies:
		var order:Dictionary=ally.get("order",{})
		if order.is_empty() or order.get("status","") not in ["issued","acknowledged","active"]: continue
		var start:=plot(ally.pos)
		var route=order.get("route",[])
		var points=route.slice(order.get("leg",0)) if not route.is_empty() else [order.get("pos",ally.pos)]
		for p:Vector2 in points:
			var end:=plot(p)
			if not start.is_equal_approx(end):
				draw_dashed_line(start,end,Color("#83e7bd99"),1.5,6.0)
			draw_arc(end,4,0,TAU,12,ALLY,1.2,true)
			start=end
	if not draft.is_empty():
		for i in range(1,draft.size()):
			if not draft[i-1].is_equal_approx(draft[i]):
				draw_dashed_line(plot(draft[i-1]),plot(draft[i]),INK,1.5,5)
		var previous:=plot(draft[-1])
		if Rect2(Vector2.ZERO,size).has_point(pointer) and bounds.has_point(world_at(pointer)) and previous.distance_to(pointer)>1.0:
			draw_dashed_line(previous,pointer,ALLY,1.5,5)
			draw_arc(pointer,5,0,TAU,20,ALLY,1.4,true)
		for i in draft.size():
			var stop:=plot(draft[i])
			draw_circle(stop,8,BASE)
			draw_arc(stop,8,0,TAU,24,INK,1.4,true)
			draw_string(mono,stop+Vector2(-3.5,4),str(i+1),HORIZONTAL_ALIGNMENT_LEFT,-1,12,INK)
	var used: Array[Rect2]=[]
	var field:=_screen_rect(bounds)
	for i in 6:
		var cell:=field.position+field.size*((i+0.5)/6.0)
		used.append(Rect2(field.position.x-15,cell.y-8,12,16))
		used.append(Rect2(cell.x-6,field.position.y-16,12,15))
	for ally:Dictionary in allies:
		if not ally.alive: continue
		var screen:=marker("ally",ally.id)
		if screen.distance_to(plot(ally.pos))>1.0: draw_line(plot(ally.pos),screen,MUTED,1.0,true)
		used.append(Rect2(screen-Vector2(12,12),Vector2(24,24)))
	for contact:Dictionary in contacts:
		var screen:=marker("contact",contact.id)
		if screen.distance_to(plot(contact.pos))>1.0: draw_line(plot(contact.pos),screen,MUTED,1.0,true)
		used.append(Rect2(screen-Vector2(8,8),Vector2(16,16)))
	_draw_guides(used)
	for label:String in landmarks:
		_chart_label(tr(label),plot(landmarks[label]),Color("#ccdbd2"),used,true)
	for contact:Dictionary in contacts:
		var point:=marker("contact",contact.id)
		var tint:=_contact_color(contact.source)
		var diamond:=PackedVector2Array([point+Vector2(0,-7),point+Vector2(7,0),point+Vector2(0,7),point+Vector2(-7,0),point+Vector2(0,-7)])
		draw_colored_polygon(diamond,tint if contact.source in ["visual","mark"] else BASE)
		draw_polyline(diamond,tint,2,true)
		if contact.source in ["activity","shot"]: draw_arc(point,10,0,TAU,16,tint,1.0,true)
		if contact.source=="last_seen": draw_line(point-Vector2(3,0),point+Vector2(3,0),tint)
		if not inspect_only and needs_relay.has(contact.id):
			draw_circle(point+Vector2(8,-8),4,BASE)
			draw_circle(point+Vector2(8,-8),2.8,ALLY)
		if hover.kind=="contact" and hover.id==contact.id: draw_arc(point,12,0,TAU,20,INK,1.6,true)
		if review_id==contact.id: draw_arc(point,15,0,TAU,28,ALLY,2.2,true)
		var age:=maxi(0,int(observed_now-float(contact.observed_at)))
		var tag:=tr("%s %ds")%[reading_name(contact),age]
		if assessed_labels.has(contact.id): tag="%s · %s"%[assessed_labels[contact.id],tag]
		_chart_label(tag,point,tint,used,false)
	for ally:Dictionary in allies:
		if not ally.alive: continue
		var p:=marker("ally",ally.id)
		var facing:Vector2=ally.get("facing",Vector2.ZERO)
		if not facing.is_zero_approx():
			var base:=p+facing*10.0
			var wing:=facing.orthogonal()*4.0
			var color:=INK if not ally.get("response",{}).is_empty() else ALLY
			draw_colored_polygon(PackedVector2Array([base+wing,p+facing*16.0,base-wing]),color)
		draw_circle(p,10,BASE)
		draw_arc(p,9,0,TAU,24,ALLY,2,true)
		draw_string(mono,p+Vector2(-4,5),str(ally.member+1),HORIZONTAL_ALIGNMENT_LEFT,-1,14,INK)
		if ally.id==recipient: draw_arc(p,15,0,TAU,24,ALLY,2,true)
	if not last_shared.is_empty() and observed_now-last_shared.time<2.0:
		var p:=plot(last_shared.pos)
		draw_arc(p,14+5*(observed_now-last_shared.time),0,TAU,36,ALLY,1.7,true)
	if holding and draft.is_empty() and not has_held and hold_time>0.10:
		draw_arc(press_point,15,-PI*0.5,-PI*0.5+TAU*minf(hold_time/HOLD_SECONDS,1),22,INK,2,true)

func pick(at:Vector2) -> Dictionary:
	var answer:={"kind":"map","id":-1}
	var distance:=15.0
	for c:Dictionary in contacts:
		var d:=marker("contact",c.id).distance_to(at)
		if d<distance:
			distance=d
			answer={"kind":"contact","id":int(c.id)}
	for a:Dictionary in allies:
		if not a.alive: continue
		var d:=marker("ally",a.id).distance_to(at)
		if d<distance:
			distance=d
			answer={"kind":"ally","id":int(a.id)}
	return answer

func _set_hover(next:Dictionary) -> void:
	if hover==next: return
	hover=next
	hover_changed.emit(hover.kind,hover.id)
	queue_redraw()

func _notification(what:int) -> void:
	if what==NOTIFICATION_WM_WINDOW_FOCUS_OUT: reset_gesture()

func valid_tip() -> bool:
	return Rect2(Vector2.ZERO,size).has_point(pointer) and bounds.has_point(world_at(pointer)) \
			and pointer.distance_to(press_point)>=DRAG_PIXELS and plot(guide_start).distance_to(pointer)>=DRAG_PIXELS

func reset_gesture() -> void:
	holding=false
	has_held=false
	panning=false
	if guiding:
		guiding=false
		preview_changed.emit()
	queue_redraw()

func _process(dt:float) -> void:
	if holding and draft.is_empty() and not has_held:
		hold_time+=dt
		if hold_time>=HOLD_SECONDS:
			has_held=true
			context.emit(pressed_target.kind,pressed_target.id,world_at(press_point),press_point+position,false)
		queue_redraw()

func _gui_input(event:InputEvent) -> void:
	if event is InputEventMouseMotion:
		pointer=event.position
		if holding and not has_held and pointer.distance_to(press_point)>=DRAG_PIXELS:
			holding=false
			guiding=draft.is_empty() and bounds.has_point(guide_start)
		if guiding:
			preview_changed.emit()
			queue_redraw()
			return
		if not draft.is_empty(): queue_redraw()
		if panning:
			camera_center-=event.relative/_scale()
			_clamp_camera()
			_redraw_map()
		_set_hover(pick(pointer))
		return
	if not event is InputEventMouseButton: return
	pointer=event.position
	if event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN] and event.pressed:
		reset_gesture()
		var anchor:=world_at(pointer)
		zoom=clampf(zoom*(1.35 if event.button_index==MOUSE_BUTTON_WHEEL_UP else 1/1.35),1.0,5.0)
		camera_center+=anchor-world_at(pointer)
		_clamp_camera()
		_redraw_map()
		accept_event()
		return
	if event.button_index==MOUSE_BUTTON_MIDDLE:
		if event.pressed: reset_gesture()
		panning=event.pressed
		accept_event()
		return
	if inspect_only:
		if event.button_index==MOUSE_BUTTON_LEFT and event.pressed:
			var point:=pick(pointer)
			_set_hover(point)
			clicked.emit(point.kind,point.id,false)
		accept_event()
		return
	if event.button_index==MOUSE_BUTTON_LEFT and not event.pressed:
		# Windows can coalesce the entire motion between press and release.
		var can_drag:=guiding or (holding and not has_held and draft.is_empty() and bounds.has_point(guide_start))
		var send_guide:=can_drag and valid_tip()
		var tap:=holding and not has_held and press_point.distance_to(pointer)<DRAG_PIXELS
		reset_gesture()
		if send_guide:
			guided.emit(guide_start,world_at(pointer),guide_to)
		elif tap and (pressed_target.kind!="map" or bounds.has_point(world_at(pointer))):
			clicked.emit(pressed_target.kind,pressed_target.id,event.shift_pressed)
		accept_event()
		return
	if not event.pressed: return
	if event.button_index==MOUSE_BUTTON_RIGHT and guiding:
		reset_gesture()
		accept_event()
		return
	if panning: return
	var target:=pick(pointer)
	if target.kind=="map" and not bounds.has_point(world_at(pointer)): return
	if event.button_index==MOUSE_BUTTON_RIGHT and draft.is_empty():
		reset_gesture()
		context.emit(target.kind,target.id,world_at(pointer),pointer+position,target.kind=="contact")
	elif event.button_index==MOUSE_BUTTON_LEFT:
		holding=true
		has_held=false
		hold_time=0
		press_point=pointer
		pressed_target=target
		guide_to=target.id if target.kind=="ally" else recipient
		guide_start=world_at(pointer)
		# Visible symbols can be offset from their actual observation.
		if target.kind!="map":
			for row:Dictionary in (allies if target.kind=="ally" else contacts):
				if row.id==target.id:
					guide_start=row.pos
					break
	accept_event()

func _clamp_camera() -> void:
	var half:=bounds.size/(2.0*zoom)
	camera_center=camera_center.clamp(bounds.position+half,bounds.end-half)

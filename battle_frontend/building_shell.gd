# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

# Untouched buildings use a box for broad-phase queries. Entry, shots and
# local damage resolve against the same walls, floors and flights.
const THICKNESS := 0.24
const POST_WIDTH := 0.50
const Stairs := preload("res://battle_frontend/building_stairs.gd")

static func columns(body: AABB,kind: String) -> Array[AABB]:
	var posts:Array[AABB]=[]
	var width:=minf(body.size.x,body.size.z)
	var depth:=maxf(body.size.x,body.size.z)
	if width<14.0 and (kind not in ["school","office","tower","depot","flats"] or width<7.75 or depth<(13.0 if kind=="depot" else 10.4)): return posts
	var bays_x:=maxi(2,ceili(body.size.x/8.0))
	var bays_z:=maxi(2,ceili(body.size.z/8.0))
	# Compact framed buildings have a line of two posts and a clear aisle
	# alongside it. Wider rooms can accommodate a full grid.
	if bays_x==2 and bays_z==2 and kind!="house":
		if body.size.x>=body.size.z: bays_x=3
		else: bays_z=3
	for col in range(1,bays_x):
		for row in range(1,bays_z):
			var foot:=body.position+Vector3(body.size.x*col/bays_x-POST_WIDTH*0.5,0,body.size.z*row/bays_z-POST_WIDTH*0.5)
			posts.append(AABB(foot,Vector3(POST_WIDTH,body.size.y,POST_WIDTH)))
	return posts

static func closed(body: AABB,kind := "",door:=AABB()) -> Array[AABB]:
	var p := body.position
	var s := body.size
	var t := THICKNESS
	var slabs: Array[AABB] = [AABB(p,Vector3(t,s.y,s.z)),AABB(Vector3(body.end.x-t,p.y,p.z),Vector3(t,s.y,s.z)),
		AABB(p+Vector3(t,0,0),Vector3(s.x-2*t,s.y,t)),
		AABB(Vector3(p.x+t,p.y,body.end.z-t),Vector3(s.x-2*t,s.y,t))]
	if door.has_volume():
		var walls:Array[AABB]=[]
		for wall in slabs: walls.append_array(subtract(wall,door))
		slabs=walls
	slabs.append_array(floors(body,kind))
	slabs.append_array(columns(body,kind))
	slabs.append_array(Stairs.flights(Stairs.plan(body,kind)))
	slabs.append_array(Stairs.guards(Stairs.plan(body,kind)))
	return slabs

static func floors(body: AABB,kind: String) -> Array[AABB]:
	var p:=body.position
	var s:=body.size
	var t:=THICKNESS
	var slabs:Array[AABB]=[]
	var stair:=Stairs.plan(body,kind)
	var stories := maxi(1,roundi(s.y/(4.8 if kind=="depot" else 3.05)))
	for i in range(1,stories+1):
		var thickness:=t if i==stories else 0.15
		var slab:=AABB(p+Vector3(t,s.y*i/stories-thickness,t),Vector3(s.x-2*t,thickness,s.z-2*t))
		if stair.is_empty() or i>int(stair.levels): slabs.append(slab)
		else: slabs.append_array(subtract(slab,stair.hole))
	return slabs

static func openings(body: AABB,point: Vector3,normal: Vector3,spread := 1.0) -> Array[AABB]:
	var center := point.clamp(body.position,body.end)
	var span := Vector3(3.05,2.62,3.05)*spread
	var axis := normal.abs().max_axis_index()
	if axis!=1 and center.y<body.position.y+2.1:
		center.y = body.position.y+span.y*0.5-0.035
	span[axis] = 1.35
	var full := AABB(center-span*0.5,span)
	if axis==1:
		return [full]
	var along := 2 if axis==0 else 0
	var pieces: Array[AABB] = []
	# A staggered edge exposes the thickness of the masonry at the sill and lintel.
	for band in [[0.0,0.22,0.36,0.12],[0.22,0.73,0.13,0.0],[0.73,0.92,0.0,0.20],[0.92,1.0,0.42,0.34]]:
		var p := full.position
		var size := full.size
		p.y += size.y*band[0]
		p[along] += band[2]
		size.y *= band[1]-band[0]
		size[along] -= band[2]+band[3]
		pieces.append(AABB(p,size))
	return pieces

static func subtract(box: AABB,hole: AABB) -> Array[AABB]:
	var cut := box.intersection(hole)
	if not cut.has_volume():
		return [box]
	var pieces: Array[AABB] = []
	var lo := box.position
	var hi := box.end
	for axis in 3:
		if cut.position[axis]-lo[axis]>0.001:
			var edge := hi
			edge[axis] = cut.position[axis]
			pieces.append(AABB(lo,edge-lo))
			lo[axis] = edge[axis]
		if hi[axis]-cut.end[axis]>0.001:
			var edge := lo
			edge[axis] = cut.end[axis]
			pieces.append(AABB(edge,hi-edge))
			hi[axis] = edge[axis]
	return pieces

static func blast_openings(center: Vector3,radius: float) -> Array[AABB]:
	# Horizontal masonry courses bound a round opening. Quantizing the two
	# cross axes gives a broken edge and keeps the collision mesh compact.
	var cuts: Array[AABB]=[]
	var course:=2.0*radius/5.0
	for row in range(-2,3):
		for column in range(-2,3):
			var y:=float(row)*course
			var z:=float(column)*course
			var chord:=radius*radius-y*y-z*z
			if chord<=0.0: continue
			var x:=sqrt(chord)
			var half:=Vector3(x,course*0.5,course*0.5)
			cuts.append(AABB(center+Vector3(0,y,z)-half,half*2.0))
	return cuts

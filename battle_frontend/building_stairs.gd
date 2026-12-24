# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

# Each storey has two parallel flights meeting on a half landing. The ground
# lobby and every floor landing share the same clear strip along the front.
const NORMAL := [Vector3.BACK,Vector3.RIGHT,Vector3.FORWARD,Vector3.LEFT]
const LOBBY := 1.88
const TURN := 1.18
const GAP := 0.16
static var plans := {}

static func configure(body:AABB,kind:String,front:int,plant:Array,posts:Array) -> Dictionary:
	var levels:=maxi(1,roundi(body.size.y/(4.8 if kind=="depot" else 3.05)))
	var rooftop:=kind in ["flats","office","tower","school","depot","shop"]
	var count:=levels if rooftop else levels-1
	var stair:Dictionary={}
	if count>0:
		var inward:Vector3=-NORMAL[front]
		var right:=Vector3.UP.cross(-inward)
		var width:=body.size.dot(right.abs())
		var depth:=body.size.dot(inward.abs())
		var story:=body.size.y/levels
		var lane:=clampf((width-2.6)*0.32,1.04,1.40) if kind!="house" else 1.05
		var steps:=ceili(story*0.5/0.165)
		# A short domestic storey needs a gentler pitch. Both the feet and the
		# head have width when passing under the next flight and its floor lip.
		var going:=0.48 if story<2.65 else 0.29
		# Shallow parcels need the available length for treads. The landing
		# still leaves the standing capsule space to turn in front of the door.
		var lobby_depth:=clampf(depth-TURN-0.31-steps*going,1.50,LOBBY)
		var run:=minf(steps*going,depth-lobby_depth-TURN-0.31)
		var best:=INF
		for sign_:float in [1.0,-1.0]:
			var side:=right*sign_
			var corner:=body.get_center()-inward*(depth*0.5-lobby_depth)-side*(width*0.5-0.31)
			corner.y=body.position.y
			var trial:={"body":body,"origin":corner,"inward":inward,"side":side,"lane":lane,"run":run,"steps":steps,
				"story":story,"levels":count,"rooftop":rooftop,"timber":kind=="house"}
			# Above a low domestic floor the front slab must release the head
			# before the feet start climbing the first flight.
			var lip:=-0.62 if story<2.55 or run/steps<0.22 else 0.0
			var hole:=bounds(trial,0.0,lip,2.0*lane+GAP,run+TURN,0,body.size.y)
			var lobby:=bounds(trial,0,-1.15,2.0*lane+GAP,0,0,body.size.y)
			var penalty:=0.0
			for post:AABB in posts:
				penalty+=hole.grow(0.10).intersection(post).get_volume()+lobby.grow(0.10).intersection(post).get_volume()
			if rooftop:
				var crown:=bounds(trial,-0.15,-1.15,2.0*lane+GAP+0.15,run+TURN+0.15,body.size.y,body.size.y+2.7)
				for box:AABB in plant:
					if box!=body: penalty+=crown.intersection(box).get_volume()
			if penalty<best:
				best=penalty
				stair=trial
				stair.hole=hole
			if is_zero_approx(penalty): break
	if not plans.has(kind): plans[kind]={}
	plans[kind][body]=stair
	return stair

static func plan(body:AABB,kind:String) -> Dictionary:
	if plans.has(kind) and plans[kind].has(body): return plans[kind][body]
	return configure(body,kind,0,[],[])

static func point(stair:Dictionary,x:float,z:float,y:float) -> Vector3:
	return stair.origin+stair.side*x+stair.inward*z+Vector3.UP*y

static func bounds(stair:Dictionary,x0:float,z0:float,x1:float,z1:float,y0:float,y1:float) -> AABB:
	var p:=point(stair,x0,z0,y0)
	var q:=point(stair,x1,z1,y1)
	return AABB(p.min(q),p.max(q)-p.min(q))

static func approach(stair:Dictionary,doorfoot:Vector3) -> Array[Vector3]:
	var foot:=point(stair,stair.lane*0.5,-0.83,0)
	var lobby:=doorfoot+Vector3(stair.inward)*(foot-doorfoot).dot(stair.inward)
	return [doorfoot,lobby,foot]

static func route(stair:Dictionary,from_level:int,to_level:int) -> Array[Vector3]:
	var path:Array[Vector3]=[]
	if stair.is_empty() or mini(from_level,to_level)<0 or maxi(from_level,to_level)>int(stair.levels): return path
	if from_level>to_level:
		path=route(stair,to_level,from_level)
		path.reverse()
		return path
	for level in range(from_level,to_level):
		var base:float=stair.story*level
		var lower:float=stair.lane*0.5
		var upper:float=1.5*stair.lane+GAP
		var far:float=stair.run+TURN*0.5
		path.append(point(stair,lower,-0.83,base))
		path.append(point(stair,lower,far,base+stair.story*0.5))
		path.append(point(stair,upper,far,base+stair.story*0.5))
		path.append(point(stair,upper,-0.83,base+stair.story))
	return path

static func flights(stair:Dictionary) -> Array[AABB]:
	var pieces:Array[AABB]=[]
	if stair.is_empty(): return pieces
	var steps:int=stair.steps
	var rise:float=0.5*stair.story/steps
	var going:float=stair.run/steps
	for level in int(stair.levels):
		var base:float=level*stair.story
		for i in steps:
			var y:=base+rise*(i+1)
			var z:=i*going
			pieces.append(bounds(stair,0,z,stair.lane,z+going,y-rise-0.05,y))
			y+=stair.story*0.5
			z=stair.run-z
			pieces.append(bounds(stair,stair.lane+GAP,z-going,2*stair.lane+GAP,z,y-rise-0.05,y))
		var mid:=base+float(stair.story)*0.5
		# The half landing bears on the top riser of its lower flight. Keep
		# its underside above that tread's soffit in the structural graph.
		pieces.append(bounds(stair,0,stair.run,2*stair.lane+GAP,stair.run+TURN,mid-rise-0.03,mid))
	return pieces

static func guards(stair:Dictionary) -> Array[AABB]:
	var pieces:Array[AABB]=[]
	if stair.is_empty(): return pieces
	var width:float=2*stair.lane+GAP
	var far:float=stair.run+TURN
	for i in range(1,int(stair.levels)+(0 if stair.rooftop else 1)):
		var y:float=stair.story*i
		_guard_edge(stair,pieces,Vector2(width+0.07,0),Vector2(width+0.07,far+0.07),y)
		_guard_edge(stair,pieces,Vector2(0.04,far+0.07),Vector2(width+0.07,far+0.07),y)
		if i==int(stair.levels):
			# The closed roof above the last bedroom means the first lane
			# has ended. Only the returning flight opens on this landing.
			_guard_edge(stair,pieces,Vector2(0.04,-0.07),Vector2(stair.lane+GAP*0.5,-0.07),y)
	return pieces

static func _guard_edge(stair:Dictionary,pieces:Array[AABB],a:Vector2,b:Vector2,y:float)->void:
	for height:float in [0.46,0.93]:
		pieces.append(bounds(stair,a.x-0.025,a.y-0.025,b.x+0.025,b.y+0.025,y+height,y+height+0.045))
	var bays:=ceili(a.distance_to(b)/1.12)
	for j in bays+1:
		var at:=a.lerp(b,float(j)/bays)
		var post:=bounds(stair,at.x-0.025,at.y-0.025,at.x+0.025,at.y+0.025,y,y+0.93)
		if post not in pieces: pieces.append(post)

static func bulkhead(stair:Dictionary) -> Array[AABB]:
	var walls:Array[AABB]=[]
	if stair.is_empty() or not stair.rooftop: return walls
	var width:float=2*stair.lane+GAP
	var far:float=stair.run+TURN
	var deck:float=stair.body.size.y
	walls.append(bounds(stair,-0.12,0,0,far+0.12,deck,deck+2.36))
	walls.append(bounds(stair,width,0,width+0.12,far+0.12,deck,deck+2.36))
	walls.append(bounds(stair,0,far,width,far+0.12,deck,deck+2.36))
	walls.append(bounds(stair,-0.15,-0.12,width+0.15,far+0.15,deck+2.36,deck+2.50))
	return walls

static func roof_clearance(stair:Dictionary) -> AABB:
	if stair.is_empty() or not stair.rooftop: return AABB()
	var deck:float=stair.body.size.y
	return bounds(stair,-0.14,-1.45,2*stair.lane+GAP+0.14,stair.run+TURN+0.14,deck-0.20,deck+2.60)

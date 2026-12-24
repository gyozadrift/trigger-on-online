# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Node3D
## The furniture and inner walls of the rooms near the eye, as frozen room_details.gd draws them. The
## baked fields hold their meshes without a single placement, while the solids are in the movement index:
## a player met desks and walls they could not see. The placements are frozen's own, written once by
## a tool of the private build.

const CELL := 20.0
const RADIUS := 16.0
const TRAVEL := 1.5
const UNSHADED := ["partition","office_partition","timber_screen","door_jamb","meeting_glass","meeting_post","meeting_track","domestic_wall","kitchen_wall","blackboard"]
var batches: Array[MultiMesh] = []  # By the list's type number.
var types := PackedStringArray()
var contacts: MultiMesh
var rooms := {}    # body: its row in the list
var floors := {}   # body: level: [[type number, pose, solid], ...], read when the eye first comes near
var cells := {}
var gone := {}     # body: the solids taken out of it
var ruined := {}
var holes := {}    # body: what was cut out of its shell
var cameras: Array = []
var surfaces: Array = []
var last := PackedVector3Array()
var near := {}
var dirty := true

static func list_of(field: Node) -> Dictionary:
	var path := "res://shell/room_fittings/%s.bin" % field.scene_file_path.get_file().get_basename().replace("_","-")
	if field.scene_file_path.is_empty() or not FileAccess.file_exists(path): return {}
	return FileAccess.open_compressed(path,FileAccess.READ,FileAccess.COMPRESSION_ZSTD).get_var()

func setup(field: Node, list: Dictionary) -> void:
	if list.is_empty() or list.rooms.is_empty(): return
	types = list.types
	for type in types: batches.append((field.get_node(type) as MultiMeshInstance3D).multimesh)
	contacts = (field.get_node("Furniture contact shadows") as MultiMeshInstance3D).multimesh
	# Some fields were baked with a few pieces of whatever stood near the baking camera.
	for node in field.get_children():
		if node is MultiMeshInstance3D and (String(node.name) in types or node.multimesh==contacts): node.multimesh.visible_instance_count = 0
	for row: Array in list.rooms:
		var body: AABB = row[0]
		rooms[body] = row
		var first := Vector2i((Vector2(body.position.x,body.position.z)/CELL).floor())
		var end := Vector2i((Vector2(body.end.x,body.end.z)/CELL).floor())
		for z in range(first.y,end.y+1):
			for x in range(first.x,end.x+1): cells.get_or_add(Vector2i(x,z),[]).append(body)

# The four watch views look into the same world.
func watch(views: Array, shown: Array) -> void:
	cameras = views
	surfaces = shown

func remove(body: AABB, solids: Array[AABB]) -> void:
	if solids.is_empty(): return
	gone.get_or_add(body,[]).append_array(solids)
	dirty = true

func cut(body: AABB, opened: Array) -> void:
	holes[body] = opened
	dirty = true

func destroy(body: AABB) -> void:
	ruined[body] = true
	dirty = true

# Frozen's field_rupture.gd tells its room presenter of every damaged unit; city_rupture.gd says it above.
func changed(_unit: Dictionary) -> void:
	pass

func reset() -> void:
	gone.clear()
	ruined.clear()
	holes.clear()
	dirty = true

func _eyes() -> PackedVector3Array:
	var out := PackedVector3Array()
	var views := cameras
	if views.is_empty(): views = [get_viewport().get_camera_3d()]
	for i in views.size():
		var eye: Camera3D = views[i]
		if eye and eye.projection==Camera3D.PROJECTION_PERSPECTIVE and (surfaces.is_empty() or surfaces[i].is_visible_in_tree()):
			out.append(eye.global_position)
	return out

func _process(_dt: float) -> void:
	if rooms.is_empty(): return
	var eyes := _eyes()
	var still := eyes.size()==last.size()
	for i in eyes.size():
		if still and eyes[i].distance_squared_to(last[i])>=TRAVEL*TRAVEL: still = false
	if still and not dirty: return
	last = eyes
	var seen := {}
	for eye in eyes: _around(eye,seen)
	if not dirty and seen==near: return
	near = seen
	dirty = false
	_draw_rooms()

# The floors within reach of the eye, by building.
func _around(eye: Vector3, seen: Dictionary) -> void:
	var here := Vector2i((Vector2(eye.x,eye.z)/CELL).floor())
	for dz in range(-1,2):
		for dx in range(-1,2):
			for body: AABB in cells.get(here+Vector2i(dx,dz),[]):
				if ruined.has(body) or eye.distance_squared_to(eye.clamp(body.position,body.end))>RADIUS*RADIUS: continue
				var story: float = rooms[body][1]
				var at := eye.y-body.position.y
				for level in range(maxi(0,floori((at-4.0)/story)),floori((at+4.0)/story)+1): seen.get_or_add(body,{})[level] = true

func _read(body: AABB) -> Dictionary:
	var row: Array = rooms[body]
	var kinds: PackedByteArray = row[3]
	var levels: PackedByteArray = row[4]
	var b: PackedFloat32Array = row[5]
	var p: PackedFloat32Array = row[6]
	var out := {}
	for i in kinds.size():
		var solid := AABB(Vector3(b[i*6],b[i*6+1],b[i*6+2]),Vector3(b[i*6+3],b[i*6+4],b[i*6+5]))
		var v: Array[Vector3] = []
		for k in range(i*12,i*12+12,3): v.append(Vector3(p[k],p[k+1],p[k+2]))
		out.get_or_add(int(levels[i]),[]).append([int(kinds[i]),Transform3D(v[0],v[1],v[2],v[3]),solid])
	return out

static func _lost(solid: AABB, solids: Array) -> bool:
	for box: AABB in solids:
		if box.position.distance_to(solid.position)<0.002 and box.end.distance_to(solid.end)<0.002: return true
	return false

func _draw_rooms() -> void:
	var draws: Array[Array] = []
	for i in batches.size(): draws.append([])
	var shades: Array[Transform3D] = []
	var rugs: Array[Transform3D] = []
	for body: AABB in near:
		if not floors.has(body): floors[body] = _read(body)
		var lost: Array = gone.get(body,[])
		for level: int in near[body]:
			for item: Array in floors[body].get(level,[]):
				if not lost.is_empty() and _lost(item[2],lost): continue
				draws[item[0]].append(item[1])
				var type := types[item[0]]
				if type=="sofa" and rooms[body][2]:
					var rug: Transform3D = item[1].translated_local(Vector3(0,0.019,0.76))
					rug.basis = rug.basis.scaled_local(Vector3(2.04,1,1.52))
					var footprint := rug*AABB(Vector3(-0.5,-0.035,-0.5),Vector3(1,0.06,1))
					if not holes.get(body,[]).any(func(hole: AABB): return hole.intersects(footprint)): rugs.append(rug)
				if type not in UNSHADED:
					var box: AABB = item[2]
					var center := box.get_center()
					center.y = item[1].origin.y+0.028
					shades.append(Transform3D(Basis.from_scale(Vector3(box.size.x+0.26,1,box.size.z+0.26)),center))
	for i in batches.size(): _fill(batches[i],draws[i])
	_fill(contacts,rugs+shades)
	for i in contacts.visible_instance_count: contacts.set_instance_custom_data(i,Color(1 if i<rugs.size() else 0,0,0,0))

static func _fill(batch: MultiMesh, poses: Array) -> void:
	if batch.instance_count<poses.size(): batch.instance_count = maxi(poses.size(),batch.instance_count*2)
	for i in poses.size(): batch.set_instance_transform(i,poses[i])
	batch.visible_instance_count = poses.size()

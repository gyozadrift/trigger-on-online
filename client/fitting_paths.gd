# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const MAX_PATHS := 64
const MAX_NAME := 24
const MAX_BENDS := preload("res://client/viper_pad.gd").MAX_BENDS

# The eight physical chip positions keep their programming when Main and Sub change names.
var slots: Array = []
var defaults := PackedInt32Array([0,0,0,0,0,0,0,0])
var fixed := PackedInt32Array([0,0,0,0,0,0,0,0])
var selected := PackedInt32Array()

func _init() -> void:
	load_profile({})

static func slot_id(arm: int, position: int) -> int:
	return arm*4+position

func set_default(id: int, index: int) -> void:
	if index>=0 and index<slots[id].size():
		defaults[id] = index

func set_fixed(id: int, index: int) -> void:
	if index>=0 and index<slots[id].size():
		fixed[id] = index

func reset_selection() -> void:
	selected = defaults.duplicate()

func remove(id: int, index: int) -> void:
	if slots[id].size()==1: return
	slots[id].remove_at(index)
	var last: int = slots[id].size()-1
	defaults[id] = mini(defaults[id]-int(index<defaults[id]),last)
	fixed[id] = mini(fixed[id]-int(index<fixed[id]),last)
	selected[id] = mini(selected[id]-int(index<selected[id]),last)

static func _decode_points(coords: Variant) -> Array:
	if not coords is Array or coords.size()>MAX_BENDS+1: return []
	var points: Array = []
	for pair in coords:
		if not pair is Array or pair.size()!=2: return []
		if typeof(pair[0]) not in [TYPE_FLOAT,TYPE_INT] or typeof(pair[1]) not in [TYPE_FLOAT,TYPE_INT]: return []
		var point := Vector2(pair[0],pair[1])
		if not point.is_finite() or point.x<0.0 or point.x>1.0 or absf(point.y)>0.5: return []
		points.append(point)
	return points if points.is_empty() or points.back()==Vector2.RIGHT else []

static func _encode_points(points: Array) -> Array:
	var pairs: Array = []
	for point: Vector2 in points:
		pairs.append([point.x,point.y])
	return pairs

func load_profile(profile: Dictionary) -> void:
	slots.clear()
	defaults.fill(0)
	fixed.fill(0)
	var old := {"name":"Path 1","horizontal":_decode_points(profile.get("route",[])),
		"vertical":_decode_points(profile.get("vertical_route",[]))}
	var saved = profile.get("viper_paths")
	for id in 8:
		var paths: Array = []
		var found_default := false
		var found_fixed := false
		if saved is Array and id<saved.size() and saved[id] is Array:
			for entry in saved[id].slice(0,MAX_PATHS):
				if not entry is Dictionary or not entry.get("name") is String: continue
				var title: String = entry.name.replace("\n"," ").replace("\r"," ").replace("\t"," ").strip_edges().left(MAX_NAME)
				if title.is_empty(): title = "Path %d"%(paths.size()+1)
				if not found_default and is_same(entry.get("default"),true):
					defaults[id] = paths.size()
					found_default = true
				if not found_fixed and is_same(entry.get("fixed"),true):
					fixed[id] = paths.size()
					found_fixed = true
				paths.append({"name":title,"horizontal":_decode_points(entry.get("horizontal",[])),
					"vertical":_decode_points(entry.get("vertical",[]))})
		if paths.is_empty(): paths.append(old.duplicate(true))
		slots.append(paths)
	reset_selection()

func encode() -> Array:
	var saved: Array = []
	for id in slots.size():
		var entries: Array = []
		for path: Dictionary in slots[id]:
			entries.append({"name":path.name,"horizontal":_encode_points(path.horizontal),
				"vertical":_encode_points(path.vertical)})
		if defaults[id]!=0:
			entries[defaults[id]]["default"] = true
		if fixed[id]!=0:
			entries[fixed[id]]["fixed"] = true
		saved.append(entries)
	return saved

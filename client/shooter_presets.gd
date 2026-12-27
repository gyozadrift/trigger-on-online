# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

# Each agent's two own presets for a Shooter slot, kept on this PC. The first preset is the
# loadout's own setting and lives with the agent. Nothing here reaches the server unasked: it
# checks what the field sends.
const PATH := "user://shooter-presets.json"
const LIMIT := 65536
const AGENTS := 32
const Allocation := preload("res://client/fitting_allocation.gd")
const START := [{"allocation":[2,6,4],"pieces":8},{"allocation":[8,2,2],"pieces":1}]
const TRACKING := Allocation.HOUND_TRACKING_DEFAULT

# "agent:slot" -> the two presets. The oldest agents leave first when the file is full.
var kept := {}

static func load_all() -> RefCounted:
	var presets := new()
	if not FileAccess.file_exists(PATH): return presets
	var file := FileAccess.open(PATH,FileAccess.READ)
	if not file or file.get_length()>LIMIT: return presets
	var json := JSON.new()
	if json.parse(file.get_as_text())!=OK or not json.data is Dictionary: return presets
	for key: String in json.data:
		var entries: Variant = json.data[key]
		if entries is Array and entries.size()==2 and entries.all(_valid): presets.kept[key] = entries.map(_clean)
	return presets

static func _valid(entry: Variant) -> bool:
	return entry is Dictionary and Allocation.valid_preset(entry.get("allocation")) and entry.get("pieces") in [1.0,8.0,27.0] \
		and entry.get("tracking") in [0.0,1.0,2.0,3.0,4.0]

static func _clean(entry: Dictionary) -> Dictionary:
	return {"allocation":entry.allocation.map(func(n) -> int: return int(n)),"pieces":int(entry.pieces),"tracking":int(entry.tracking)}

# The slot's presets 2 and 3. A Hound's start with the loadout's tracking until they are set.
func pair(agent: String, slot: int, tracking := TRACKING) -> Array:
	var key := "%s:%d"%[agent,slot]
	if kept.has(key): return kept[key].duplicate(true)
	return START.map(func(entry: Dictionary) -> Dictionary: return entry.duplicate(true).merged({"tracking":tracking}))

func keep(agent: String, slot: int, presets: Array) -> void:
	var key := "%s:%d"%[agent,slot]
	kept.erase(key)
	kept[key] = presets.map(_clean)
	if not agent.is_empty(): _save()

# A recruit has no id before it is saved. Its presets move to the one it gets, or go with its design.
func adopt(agent: String) -> void:
	for slot in 8:
		var key := ":%d"%slot
		if kept.has(key) and not agent.is_empty(): keep(agent,slot,kept[key])
		kept.erase(key)

func _save() -> void:
	var agents := {}
	for key: String in kept:
		if not key.begins_with(":"): agents[key.get_slice(":",0)] = true
	for agent: String in agents.keys().slice(0,maxi(0,agents.size()-AGENTS)):
		for slot in 8: kept.erase("%s:%d"%[agent,slot])
	var named := {}
	for key: String in kept:
		if not key.begins_with(":"): named[key] = kept[key]
	# Written whole beside the old file first, as the device settings are.
	var file := FileAccess.open(PATH+".new",FileAccess.WRITE)
	if not file or not file.store_string(JSON.stringify(named)): return
	file.close()
	DirAccess.rename_absolute(PATH+".new",PATH)

# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const PATH := "user://device-settings.json"
const PREVIOUS := "user://device-settings.previous.json"
const DEFAULTS := {
	"language": "en", "fullscreen": false, "field_details": true, "graphics": "full", "look_sensitivity": 1.0,
	"volume": 0.5, "effects_volume": 1.0, "ambience_volume": 1.0, "music_volume": 1.0,
	"preview_field": "Cityscape A", "preview_weather": "Clear", "preview_time": "Day",
	"preview_group": "B Rank Middle"
}

static func has_saved_device() -> bool:
	return FileAccess.file_exists(PATH) or FileAccess.file_exists(PREVIOUS) or (
		FileAccess.file_exists("user://preferences-0.json") or FileAccess.file_exists("user://preferences-1.json"))

func restore(fields: Array, weather: Array, times: Array) -> Dictionary:
	var values := DEFAULTS.duplicate()
	values.language = "ja" if OS.get_locale_language()=="ja" else "en"
	var saved := _read(PATH)
	if saved.is_empty():
		saved = _read(PREVIOUS)
	if saved.is_empty():
		saved = _previous_device(fields, weather, times)
	for key: String in values:
		var item: Variant = saved.get(key)
		match typeof(values[key]):
			TYPE_BOOL:
				if item is bool: values[key] = item
			TYPE_STRING:
				if item is String: values[key] = item
			TYPE_FLOAT:
				if (item is float or item is int) and is_finite(float(item)):
					values[key] = clampf(item,0.4,2.0) if key=="look_sensitivity" else clampf(item,0.0,1.0)
	if values.language not in ["en","ja"]:
		values.language = "ja" if OS.get_locale_language()=="ja" else "en"
	if values.graphics not in ["full","light"]: values.graphics = DEFAULTS.graphics
	if values.preview_field not in fields: values.preview_field = DEFAULTS.preview_field
	if values.preview_weather not in weather: values.preview_weather = DEFAULTS.preview_weather
	if values.preview_time not in times: values.preview_time = DEFAULTS.preview_time
	return values

func _read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path,FileAccess.READ)
	if not file or file.get_length()>4096:
		return {}
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK or not json.data is Dictionary:
		return {}
	return json.data

func _legacy_integer(value: Variant, low: int, high: int) -> bool:
	return (value is float or value is int) and value>=low and value<=high and value==int(value)

func _valid_previous(record: Dictionary) -> bool:
	if not record.get("locale") in ["en","ja"] or not record.get("fullscreen") is bool:
		return false
	if not _legacy_integer(record.get("shortcut"),0,1) or not _legacy_integer(record.get("volume"),0,100):
		return false
	for key in ["music","effects","ambience"]:
		if record.has(key) and not _legacy_integer(record[key],0,100):
			return false
	return (_legacy_integer(record.get("title_field",1),0,7) and _legacy_integer(record.get("title_weather",0),0,2)
		and _legacy_integer(record.get("title_period",0),0,1) and _legacy_integer(record.get("sensitivity",10),4,20)
		and record.get("detailed",true) is bool)

func _previous_device(fields: Array, weather: Array, times: Array) -> Dictionary:
	# The prototype alternated two revisioned device files. Import only settings
	# owned by this device; a player profile is never an input to this reader.
	var record := {}
	var latest := 0
	for slot in 2:
		var candidate := _read("user://preferences-%d.json"%slot)
		var rev: Variant = candidate.get("revision")
		if not _legacy_integer(rev,latest+1,2147483647) or int(rev)%2!=slot or not _valid_previous(candidate):
			continue
		latest = int(rev)
		record = candidate
	var settings := {}
	for pair in [["locale","language"],["fullscreen","fullscreen"],["detailed","field_details"]]:
		if record.has(pair[0]):
			settings[pair[1]] = record[pair[0]]
	for pair in [["volume","volume"],["effects","effects_volume"],["ambience","ambience_volume"],
			["music","music_volume"],["sensitivity","look_sensitivity"]]:
		var number: Variant = record.get(pair[0])
		if (number is int or number is float) and is_finite(float(number)):
			settings[pair[1]] = float(number)/(10.0 if pair[0]=="sensitivity" else 100.0)
	for pair in [["title_field","preview_field",fields],["title_weather","preview_weather",weather],["title_period","preview_time",times]]:
		var index: Variant = record.get(pair[0])
		if (index is int or index is float) and is_finite(float(index)) and index==int(index) and index>=0 and index<pair[2].size():
			settings[pair[1]] = pair[2][int(index)]
	return settings

func save(values: Dictionary) -> void:
	var local := {}
	for key: String in DEFAULTS:
		local[key] = values.get(key, DEFAULTS[key])
	var prior := _read(PATH)
	# A slider commits on release. Leaving Settings with the same values should
	# not rotate the recovery record or block the next title draw on disk writes.
	if prior == local:
		return
	var temp := PATH+".%d.tmp"%OS.get_process_id()
	var file := FileAccess.open(temp,FileAccess.WRITE)
	if file==null:
		push_error("Could not open device settings: "+error_string(FileAccess.get_open_error()))
		return
	var written := file.store_string(JSON.stringify(local))
	file.close()
	if written and prior.size() == DEFAULTS.size() and prior.has_all(DEFAULTS.keys()):
		# On Windows Godot removes an existing destination before moving the file.
		# Preserve the settled record first so an interrupted publish remains recoverable.
		written = DirAccess.rename_absolute(PATH,PREVIOUS) == OK
	if not written or DirAccess.rename_absolute(temp,PATH)!=OK:
		DirAccess.remove_absolute(temp)
		push_error("Could not finish writing device settings.")

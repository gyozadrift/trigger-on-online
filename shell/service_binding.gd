# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const FILE := "res://shell/service.json"

static func connection() -> Dictionary:
	var file := FileAccess.open(FILE, FileAccess.READ)
	if not file or file.get_length() > 12288:
		return {}
	var data: Variant = JSON.parse_string(file.get_as_text())
	if not data is Dictionary or not data.get("service") is String or not data.get("pins") is String:
		return {}
	return {"url": data.service, "pem": data.pins}

static func arguments() -> PackedStringArray:
	return PackedStringArray(["--binding", FileAccess.get_sha256(FILE)])

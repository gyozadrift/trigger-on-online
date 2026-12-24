# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

static func connection() -> Dictionary:
	if not OS.has_feature("online_dev") or OS.get_environment("TRIGGER_ON_ISSUER_URL").is_empty():
		return {}
	var url := OS.get_environment("TRIGGER_ON_LOBBY_URL")
	var prefix := "https://127.0.0.1:"
	if not url.begins_with(prefix):
		return {}
	var port := url.trim_prefix(prefix)
	if not port.is_valid_int() or str(port.to_int()) != port or port.to_int() < 1 or port.to_int() > 65535:
		return {}
	return {"url": url, "pem": OS.get_environment("TRIGGER_ON_LOBBY_CA_PEM")}

static func arguments() -> PackedStringArray:
	return PackedStringArray()

# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

# Written by a private tool: where each part starts, its size and its SHA-256.
const FILE := "menu-sound.bin"
const PARTS := {
	"title_1.ogg": [0, 1411639, "3b6112afe6a56ccc08451253f6798d6f6bd68163b71e5cca92e5678d071bdfae"],
	"branch.ogg": [1411639, 969119, "faf5366c7ac313dba93aec229935f656786e8418fac662a56ae928cc39dfc118"],
	"ui_press.wav": [2380758, 7664, "60cc77adad1ee8ffdb59b938653531035b80783a02160f7fab4f60f485c4be80"],
}
# Seconds at which a song goes on after its end: its last notes are already laid over this opening.
const LOOP_FROM := {
	"title_1.ogg": 3.456,
	"branch.ogg": 3.429,
}

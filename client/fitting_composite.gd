# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const BASES := ["Asteroid","Hound","Viper","Meteor"]
const NAMES := {
	"Asteroid + Asteroid":"Gimlet", "Asteroid + Viper":"Cobra", "Viper + Asteroid":"Cobra",
	"Hound + Hound":"Hornet", "Hound + Meteor":"Salamander", "Meteor + Hound":"Salamander",
	"Viper + Meteor":"Tomahawk", "Meteor + Viper":"Tomahawk"
}

static func label(first: String, second: String) -> String:
	var pair := first+" + "+second
	return "%s (%s)"%[NAMES[pair],pair] if NAMES.has(pair) else pair

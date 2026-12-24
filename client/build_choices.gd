# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

static func readable(source: Dictionary) -> bool:
	if not source.has("fitting"): return true
	var config: Variant = source.fitting
	if not config is Dictionary or config.get("version") != 1: return false
	for field in ["shooter_defaults","scope_defaults","gun_allocations","gun_recipes","viper_paths"]:
		var size := 8 if field in ["shooter_defaults","viper_paths"] else 2
		if not config.get(field) is Array or config[field].size() != size: return false
	for slot in config.shooter_defaults:
		if not slot is Dictionary or not slot.has_all(["pieces","tracking","pattern","allocation"]) or not _three(slot.allocation): return false
	for scope in config.scope_defaults:
		if not scope is Dictionary or not scope.has_all(["Egret","Ibis","Lightning"]): return false
	for hand in config.gun_allocations:
		if not hand is Array or hand.size() != 4: return false
		for allocation in hand:
			if allocation != null and not _three(allocation): return false
	for pair in config.gun_recipes:
		if not pair is Array or pair.size() not in [0,2]: return false
	for library in config.viper_paths:
		if not library is Array or library.is_empty() or library.size() > 64: return false
		for path in library:
			if not path is Dictionary or not path.has_all(["name","horizontal","vertical"]): return false
			if not path.name is String or not path.horizontal is Array or not path.vertical is Array: return false
	return true

static func _three(value: Variant) -> bool:
	return value is Array and value.size() == 3 and value.all(func(n): return n is int or n is float)

# Godot's JSON reader decodes numbers as floats. Recreate the declared integer
# choices on write while retaining fractional coordinates in custom Viper paths.
static func writable(source: Dictionary) -> Dictionary:
	var result := {}
	for field in ["version","stats","main","sub","main_forms","sub_forms","main_on_left","fitting"]:
		if source.has(field): result[field] = source[field]
	result = result.duplicate(true)
	for stat in result.stats:
		result.stats[stat] = int(result.stats[stat])
	if not result.has("fitting"): return result
	var config: Dictionary = result.fitting
	config.version = int(config.version)
	for shooter in config.shooter_defaults:
		for key in ["pieces","tracking","pattern"]:
			shooter[key] = int(shooter[key])
		_integers(shooter.allocation)
	for scope in config.scope_defaults:
		for rifle in scope: scope[rifle] = int(scope[rifle])
	for hand in config.gun_allocations:
		for shares in hand:
			if shares is Array: _integers(shares)
	return result

static func _integers(shares: Array) -> void:
	for i in shares.size():
		shares[i] = int(shares[i])

static func field_position(build: Dictionary) -> String:
	var slots: Array = build.main + build.sub
	var ranged := slots.any(func(chip): return chip in ["Asteroid","Hound","Viper","Meteor"])
	var title := "Support"
	if slots.any(func(chip): return chip in ["Egret","Lightning","Ibis"]):
		title = "Sniper"
	elif slots.any(func(chip): return chip in ["Kogetsu","Raygust","Scorpion"]):
		title = "All-Rounder" if ranged else "Attacker"
	elif (build.main_forms + build.sub_forms).any(func(form): return form != ""):
		title = "Gunner"
	elif ranged:
		title = "Shooter"
	return title

static func reserve_hundredths(build: Dictionary, rules: Dictionary) -> int:
	var chips := preload("res://client/fitting_readout.gd").fitted_chips(build.main,build.sub)
	var gear: Dictionary = rules.equipment
	return int(build.stats.trion)*int(gear.trion_per_rating) - chips*int(gear.trion_per_chip)

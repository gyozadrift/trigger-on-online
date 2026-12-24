# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

# One of a field's six weather and time conditions. Every value was recorded
# from frozen arena_view.gd::set_conditions and the field's own night lighting
# when the scene was baked, for
# every property that differs between any two conditions. Applying one
# condition therefore never depends on which was applied before.

static func apply(scenery: Node3D, condition: String) -> bool:
	var table: Variant = scenery.get_meta("conditions",null)
	if not table is Dictionary or not table.get(condition) is Dictionary: return false
	var state: Dictionary = table[condition]
	for path: NodePath in state.nodes:
		var node := scenery.get_node_or_null(path)
		if not node: return false
		var values: Dictionary = state.nodes[path]
		for property in values: node.set(property,values[property])
	for row: Array in state.materials:
		var material: Material = row[0]
		for property in row[1]: material.set(property,row[1][property])
	for child in scenery.get_children():
		if child is WorldEnvironment:
			for property in state.environment: child.environment.set(property,state.environment[property])
	var deep := scenery.get_meta("underwater_environment",null) as Environment
	if not deep: return false
	for property in state.underwater: deep.set(property,state.underwater[property])
	return true

# The rain or snow volume of the applied condition, which frozen keeps ahead
# of the eye (arena_view.gd::sync).
static func precipitation(scenery: Node3D) -> GPUParticles3D:
	for child in scenery.get_children():
		if child is GPUParticles3D and child.visible: return child
	return null

static func place(drops: GPUParticles3D, eye: Camera3D) -> void:
	drops.global_position = eye.global_position-eye.global_basis.z*5.0+Vector3.UP*7.5

# Frozen main.gd, each frame: on the river, an eye below the surface and inside
# the channel sees through the underwater environment; otherwise the field's.
static func eye_environment(eye: Vector3, level: float, underwater: Environment, surface: Script) -> Environment:
	return underwater if under_surface(eye,level,surface) else null

static func under_surface(point: Vector3, level: float, surface: Script) -> bool:
	return point.y < level-0.04 and surface.in_water(Vector2(point.x,point.z),level)

# Frozen sound.gd::_world_bus on the river: a sound and the ear on opposite
# sides of the surface meet through "Across water"; both below it, "Submerged".
static func world_bus(source: Vector3, ear: Vector3, level: float, surface: Script) -> StringName:
	var wet_ear := under_surface(ear,level,surface)
	if under_surface(source,level,surface) != wet_ear: return &"Across water"
	return &"Submerged" if wet_ear else &"Effects"

# What frozen field_ambience.gd asks of the match (`world.rank_stage`,
# `world.conditions`, `world.ice`), answered from the baked scene.
class Stage extends RefCounted:
	const STEP := 0.125  # weather_shelter.gd
	var bounds: Rect2
	var structures := {}
	var structure_bins := {}  # candidates() scans; a detail sound is rare
	var fans: PackedVector3Array
	var area: Rect2
	var heights: Image

	# The highest roof or solid over a point, as frozen painted it for rain shelter.
	func height_at(at: Vector2, _from: float, _to: float, _swimming: bool, open: float) -> float:
		var texel := Vector2i(((at-area.position)/STEP).floor())
		if texel.x < 0 or texel.y < 0 or texel.x >= heights.get_width() or texel.y >= heights.get_height(): return open
		return heights.get_pixelv(texel).r

	func nearest_rooftop_fan(ear: Vector3, radius: float) -> Vector3:
		var nearest := Vector3.INF
		var limit := radius*radius
		for center in fans:
			var distance := ear.distance_squared_to(center)
			if distance < limit:
				limit = distance
				nearest = center
		return nearest

	func candidates(_bins: Dictionary, rect: Rect2) -> Array:
		var found := []
		for owner: AABB in structures:
			if rect.intersects(Rect2(owner.position.x,owner.position.z,owner.size.x,owner.size.z),true): found.append(owner)
		return found

class Field extends RefCounted:
	var rank_stage: Stage
	var conditions
	var ice := {"active":false,"broken":{}}

static func ambience_field(scenery: Node3D, conditions, frozen_river: bool) -> Field:
	var sources: Variant = scenery.get_meta("ambience_sources",null)
	var shelter: Variant = scenery.get_meta("weather_shelter",null)
	if not sources is Dictionary or not shelter is Dictionary or not shelter.get("heights") is Image: return null
	var stage := Stage.new()
	stage.bounds = sources.bounds
	stage.fans = sources.fans
	for row: Array in sources.structures:
		stage.structures[row[0]] = {"kind":row[1]}
		if row[2]: stage.structures[row[0]].window_seed = 0
	stage.area = shelter.area
	stage.heights = shelter.heights
	var field := Field.new()
	field.rank_stage = stage
	field.conditions = conditions
	field.ice.active = frozen_river
	return field

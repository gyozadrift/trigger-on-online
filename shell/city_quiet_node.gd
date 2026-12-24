# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Node3D
# Stands in for a frozen scenery script that the baked scene does not carry
# (mall_lighting.gd on "ShopLights"), so frozen field_rupture.gd can call it.
# It changes nothing.

func set_fixture_intact(_body: AABB, _intact: bool) -> void:
	pass

func reset() -> void:
	pass

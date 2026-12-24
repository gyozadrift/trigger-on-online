# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

# Local origin is the braced agent's mid-height. X and Z are measured in
# footprint radii; Y stays in meters when the user widens the enclosure.
const SIDES := 6
# Seat the crystal's widest section at the soles. The lower cap passes
# through an upper floor or roof and encloses the lead boot on a slope.
const CENTER_Y := -0.15
const UPPER_TIP := Vector3(0,CENTER_Y+1.45,0)
const LOWER_TIP := Vector3(0,CENTER_Y-1.45,0)
static var lower_ring := _ring(CENTER_Y-0.75)
static var upper_ring := _ring(CENTER_Y+0.75)
static var planes := _planes()

static func world_scale(radius: float,vertical_scale := 1.0) -> Vector3:
	return Vector3(radius,vertical_scale,radius)

static func _ring(height: float) -> PackedVector3Array:
	var points := PackedVector3Array()
	for i in SIDES:
		var angle := i*TAU/SIDES+PI/12.0
		points.append(Vector3(cos(angle),height,sin(angle)))
	return points

static func _planes() -> Array[Plane]:
	var faces: Array[Plane] = []
	for i in SIDES:
		var j := (i+1)%SIDES
		# Godot's three-point Plane uses the clockwise face normal.
		faces.append(Plane(lower_ring[i],lower_ring[j],upper_ring[j]))
		faces.append(Plane(upper_ring[i],upper_ring[j],UPPER_TIP))
		faces.append(Plane(lower_ring[j],lower_ring[i],LOWER_TIP))
	return faces

static func shell_mesh() -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in SIDES:
		var j := (i+1)%SIDES
		var wall := PackedVector3Array([lower_ring[i],lower_ring[j],upper_ring[j],lower_ring[i],upper_ring[j],upper_ring[i]])
		var coords := PackedVector2Array([Vector2(0,0),Vector2(1,0),Vector2(1,1),Vector2(0,0),Vector2(1,1),Vector2(0,1)])
		for k in wall.size():
			surface.set_normal(planes[3*i].normal)
			surface.set_uv(coords[k])
			surface.set_uv2(Vector2.ZERO)
			surface.add_vertex(wall[k])
		var triangle_uv := PackedVector2Array([Vector2(0,0),Vector2(1,0),Vector2(0,1)])
		var caps := [PackedVector3Array([upper_ring[i],upper_ring[j],UPPER_TIP]),
			PackedVector3Array([lower_ring[j],lower_ring[i],LOWER_TIP])]
		for cap in caps.size():
			for k in 3:
				surface.set_normal(planes[3*i+1+cap].normal)
				surface.set_uv(triangle_uv[k])
				surface.set_uv2(Vector2(1,0))
				surface.add_vertex(caps[cap][k])
	return surface.commit()

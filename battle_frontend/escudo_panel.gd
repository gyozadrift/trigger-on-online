# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const SIZE := Vector3(2.4,2.0,0.54)
static func shell_mesh() -> ArrayMesh:
	var perimeter := PackedVector2Array([Vector2(-0.47,-0.5),Vector2(0.47,-0.5),
		Vector2(0.5,-0.35),Vector2(0.5,0.35),Vector2(0.47,0.5),
		Vector2(-0.47,0.5),Vector2(-0.5,0.35),Vector2(-0.5,-0.35)])
	var shell := SurfaceTool.new()
	shell.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in perimeter.size():
		var p := perimeter[i]
		var q := perimeter[(i+1)%perimeter.size()]
		var a := Vector3(p.x,-0.5,p.y)
		var b := Vector3(q.x,-0.5,q.y)
		var c := a+Vector3.UP
		var d := b+Vector3.UP
		var normal := Vector3(q.y-p.y,0,p.x-q.x).normalized()
		for v: Vector3 in [a,b,c,c,b,d]:
			shell.set_normal(normal)
			shell.add_vertex(v)
		for v: Vector3 in [Vector3.UP*0.5,c,d]:
			shell.set_normal(Vector3.UP)
			shell.add_vertex(v)
		for v: Vector3 in [Vector3.DOWN*0.5,b,a]:
			shell.set_normal(Vector3.DOWN)
			shell.add_vertex(v)
	return shell.commit()

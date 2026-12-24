# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends MeshInstance3D

const INK := Color("#81edd1")
const BLOCKED := Color("#ffa46d")
var course := ImmediateMesh.new()
var wait := 0.0
var obstructed := false

func _ready() -> void:
	mesh = course
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var paint := StandardMaterial3D.new()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.cull_mode = BaseMaterial3D.CULL_DISABLED
	paint.vertex_color_use_as_albedo = true
	material_override = paint
	hide()

func show_course(combat: RefCounted, actor: Dictionary, target: Vector3, mirror: bool, path: Dictionary, camera: Camera3D, dt: float, hand: String) -> void:
	wait -= dt
	if visible and wait>0.0:
		return
	wait = 1.0/24.0
	var guide: Dictionary = combat.viper_guide(actor,target,mirror,path.horizontal,path.vertical,hand)
	var points: PackedVector3Array = guide.points
	obstructed = guide.blocked
	course.clear_surfaces()
	if points.size()<2:
		hide()
		return
	course.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(1,points.size()):
		var from := points[i-1]
		var to := points[i]
		var length := from.distance_to(to)
		var direction := from.direction_to(to)
		var distance := 0.36 if i==1 else 0.0
		while distance<length:
			var a := from+direction*distance
			var b := from+direction*minf(distance+0.18,length)
			_stroke(a,b,camera,INK)
			distance += 0.56
	var mark := points[-1]
	var right := camera.global_basis.x
	var up := camera.global_basis.y
	if obstructed:
		mark += mark.direction_to(camera.global_position)*0.035
		for side: float in [-1.0,1.0]:
			var axis := (right+side*up)*0.11
			_stroke(mark-axis,mark+axis,camera,BLOCKED)
	else:
		var previous := mark+right*0.15
		for i in range(1,13):
			var angle := i*TAU/12.0
			var next := mark+(right*cos(angle)+up*sin(angle))*0.15
			_stroke(previous,next,camera,INK)
			previous = next
	course.surface_end()
	show()

func _stroke(a: Vector3,b: Vector3,camera: Camera3D,color: Color) -> void:
	var width := (b-a).cross(camera.global_position-(a+b)*0.5).normalized()*0.015
	if width.is_zero_approx():
		width = camera.global_basis.x*0.015
	for point: Vector3 in [a-width,a+width,b+width,a-width,b+width,b-width]:
		course.surface_set_color(color)
		course.surface_add_vertex(point)

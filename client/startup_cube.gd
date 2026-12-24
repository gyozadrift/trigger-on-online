# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Control

const PLATE := preload("res://client/startup/startup.png")
const CUBE := preload("res://client/startup/startup_cube.gdshader")

var black_cube := false:
	set(value):
		black_cube = value
		if is_instance_valid(cube.material):
			cube.material.set_shader_parameter(&"black_cube", value)

var cube := ColorRect.new()
var first_draw_usec := -1

func _ready() -> void:
	black_cube = randi_range(0,19) < 4
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var surface := ShaderMaterial.new()
	surface.shader = CUBE
	surface.set_shader_parameter(&"black_cube", black_cube)
	cube.material = surface
	cube.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(cube)
	resized.connect(_layout)
	_layout()
	RenderingServer.frame_post_draw.connect(_first_presented,CONNECT_ONE_SHOT)
	RenderingServer.frame_pre_draw.connect(_advance_cube)

func opening_complete() -> bool:
	return cube.material.get_shader_parameter(&"elapsed") >= 0.20

func begin_presentation() -> void:
	first_draw_usec = -1
	cube.material.set_shader_parameter(&"elapsed",0.0)
	if not RenderingServer.frame_post_draw.is_connected(_first_presented):
		RenderingServer.frame_post_draw.connect(_first_presented,CONNECT_ONE_SHOT)
	show()

func finish() -> void:
	if RenderingServer.frame_pre_draw.is_connected(_advance_cube):
		RenderingServer.frame_pre_draw.disconnect(_advance_cube)
	hide()

func _first_presented() -> void:
	# Initial pipeline setup precedes the first visible pose. Start its clock
	# only after that frame has rendered so the second pose advances one frame.
	first_draw_usec = Time.get_ticks_usec()

func _advance_cube() -> void:
	var elapsed := 0.0 if first_draw_usec < 0 else (Time.get_ticks_usec() - first_draw_usec) / 1000000.0
	cube.material.set_shader_parameter(&"elapsed", elapsed)

func _layout() -> void:
	var scale_factor := minf(size.x / 1280.0, size.y / 720.0)
	cube.size = Vector2(384,384) * scale_factor
	cube.position = size * 0.5 - Vector2(192,220) * scale_factor
	queue_redraw()

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO,size),Color("#070c15"))
	var plate_size := Vector2(1280,720) * minf(size.x / 1280.0,size.y / 720.0)
	draw_texture_rect(PLATE, Rect2((size - plate_size) * 0.5,plate_size),false)

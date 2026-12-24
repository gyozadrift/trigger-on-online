# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Control

const PAPER := Color("#edf4e9")
const MINT := Color("#80edc3")
const RULE := Color("#344e5a")
const MUTED := Color("#afc6cb")
const BASE := Vector2(1280,720)

var chart := TextureRect.new()
var chart_field := ""
var field := ""
var seat := ""
var conditions := ""
var status := ""
var progress := 0.0
var display: Font
var mono: Font

func setup(display_font: Font, mono_font: Font) -> void:
	name = "FieldTransfer"
	display = display_font
	mono = mono_font
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(chart)
	chart.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chart.set_process(false)
	resized.connect(_place_chart)
	_place_chart()
	hide()

func _place_chart() -> void:
	var factor := minf(size.x/BASE.x,size.y/BASE.y)
	chart.size = Vector2(692,474)
	chart.position = (size-BASE*factor)*0.5+Vector2(514,115)*factor
	chart.scale = Vector2.ONE*factor
	queue_redraw()

# The title has already built this exact layout. Keep a single static chart
# ready so a deploy click only changes visibility and text.
func chart_field_plan(choice: String, texture: Texture2D) -> void:
	if chart_field == choice: return
	chart.texture = texture
	chart_field = choice
	chart.visible = chart_field == field
	queue_redraw()

func open(choice: String, destination: String, weather: String, period: String, first_step: String) -> void:
	field = choice
	seat = destination
	conditions = "%s  /  %s"%[tr(weather),tr(period)] if not weather.is_empty() else ""
	chart.visible = chart_field==field
	set_step(first_step,0.02)
	show()

func set_step(caption: String, fraction: float) -> void:
	status = caption
	progress = fraction
	queue_redraw()

func present() -> void:
	# Yield past presentation and resume on the main loop, outside the draw.
	var tree := get_tree()
	if DisplayServer.get_name()!="headless":
		await RenderingServer.frame_post_draw
	await tree.process_frame

func _draw() -> void:
	if not display: return
	draw_rect(Rect2(Vector2.ZERO,size),Color("#0d1b26"))
	var factor := minf(size.x/BASE.x,size.y/BASE.y)
	draw_set_transform((size-BASE*factor)*0.5,0,Vector2.ONE*factor)
	for i in 3:
		var start := Vector2(65+i*8,57)
		draw_line(start,start+Vector2(-7,19),MINT,4,true)
	draw_string(mono,Vector2(102,72),tr("BORDER  /  FIELD TRANSFER"),HORIZONTAL_ALIGNMENT_LEFT,-1,17,PAPER)
	draw_line(Vector2(58,95),Vector2(1220,95),RULE)
	draw_string(mono,Vector2(61,274),tr(seat).to_upper(),HORIZONTAL_ALIGNMENT_LEFT,-1,19,MINT)
	var field_label := tr(field)
	var font_size := mini(66,floori(440.0*66.0/maxf(display.get_string_size(field_label,HORIZONTAL_ALIGNMENT_LEFT,-1,66).x,1.0)))
	draw_string(display,Vector2(58,349),field_label,HORIZONTAL_ALIGNMENT_LEFT,-1,font_size,PAPER)
	draw_string(mono,Vector2(62,391),conditions,HORIZONTAL_ALIGNMENT_LEFT,-1,21,MUTED)
	if not chart.visible:
		var center := Vector2(860,352)
		for radius: float in [50.0,96.0,144.0]:
			draw_arc(center,radius,0,TAU,96,RULE,1.3,true)
		draw_line(center+Vector2.LEFT*163,center+Vector2.RIGHT*163,RULE)
		draw_line(center+Vector2.UP*163,center+Vector2.DOWN*163,RULE)
		draw_circle(center,4.0,MINT)
	draw_line(Vector2(58,611),Vector2(1220,611),RULE)
	draw_string(mono,Vector2(61,654),tr(status),HORIZONTAL_ALIGNMENT_LEFT,-1,19,PAPER)
	draw_rect(Rect2(58,674,1162,3),RULE)
	draw_rect(Rect2(58,674,1162*progress,3),MINT)

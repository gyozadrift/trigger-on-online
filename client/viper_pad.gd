# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Control

signal changed(points: Array)

const MINT := Color("#71f1c0")
const FIELD := Color("#101f2c")
const LINES := Color("#2d4351")
const PAD := 26.0
const MAX_BENDS := 8
var bend_limit := 5

var points: Array = []
var dragging := -1
var selected := 0
var by_depth := false

func _order_points() -> void:
	if not by_depth or points.is_empty():
		return
	var moving: Vector2 = points[selected]
	while selected>0 and points[selected-1].x>moving.x:
		points[selected]=points[selected-1]
		selected-=1
	while selected+1<points.size() and points[selected+1].x<moving.x:
		points[selected]=points[selected+1]
		selected+=1
	points[selected]=moving
	if dragging>=0:
		dragging = selected

func _ready() -> void:
	focus_mode = Control.FOCUS_ALL
	focus_entered.connect(queue_redraw)
	focus_exited.connect(queue_redraw)

func _plot(p: Vector2) -> Vector2:
	return Vector2(PAD + p.x * (size.x - PAD * 2.0), size.y * 0.5 + p.y * (size.y - PAD * 2.0))

func _relative(p: Vector2) -> Vector2:
	return Vector2(clampf((p.x - PAD) / (size.x - PAD * 2.0), 0.04, 0.97), clampf((p.y - size.y * 0.5) / (size.y - PAD * 2.0), -0.5, 0.5))

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), FIELD)
	if has_focus():
		draw_rect(Rect2(Vector2.ONE,size-Vector2.ONE*2),Color("#b1c3c9"),false,2)
	for i in range(11):
		var x := _plot(Vector2(i * 0.1, 0)).x
		draw_line(Vector2(x, PAD), Vector2(x, size.y - PAD), LINES, 1)
	for i in range(7):
		var y := lerpf(PAD, size.y - PAD, i / 6.0)
		draw_line(Vector2(PAD, y), Vector2(size.x - PAD, y), LINES, 1)
	var previous := _plot(Vector2.ZERO)
	for index in points.size():
		var next := _plot(points[index])
		draw_line(previous, next, MINT, 3, true)
		draw_circle(next, 7, FIELD)
		draw_arc(next, 7, 0, TAU, 24, MINT, 2, true)
		if has_focus() and selected == index:
			draw_arc(next,12,0,TAU,32,Color.WHITE,2,true)
		previous = next
	var end := _plot(Vector2.RIGHT)
	draw_line(previous, end, MINT, 3, true)
	draw_circle(_plot(Vector2.ZERO), 5, Color.WHITE)
	draw_arc(end, 8, 0, TAU, 24, Color.WHITE, 2, true)

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			grab_focus()
			dragging = -1
			for i in points.size():
				if _plot(points[i]).distance_to(event.position) < 15:
					dragging = i
					break
			if dragging < 0 and points.size() < bend_limit:
				points.append(_relative(event.position))
				dragging = points.size() - 1
			if dragging >= 0:
				selected = dragging
			_order_points()
			queue_redraw()
			changed.emit(points.duplicate())
		else:
			dragging = -1
		accept_event()
	elif event is InputEventMouseMotion and dragging >= 0 and dragging < points.size():
		points[dragging] = _relative(event.position)
		_order_points()
		changed.emit(points.duplicate())
		queue_redraw()
		accept_event()
	elif event is InputEventKey and event.pressed:
		match event.keycode:
			KEY_INSERT:
				if not event.echo and points.size() < bend_limit:
					var previous: Vector2 = points.back() if not points.is_empty() else Vector2.ZERO
					points.append(previous.lerp(Vector2.RIGHT,0.5).clamp(Vector2(0.04,-0.5),Vector2(0.97,0.5)))
					selected = points.size()-1
			KEY_DELETE, KEY_BACKSPACE:
				if not event.echo and not points.is_empty():
					points.remove_at(selected)
					selected = maxi(0,selected-1)
			KEY_SPACE:
				if not event.echo and not points.is_empty():
					selected = (selected+1) % points.size()
			KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN:
				if not points.is_empty():
					var offset := Vector2(int(event.keycode==KEY_RIGHT)-int(event.keycode==KEY_LEFT),
						int(event.keycode==KEY_DOWN)-int(event.keycode==KEY_UP))*0.025
					points[selected] = (Vector2(points[selected])+offset).clamp(Vector2(0.04,-0.5),Vector2(0.97,0.5))
			_:
				return
		_order_points()
		changed.emit(points.duplicate())
		queue_redraw()
		accept_event()

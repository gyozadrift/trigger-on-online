# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Control

const Names := preload("res://shell/agent_names.gd")
const AgentCard := preload("res://shell/watch_agent_card.gd")
const TAG_HEIGHT := 21.0
const TAG_WIDEST := 132.0
const TAG_FONT := 13
const PAPER := Color("#112230")
const TRACK := Color("#526370")
var font: Font
var palette: Array
var tags := []
var squads := []  # Each squad's name as its tags carry it (Names.squad_tags).
var inspector := AgentCard.new()
var hovered_id := -1
var inspection_enabled := true
var pointer := Vector2.INF
var field_bounds := Rect2()
var placements: Array[Vector2] = []
var next_card_update := 0
var recorded := false

func setup_replay(body: Font,heading: Font,mono: Font,colors: Array) -> void:
    recorded = true
    setup(body,heading,mono,colors)

func setup(body: Font,heading: Font,mono: Font,colors: Array) -> void:
    mouse_filter = Control.MOUSE_FILTER_IGNORE
    font = heading
    palette = colors
    for radius in range(1,6):
        placements.append(Vector2(0,-radius))
        for y in range(-radius,radius+1):
            for x in range(-radius,radius+1):
                if maxi(absi(x),absi(y))==radius and (x!=0 or y!=-radius):
                    placements.append(Vector2(x,y))
    add_child(inspector)
    inspector.build(body,heading,mono,recorded)
    inspector.hide()
    get_window().mouse_exited.connect(_clear_pointer)

func _clear_pointer() -> void:
    pointer = Vector2.INF
    _inspect_hover()

func _input(event: InputEvent) -> void:
    if is_visible_in_tree() and event is InputEventMouseMotion:
        pointer = event.position
        _inspect_hover()

func track(agents: Array) -> void:
    tags.clear()
    field_bounds = Rect2(4,58,1272,588 if recorded else 608)
    for actor: Dictionary in agents:
        if not actor.alive: continue
        var tag := {"point":actor.point,"actor":actor,"team":actor.team,"name":_tag_name(actor)}
        tag.size = Vector2(ceilf(font.get_string_size(tag.name,HORIZONTAL_ALIGNMENT_LEFT,-1,TAG_FONT).x)+8,TAG_HEIGHT)
        if not recorded: tag.health = clampf(actor.trion/maxf(1.0,actor.max_trion),0,1)
        tags.append(tag)
    var occupied: Array[Rect2] = []
    for tag: Dictionary in tags:
        var best := Rect2()
        var min_overlap := INF
        for offset: Vector2 in placements:
            var pos: Vector2 = (tag.point+offset*(tag.size+Vector2(4,4))-tag.size*0.5).clamp(field_bounds.position,field_bounds.end-tag.size).round()
            var box := Rect2(pos,tag.size)
            var overlap := 0.0
            for previous: Rect2 in occupied:
                overlap += previous.intersection(box).get_area()
            for other: Dictionary in tags:
                if box.grow(3).has_point(other.point):
                    overlap += tag.size.x*tag.size.y
            if overlap<min_overlap:
                min_overlap = overlap
                best = box
            if is_zero_approx(overlap):
                break
        tag.box = best
        occupied.append(best.grow(2))
    _inspect_hover()
    queue_redraw()

# The squad, then which of its agents.
func _tag_name(actor: Dictionary) -> String:
    return Names.fit("%s "+str(actor.member+1),[squads[actor.team]],font,TAG_FONT,TAG_WIDEST)

func tag_at(local_pointer: Vector2) -> Dictionary:
    var selected: Dictionary = {}
    if not inspection_enabled or not field_bounds.has_point(local_pointer):
        return selected
    var nearest := 9.0*9.0
    for tag: Dictionary in tags:
        if tag.box.has_point(local_pointer):
            return tag
        var distance: float = tag.point.distance_squared_to(local_pointer)
        if distance<nearest:
            selected = tag
            nearest = distance
    return selected

func _inspect_hover() -> void:
    var local_pointer := get_global_transform_with_canvas().affine_inverse()*pointer if pointer.is_finite() else Vector2.INF
    var selected := tag_at(local_pointer)
    if selected.is_empty():
        if hovered_id>=0:
            hovered_id = -1
            inspector.hide()
            queue_redraw()
        return
    var now := Time.get_ticks_msec()
    if selected.actor.id!=hovered_id or now>=next_card_update:
        inspector.inspect(selected.actor,palette[selected.team])
        next_card_update = now+125
    hovered_id = selected.actor.id
    var offset := Vector2(18,12)
    var pos := local_pointer+offset
    if pos.x+inspector.size.x>field_bounds.end.x:
        pos.x = local_pointer.x-offset.x-inspector.size.x
    if pos.y+inspector.size.y>field_bounds.end.y:
        pos.y = local_pointer.y-offset.y-inspector.size.y
    inspector.position = pos.clamp(field_bounds.position,field_bounds.end-inspector.size).round()
    inspector.show()
    queue_redraw()

func set_inspection(enabled: bool) -> void:
    inspection_enabled = enabled
    _inspect_hover()

func _draw() -> void:
    for tag: Dictionary in tags:
        var point: Vector2 = tag.point
        var box: Rect2 = tag.box
        var tip := point.clamp(box.position,box.end)
        draw_line(point,tip,PAPER,3.0,true)
        draw_line(point,tip,palette[tag.team],1.5,true)
    for tag: Dictionary in tags:
        var box: Rect2 = tag.box
        var color: Color = palette[tag.team]
        draw_rect(box,PAPER)
        if tag.actor.id==hovered_id:
            draw_rect(box.grow(1),color,false,2)
        draw_string(font,box.position+Vector2(0,15),tag.name,HORIZONTAL_ALIGNMENT_CENTER,box.size.x,TAG_FONT,color)
        if recorded: continue
        var bar := Rect2(box.position+Vector2(2,18),Vector2(box.size.x-4,2))
        draw_rect(bar,TRACK)
        bar.size.x *= tag.health
        draw_rect(bar,color)

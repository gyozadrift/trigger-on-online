# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Control

const AXES := ["Trion","Attack","Def / Support","Mobility","Skill","Range","Command","Special tactics"]
const GRID_LIMIT := 10.0
const PLOT_RESERVE := 12.0
const GRID := Color("#405462")
const OUTLINE := Color("#8ef3cc")
var values: Array = []:
    set(next):
        values = next
        if plot:
            plot.queue_redraw()
var font: Font
var japanese := false
const AXES_JA := ["トリオン","攻撃","防御・援護","機動","技術","射程","指揮","特殊戦術"]
var plot: Control

func _ready() -> void:
    # Plot at its real scale. The chart's rectangle clips extreme values before
    # they can paint into nearby controls.
    clip_contents = true
    mouse_filter = Control.MOUSE_FILTER_IGNORE
    plot = Control.new()
    plot.mouse_filter = Control.MOUSE_FILTER_IGNORE
    add_child(plot)
    plot.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    plot.draw.connect(_draw_plot)

func ring_ratio(value: float) -> float:
    return value/PLOT_RESERVE

func spoke_value(index: int) -> float:
    return maxf(GRID_LIMIT,values[index])

func _draw_plot() -> void:
    if values.size()!=AXES.size() or not font:
        return
    var center := size*0.5
    var radius := minf(size.x*0.29,size.y*0.36)
    var fill := PackedVector2Array()
    var captions := []
    for ring in [2,4,6,8,10]:
        var polygon := PackedVector2Array()
        for i in 9:
            var axis := Vector2.UP.rotated((i%8)*TAU/8.0)
            polygon.append(center+axis*radius*ring_ratio(ring))
        plot.draw_polyline(polygon,Color("#79949d") if ring==10 else GRID,1.6 if ring==10 else 1.0,true)
    for i in 8:
        var radial := Vector2.UP.rotated(i*TAU/8.0)
        plot.draw_line(center,center+radial*radius*ring_ratio(spoke_value(i)),GRID,1.0,true)
        fill.append(center+radial*radius*ring_ratio(maxf(0.0,values[i])))
        var score := str(int(values[i]))
        var caption := "%s  %s"%[AXES_JA[i] if japanese else AXES[i],score]
        var width := font.get_string_size(caption,HORIZONTAL_ALIGNMENT_LEFT,-1,15).x
        var at := center+radial*(radius+16.0)
        # Put text beside each ray so the vertex remains visible past the outer ring.
        if absf(radial.x)<0.1:
            at.x += 12.0
            at.y += 5.0
        else:
            if radial.x<0.0:
                at.x -= width
            at.y += 21.0 if radial.y < -0.1 else -10.0
        at.x = clampf(at.x,4.0,size.x-width-4.0)
        captions.append([caption,at,width])
    for i in 8:
        if values[i] < 0:
            continue
        var next := (i+1)%8
        if values[next] >= 0:
            if values[i] > 0 and values[next] > 0:
                plot.draw_colored_polygon(PackedVector2Array([center,fill[i],fill[next]]),Color("#66d8be53"))
            plot.draw_line(fill[i],fill[next],OUTLINE,2.0,true)
        plot.draw_circle(fill[i],3.2,Color("#d4fff0"))
    for vertex: Vector2 in fill:
        if Rect2(Vector2.ZERO,size).grow(-4.0).has_point(vertex):
            continue
        var axis := center.direction_to(vertex)
        var edge := minf((center.x-5.0)/maxf(absf(axis.x),0.001),(center.y-5.0)/maxf(absf(axis.y),0.001))
        var tip := center+axis*edge
        var base := tip-axis*7.0
        var arrow := PackedVector2Array([base+axis.orthogonal()*6.0,tip,base-axis.orthogonal()*6.0])
        plot.draw_polyline(arrow,Color("#101c2a"),6.0,true)
        plot.draw_polyline(arrow,Color("#ecfff7"),2.0,true)
    # Keep the numeric readout visible even where a large polygon crosses it.
    for entry: Array in captions:
        var at: Vector2 = entry[1]
        plot.draw_rect(Rect2(at-Vector2(3,16),Vector2(entry[2]+6,21)),Color("#101c2af5"))
        plot.draw_string(font,at,entry[0],HORIZONTAL_ALIGNMENT_LEFT,-1,15,Color("#edf4ef"))
    var tick := center+Vector2.UP.rotated(TAU/16.0)*radius*ring_ratio(GRID_LIMIT)
    plot.draw_string(font,tick+Vector2(3,2),"10",HORIZONTAL_ALIGNMENT_LEFT,-1,12,Color("#b3c9ca"))

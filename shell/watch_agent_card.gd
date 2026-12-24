# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Control

const Chart := preload("res://client/parameter_chart.gd")
const Reach := preload("res://client/equipment_range.gd")
const Names := preload("res://shell/agent_names.gd")
const Choices := preload("res://client/build_choices.gd")
const PANEL := Color("#112230")
const TEXT := Color("#f1f4e9")
const MUTED := Color("#aec2ca")
const LINE := Color("#3a5160")
const CARD_SIZE := Vector2(468,314)
var body: Font
var heading: Font
var mono: Font
var stripe: ColorRect
var identity: Label
var callsign: Label
var reserve: Label
var reserve_fill: ColorRect
var forecast: Label
var banks: Array = []
var stat_values: Array[Label] = []
var status: Label
var hands: Array[Label] = []

func build(body_font: Font,heading_font: Font,mono_font: Font,recorded := false) -> void:
    body = body_font
    heading = heading_font
    mono = mono_font
    size = Vector2(340,137) if recorded else CARD_SIZE
    mouse_filter = Control.MOUSE_FILTER_IGNORE
    _rect(Rect2(0,0,size.x,size.y),PANEL)
    stripe = _rect(Rect2(0,0,size.x,3),TEXT)
    identity = _label(Rect2(13,7,440,20),14,mono,MUTED)
    callsign = _label(Rect2(13,25,201,32),23,heading,TEXT)
    callsign.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
    if recorded:
        identity.size.x = 314
        callsign.size.x = 314
        _rect(Rect2(13,59,314,1),LINE)
        for i in 2:
            hands.append(_label(Rect2(13+i*157,66,155,25),15,body,TEXT))
        status = _label(Rect2(13,99,314,25),14,body,MUTED)
        return
    reserve = _label(Rect2(239,28,215,26),14,mono,TEXT)
    reserve.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
    _rect(Rect2(14,59,440,3),LINE)
    reserve_fill = _rect(Rect2(14,59,440,3),TEXT)
    for side in 2:
        var y := 68+side*47
        var hand := _label(Rect2(14,y,330,18),13,mono,MUTED)
        var chips: Array[Label] = []
        for slot in 4:
            var label := _label(Rect2(14+slot*110,y+18,108,23),15,body,TEXT)
            label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
            chips.append(label)
        banks.append({"hand":hand,"chips":chips})
    _rect(Rect2(14,163,440,1),LINE)
    for i in 8:
        var x := 14 if i<4 else 244
        var y := 170+(i%4)*21
        _label(Rect2(x,y,120,21),15,body,MUTED).text = Chart.AXES[i]
        var number := _label(Rect2(x+160,y,50,21),15,mono,TEXT)
        number.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
        stat_values.append(number)
    _rect(Rect2(14,259,440,1),LINE)
    status = _label(Rect2(14,263,440,25),14,body,MUTED)
    forecast = _label(Rect2(14,287,440,23),14,mono,Color("#ffd3b9"))

func inspect(actor: Dictionary,squad_color: Color) -> void:
    stripe.color = squad_color
    var words := "%s"
    if hands.is_empty(): words += "  ·  "+tr(Choices.field_position(actor))
    identity.text = Names.fit(words,[actor.get("squad_name","")],mono,14,identity.size.x)
    identity.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    identity.add_theme_color_override("font_color",squad_color)
    callsign.text = actor.display_name
    callsign.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    if not hands.is_empty():
        for i in 2:
            var chip: String = actor.held[i] if not actor.held.is_empty() else ""
            hands[i].text = tr("LEFT" if i==0 else "RIGHT")+"   "+tr(chip) if chip!="" else ""
        _status(actor,actor.leaking)
        return
    var limit := float(actor.max_trion)/1000.0
    var fraction := clampf(float(actor.trion)/maxf(1.0,actor.max_trion),0.0,1.0)
    reserve.text = tr("%.2f / %.2f TRION")%[fraction*limit,limit]
    reserve_fill.size.x = 440.0*fraction
    reserve_fill.color = squad_color
    var pending := float(actor.pending)/1000.0
    forecast.visible = pending>0.0
    if forecast.visible:
        forecast.text = tr("Settles at %.2f") % maxf(0.0,limit*fraction-pending)
    for i in 2:
        var side := "main" if i==0 else "sub"
        var main_left: bool = actor.get("main_on_left",false)
        var left := main_left if i==0 else not main_left
        banks[i].hand.text = "%s  /  %s"%[tr(side.to_upper()),tr("LEFT" if left else "RIGHT")]
        var forms: Array = actor[side+"_forms"]
        var gun := ""
        for form: String in forms:
            if not form.is_empty(): gun = form
        if gun!="": banks[i].hand.text += "   ·   "+tr(gun)
        for slot in 4:
            var chip: String = actor[side][slot]
            var label: Label = banks[i].chips[slot]
            label.text = "—" if chip.is_empty() else tr(chip)
            if gun!="" and chip in ["Asteroid","Viper","Hound","Meteor"]:
                label.text += " · "+tr("Gun") if forms[slot]!="" else " · "+tr("Cube")
            var active: bool = not chip.is_empty() and slot==int(actor.selected[0 if left else 1])
            label.add_theme_color_override("font_color",squad_color if active else (MUTED if chip.is_empty() else TEXT))
            var face := heading if active else body
            var px := 15
            while px>9 and face.get_string_size(label.text,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x>label.size.x:
                px-=1
            label.autowrap_mode = TextServer.AUTOWRAP_WORD if px==9 else TextServer.AUTOWRAP_OFF
            label.add_theme_font_override("font",face)
            label.add_theme_font_size_override("font_size",px)
    var stats: Dictionary = actor.stats
    var grades := [stats.trion,stats.attack,stats.support,stats.mobility,stats.skill,Reach.grade(actor)]
    grades.append_array(Reach.field_ratings(stats))
    for i in grades.size():
        stat_values[i].text = str(int(grades[i]))
    _status(actor,pending>0.0)

func _status(actor: Dictionary,leaking: bool) -> void:
    var state := "Trion leak" if leaking else "Active"
    if actor.cloaked: state = "Chameleon on"
    var missing := PackedStringArray()
    for limb in 4:
        if actor.lost[limb]: missing.append(tr(["left arm","right arm","left leg","right leg"][limb]))
    if not missing.is_empty(): state = tr("Lost %s")%tr(" and ").join(missing)
    status.text = tr(state)
    if actor.has("points"):
        var points: int = actor.points
        status.text = (tr("%d point" if absi(points)==1 else "%d points")%points)+"   ·   "+status.text
    status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS

func _rect(box: Rect2,color: Color) -> ColorRect:
    var node := ColorRect.new()
    node.mouse_filter = Control.MOUSE_FILTER_IGNORE
    node.position = box.position
    node.size = box.size
    node.color = color
    add_child(node)
    return node

func _label(box: Rect2,px: int,font: Font,color: Color) -> Label:
    var label := Label.new()
    label.mouse_filter = Control.MOUSE_FILTER_IGNORE
    label.position = box.position
    label.size = box.size
    label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    label.add_theme_font_override("font",font)
    label.add_theme_font_size_override("font_size",px)
    label.add_theme_color_override("font_color",color)
    add_child(label)
    return label

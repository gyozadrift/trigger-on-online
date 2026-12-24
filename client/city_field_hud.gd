# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Control

const BASE := Vector2(1280,720)
const SHOTGUN := 3  # city_arms.gd FORMS.
const MINT := Color("#78e9be")  # Frozen ui.gd MINT.
const FULL_ATTACK_RECOVERY := 0.85  # Frozen combat.gd:66: the Shield's wait the bar refills over.
const Radar := preload("res://client/city_radar.gd")
const Reticle := preload("res://client/fitting_reticle.gd")
var radar:Radar
var team_color:Color
var inactive:PackedInt32Array
var stage:Control
var hints:RefCounted
var widgets := {}
var squad_sizes: Array = []
var trion:Label
var hands:Array[Label] = []
var message:Label
var timer: Timer
var details := true
var aim_screen := Vector2.INF:
	set(value):
		if aim_screen==value: return
		aim_screen = value
		queue_redraw()
# Frozen reticle.gd `obstructed` and `locked`: the muzzle's line meets cover; a Hound would lock.
var obstructed := false:
	set(value):
		if obstructed==value: return
		obstructed = value
		queue_redraw()
var locked := false:
	set(value):
		if locked==value: return
		locked = value
		queue_redraw()
var crosshair := false:
	set(value):
		if crosshair == value: return
		crosshair = value
		queue_redraw()
# Frozen reticle.gd `unaided_rings` and `rifle_obstructed`: at the hip, each usable rifle's
# unaided spread as a ring in viewport pixels, and whether that rifle's own line is blocked.
var unaided_rings: Array[PackedVector2Array] = [PackedVector2Array(),PackedVector2Array()]
var rifle_blocked := [false,false]
# Frozen's Practice: after the seat's own bailout the hint names only the menu.
var practice := false
var tuning_hand := -1
var tuning_pick := -1
var tuning_round := -1
# Frozen reticle.gd: what a shot met, the hit's four marks, and the side a hit came from.
var result_text := ""
var result_time := 0.0
var flash := 0.0
var hurt := 0.0
var bearing := 0.0
# "", "swim", "ice" (swimming on a frozen river), "dive" or "under" (diving beneath whole ice).
var water := ""
# Paused, the HUD goes as frozen's goes with its match
# page (frozen ui.gd:187-191), except the match clock's box (frozen ui.gd:1909-1911). The match runs
# on online, so the box stays at full ink: it moves to this layer, drawn over the shell's dim.
var clock_layer := Control.new()
var clock_box: Array[Control] = []
var clock_places: Array[int] = []
var paused := false:
	set(value):
		if paused==value: return
		paused = value
		if paused: clear_results()
		if not stage: return
		stage.visible = not paused
		clock_layer.visible = paused
		clock_layer.size = BASE
		if paused:
			clock_places.assign(clock_box.map(func(item: Control): return item.get_index()))
			for item in clock_box: item.reparent(clock_layer,false)
		else:
			for i in clock_box.size():
				clock_box[i].reparent(stage,false)
				stage.move_child(clock_box[i],clock_places[i])

static func loose_round(state:Dictionary, picks:Array, h:int) -> int:
	if h not in [0,1] or picks.size()!=2 or state.get("slots",[]).size()!=8: return -1
	var pick := int(picks[h])
	if pick not in range(4): return -1
	var slot:Dictionary = state.slots[4*h+pick]
	var chip := int(slot.get("round",-1))
	return chip if int(slot.get("form",-1))==0 and chip in [1,2,3,4] else -1

func close_tuning() -> void:
	tuning_hand = -1
	tuning_pick = -1
	tuning_round = -1
	if widgets.has("shooter_panel"): widgets.shooter_panel.hide()

func check_tuning(state:Dictionary, picks:Array) -> void:
	if tuning_hand<0: return
	if loose_round(state,picks,tuning_hand)!=tuning_round or int(picks[tuning_hand])!=tuning_pick or state.get("fusion")!=null:
		close_tuning()

func toggle_tuning(state:Dictionary, picks:Array, h:int) -> bool:
	var chip := loose_round(state,picks,h)
	if chip<0 or state.get("fusion")!=null or not widgets.has("shooter_value_8"): return false
	if tuning_hand==h: close_tuning()
	else:
		tuning_hand = h
		tuning_pick = int(picks[h])
		tuning_round = chip
	return true

func _ready() -> void:
	set_process(false)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(_fit)
	timer = Timer.new()
	add_child(timer)
	timer.one_shot = true
	timer.timeout.connect(notice.bind(""))

func show_result(result: String) -> void:
	# Frozen shows a shot's result only on its match page (main.gd:146, ui.gd:2434).
	if paused: return
	result_text = result
	if result=="HIT": flash = 0.18
	elif result=="FRIENDLY FIRE": flash = 0.0   # No hit marks on a friendly contact.
	result_time = 0.70
	set_process(true)
	queue_redraw()

func show_unaided(rings: Array[PackedVector2Array], blocked: Array) -> void:
	if rings==unaided_rings and blocked==rifle_blocked: return
	unaided_rings = rings
	rifle_blocked = blocked
	queue_redraw()

func struck(relative: Vector2) -> void:
	if paused: return
	bearing = relative.angle()
	hurt = 0.48
	set_process(true)
	queue_redraw()

func clear_results() -> void:
	result_time = 0.0
	flash = 0.0
	hurt = 0.0
	queue_redraw()

func _process(dt:float) -> void:
	result_time = maxf(0.0,result_time-dt)
	flash = maxf(0.0,flash-dt)
	hurt = maxf(0.0,hurt-dt)
	if result_time==0.0 and flash==0.0 and hurt==0.0: set_process(false)
	queue_redraw()

func _draw() -> void:
	var to_local := get_global_transform_with_canvas().affine_inverse()
	var center := crosshair_at()
	var unit := maxf(1.0,size.y/BASE.y)
	# Frozen reticle.gd:225-236 draws the rifles' brackets under the rest.
	if crosshair: Reticle.draw_strokes(self,Reticle.bracket_strokes(unaided_rings,rifle_blocked,to_local,unit))
	if hurt>0.0:
		var alpha := minf(1.0,hurt*6.0)
		draw_arc(center,31.0*unit,bearing-0.42,bearing+0.42,14,Color(0.12,0.09,0.10,alpha),5.5*unit,true)
		draw_arc(center,31.0*unit,bearing-0.42,bearing+0.42,14,Color(1.0,0.52,0.36,alpha),3.2*unit,true)
	# Frozen reticle.gd draws a hit's marks over the lock's arcs they cross.
	if crosshair: Reticle.draw_strokes(self,Reticle.crosshair_strokes(center,unit,obstructed,locked))
	if flash>0.0: Reticle.draw_strokes(self,Reticle.hit_strokes(center,unit))
	if result_time<=0.0: return
	var color := Color("#a6ffce")
	if result_text.begins_with("GUARD") or result_text=="BLOCKED": color = Color("#ffd28b")
	elif result_text.begins_with("WEIGHT"): color = Color("#dfd5ff")
	elif result_text=="FRIENDLY FIRE": color = Color("#ffad83")
	color.a = minf(1.0,result_time*6.0)
	var label := tr(result_text)
	draw_set_transform(size*0.5,0.0,Vector2.ONE*unit)
	draw_string_outline(get_theme_default_font(),Vector2(-105,42),label,HORIZONTAL_ALIGNMENT_CENTER,210,15,4,Color(0.035,0.07,0.10,color.a))
	draw_string(get_theme_default_font(),Vector2(-105,42),label,HORIZONTAL_ALIGNMENT_CENTER,210,15,color)
	draw_set_transform(Vector2.ZERO)

func crosshair_at() -> Vector2:
	if not crosshair or not aim_screen.is_finite(): return size*0.5
	return Reticle.on_grid(size*0.5,get_global_transform_with_canvas().affine_inverse()*aim_screen)

# `names`: each squad's name; `squad`: this seat's; `sizes`: the fighters in each squad.
# Frozen's Practice HUD has no clock.
func bind_stage(packed:PackedScene, names:PackedStringArray, squad:int, sizes:Array) -> bool:
	var instance := packed.instantiate()
	stage = instance as Control
	if not stage:
		if instance: instance.free()
		return false
	add_child(stage)
	for item:Control in stage.find_children("*", "Control", true, false):
		var key := str(item.get_meta("field_readout", ""))
		if not key.is_empty():
			widgets[key] = item
			item.hide()
	var required := ["health","main","sub","main_label","sub_label","notice","observer"]
	for i in names.size(): required.append_array(["SQUAD_SLOT_%d" % i,"alive%d" % i,"score%d" % i])
	for key: String in required:
		if not widgets.get(key) is Label: return false
	if not widgets.get("banner") is Control: return false
	squad_sizes = sizes
	for i in names.size():
		var plate:Label = widgets["SQUAD_SLOT_%d" % i]
		plate.text = names[i]
		plate.clip_text = true
		plate.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		plate.show()
		widgets["alive%d" % i].show()
		widgets["score%d" % i].show()
	var standing: Array = sizes.duplicate()
	var none: Array = []
	none.resize(sizes.size())
	none.fill(0)
	read_squads(none,standing)
	if not widgets.get("radar") is Control or not stage.has_meta("team_colors"): return false
	inactive = stage.get_meta("inactive_slots",PackedInt32Array())
	if inactive.size()!=12: return false
	team_color = stage.get_meta("team_colors")[squad]
	widgets.stripe.color = team_color
	widgets.observer.add_theme_color_override("font_color",team_color)
	# Leave the original tagged control, its clip parent and their offsets intact.
	var host:Control = widgets.radar
	radar = Radar.new()
	radar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	radar.team_color = team_color
	host.add_child(radar)
	radar.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	radar.hide()
	host.show()
	widgets.observer.text = ""
	widgets.observer.show()
	# Only native Controls are baked, and the original direction arrow is a Polygon2D.
	if widgets.has("report_bearing"):
		var bearing: Panel = widgets.report_bearing
		bearing.get_child(0).name = "Caption"
		var arrow := Polygon2D.new()
		arrow.name = "Arrow"
		arrow.polygon = PackedVector2Array([Vector2(0,-7),Vector2(6,4),Vector2(0,1),Vector2(-6,4)])
		arrow.color = Color("#ffd294")
		arrow.position = Vector2(14,14.5)
		bearing.add_child(arrow)
		var cue:Panel = bearing.duplicate()
		cue.name = "Guide"
		cue.get_node("Arrow").color = operator.GUIDE
		cue.get_node("Caption").add_theme_color_override("font_color",operator.GUIDE)
		bearing.get_parent().add_child(cue)
		widgets.guide = cue
		widgets.radio.show()
	trion = widgets.health
	hands.assign([widgets.main,widgets.sub])
	message = widgets.notice
	for key in ["health","main","sub","main_label","sub_label","clock","stripe"]:
		if widgets.has(key): widgets[key].show()
	for label in hands:
		label.clip_text = true
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	# The clock's box: the smallest panel behind the time and what lies on it. Practice has none.
	if widgets.has("clock"):
		var panel: ColorRect = null
		for item in stage.get_children():
			if item is ColorRect and item.get_rect().encloses(widgets.clock.get_rect()) and (not panel or item.get_rect().get_area()<panel.get_rect().get_area()):
				panel = item
		if panel:
			for item in stage.get_children():
				if item is Control and panel.get_rect().encloses(item.get_rect()): clock_box.append(item)
	clock_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	clock_layer.clip_contents = true
	clock_layer.z_index = 1
	clock_layer.hide()
	add_child(clock_layer)
	_fit()
	return true

# `over`: what the shell draws over the field. Its opaque panels lie over the paused clock, so the
# layer ends where the first of them begins over the box; the dims are translucent and stay under.
func cut_clock(over: Array) -> void:
	if not paused or clock_box.is_empty(): return
	var box := clock_box[0].get_global_rect()
	for item in clock_box: box = box.merge(item.get_global_rect())
	var top := INF
	for page: Node in over:
		var panels: Array = page.find_children("*","ColorRect",true,false)
		if page is ColorRect: panels.append(page)
		for panel: ColorRect in panels:
			var area := panel.get_global_rect()
			if panel.color.a>=1.0 and panel.is_visible_in_tree() and area.intersects(box): top = minf(top,area.position.y)
	var bottom := BASE.y
	if top<INF: bottom = clampf((clock_layer.get_global_transform().affine_inverse()*Vector2(0.0,top)).y,0.0,BASE.y)
	if clock_layer.size.y!=bottom: clock_layer.size = Vector2(BASE.x,bottom)

func _fit() -> void:
	if not stage: return
	var factor := minf(size.x/BASE.x,size.y/BASE.y)
	stage.size = BASE
	stage.scale = Vector2.ONE*factor
	stage.position = (size-BASE*factor)*0.5
	clock_layer.scale = stage.scale
	clock_layer.position = stage.position

var operator := preload("res://shell/operator_radio.gd").new()
var report_tick := -1000
var report_pos := Vector2.INF
var guide_tick := -1000
var guide := PackedVector2Array()

func warning(event: Dictionary) -> void:
	operator.comms.push_front(operator.event(event))
	if operator.comms.size()>2: operator.comms.pop_back()

func read_reports(tick: int) -> void:
	if not widgets.has("radio_panel"): return
	var mark := report_pos if tick-report_tick<240 else Vector2.INF
	if mark != radar.operator_mark:
		radar.operator_mark = mark
		radar.queue_redraw()
	_point_cue(widgets.report_bearing,mark,false)
	if tick-guide_tick>=240: guide.clear()
	if radar.guide != guide:
		radar.guide = guide.duplicate()
		radar.queue_redraw()
	_point_cue(widgets.guide,guide[1] if not guide.is_empty() else Vector2.INF,true)
	var report:Rect2=widgets.report_bearing.get_rect()
	if widgets.guide.visible and widgets.report_bearing.visible and widgets.guide.get_rect().intersects(report):
		widgets.guide.position.y = report.position.y-widgets.guide.size.y-4 if widgets.guide.position.y<report.position.y else report.end.y+4
	while not operator.comms.is_empty() and tick-roundi(operator.comms.back().time*60.0)>480:
		operator.comms.pop_back()
	widgets.radio_panel.visible = not operator.comms.is_empty()
	if operator.comms.is_empty(): return
	var messages := "\n".join(operator.comms.map(operator.caption))
	var radio: Label = widgets.radio
	if radio.text!=messages:
		radio.text=messages
		radio.size.y=radio.get_minimum_size().y
		widgets.radio_panel.size.y=radio.size.y+6.0

func _point_cue(cue:Panel, mark:Vector2, guiding:bool) -> void:
	cue.visible=mark.is_finite()
	if not cue.visible: return
	var delta:=mark-radar.origin
	var nearby:=delta.length_squared()<4.0
	var angle:=radar.forward.angle_to(delta)
	var direction:=Vector2.UP.rotated(angle)
	var arrow:Polygon2D=cue.get_node("Arrow")
	var label:Label=cue.get_node("Caption")
	arrow.visible=not nearby
	arrow.rotation=angle
	var hour:=posmod(roundi(angle*12.0/TAU)-1,12)+1
	if guiding:
		label.text=tr("Guide point") if nearby else tr("Guide · %d o'clock")%hour
	else:
		label.text=tr("Reported area") if nearby else tr("Report · %d o'clock")%hour
	if nearby: direction=Vector2.UP
	cue.position=(BASE*0.5+direction*Vector2(202,107)-cue.size*0.5).round()

func read_clock(tick:int) -> void:
	if not widgets.has("clock"): return
	var seconds := ceili(maxi(0,54000-maxi(0,tick))/60.0)
	widgets.clock.text = "%d:%02d"%[floori(seconds/60.0), seconds%60]

# Frozen ui.gd's squad plates: each squad's points and its fighters standing of its size.
func read_squads(scores:Array, alive:Array, audience := false) -> void:
	for i in mini(squad_sizes.size(),mini(scores.size(),alive.size())):
		var pattern := tr("%d/%d alive") if audience else "%d / %d"
		widgets["alive%d" % i].text = pattern % [int(alive[i]),int(squad_sizes[i])]
		widgets["score%d" % i].text = str(int(scores[i]))

func notice(text:String, seconds := .70) -> void:
	message.text = text
	# Frozen ui.gd::update_hud: the banner grows with its text.
	message.size.y = maxf(36.0,message.get_minimum_size().y)
	widgets.banner.size.y = message.size.y+2.0
	message.visible = not text.is_empty()
	widgets.banner.visible = message.visible
	if message.visible: timer.start(seconds)
	else: timer.stop()

func _read_shooter(state:Dictionary, rounds:Array) -> void:
	if not widgets.has("shooter_panel"): return
	var panel:Control = widgets.shooter_panel
	panel.hide()
	if not widgets.has("shooter_value_8") or state.get("fusion")!=null: return
	var picks:Array = state.get("selected",[])
	var chips := [loose_round(state,picks,0),loose_round(state,picks,1)]
	var editing := tuning_hand in [0,1]
	var h := tuning_hand if editing else (0 if chips[0]>=0 else 1)
	var chip:int = chips[h]
	if chip not in range(rounds.size()): return
	if editing and (tuning_pick!=int(picks[h]) or tuning_round!=chip): return
	var side := "Left" if h==0 else "Right"
	var chord := "Ctrl+Z" if h==0 else "Ctrl+C"
	var hint := "Ctrl+Z  Left   Ctrl+C  Right" if chips[0]>=0 and chips[1]>=0 else chord+"  "+tr(side)
	if not editing and not details: return
	var title:Label = widgets.shooter_title
	var keys:Label = widgets.shooter_keys
	title.text = "%s · %s"%[tr(side.to_upper()),tr(str(rounds[chip]))] if editing else tr("Adjust bullets")
	title.size.x = 206 if editing else 126
	keys.position.x = 220 if editing else 143
	keys.size.x = 123 if editing else 200
	keys.text = tr("%s  Done")%chord if editing else hint
	title.show()
	keys.show()
	widgets.shooter_grid.visible = editing
	var footer:Label = widgets.shooter_footer
	footer.visible = editing
	if editing:
		footer.position.y = 187
		var slot:Dictionary = state.slots[h*4+int(picks[h])]
		var formed:bool = state.prepared[h]
		footer.text = "Ctrl lowers values   ·   %s %s"%["LMB" if h==0 else "RMB","fire" if formed else "form"]
		var placed := false
		for piece:Dictionary in state.formations:
			if int(piece.get("hand",-1))==h and piece.get("scattered",false): placed=true
		var values:Array = [str(int(slot.shares[0])),str(int(slot.shares[1])),str(int(slot.shares[2])),str(int(slot.pieces)),
			("Placed" if placed else "At aim") if formed else "Form first","Waves" if state.waves[h] else "Together",
			"%d/4"%int(slot.tracking),str(slot.get("path_name",int(slot.path)+1)) if chip==2 else ["Seek","Late seek","Straight","Arc"][int(slot.pattern)],"4 / 4 / 4"]
		for i in 9:
			var value:Label = widgets["shooter_value_%d"%i]
			value.get_parent().visible = i not in [6,7] or (str(rounds[chip])=="Hound" or (i==7 and str(rounds[chip])=="Viper"))
			if i==7:
				var caption := value.get_parent().get_child(1) as Label
				caption.text = "Path" if str(rounds[chip])=="Viper" else "Pattern"
			value.text = values[i]
			value.show()
	if not panel.has_meta("field_bottom"): panel.set_meta("field_bottom",panel.position.y+panel.size.y)
	panel.size.y = 214 if editing else 34
	panel.position.y = float(panel.get_meta("field_bottom"))-panel.size.y
	panel.show()

# Frozen ui.gd::update_hud: the composite panel above the Shooter panel.
func _read_composite(state:Dictionary) -> void:
	if not widgets.has("composite_panel"): return
	var panel:Control = widgets.composite_panel
	var label:String = state.get("composite_label","")
	var hint:String = state.get("composite_hint","")
	var progress:float = state.get("composite_progress",-1.0)
	var adjusting := tuning_hand in [0,1]
	var shooter:Control = widgets.get("shooter_panel")
	if shooter and progress>=0.0: shooter.hide()
	var idle := progress<0.0 and not label.is_empty()
	panel.visible = ((details and not adjusting) or not idle) and (not label.is_empty() or not hint.is_empty())
	if not panel.visible: return
	if not panel.has_meta("field_bottom"): panel.set_meta("field_bottom",panel.position.y+panel.size.y)
	var bottom := float(panel.get_meta("field_bottom")) if details else 699.0
	if shooter and shooter.visible: bottom = shooter.position.y-6.0
	panel.position.y = bottom-panel.size.y
	widgets.composite_label.text = label if not label.is_empty() else "Composite ammunition"
	widgets.composite_label.show()
	var clock:Label = widgets.composite_clock
	clock.visible = state.has("composite_remaining") and progress<1.0
	var line:Label = widgets.composite_hint
	line.size.x = 230 if clock.visible else 325
	line.text = hint if details else hint.replace("LMB  ","Left  ").replace("RMB  ","Right  ")
	line.show()
	widgets.composite_track.visible = progress>=0.0
	widgets.composite_bar.visible = progress>=0.0
	widgets.composite_bar.size.x = 325.0*clampf(progress,0.0,1.0)
	if progress>=0.0 and hint.is_empty():
		line.text = "Ready" if progress>=1.0 else "Composing"
		if details: line.text = "Ready · Click to fire" if progress>=1.0 else "Hold LMB + RMB to cancel"
	if clock.visible:
		var remaining := maxf(float(state.composite_remaining),0.0)
		var whole := ceili(remaining)
		clock.text = "%d:%02d"%[whole/60,whole%60] if remaining>=60.0 else "%.1f s"%(ceilf(remaining*10.0)/10.0)

func _control_hints(state:Dictionary, jp:bool, rounds:Array) -> void:
	var braced: bool = not water.is_empty() and 2 in state.get("shields",[])
	# Frozen ui.gd:2276: after the seat's own bailout, the orbiting camera's keys.
	if not state.get("standing",true): widgets.controls.text = tr("Mouse  Orbit   P  Swap shoulder")
	elif braced: widgets.controls.text = "固定シールドを解除すると泳げる" if jp else "Release Fixed Shield to swim"
	else: match water:
		"under": widgets.controls.text = "氷の割れ目から浮上" if jp else "Find an opening to surface"
		"dive": widgets.controls.text = "Xを離すと浮上" if jp else "Release X to surface"
		"ice": widgets.controls.text = "X 潜水　Space 氷上に上がる" if jp else "X  Dive    Space  Climb ice rim"
		"swim": widgets.controls.text = "WASD 泳ぐ　X 長押しで潜水" if jp else "WASD  Swim    Hold X  Dive"
		_:
			var lost: Dictionary = state.get("lost",{})
			if lost.has("left_leg") and lost.has("right_leg"):
				widgets.controls.text = tr("P  Swap shoulder   `  Hints" if state.get("supports",{}).is_empty() or state.get("rolls",false) else "X  Crouch   P  Swap shoulder")
			else: widgets.controls.text = tr("Shift Dash · Space Jump · ` Hints")
	# With the hints hidden, frozen keeps this one notice up while the ice is overhead.
	var under := water=="under" and not braced and not details
	if under and not message.visible:
		message.text = "氷の下" if jp else "Under ice"
		message.show()
		widgets.banner.show()
	elif not under and message.visible and timer.is_stopped(): notice("")
	widgets.hint.text = _hint(state,rounds)

# Frozen ui.gd::update_hud: what the held Triggers' keys do now. A later line replaces an earlier one.
func _hint(state:Dictionary, rounds:Array) -> String:
	# Frozen ui.gd:2346-2347: after the seat's own bailout, only the menu.
	if not state.get("standing",true): return tr("Esc  Menu" if practice else "Bailed out   Esc  Menu")
	var hint := tr("Ctrl+click  Alternate   Esc  Menu")
	if state.get("selected",[]).size()!=2 or state.get("slots",[]).size()!=8: return hint
	var chips := ["",""]
	var guns := ["",""]
	for h in 2:
		var pick := int(state.selected[h])
		if pick not in range(4): continue
		var slot: Dictionary = state.slots[h*4+pick]
		if int(slot.round) in range(rounds.size()): chips[h] = rounds[int(slot.round)]
		if int(slot.form)==SHOTGUN: guns[h] = "Shotgun"
		elif int(slot.form)>0: guns[h] = "gun"
	var rifles := chips.filter(func(chip: String) -> bool: return chip in ["Egret","Lightning","Ibis"])
	var keys_of := func(held: Array) -> String: return "Z/C" if held[0] and held[1] else ("Z" if held[0] else "C")
	if "Grasshopper" in chips: hint = tr("Ctrl+click  Place pad")  # Frozen ui.gd:2285-2286.
	if not rifles.is_empty(): hint = tr("F  Scope   Q/E  Switch   Esc  Menu")
	if "Raygust" in chips or "Shield" in chips:
		hint = tr("F  Scope    Z/C  L/R mode") if not rifles.is_empty() else tr("Z/C  L/R mode    Ctrl+click  Alt")
	if rifles.is_empty() and "Shield" in chips:
		var keys: String = keys_of.call([chips[0]=="Shield",chips[1]=="Shield"])
		hint = tr("%s  Fixed    Ctrl+%s  Shape")%[keys,keys]
	if "Shotgun" in guns: hint = tr("Ctrl+click  Wide spread")
	elif guns!=["",""]: hint = tr("Q/E  Cycle trigger   Esc  Menu")
	# Frozen ui.gd:2302-2303: while a Shooter's panel is open, Q/E and the menu; no blade or
	# scope line replaces it, though a broken guard still does.
	var adjusting := tuning_hand>=0
	if adjusting: hint = tr("Q/E  Cycle trigger   Esc  Menu")
	var genyo: Array = state.get("genyo",[false,false])
	var bends := [genyo[0] and chips[0]=="Kogetsu",genyo[1] and chips[1]=="Kogetsu"]
	if not adjusting and (bends[0] or bends[1]):
		hint = tr("%s  Blade mode   Ctrl+%s  Cast")%[keys_of.call(bends),"click" if bends[0] and bends[1] else ("LMB" if bends[0] else "RMB")]
	if "Scorpion" in chips and not adjusting:
		var dual := chips==["Scorpion","Scorpion"]
		var keys: String = keys_of.call([chips[0]=="Scorpion",chips[1]=="Scorpion"])
		var lost: Dictionary = state.get("lost",{})
		var legs := int(lost.has("left_leg"))+int(lost.has("right_leg"))
		var supports: Dictionary = state.get("supports",{})
		if legs==0:
			if dual: hint = tr("LMB+RMB  Mantis   Ctrl+click  Shape")
			elif rifles.is_empty() and guns==["",""]:
				hint = tr("Ctrl+%s  Shape   Ctrl+click  Cast")%keys if int(state.get("skill",6))>=4 else tr("Ctrl+click  Extend   Split at Skill 4")
		elif supports.is_empty(): hint = tr("%s  Leg support")%keys+("   LMB+RMB  "+tr("Mantis") if dual else "")
		elif state.get("swimming",false): hint = tr("%s  Release support")%keys
		elif legs==2 and state.get("rolls",false): hint = tr("WASD  Roll   %s  Toggle support")%keys
		elif legs==2: hint = tr("WASD  Walk   Roll at Skill %d")%8
		else:
			# The kick is the supporting hand's own button.
			var left: bool = supports.has("main")==bool(state.get("main_on_left",false))
			hint = tr("%s  Kick   %s  Toggle support")%["LMB" if left else "RMB",keys]
	if int(state.get("scope_hand",-1))>=0 and not adjusting:
		if rifles.size()==2: hint = tr("Z/C  Optic   Ctrl+Z/C  Pin aim")
		elif "Lightning" in rifles: hint = tr("3× fixed   F  Exit scope")
		else: hint = tr("Wheel or %s  Zoom   F  Exit")%("Z" if int(state.scope_hand)==0 else "C")
	if state.get("guard_broken",false) and state.get("holding_guard",false): hint = tr("Shield broken · Release to recharge")
	elif state.get("holding_guard",false) and float(state.get("guard_delay",0.0))>0.0:
		hint = tr("Full attack  /  Guard in %s")%_countdown(float(state.guard_delay))  # Frozen ui.gd:2344-2345.
	return hint

# Frozen ui.gd:2210: the Shield's wait, rounded up to a tenth of a second.
func _countdown(delay:float) -> String:
	return tr("%.1f s")%(ceilf(delay*10.0)/10.0)

# Frozen ui.gd::update_hud and trion_readout.gd: what the wounds have still to take, and the limbs lost.
func _wounds(state:Dictionary, limit:float, current:float) -> void:
	if not widgets.has("leak_bar"): return
	var pending: float = state.get("pending",0.0)
	var fraction := clampf(current/limit,0.0,1.0) if limit>0.0 else 0.0
	var settled := clampf((current-pending)/limit,0.0,1.0) if limit>0.0 else 0.0
	for key: String in ["forecast","forecast_panel"]: widgets[key].visible = pending>0.0
	if pending>0.0:
		# A leak cannot take what is no longer there.
		var total := maxf(0.0,float(state.get("wound_total",0.0))-maxf(0.0,pending-current))
		widgets.forecast.text = tr("Damage %.2f → %.2f   ·   Settles at %.2f")%[float(state.get("wounded",0.0)),total,maxf(0.0,current-pending)]
	widgets.leak_bar.position.x = 38.0+350.0*settled
	widgets.leak_bar.size.x = 350.0*(fraction-settled)
	widgets.leak_bar.show()
	widgets.injuries.position.y = 519 if pending>0.0 else 545
	widgets.injuries.text = injuries(state.get("lost",{}))
	widgets.injuries.show()

func injuries(missing:Dictionary) -> String:
	var parts := PackedStringArray()
	for limb: String in ["arm","leg"]:
		var left := missing.has("left_"+limb)
		var right := missing.has("right_"+limb)
		if left and right: parts.append(tr("both "+limb+"s"))
		elif left: parts.append(tr("left "+limb))
		elif right: parts.append(tr("right "+limb))
	return "" if parts.is_empty() else tr("Lost %s")%tr(" and ").join(parts)

func read_state(state:Dictionary, hand:int, jp:bool, forms:Array, rounds:Array) -> void:
	# Owner payload only: capacity and remaining are usable parameter points,
	# both AFTER the return reserve. Do not use the first sample as capacity.
	trion.text = ""
	widgets.bar.hide()
	if typeof(state.get("trion_available")) in [TYPE_FLOAT,TYPE_INT] and typeof(state.get("trion_points")) in [TYPE_FLOAT,TYPE_INT]:
		var limit := float(state.trion_available)
		var current := float(state.trion_points)
		if is_finite(limit) and limit>=0.0 and is_finite(current):
			var fraction := clampf(current/limit,0.0,1.0) if limit>0.0 else 0.0
			trion.text = tr("%.2f / %.2f TRION")%[limit*fraction,limit]
			widgets.bar.size.x = 350.0*fraction
			widgets.bar.color = team_color if fraction>0.30 else Color("#ff7c70")
			widgets.bar.show()
			_wounds(state,limit,current)
	var call_sign:String = state.get("display_name","")
	widgets.observer.text = tr("%s · You")%call_sign if not call_sign.is_empty() else ""
	widgets.switch_panel.visible = details and tuning_hand<0 and state.get("selected",[]).size()==2 and state.get("slots",[]).size()==8
	for key in ["controls_panel","controls","hint"]: widgets[key].visible = details
	if details: _control_hints(state,jp,rounds)
	_read_shooter(state,rounds)
	_read_composite(state)
	for h in 2:
		hands[h].text = ""
		var heading:Label = widgets.main_label if h==0 else widgets.sub_label
		heading.text = ""
		if state.get("selected",[]).size()!=2 or state.get("slots",[]).size()!=8: continue
		var pick := int(state.selected[h])
		for shortcut in 3:
			var row:Label = widgets["reserve_%d_%d"%[h,shortcut]]
			row.text = "—"
			row.show()
			if pick not in range(4): continue
			var other:Dictionary = state.slots[h*4+inactive[pick*3+shortcut]]
			var r := int(other.get("round",-1))
			var f := int(other.get("form",-1))
			if r in range(1,rounds.size()) and f in range(forms.size()):
				row.text = "%s (%s)"%[rounds[r],forms[f]] if f>0 else str(rounds[r])
		if pick not in range(4): continue
		var slot:Dictionary = state.slots[h*4+pick]
		var chip := int(slot.get("round",-1))
		var form := int(slot.get("form",-1))
		if chip not in range(rounds.size()) or form not in range(forms.size()): continue
		var bank := "main" if h==0 else "sub"
		var trigger := str(rounds[chip])
		var mode := mode_name(state,h,rounds)
		# Frozen ui.gd:2228-2229: a Kogetsu's option and a free Scorpion's form are named
		# in the hand's reserve, not its heading.
		var kogetsu_option := mode if trigger=="Kogetsu" else ""
		var scorpion_form := ""
		if trigger=="Scorpion" and mode.is_empty():
			scorpion_form = ["Straight","Split","Fan"][clampi(int(state.get("blade_forms",[0,0])[h]),0,2)]
		# Frozen ui.gd:2250-2275: a Shield, or a Raygust held as one, shows the shared guard reserve;
		# a hand holding a formed cube, its pieces left.
		var charge = state.get("guard_charge")
		var guarded := (chip==16 or mode=="Shield") and charge!=null
		var held := int(state.get("held_pieces",[0,0])[h])
		widgets[bank+"_reserve"].visible = guarded or held>0 or not scorpion_form.is_empty() or not kogetsu_option.is_empty()
		for suffix in ["_track","_charge"]: widgets[bank+suffix].visible = guarded
		if guarded:
			var tint := Color("#ffa46d") if state.guard_broken or charge<.35 else MINT
			var reserve := "BROKEN" if state.guard_broken else "%d%%"%ceili(charge*100)
			var fill := float(charge)
			# Frozen ui.gd:2259-2262: while the Shield waits after a full attack, the wait, amber.
			var delay := float(state.get("guard_delay",0.0))
			if delay>0.0 and not state.guard_broken:
				tint = Color("#ffa46d")
				reserve = _countdown(delay)
				fill = clampf(1.0-delay/FULL_ATTACK_RECOVERY,0.0,1.0)
			widgets[bank+"_reserve"].text = reserve
			widgets[bank+"_reserve"].add_theme_color_override("font_color",tint)
			widgets[bank+"_charge"].color = tint
			widgets[bank+"_charge"].size.x = 169.0*fill
		elif held>0:
			widgets[bank+"_reserve"].text = "×%d"%held
			widgets[bank+"_reserve"].add_theme_color_override("font_color",MINT)
		elif not scorpion_form.is_empty():
			widgets[bank+"_reserve"].text = tr("Straight","scorpion") if scorpion_form=="Straight" else tr(scorpion_form)
			widgets[bank+"_reserve"].add_theme_color_override("font_color",MINT)
		elif not kogetsu_option.is_empty():
			widgets[bank+"_reserve"].text = tr(kogetsu_option)
			widgets[bank+"_reserve"].add_theme_color_override("font_color",MINT)
		var side := ("左" if h==0 else "右") if jp else ("L" if h==0 else "R")
		if state.get("main_on_left") is bool:
			side = tr("MAIN") if (h==0)==bool(state.main_on_left) else tr("SUB")
		heading.position.x = 38.0+180.0*h
		hands[h].position.x = heading.position.x
		# Frozen ui.gd:2225-2242: the mouse and Q/E keys and the hand's own keys go with
		# the hints; then a gun's Trigger, or the mode; ALT while a Ctrl press holds the
		# hand's alternate use.
		var key := "Z" if h==0 else "C"
		var standing: bool = state.get("standing",true)
		var shown := standing and details
		var alt: bool = state.get("alt",[false,false])[h]
		heading.text = (("LMB/Q " if h==0 else "RMB/E ") if shown else "")+side
		if form>0: heading.text += "  "+tr(trigger)
		elif not kogetsu_option.is_empty():
			if shown: heading.text += "   "+tr("%s mode")%key
		elif not mode.is_empty(): heading.text += " "+tr(mode)
		elif trigger=="Grasshopper" and not alt and shown: heading.text += " "+tr("%s+Wheel")%key
		elif not scorpion_form.is_empty() and shown and int(state.get("skill",6))>=4: heading.text += "   Ctrl+"+key
		if form==0 and scorpion_form.is_empty() and kogetsu_option.is_empty() and standing and alt and trigger!="Shield": heading.text += " ALT"
		hands[h].text = str(forms[form] if form>0 else rounds[chip])

# Frozen main.gd::_mode_name: what the hand's held Trigger is set to, from the seat's own view.
func mode_name(state:Dictionary, h:int, rounds:Array) -> String:
	var slot:Dictionary = state.slots[h*4+int(state.selected[h])]
	var trigger := str(rounds[int(slot.round)])
	var form := int(slot.form)
	var other := {}
	if int(state.selected[1-h]) in range(4): other = state.slots[(1-h)*4+int(state.selected[1-h])]
	var beside := str(rounds[int(other.round)]) if int(other.get("round",-1)) in range(rounds.size()) else ""
	var lost: Dictionary = state.get("lost",{})
	match trigger:
		"Egret","Lightning","Ibis":
			# trion_body.gd::rifle_grip_hint: any reason the rifle has no grip.
			if lost.has(["left_arm","right_arm"][h]): return "No grip"
			if trigger=="Lightning": return ""
			var busy := beside in ["Egret","Lightning","Ibis","Raygust","Kogetsu"] or int(other.get("form",0))>0
			if not busy and not lost.has(["left_arm","right_arm"][1-h]): return ""
			return "No grip" if trigger=="Ibis" or int(state.get("skill",6))<9 else ""
		"Starmaker":
			return "Mark" if beside in ["Asteroid","Viper","Hound","Meteor"] else "Need bullet"
		"Kogetsu":
			if not state.get("genyo",[false,false])[h]: return ""
			match int(state.get("bends",[0,0])[h]):
				-1: return "Genyo L"
				1: return "Genyo R"
			return "Senku" if state.get("senku",[false,false])[h] else ""
		"Scorpion":
			var role := "main" if (h==0)==bool(state.get("main_on_left",false)) else "sub"
			match str(state.get("supports",{}).get(role,"")):
				"left_leg": return "L leg"
				"right_leg": return "R leg"
		"Hound":
			if form==0: return ["Seek","Late seek","Straight","Arc"][clampi(int(slot.get("pattern",0)),0,3)]
		"Viper":
			if form==0: return "%d/%d"%[int(slot.get("path_place",0))+1,int(slot.get("path_count",1))]
		"Chameleon":
			return "On" if int(state.get("cloak_hand",-1))==h else "Off"
		"Bagworm Tag":
			return "On" if state.get("masked",false) else "Off"
		"Bagworm":
			return "On" if state.get("masked",false) and int(state.get("coat_hand",-1))==h else "Off"
		"Raygust":
			return "Shield" if int(state.get("ray",[0,0])[h])==1 else "Blade"
		"Shield":
			var setting := int(state.get("shields",[0,0])[h])
			if setting==2: return "Fixed"
			if state.get("guard_ally",[false,false])[h]: return "Ally"
			if state.get("guard_wide",[false,false])[h]: return "Wide"
			return "Sphere" if setting==1 else "Panel"
	return ""

# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Control

# Four eyes on one World3D. Only the first viewport listens and drives ambience.
const Markers := preload("res://shell/watch_markers.gd")
const Names := preload("res://shell/agent_names.gd")
const Locale := preload("res://shell/game_locale.gd")
# Frozen scoreboard.gd:4, which colours frozen's audience marks and board.
const COLORS := [Color("#78e9be"),Color("#ff947f"),Color("#f5cc73"),Color("#c0a1ff")]
# Frozen audience_boundary.gdshader. Frozen draws it on its one audience camera
# (arena_view.gd:115-131). Here four eyes share the world and all draw this quad,
# so only an orthographic eye, the overview, keeps it.
const MATTE := """shader_type spatial;
render_mode unshaded, fog_disabled, depth_draw_never, depth_test_disabled, shadows_disabled, cull_disabled;

uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
uniform vec4 field;

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
	if (PROJECTION_MATRIX[3][3] < 0.5) {
		POSITION = vec4(2.0, 2.0, 2.0, 1.0);
	}
}

void fragment() {
	float depth = texture(scene_depth, SCREEN_UV).r;
	vec3 ndc = vec3(SCREEN_UV*2.0-1.0, mix(CLIP_SPACE_FAR, 1.0, depth));
	vec4 view_pos = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	vec2 p = (INV_VIEW_MATRIX * vec4(view_pos.xyz / view_pos.w, 1.0)).xz;
	vec2 beyond = max(field.xy-p, p-field.zw);
	float distance_to_edge = max(beyond.x, beyond.y);
	float shade = smoothstep(0.28, 1.55, distance_to_edge);
	float pixel = clamp(fwidth(distance_to_edge), 0.04, 0.70);
	float line = 1.0 - smoothstep(0.24, 0.24 + pixel, abs(distance_to_edge));
	ALBEDO = mix(vec3(0.036, 0.085, 0.12), vec3(0.46, 0.86, 0.93), line);
	ALPHA = max(0.53 * shade, 0.5 * line);
}
"""
const VIEW := Rect2(0,54,1280,616)
# Frozen's plates share 558 px from x 319 (ui.gd:2077-2078). Online, Four views starts at
# 793 where frozen's notice and Pause sat, so the plates end 8 px before it.
const PLATES := 472.0
var area := VIEW
var recorded := false
var snap := false
var previous_score := []
var watch
var field
var ui
var cameras := []
var surfaces := []
var pickers := []
var modes := []
var holds := [-1.0,-1.0,-1.0,-1.0]
var marks := Markers.new()
var four := false
var previous := {}
var latest := {}
var score: Label  # The live clock, which the room observer reads.
var plates := []  # Per squad: its alive and points labels.
var hint: Label
var capture
var toggle: Button
var menu: ColorRect
var board: Control
var matte: MeshInstance3D
var last_tick := -1
var overlay_open := false
var after_seek := Callable()
var follow_after_seek := -1
var follow_until := 0
var turning := -1
var pointer := Vector2.ZERO
# Captions Settings can switch: [node, English, Japanese], said again by relabel().
var wording := []

func t(en: String, ja: String) -> String:
	return watch.t(en,ja)

func word(node: Control, en: String, ja: String) -> void:
	node.set("text",t(en,ja))
	wording.append([node,en,ja])

func label(parent: Control, text: String, box: Rect2, px: int, tint: Color, family := "body") -> Label:
	var node: Label = ui._label(text,px,tint,family)
	parent.add_child(node)
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	node.position = box.position
	node.size = box.size
	node.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	node.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return node

func panel(box: Rect2, color: Color) -> ColorRect:
	var node := ColorRect.new()
	add_child(node)
	node.position = box.position
	node.size = box.size
	node.color = color
	return node

func button(parent: Control, id: String, caption: String, box: Rect2, action: Callable) -> Button:
	var control: Button = watch.button(id,caption,box,action)
	control.reparent(parent,false)
	control.focus_mode = Control.FOCUS_NONE
	return control

func setup(controller, scene, frame: Dictionary) -> void:
	watch = controller
	field = scene
	ui = controller.ui
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	recorded = not field.watching
	if recorded:
		area.size.y = 596
		replay_header()
	else:
		field.hud.hide()
		field.ambience.begin()
		field.arms.sound.set_arena_active(true)
		var header := panel(Rect2(0,0,1280,54),ui.NAVY)
		live_header(header)
		toggle = button(header,"Split","",Rect2(793,7,178,40),split)
		word(button(header,"Overview","",Rect2(980,7,141,40),overview),"Map  [M]","全体  [M]")
		word(button(header,"Menu","",Rect2(1130,7,133,40),toggle_menu),"Menu","メニュー")
		var footer := panel(Rect2(0,670,1280,50),ui.NAVY)
		hint = label(footer,"",Rect2(342,0,740,50),17,ui.MUTED)
		hint.visible = ui.field_details
		word(label(footer,"",Rect2(1100,0,175,50),17,ui.MINT),"Tab   Standings","Tab   順位表")
	surfaces.append(field.world.get_parent())
	cameras.append(field.camera)
	for i in range(1,4):
		var container := SubViewportContainer.new()
		container.stretch = true
		container.mouse_filter = Control.MOUSE_FILTER_IGNORE
		field.add_child(container)
		field.move_child(container,get_index())
		var view := SubViewport.new()
		view.world_3d = field.world.find_world_3d()
		view.audio_listener_enable_3d = false
		view.msaa_3d = Viewport.MSAA_4X
		container.add_child(view)
		var eye = field.camera.get_script().new()
		view.add_child(eye)
		eye.world = field.geometry
		eye.near = field.camera.near
		eye.far = field.camera.far
		eye.current = true
		surfaces.append(container)
		cameras.append(eye)
	if field.scenery: field.scenery.get_node("RoomFittings").watch(cameras,surfaces)
	marks.squads = Names.squad_tags(field.squads)
	for i in 4:
		var picker := OptionButton.new()
		picker.name = "WatchPick"+str(i)
		picker.fit_to_longest_item = false
		picker.focus_mode = Control.FOCUS_NONE
		picker.clip_text = true
		picker.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		ui._style_button(picker)
		picker.add_item(t("Overview","全体"))
		for id in field.teams.size():
			picker.add_item(field.fighters[id]+"    "+marks.squads[int(field.teams[id])])
		ui._style_popup(picker)
		picker.item_selected.connect(pick.bind(i))
		add_child(picker)
		pickers.append(picker)
		# Frozen's 155 px (ui.gd:2094) holds its "Agent camera".
		modes.append(button(self,"Mode"+str(i),"",Rect2(0,0,155,37),turn.bind(i)))
	add_child(marks)
	marks.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if recorded:
		marks.setup_replay(ui.regular_font,ui.display_font,ui.mono_font,COLORS)
		board = field.scoreboard
		toggle.disabled = true
		for picker in pickers: picker.disabled = true
		field.camera.overview()
		place()
		return
	# Frozen frames only its live audience's map (arena_view.gd:115-131); it has no replays.
	matte = overview_matte(field.camera.world.walk_bounds)
	field.camera.add_child(matte)
	marks.setup(ui.regular_font,ui.display_font,ui.mono_font,COLORS)
	board = live_board()
	menu = live_menu()
	capture = preload("res://shell/watch_capture.gd").new()
	add_child(capture)
	capture.setup(self,hint.get_parent())
	sample(frame)
	place()
	_process(0.0)
	assign_layers()

# Frozen ui.gd:2072-2083: the audience's header names the field, its TIME and each squad
# with its fighters standing and points. LIVE / EXHIBITION takes frozen's AI RANK WAR line.
func live_header(header: Control) -> void:
	word(label(header,"",Rect2(30,11,174,17),13,ui.MINT,"mono"),"LIVE   /   EXHIBITION","観戦中   /   エキシビション")
	var names: Array = watch.flow._field_names(field.map_id)
	var map: String = names[0] if not names.is_empty() else ""
	# Frozen's label translates the map by terms_ja.gd:16, as game_locale.gd does here.
	word(label(header,"",Rect2(29,26,181,25),21,ui.INK,"display"),map,Locale.TEXT.get(map,map))
	header_rule(header,Rect2(217,17,1,30),ui.LINE)
	# Frozen field_ja.gd:118.
	word(label(header,"",Rect2(234,11,72,17),13,ui.MUTED,"mono"),"TIME","残り時間")
	score = label(header,"--:--",Rect2(234,26,72,25),21,ui.INK,"display")
	var width: float = PLATES/field.squads.size()
	for team in field.squads.size():
		var x: float = 319.0+width*team
		var tint: Color = COLORS[team]
		header_rule(header,Rect2(x,10,width-6,3),tint)
		# Written after its box is set, so a long name is cut there instead of widening it.
		label(header,"",Rect2(x+8,14,width-18,19),15,tint,"display").text = field.squads[team]
		var points := label(header,"0",Rect2(x+width-51,30,35,23),19,ui.INK,"display")
		points.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		plates.append([label(header,"",Rect2(x+8,32,95,20),14,ui.MUTED,"mono"),points])

func header_rule(header: Control, box: Rect2, tint: Color) -> void:
	var rule := ColorRect.new()
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rule.position = box.position
	rule.size = box.size
	rule.color = tint
	header.add_child(rule)

# Frozen ui.gd:2166-2173 update_hud(): "%d/%d alive" (field_ja.gd:129) and the clock as m:ss.
func read_plates(frame: Dictionary) -> void:
	var standing := []
	for team in frame.scores.size(): standing.append([0,0])
	for card: Dictionary in frame.cards:
		standing[card.team][1] += 1
		if card.alive: standing[card.team][0] += 1
	for team in mini(plates.size(),frame.scores.size()):
		plates[team][0].text = t("%d/%d alive","残り %d/%d") % standing[team]
		plates[team][1].text = str(int(frame.scores[team]))
	var seconds := maxi(0,900-int(frame.tick/60.0))
	score.text = "%d:%02d" % [seconds/60,seconds%60]

# Frozen ui.gd:2134-2147: the audience holds Tab for the match scoreboard, no squad its own.
func live_board() -> Control:
	var scoreboard: Control = load("res://shell/standings.gd").new()
	scoreboard.japanese = ui.language=="ja"
	scoreboard.heading = ui.display_font
	scoreboard.body = ui.regular_font
	scoreboard.numbers = ui.mono_font
	scoreboard.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(scoreboard)
	scoreboard.position = Vector2(83,217)
	scoreboard.size = Vector2(1114,270)
	scoreboard.hide()
	return scoreboard

func live_menu() -> ColorRect:
	var sheet := panel(Rect2(0,0,1280,720),Color("#09121de6"))
	word(label(sheet,"",Rect2(440,215,500,52),24,ui.INK),"The match continues live.","試合は進行中です。")
	button(sheet,"Resume","Resume",Rect2(440,297,400,52),toggle_menu)
	# Frozen ui.gd:2446: the audience's pause sheet offers Settings after Resume.
	button(sheet,"Settings","Settings",Rect2(440,370,400,52),open_settings)
	word(button(sheet,"Leave","",Rect2(440,443,400,52),watch.leave),"Stop observing","観戦を終了")
	sheet.hide()
	return sheet

func overview_matte(bounds: Rect2) -> MeshInstance3D:
	var screen := QuadMesh.new()
	screen.size = Vector2(2,2)
	var quad := MeshInstance3D.new()
	quad.name = "OverviewMatte"
	quad.mesh = screen
	quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	quad.position.z = -1.0
	# The vertex shader places the quad on whichever eye's screen draws it.
	# Keep it from being culled by an eye that looks elsewhere.
	quad.custom_aabb = AABB(Vector3.ONE*-4096.0,Vector3.ONE*8192.0)
	var shader := Shader.new()
	shader.code = MATTE
	var material := ShaderMaterial.new()
	material.shader = shader
	material.render_priority = -1
	material.set_shader_parameter("field",Vector4(bounds.position.x,bounds.position.y,bounds.end.x,bounds.end.y))
	quad.material_override = material
	return quad

func assign_layers() -> void:
	# Keep each body on its own visual layer. A crowded shoulder can hide it
	# in that camera alone without removing it from the other three views.
	for id in field.teams.size():
		for mesh in rig(id).rig.root.find_children("*","GeometryInstance3D",true,false):
			if mesh.layers==1: mesh.layers = 1<<(id+1)

func replay_header() -> void:
	var header := panel(Rect2(0,0,1280,54),ui.NAVY)
	var widgets: Dictionary = field.hud.widgets
	if field.practice:
		label(header,t("Practice","訓練"),Rect2(16,0,106,54),18,ui.MINT)
	else:
		var clock: Label = widgets.clock
		clock.position = Vector2(8,7)
		clock.size = Vector2(102,40)
	var width: float = 564.0/field.squads.size()
	for team in field.squads.size():
		var x: float = 119.0+width*team
		var plate: Label = widgets["SQUAD_SLOT_%d"%team]
		plate.autowrap_mode = TextServer.AUTOWRAP_OFF
		plate.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		plate.position = Vector2(x+8,4)
		plate.size = Vector2(width-18,21)
		var alive: Label = widgets["alive%d"%team]
		alive.position = Vector2(x+8,25)
		alive.add_theme_font_size_override("font_size",14)
		alive.size = Vector2(95,24)
		var points: Label = widgets["score%d"%team]
		points.position = Vector2(x+width-45,23)
		points.add_theme_font_size_override("font_size",19)
		points.size = Vector2(35,26)
		var stripe := panel(Rect2(x,0,width-6,3),plate.get_theme_color("font_color"))
		stripe.mouse_filter = Control.MOUSE_FILTER_IGNORE
		# The plate belongs to the HUD, which lets the pointer through to this header.
		var whole := Control.new()
		header.add_child(whole)
		whole.position = Vector2(x,0)
		whole.size = Vector2(width-6,54)
		whole.tooltip_text = field.squads[team]
		whole.mouse_filter = Control.MOUSE_FILTER_PASS
	var notice: Label = field.hud.message
	notice.position = Vector2(693,2)
	notice.size = Vector2(276,50)
	notice.add_theme_font_size_override("font_size",14)
	notice.clip_text = true
	hint = label(header,"",Rect2(693,2,276,50),14,ui.MUTED)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	toggle = button(header,"Split","",Rect2(980,7,151,40),split)
	button(header,"Overview",t("Map  [M]","全体  [M]"),Rect2(1140,7,126,40),overview)

func close() -> void:
	hide()
	# A field kept for its standings can play the recording again with new views.
	if matte: matte.queue_free()
	if field.scenery: field.scenery.get_node("RoomFittings").watch([],[])
	for i in range(1,surfaces.size()):
		surfaces[i].hide()
		surfaces[i].queue_free()
	queue_free()

# Called only after CityWalk commits a complete world, pose and score.
# No live cards, participant fitting or private bank fields enter playback.
func recorded_frame(frame: Dictionary, sought: bool) -> void:
	snap = sought
	if not sought and last_tick==int(frame.tick) and previous_score==field.replay_score: return
	if last_tick<0:
		assign_layers()
		toggle.disabled = false
		for picker in pickers: picker.disabled = false
	last_tick = int(frame.tick)
	previous_score = field.replay_score
	var standings: Array = [] if field.practice else field._replay_card()
	var cards := []
	for id in field.teams.size():
		var actor: Dictionary = rig(id).actor
		var team := int(field.teams[id])
		var member: int = field._member(id)
		var card := {"id":id,"team":team,"member":member,"alive":actor.alive,
			"display_name":field.fighters[id],"squad_name":field.squads[team],
			"pitch":0,"main_on_left":false,"held":[],"lost":[],
			"cloaked":actor.has("chameleon_hand"),"leaking":actor.get("leaking",false)}
		if not standings.is_empty(): card.points = standings[team].agents[member].points
		if frame.arms!=null:
			for hand in frame.arms.hands[id]:
				card.held.append(field.arms.CHIPS[int(hand[0])])
		for part in field.arms.LIMBS: card.lost.append(actor.lost_limbs.has(part))
		cards.append(card)
	latest = {"cards":cards,"scores":field.replay_score[1]}
	if sought: marks.next_card_update = 0
	for picker: OptionButton in pickers:
		for id in cards.size(): picker.set_item_disabled(id+1,not cards[id].alive)
	if sought and after_seek.is_valid():
		var action := after_seek
		after_seek = Callable()
		action.call()
	# A Practice pre-roll can start in the previous body's absence.
	if follow_after_seek>=0 and (cards[follow_after_seek].alive or field.replay_tick>=follow_until):
		follow(0,follow_after_seek,true)
		follow_after_seek = -1

func follow_mark(id: int, tick: int) -> void:
	follow_after_seek = id
	follow_until = tick

func overlay(enabled: bool) -> void:
	overlay_open = enabled
	for eye in cameras: eye.fly_keys.clear()
	turning = -1
	inspect()

func sample(frame: Dictionary) -> void:
	if not latest.is_empty() and frame.tick<=latest.tick: return
	for part: Array in frame.changes:
		field.world_line(int(part[0]),int(part[1]),int(part[2]),part[3])
	capture.last_sample = Time.get_ticks_msec()
	previous = frame if latest.is_empty() else latest
	latest = frame
	field.replay_tick = float(previous.tick)
	# The service marks a generated fighter " [Bot]", in Japanese " [AI]" (ordinary_fixtures._field_cfg) for
	# matches that mix players in. Watch opens only an empty exhibition, every fighter
	# generated, and frozen's board rows and hover card read the plain name
	# (battle.gd:2013, scoreboard.gd:44, watch_agent_card.gd:67).
	for id in frame.cards.size():
		frame.cards[id].merge({"id":id,"team":int(field.teams[id]),"member":field._member(id),
			"display_name":field.fighters[id].trim_suffix(" [AI]").trim_suffix(" [Bot]"),"squad_name":field.squads[int(field.teams[id])],
			"alive":frame.fighters[id][2]!="out"})
	board.refresh(standings(frame))
	read_plates(frame)
	for picker: OptionButton in pickers:
		for id in frame.cards.size(): picker.set_item_disabled(id+1,not frame.cards[id].alive)
	last_tick = int(frame.tick)

# Frozen battle.gd:2007-2015 scorecard(). The survival bonus is awarded only as
# the match ends (battle.gd:1999-2001), so it is none while the match is live.
func standings(frame: Dictionary) -> Array:
	var table := []
	for team in frame.scores.size():
		table.append({"team":team,"name":field.squads[team],"agents":[],"bonus":0,"total":int(frame.scores[team])})
	for id in frame.cards.size():
		var card: Dictionary = frame.cards[id]
		table[card.team].agents.append({"id":id,"member":card.member,"name":card.display_name,
			"points":int(card.points),"alive":card.alive})
	return table

func place() -> void:
	# Four views draw the field four times, so they go without the costly parts.
	if field.scenery:
		field.FieldLook.apply(field.scenery,field.world,"light" if four else field.graphics,field.field_conditions.time=="Night")
		field.overview_air = overview_air(field.scenery)
	toggle.text = t("Single view","1画面") if four else t("Four views","4画面")
	for i in 4:
		var half := area.size.y/2.0
		var box := Rect2(640*(i%2),area.position.y+half*(i/2),639,half-1) if four else area
		var surface: Control = surfaces[i]
		surface.visible = four or i==0
		surface.set_anchors_preset(Control.PRESET_TOP_LEFT)
		surface.position = box.position
		surface.size = box.size
		pickers[i].visible = surface.visible
		pickers[i].position = box.position+Vector2(10,8)
		pickers[i].size = Vector2(237,37)
		modes[i].position = box.position+Vector2(252,8)
		if cameras[i].view_mode=="overview": map_eye(i)
		refresh_mode(i)
	inspect()

# Frozen arena_view.gd:253-257: the audience's map keeps a trace of the haze. From its height the field's own hides everything.
static func overview_air(scenery: Node3D) -> Environment:
	for child in scenery.get_children():
		if child is WorldEnvironment and child.environment.fog_enabled and child.environment.fog_density>0.0:
			var air: Environment = child.environment.duplicate()
			air.fog_density = 0.00025
			return air
	return null

func map_eye(i: int) -> void:
	var eye = cameras[i]
	eye.overview()
	eye.environment = field.overview_air
	pickers[i].select(0)
	eye.cull_mask = (1<<20)-1
	holds[i] = -1.0
	refresh_mode(i)

func refresh_mode(i: int) -> void:
	var eye = cameras[i]
	pickers[i].tooltip_text = pickers[i].text if pickers[i].selected>0 else ""
	modes[i].visible = surfaces[i].visible and eye.view_mode in ["agent","orbit"]
	# Frozen ui.gd:2109 and field_ja.gd:123-124: the button names the view it switches to.
	modes[i].text = t("Orbit follow","追従カメラ") if eye.view_mode=="agent" else t("Agent camera","隊員視点")
	if i!=0: return
	if recorded:
		if four: hint.text = t("Audio from top left","音声は左上の視点")
		elif eye.view_mode=="overview": hint.text = t("Hover to inspect · Click to fly","隊員に重ねて情報表示 · 地形をクリックで移動")
		elif eye.view_mode=="free": hint.text = t("WASD  Move · Q/E  Height","WASD  移動 · Q/E  上下")
		else: hint.text = t("Right drag in Orbit to rotate","周回中に右ドラッグで回転")
		return
	if four: hint.text = t("Pick a fighter per view   ·   Audio from top left","各画面で隊員を選択   ·   音声は左上の視点")
	elif eye.view_mode=="overview": hint.text = t("Hover for stats   ·   Click tag to follow   ·   Click field to fly","カーソルで能力表示   ·   番号をクリックで追従   ·   地形をクリックで自由移動")
	elif eye.view_mode=="free": hint.text = t("WASD  Move     Q / E  Height     Shift  Fast     Right drag  Look","WASD  移動     Q / E  上下     Shift  高速     右ドラッグ  視点")
	else: hint.text = t("Right drag in Orbit to rotate   ·   M  Map","周回中に右ドラッグで回転   ·   M  全体表示")

func overview() -> void:
	follow_after_seek = -1
	four = false
	map_eye(0)
	place()

func split() -> void:
	four = not four
	if four:
		var panels := open_panels()
		for i: int in panels: follow(i,panels[i],true)
	place()

# Each panel without a subject takes the next living fighter that no panel
# already follows, so one fighter never fills two panels.
func open_panels() -> Dictionary:
	var taken := {}
	for eye in cameras:
		if eye.view_mode in ["agent","orbit"]: taken[eye.followed_id] = true
	var panels := {}
	var next := 0
	for i in 4:
		if cameras[i].view_mode in ["agent","orbit"]: continue
		while next<latest.cards.size() and (taken.has(next) or not latest.cards[next].alive): next+=1
		if next<latest.cards.size():
			panels[i] = next
			next+=1
	return panels

func pick(index: int, i: int) -> void:
	if i==0: follow_after_seek = -1
	if index==0: map_eye(i)
	else: follow(i,index-1,true)
	inspect()

func turn(i: int) -> void:
	if i==0: follow_after_seek = -1
	follow(i,cameras[i].followed_id,cameras[i].view_mode!="agent")

func rig(id: int):
	return field.owner_rig if id==field.seat else field.rigs[id]

func selection() -> Array:
	var result := []
	for i in (4 if four else 1):
		var eye = cameras[i]
		var item := {"mode":eye.view_mode}
		if eye.view_mode in ["agent","orbit"]: item.seat = eye.followed_id
		if eye.view_mode in ["free","orbit"]:
			item.yaw = eye.yaw
			item.pitch = eye.pitch
		if eye.view_mode=="free":
			var pos: Vector3 = eye.global_position
			item.eye = [pos.x,pos.y,pos.z]
		result.append(item)
	return result

func restore_selection(items: Array) -> void:
	# Avoid split()'s initial auto-fill. The saved overviews were deliberate.
	four = items.size()==4
	for i in 4: map_eye(i)
	place()
	for i in items.size():
		var item: Dictionary = items[i]
		var eye = cameras[i]
		if item.mode=="overview": continue
		if item.mode=="free":
			eye.free_view(Vector3(item.eye[0],item.eye[1],item.eye[2]),item.yaw,item.pitch)
			refresh_mode(i)
		else:
			follow(i,int(item.seat),item.mode=="agent",true)
			if item.mode=="orbit":
				eye.yaw = float(item.yaw)
				eye.pitch = float(item.pitch)
	inspect()

func follow(i: int, id: int, agent: bool, restoring := false) -> void:
	if id<0 or (not restoring and not latest.cards[id].alive): return
	var actor: Dictionary = rig(id).actor.duplicate()
	actor.aim_pitch = float(latest.cards[id].pitch)/1000.0
	actor.main_on_left = latest.cards[id].main_on_left
	cameras[i].watch_agent(actor,agent)
	pickers[i].select(id+1)
	holds[i] = -1.0
	refresh_mode(i)
	inspect()

# Frozen keeps the audience's tags drawn and tracked beneath the Tab board and stops
# only their hover (ui.gd:2149-2153; main.gd:1145-1147 tracks them whatever the board).
# A recording's board is the field's own and still covers them.
func tags_shown() -> bool:
	return not (overlay_open or four or (menu and menu.visible) or (recorded and board.visible)) and field.camera.view_mode=="overview"

func inspect() -> void:
	marks.visible = tags_shown()
	marks.set_inspection(marks.visible and not board.visible)

# The match runs on beneath Settings; its Back returns to this menu.
func open_settings() -> void:
	ui.settings.open("watch",relabel)
	# The sheet's backdrop lets the pointer through to this menu's buttons
	# beneath it. Stop it above the field; the next page removes the cover.
	var cover := Control.new()
	cover.mouse_filter = Control.MOUSE_FILTER_STOP
	ui._place(cover,Rect2(Vector2.ZERO,ui.BASE))
	ui.stage.move_child(cover,ui.field_scene.get_index()+1)

# Settings can switch the language while the match runs on. Frozen's audience follows at once:
# its board calls tr() as it draws (scoreboard.gd:37-53), its buttons translate themselves.
func relabel() -> void:
	for item: Array in wording: item[0].text = t(item[1],item[2])
	for picker: OptionButton in pickers: picker.set_item_text(0,t("Overview","全体"))
	if not recorded and not latest.is_empty(): read_plates(latest)
	board.japanese = ui.language=="ja"
	board.queue_redraw()
	capture.relabel()
	place()

func toggle_menu() -> void:
	turning = -1
	menu.visible = not menu.visible
	hint.visible = ui.field_details
	for eye in cameras: eye.fly_keys.clear()
	watch.ui.page = "watch_menu" if menu.visible else "watch_live"
	board.hide()
	inspect()

func _notification(what: int) -> void:
	if what==NOTIFICATION_WM_WINDOW_FOCUS_OUT and is_instance_valid(board):
		turning = -1
		for eye in cameras: eye.fly_keys.clear()
		board.hide()
		inspect()

func _input(event: InputEvent) -> void:
	if overlay_open or latest.is_empty() or not is_visible_in_tree() or (menu and menu.visible): return
	if event is InputEventKey and not event.echo:
		if event.pressed and (event.keycode==KEY_QUOTELEFT or event.physical_keycode==KEY_QUOTELEFT):
			ui.field_details = not ui.field_details
			hint.visible = ui.field_details
			ui.save_device_settings()
			get_viewport().set_input_as_handled()
			return
		if event.keycode==KEY_TAB:
			turning = -1
			for eye in cameras: eye.fly_keys.clear()
			if recorded: return
			board.visible = event.pressed
			inspect()
			get_viewport().set_input_as_handled()
			return
		if event.keycode==KEY_M and event.pressed and not board.visible:
			overview()
			return
	if board.visible: return
	var pos: Vector2 = get_global_transform_with_canvas().affine_inverse()*event.position if event is InputEventMouse else Vector2.ZERO
	if event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT and area.has_point(pos):
		for control in pickers+modes:
			if control.visible and control.get_rect().has_point(pos): return
		if marks.visible:
			var tag := marks.tag_at(pos)
			if not tag.is_empty(): follow(0,tag.actor.id,false)
			elif field.camera.visit(field.camera,pos-area.position):
				refresh_mode(0)
				inspect()
		return
	var index := (1 if pos.x>=640 else 0)+(2 if pos.y>=area.get_center().y else 0) if four else 0
	if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_RIGHT:
		turning = index if event.pressed and area.has_point(pos) else -1
		pointer = event.position
	elif event is InputEventMouseMotion and turning>=0:
		# Motion events from a Windows desktop can omit the button mask.
		# Keep the drag in the panel where the press began.
		cameras[turning].rotate_view(event.position-pointer,ui.look_sensitivity)
		pointer = event.position
	elif event is InputEventKey:
		cameras[0].flight_key(event)

func _process(dt: float) -> void:
	if latest.is_empty() or not is_visible_in_tree(): return
	if recorded:
		hint.visible = ui.field_details and not field.hud.message.visible
		if board.visible and marks.visible: inspect()
	else:
		field.replay_tick = minf(float(latest.tick),field.replay_tick+dt*60)
		field.pose_audience(previous,latest,dt)
	for i in (4 if four else 1): update_eye(i,dt,snap or field.replay_sample>=0)
	snap = false
	field._follow_eye(dt)
	if tags_shown():
		if not marks.visible: inspect()
		for card in latest.cards:
			card.point = area.position+field.camera.unproject_position(rig(card.id).pictured+Vector3.UP*1.7)
		marks.track(latest.cards)

func update_eye(i: int, dt: float, sought: bool) -> void:
	var eye = cameras[i]
	var id: int = eye.followed_id
	if id>=0:
		if latest.cards[id].alive:
			holds[i] = -1.0
			var body = rig(id)
			var actor: Dictionary = body.actor.duplicate()
			actor.aim_pitch = float(latest.cards[id].pitch)/1000.0
			eye.follow_picture(actor,body.pictured,0.0 if sought else dt,sought)
			eye.cull_mask = ((1<<20)-1) & (~(1<<(id+1)) if eye.arm_length<0.74 else -1)
		elif recorded:
			var fall: int = field.replay_score[2][id]
			if fall<0 or field.replay_tick>=fall+field.BAILOUT_HOLD*60 or field.replay_tick>=field.replay_end:
				map_eye(i)
			elif sought:
				var body = rig(id)
				eye.follow_picture(body.actor,body.pictured,0.0,true)
		elif holds[i]<0:
			eye.cull_mask = (1<<20)-1
			holds[i] = field.clock+field.BAILOUT_HOLD
		elif field.clock>=holds[i]: map_eye(i)
	elif eye.view_mode=="free" and not (menu and menu.visible): eye.fly(dt)
	if i>0:
		eye.environment = field.overview_air if eye.projection==Camera3D.PROJECTION_ORTHOGONAL else null
		if field.underwater:
			var surface := load("res://battle_frontend/field_surface.gd")
			if field.Conditions.under_surface(eye.global_position,field.field_conditions.water_level(),surface): eye.environment = field.underwater

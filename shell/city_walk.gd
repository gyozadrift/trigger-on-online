# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Control

signal leave_requested
# Esc: the frozen pause sheet opens while the shared match keeps running.
signal menu_requested
signal details_changed(enabled: bool)
signal desk_opened
signal call_accepted
# The ending has been shown; standings wait for the sealed result.
signal finished
signal replay_chunk_needed(index: int)
signal reconciling(from_tick: int, to_tick: int, predicted_feet: Vector3)

const Actor := preload("city_walk_actor.gd")
const Controls := preload("city_walk_controls.gd")
const Arms := preload("city_arms.gd")
const MoleClaw := preload("mole_claw.gd")
const Hud := preload("res://client/city_field_hud.gd")
const Conditions := preload("res://shell/city_conditions.gd")
const Hearing := preload("res://shell/hearing.gd")
const FieldLook := preload("res://shell/field_look.gd")
const World := preload("res://shell/city_world.gd")
const Names := preload("res://shell/agent_names.gd")
const FIELDS := ["cityscape-a","cityscape-b","cityscape-c","cityscape-d","riverbank-a","industrial-area","forest","exhibition-hall"]
# Alt+B is held on the wire long enough to survive loss, and for less than the
# worker's half-second spacing so that one press is one attempt.
const BAILOUT_SECONDS := 0.3
const TAP_SECONDS := 0.2  # A shorter Ctrl+Z or Ctrl+C takes the Shooter's next preset; a longer one opens its triangle.
const SCAN := 64  # The move's button bit for a held scan.
const RESERVE_KEYS := [KEY_T,KEY_G,KEY_B,KEY_Y,KEY_H,KEY_N]
const BAILOUT_HOLD := 0.89  # Frozen View.Bailout.CAMERA_HOLD.
const CONTACT_SECONDS := 0.217  # The worker's melee.rs CONTACT for a centered stroke.
const KEY_TICKS := 6        # Replay keyframes are every sixth tick.
const FRAME_TICKS := 3      # The worker's regular 20 Hz projection.
const CHUNK_FRAMES := 30
const LEASE := 15.0/60.0
const TICK := 1.0/60.0
const DASH_SECONDS := 0.27
const ESCUDO_LAUNCH := 10.5  # Metres a second, off a panel that grew its whole 2 m.
const DASH_TICKS := ceili(DASH_SECONDS/TICK)
const RADAR_RANGE := 180.0
const PERIOD := 1.0/20.0 # Continuous look follows the seat-view rate.
var geometry := Controls.new()
var world := SubViewport.new()
var camera
var hud := Hud.new()
var owner_rig := Actor.new()
var arms := Arms.new()
var rigs := {}  # The other fighters in view, by seat.
var kept := {}  # Their rigs while not in view, by seat: hidden, holding only what this seat was sent.
var teams: Array = []  # Each fighter's squad, by seat.
var desk: Control
var desk_fields: Array = []
var desk_team := -1
var desk_page := {}
var desk_send: Callable
var report_tone: Node = preload("res://shell/operator_sound.gd").new()
var report_heard := -1
var bodyless := false
var operating := false
var practice := false:  # Frozen's Practice: no clock, no scoreboard, no ending.
	set(value):
		practice = value
		hud.practice = value
var looks: Array = []  # Each fighter's look, by seat, once this seat knows it.
var emblems := preload("res://shell/emblems.gd").new()  # Its `account` is set by the page that opens the field.
var scenery: Node3D
var precipitation: GPUParticles3D
var map_id := ""
var field_conditions
var underwater: Environment
var vision_mode := 0
var overview_air: Environment  # What an audience's overview sees the field through (watch_views.gd).
# The Graphics setting when the field opened (field_look.gd).
var graphics := "full"
var assisted_night: Environment
var assisted_glare: Environment
var assisted_water: Environment
var river_shader: Shader  # The river's own, which a swimmer's wake is drawn with.
var ear_wet := false
# Lasting world changes from the worker's reliable feed, each applied once, in
# its order. A long item arrives as several lines of text.
var world_seen := 0
var world_text := PackedStringArray()
var world_place := 0
var world_waiting: Array[Array] = []  # Items that came before the scenery was ready.
var vault_plan := {}                  # The window vault this seat last predicted starting.
var terrain: RefCounted               # city_world.gd, once the field is bound.
var prints: Array[Dictionary] = []  # Boot prints in snow this seat made or has had in sight.
var snow_trail: MultiMeshInstance3D
var next_tracks := 0.0
var ambience: AudioStreamPlayer
var hearing: Node3D  # What is heard and not shown.
var heard: Array[Array] = []  # Told before the view that says whose steps are seen.
var send_move: Callable
var send_panel: Callable
var tune_since: Array[float] = [-1.0,-1.0]  # Each hand's Ctrl+Z or Ctrl+C on a Shooter: when it went down, 0 once it opened the triangle.
var hand_button := [0,0]  # The mouse button that holds each hand.
var send_call: Callable
var last_call_notice := -1
var cover := preload("res://shell/cover_marks.gd").new()
var seat := -1
var sensitivity := 1.0
var active := false
var loading_view := {}
var reveal_frame := -1
var stage_ready := false
var captured := false
# The rifle scope: each hand's magnifications, the hand shown scoped
# (-1 none), where this seat pinned each hand's mark, and the overlay.
var Optics  # battle_frontend/sniper_optics.gd, from the field pack.
const Readout := preload("res://client/fitting_readout.gd")
const Reticle := preload("res://client/fitting_reticle.gd")
var scope_zooms: Array[Dictionary] = []
var scope_shown := -1
var scope_view := preload("res://client/fitting_reticle.gd").new()
var skip_motion := false
var authority_feet := Vector3.ZERO
var authority_facing := Vector2.UP
var pictured := Vector3.ZERO
var aim := Vector3.FORWARD
var aimed_point := Vector3.ZERO
var recoil_shown := 0.0
var _shoulder_angle := NAN
var tick := -1
var ack := 0
var sequence := 0
var mode := "ground"
var motion := [0,0,0,0,0,0,0,0,0]
var render_mode := "ground"
var render_motion := [0,0,0,0,0,0,0,0,0]
var transit := 0.0
var clock_offsets: Array[float] = []
var mobility_offset := 0.0
var confirmed_input := {"move":Vector2.ZERO,"buttons":0}
var intent_anchor := {"seq":-1,"at":0.0}
var command_time := 0.0
var input_changed_at := 0.0
var last_buttons := 0
var last_look := Vector2.ZERO
var contacts := {}  # Their latest poses from the worker, by seat.
var waiting_poses := {}  # Only this tick's header may authorize a pose part.
var pending: Array[Dictionary] = []
var clock := 0.0
var received_at := 0.0
var live_at := -1.0  # When this field was first played in.
var state_time := -1.0
var next_send := 0.0
var last_send := -1.0
var crouch := 0.0
var crouching := false  # X turns it on and off on land. In water X is held to dive.
var latched := 0
var scan_hold := false  # This worker takes the scan as a held bit. One before 0.2.0 knows only J's press.
var scan_keys := {}
var last_move := Vector2.ZERO
var last_keys := Vector2.ZERO
var window: Window
var held := {}
# Physical left/right hands, as frozen main.gd reads the mouse buttons. The
# worker maps them to Main and Sub from the locked build.
var hand_held: Array[bool] = arms.hand_held
var hand_alt: Array[bool] = arms.hand_alt
var hand_presses: Array[int] = [0,0] # Cumulative, 4 bits each on the wire.
var hand_cycles: Array[int] = [0,0]  # Q/E, cumulative like the presses.
var last_cycles := 0
var menu_open := false
# Behind the transfer panel the camera and rig are already posed as on the
# first playing frame, so what that frame shows has been drawn once before.
var staged := false
var revealing := false
var revealed: Array[Node3D] = []
var bailout_until := 0.0
var last_bailing := false
var last_left_shoulder := false
var ending := {}
var pending_ending := {} # An ending that arrived while the field was still loading.
var ended_at := -1.0
var ending_hold := 0.0
var owner_left_at := -1
var squads := PackedStringArray()
var fighters := PackedStringArray()
var live_scores: Array = []
var live_agents: Array = []  # Each fighter's points and whether it is out, once somebody has fallen.
var fonts: Array = [] # Display, regular and mono, from the shell.
var scoreboard: Control
# Replay: sealed audience keyframes by chunk, a playhead in ticks, and the look
# of the other fighter kept from the match.
var replaying := false
var watching := false
var replay_views
var replay_chunks := {}
var replay_index: Array = [] # The manifest's chunk table: index, first_tick, last_tick.
var replay_wanted := {}
var replay_world := -1.0     # The tick the field has been brought to from the replay's record.
var replay_last_change := -1.0
var replay_end := 0
var replay_tick := 0.0
var replay_target := -1.0
var replay_sample := -1 # Exact tick while exporting. Normal playback follows frame time.
var replay_capture: AudioEffectCapture
var replay_playing := true
var replay_looks: Array = []
var replay_awards: Array = []
var replay_score: Array = []
var replay_shown := -1
var last_hands := 0
var last_presses := 0

func _init() -> void:
	add_child(emblems)
	add_child(report_tone)
	emblems.arrived.connect(_emblem_arrived)

static func point(p: Array) -> Vector3:
	return Vector3(p[0],p[2],p[1])/1000.0

static func heading(f: Array) -> Vector2:
	return Vector2(f[0],f[1]).normalized()

# Whether this build's own field art for `slug` is installed and mounted. The
# room page asks before a seat requests admission, so a match cannot start for
# a seat whose field pack differs; the pack is hashed once a process.
static func installed(slug: String) -> bool:
	if slug not in FIELDS: return false
	var city := "res://client/studio/%s.scn" % slug.replace("-","_")
	if not ResourceLoader.exists(city):
		var pack := OS.get_executable_path().get_base_dir().path_join("shell-media/city-walk.pck")
		var digest := FileAccess.get_file_as_string("res://shell/city_walk.sha256").strip_edges()
		if digest.length() != 64 or FileAccess.get_sha256(pack) != digest or not ProjectSettings.load_resource_pack(pack,false): return false
		var paths: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://battle_frontend/art_uids.json"))
		for key: String in paths:
			var uid := ResourceUID.text_to_id(key)
			if not ResourceUID.has_id(uid): ResourceUID.add_id(uid,paths[key])
	return ResourceLoader.exists(city)

func initialize(setup: Dictionary, transfer, look_sensitivity: float, panel: Control, language: String) -> bool:
	if seat != -1 or setup.get("v") != 1 or setup.get("op") != "field" or not setup.get("map_id") is String: return false
	var map: PackedStringArray = setup.map_id.split(".")
	var seasonal: bool = transfer.get("seasonal")==true
	if map[0] not in FIELDS or (map.size()!=3 and not (seasonal and map.size()==1)): return false
	# Rivals warm the scene out of sight. The authoritative weather is
	# applied to the same instance before the first playable frame.
	map_id = setup.map_id if map.size()==3 else str(map[0])+".clear.day"
	if setup.has("role"):
		if setup.role not in ["operator","out"] or not installed(map[0]): return false
		operating = setup.role=="operator"
		seat = int(setup.seat)
		desk_team = int(setup.team)
		if operating != (seat==-1) or desk_team not in range(4): return false
		if operating: desk_send = transfer.desk_action
		bodyless = true
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		stage_ready = true
		for item: Array in world_waiting: _apply_world(item)
		world_waiting.clear()
		panel.set_step("Operator link ready",1.0)
		if seasonal and not await _wait_for_start(transfer,panel): return false
		while desk_page.is_empty() and pending_ending.is_empty():
			await panel.present()
			if not is_inside_tree() or (transfer.phase!="paired" and pending_ending.is_empty()): return false
		active = true
		if not pending_ending.is_empty(): finish(pending_ending)
		else: _show_desk()
		return true
	# Each fighter's squad by seat, and the looks this seat knows before play: its own,
	# its squad mates' and generated fighters'. Another fighter's look comes with the
	# first sight of it.
	if not setup.get("teams") is Array or not setup.get("looks") is Array or setup.looks.size() != setup.teams.size(): return false
	teams = setup.teams
	looks = setup.looks.duplicate()
	if int(setup.get("seat",-1)) not in range(teams.size()) or not looks[int(setup.seat)] is Dictionary: return false
	seat = int(setup.seat)
	desk_team = int(teams[seat])
	if not _pose(setup) or (looks[seat].get("operator_uniform",false) and not looks[seat].has("body")): return false
	if not setup.get("fitting") is Dictionary: return false
	send_move = transfer.move
	if not send_move.is_valid(): return false
	send_panel = transfer.panel
	arms.send_tune = transfer.tune
	send_call = transfer.field_call
	mobility_offset = float(setup.mobility)-6.0
	sensitivity = look_sensitivity
	authority_feet = point(setup.position_mm)
	authority_facing = heading(setup.facing_milli)
	if not setup.get("fighters") is Array or setup.fighters.size() != teams.size(): return false
	for name_pair: Array in setup.squads: squads.append(name_pair[1 if language=="ja" else 0])
	for name_pair: Array in setup.fighters: fighters.append(Names.marked(name_pair[1 if language=="ja" else 0],looks[fighters.size()],language=="ja"))
	practice = bool(setup.get("practice",false))
	if not await _load_world(setup.fitting,panel,language): return false
	if seasonal and not await _wait_for_start(transfer,panel): return false
	# The live loadout adds readouts and meshes missing from the effect
	# warm-up. Draw those from this seat's view before opening input.
	if loading_view.get("arms") is Dictionary and pending_ending.is_empty():
		arms.stage_owner(loading_view.arms)
		hud.read_clock(int(loading_view.tick))
		await panel.present()
		if not is_inside_tree(): return false
		if DisplayServer.get_name() != "headless":
			RenderingServer.force_draw(false,TICK)
	# Loading can block the pipe for seconds. Let the helper mark a new
	# view after warm-up before revealing a body that may have fallen.
	if teams.size() > 2 and pending_ending.is_empty():
		transfer.request_reveal()
		var deadline := Time.get_ticks_msec() + 10000
		while not transfer.reveal_ready and pending_ending.is_empty():
			await panel.present()
			if not is_inside_tree(): return false
			if pending_ending.is_empty() and (transfer.phase != "paired" or Time.get_ticks_msec() >= deadline): return false
	await panel.present()
	if not is_inside_tree(): return false
	_start_play()
	ambience.begin()  # Frozen sound.gd::set_arena_active.
	window = get_window()
	window.focus_exited.connect(_release)
	window.focus_entered.connect(_capture)
	visibility_changed.connect(_visibility)
	_capture()
	if not pending_ending.is_empty(): finish(pending_ending)
	return true

func _show_desk() -> void:
	_release()
	if not bodyless:
		ambience.silence()
		arms.sound.set_arena_active(false)
		world.audio_listener_enable_3d = false
		world.get_parent().hide()
		hud.hide()
	desk = preload("res://shell/operator_desk.gd").new()
	desk.emblems = emblems
	add_child(desk)
	desk.setup(desk_fields,desk_page,not operating,desk_send,fonts)
	desk.pause_requested.connect(open_menu)
	desk.visible = not menu_open
	desk_opened.emit()

# A desk-only connection receives the roster and the other looks at seal.
# A 3D world is needed only if the participant opens that replay.
func seal_roster(roster: Array, language: String) -> void:
	if not bodyless or not teams.is_empty(): return
	for row: Dictionary in roster:
		# The two seats of a duel score under their own fighter IDs.
		var team := int(str(row.team).trim_prefix("squad-"))-1 if row.has("team") else teams.size()
		teams.append(team)
		if squads.size() <= team: squads.resize(team+1)
		squads[team] = row.squad_ja if language=="ja" else row.squad
		fighters.append(Names.marked(row.fighter_ja if language=="ja" else row.fighter,row.look,language=="ja"))
		looks.append(row.look)

func load_audience(panel: Control, language: String) -> bool:
	if operating:
		for i in teams.size():
			if int(teams[i]) == desk_team:
				seat = i
				break
	active = false
	arms.audience = true
	if not await _load_world({},panel,language): return false
	active = true
	return true

func _wait_for_start(transfer, panel: Control) -> bool:
	if not transfer.deploy(): return false
	while transfer.field_state=="deployed":
		await panel.present()
		if not is_inside_tree(): return false
	if transfer.field_state!="ready" or transfer.start_map.is_empty(): return false
	var final_map: String = transfer.start_map
	var parts := final_map.split(".")
	if parts.size()!=3 or parts[0]!=map_id.get_slice(".",0): return false
	var changed := final_map!=map_id
	map_id = final_map # Before the rigs, which ask it for snow.
	if changed and not bodyless:
		if not _conditions(parts) or not _soundscape(parts,desk_fields[0]): return false
		_on_river(owner_rig)
		for rig in kept.values(): _on_river(rig)
		hearing.snowy = owner_rig.snowy
		# A rival staged clear daylight before the reveal. Present the effects
		# once in the new lighting while the transfer panel still covers them.
		if not await _warm_effects(panel): return false
		arms.clear()
	desk_fields = [desk_fields[0],parts[1].capitalize(),parts[2].capitalize()]
	return true

# The field's first draw builds the programs of everything in it. In one frame that held a new
# PC's window for 4 to 13 s. Its parts are shown some materials at a time, aiming at a few frames
# a second: a long run of slightly slow ones would weigh on the whole desktop.
func _reveal_field(panel: Control) -> bool:
	var parts := scenery.find_children("*","GeometryInstance3D",true,false).filter(func(part): return part.visible)
	for part in parts: part.hide()
	var known := {}
	var fresh := 0
	var each := 1
	for part: GeometryInstance3D in parts:
		part.show()
		var mesh: Mesh = part.mesh if part is MeshInstance3D else (part.multimesh.mesh if part is MultiMeshInstance3D and part.multimesh else null)
		var paints := [part.material_override]
		if not part.material_override and mesh:
			paints = range(mesh.get_surface_count()).map(func(i): return mesh.surface_get_material(i))
		for paint in paints:
			if paint and not known.has(paint):
				known[paint] = true
				fresh += 1
		if fresh<each: continue
		fresh = 0
		var took: int = await _show_step(panel)
		if not is_inside_tree(): return false
		if took<100: each = mini(each*4,256)
		elif took<250: each = mini(each*2,256)
		elif took>600: each = maxi(each/2,1)
	return true

# One step of the loading, and its milliseconds. With its programs already cached a step takes
# 50 to 150 ms, and ten in a row keep the graphics card from the rest of the desktop for a
# second. Slow steps start at least STEP_MS apart, with ordinary frames between.
const STEP_MS := 160
func _show_step(panel: Control) -> int:
	var started := Time.get_ticks_msec()
	await panel.present()
	var took := Time.get_ticks_msec()-started
	while took>40 and is_inside_tree() and Time.get_ticks_msec()-started<STEP_MS:
		await panel.present()
	return took

func _warm_effects(panel: Control) -> bool:
	var more := true
	var calls := 1
	while more:
		for i in calls:
			if more: more = arms.warm(Time.get_ticks_usec()/1000000.0)
		var took: int = await _show_step(panel)
		if not is_inside_tree(): return false
		if took<100: calls *= 2
	return true

func _conditions(map: PackedStringArray) -> bool:
	# The room's weather and time, as recorded from frozen set_conditions.
	if not scenery or not Conditions.apply(scenery,map[1]+"."+map[2]): return false
	precipitation = Conditions.precipitation(scenery)
	FieldLook.prepare(scenery,graphics,map[2]=="night")
	FieldLook.apply(scenery,world,graphics,map[2]=="night")
	if map[2] == "night":
		for child in scenery.get_children():
			if child is WorldEnvironment:
				assisted_night = child.environment.duplicate()
				assisted_night.ambient_light_color = Color("c1ced8")
				assisted_night.ambient_light_energy = 0.64
				assisted_glare = assisted_night.duplicate()
				assisted_glare.fog_light_color = Color("a6aeb5")
				assisted_glare.fog_density *= 1.45
				assisted_night.fog_density *= 0.65
	# Frozen battle.conditions and sound.gd::set_field, for this room's setup.
	field_conditions = load("res://battle_frontend/field_conditions.gd").new()
	field_conditions.weather = map[1].capitalize()
	field_conditions.time = map[2].capitalize()
	if map[0] == "riverbank-a":
		underwater = scenery.get_meta("underwater_environment") as Environment
		assisted_water = underwater.duplicate()
		assisted_water.fog_density *= 0.64
		assisted_water.ambient_light_energy += 0.18
		# Frozen arena_view.gd:477: a swimmer's wake is drawn with the shader that draws the river.
		var water := scenery.find_child("Flood current",true,false) as MeshInstance3D
		if not water or not water.material_override is ShaderMaterial: return false
		river_shader = water.material_override.shader
	return true

func _soundscape(map: PackedStringArray, title: String) -> bool:
	var heard := Conditions.ambience_field(scenery,field_conditions,map[0] == "riverbank-a" and map[1] == "snow")
	if not heard: return false
	if field_conditions.weather == "Snow":
		snow_trail = load("res://battle_frontend/snow_trail.gd").new()
		world.add_child(snow_trail)
	ambience.configure(title,field_conditions.weather,field_conditions.time,heard)
	return true

func _load_world(fitting: Dictionary, panel: Control, language: String) -> bool:
	var map := map_id.split(".")
	var city := "res://client/studio/%s.scn" % map[0].replace("-","_")
	if not installed(map[0]): return false
	# A field player can reopen the same world as an audience after results.
	camera = load("res://shell/watch_camera.gd").new()
	var look: Dictionary = looks[seat]
	if ResourceLoader.load_threaded_request(city,"PackedScene") != OK: return false
	while ResourceLoader.load_threaded_get_status(city) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		await get_tree().process_frame
		if not is_inside_tree(): return false
	var packed := ResourceLoader.load_threaded_get(city) as PackedScene
	if not packed: return false
	scenery = packed.instantiate() as Node3D
	if not _conditions(map): return false
	if map[0]=="cityscape-d":
		if not preload("city_receiving.gd").new().install(scenery): return false
	var title := ""
	for word in map[0].split("-"): title += ("" if title.is_empty() else " ")+word.capitalize()
	if not geometry.bind(scenery,map[0],title): return false
	# The HUD frozen lays out: for two squads of one, or by squad count for Practice
	# ("practice3", "practice4") and for a larger match ("match3", "match4").
	var squad_count: int = squads.size()
	var stage := scenery.get_meta("field_hud",null) as PackedScene
	if practice or squad_count > 2:
		stage = scenery.get_meta("field_huds",{}).get(("practice" if practice else "match")+str(squad_count)) as PackedScene
	if not stage: return false
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var container := SubViewportContainer.new()
	container.stretch = true
	container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(container)
	container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	world.own_world_3d = true
	world.audio_listener_enable_3d = true
	container.add_child(world)
	world.add_child(scenery)
	world.add_child(camera)
	# With the scenery in its world: the changes the worker has already shown this seat.
	terrain = World.new()
	terrain.bind(scenery,geometry)
	terrain.rupture.struck = cover.changed
	# Inside the field's own 3D world, where the eye listens: the river, fans,
	# birds and runoff are positional voices under this node.
	ambience = load("res://battle_frontend/field_ambience.gd").new()
	world.add_child(ambience)
	if not _soundscape(map,title): return false
	camera.world = geometry
	camera.near = 0.06
	camera.far = 560.0
	camera.current = true
	pictured = authority_feet
	panel.set_step("Forming trion bodies",0.55)
	await panel.present()
	if not is_inside_tree(): return false
	world.add_child(owner_rig)
	owner_rig.bind(seat,int(teams[seat]),_member(seat),look,pictured,authority_facing)
	owner_rig.wear(emblems.texture(look.get("emblem")))
	arms.teams = teams
	arms.support = geometry.support
	arms.call_sign = fighters[seat] if seat in range(fighters.size()) else ""
	_on_river(owner_rig)
	owner_rig.rig.motion.ground_height = geometry.sole_height.bind(owner_rig)
	camera.reset(owner_rig.actor)
	add_child(hud)
	# The setup line's numbers arrive as floats: count by value.
	var sizes: Array = []
	sizes.resize(squads.size())
	sizes.fill(0)
	for squad: Variant in teams: sizes[int(squad)] += 1
	if not hud.bind_stage(stage,squads,int(teams[seat]),sizes): return false
	hud.operator.team = int(teams[seat])
	hud.operator.walk_bounds = preload("res://client/studio/operator_charts.res").get_meta(map[0].replace("-","_")).bounds
	for i in fighters.size():
		var team := int(teams[i])
		hud.operator.names[i] = fighters[i]
		hud.operator.seats[i] = [team,_member(i)+1,squads[team]]
		if team==desk_team: hud.operator.known[i] = true
	stage_ready = true
	for item: Array in world_waiting: _apply_world(item)
	world_waiting.clear()
	# The radar draws the field's chart under its returns (frozen radar.gd::observe):
	# frozen's own rank chart as the field was baked (street-level walls, the river and
	# its outline, the bridge deck). It does not change when cover is demolished.
	if hud.radar: hud.radar.chart = scenery.get_meta("public_rank_chart",{})
	# Frozen ui.gd::_match_scoreboard.
	scoreboard = load("res://shell/standings.gd").new()
	scoreboard.japanese = language=="ja"
	scoreboard.own = int(teams[seat])
	scoreboard.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if fonts.size() == 3:
		scoreboard.heading = fonts[0]
		scoreboard.body = fonts[1]
		scoreboard.numbers = fonts[2]
	hud.stage.add_child(scoreboard)
	scoreboard.position = Vector2(83,217)
	scoreboard.size = Vector2(1114,270)
	scoreboard.hide()
	# Frozen's board draws the fallen like the rest. Here their rows are grayed out.
	var shade := Control.new()
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scoreboard.add_child(shade)
	shade.draw.connect(_shade_fallen.bind(shade))
	scoreboard.draw.connect(shade.queue_redraw)
	world.add_child(arms)
	arms.bind(world,seat,fitting,owner_rig,hud,language)
	arms.claws.support = geometry.support
	arms.claws.snowed = func(at: Vector3) -> bool: return owner_rig.snowy and owner_rig.under_sky.call(at)
	arms.clear_flight = func(from: Vector3, to: Vector3) -> float: return geometry.distance(from,to,0.0)
	Optics = load("res://battle_frontend/sniper_optics.gd")
	scope_zooms = Optics.read(fitting.get("scope_defaults"))
	scope_view.japanese = language=="ja"
	scope_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scope_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	scope_view.hide()
	hud.add_child(scope_view)
	hud.move_child(scope_view,0)
	arms.sound.world_bus = _world_bus
	hearing = Hearing.new()
	hearing.sound = arms.sound
	hearing.snowy = owner_rig.snowy
	world.add_child(hearing)
	if not await _reveal_field(panel): return false
	# Frozen main.gd:312-320: every fighter's body is formed behind the transfer panel,
	# 6.5 ms at a time, and kept. Here: each whose look this seat has been sent.
	var slice := Time.get_ticks_usec()
	for id in teams.size():
		if id == seat or not looks[id] is Dictionary: continue
		_form_rig(id,looks[id])
		if id+1 < teams.size() and Time.get_ticks_usec()-slice >= 6500:
			panel.set_step("Forming trion bodies",0.55+0.4*(id+1)/teams.size())
			await panel.present()
			if not is_inside_tree(): return false
			slice = Time.get_ticks_usec()
	# Present the actual field, rig and every Trigger effect behind the frozen
	# transfer panel before accepting player input. The first playing frame
	# and the first Trigger use can then reuse their GPU programs.
	staged = true
	# On a fresh graphics profile compiling the whole scene in one draw
	# can starve the window message pump for several seconds. The field
	# comes first, then the bodies, then the effects a few at a time.
	await panel.present()
	if not is_inside_tree(): return false
	_stage_rigs()
	await panel.present()
	if not is_inside_tree(): return false
	if not await _warm_effects(panel): return false
	# Then what a body wears only in use, and what stands around it: neither the first
	# blade or cloak nor the first look around may build a program in play.
	revealing = true
	await panel.present()
	revealing = false
	if not is_inside_tree(): return false
	var yaw: float = camera.yaw
	for turn in range(1,8):
		camera.yaw = yaw+TAU*turn/8.0
		await _show_step(panel)
		if not is_inside_tree(): return false
	camera.yaw = yaw
	owner_rig.warm_departure(camera.global_position-camera.global_basis.z*3.0)
	terrain.rupture.warm(scenery,camera.global_position,-camera.global_basis.z)
	await panel.present()
	if not is_inside_tree(): return false
	for rig: Actor in kept.values(): rig.hide()
	arms.clear()
	owner_rig.restore()
	terrain.rupture.cool()
	if not is_inside_tree(): return false
	panel.set_step("Transfer ready",1.0)
	return true

func _pose(d: Dictionary) -> bool:
	for key in ["position_mm","facing_milli"]:
		var a: Variant = d.get(key)
		if not a is Array or a.size() != (3 if key=="position_mm" else 2): return false
		for n: Variant in a:
			if typeof(n) not in [TYPE_INT,TYPE_FLOAT] or not is_finite(float(n)) or floor(float(n)) != n: return false
	return not heading(d.facing_milli).is_zero_approx()

# The seat's saved Viper routes after an edit on the pause sheet, for the HUD's names.
func set_routes(saved: Array) -> void:
	arms.fitting["viper_paths"] = saved

# A view too large for its datagram: the rest of that tick's poses, hands and items.
func receive_fx(at: int, items: Array) -> void:
	if not active or at != tick: return
	var rest: Array = []
	for item: Variant in items:
		if not item is Array or item.is_empty(): continue
		if item[0] == "contact" and item.size() == 6 and int(item[1]) in range(teams.size()) and int(item[1]) != seat:
			if not waiting_poses.has(int(item[1])): continue
			var pose := {"seat":int(item[1]),"position_mm":item[2],"facing_milli":item[3],"mode":item[4],"motion":item[5]}
			if _pose(pose) and pose.mode is String and pose.motion is Array and pose.motion.size() == 9:
				if rigs.has(pose.seat) and not waiting_poses[pose.seat]: _rest_rig(pose.seat)
				waiting_poses.erase(pose.seat)
				contacts[pose.seat] = pose
				_see(pose.seat,pose)
		elif item[0] == "hands" and item.size() == 3:
			if arms.latest is Dictionary: arms.latest.peers.append([int(item[1]),item[2]])
		else: rest.append(item)
	arms.extend(rest)
	arms.claws.heed(arms.claw_rows,seat,tick,state_time,clock)

func _start_play() -> void:
	reveal_frame = Engine.get_frames_drawn()
	active = true
	if not loading_view.is_empty():
		receive(loading_view)
		loading_view = {}

func receive(frame: Dictionary) -> void:
	if frame.get("v") != 1 or frame.get("op") != "frame" or not _pose(frame): return
	var t := int(frame.get("tick",-1))
	var a := int(frame.get("ack",-1))
	if t < tick or (t == tick and a <= ack) or a < ack or a > sequence: return
	if not frame.get("contacts") is Array or not frame.get("mode") is String: return
	if not active:
		# Setup may still be waiting for the field resource. Keep just the newest
		# view and apply it after the departure warm-up has restored the body.
		if t >= int(loading_view.get("tick",-1)): loading_view = frame
		return
	# A skipped update can conceal a loss of sight. Only bridge a short
	# gap when the server confirms that this seat kept seeing that fighter.
	var since := {}
	if frame.get("arms") is Dictionary:
		for item: Array in frame.arms.fx:
			if item[0]=="body" and item.size()==8: since[int(item[1])] = int(item[7])
	var continuous := {}
	var shown := {}
	var missing := {}
	for row: Variant in frame.contacts:
		if not row is Dictionary or int(row.get("seat",-1)) not in range(teams.size()) or int(row.seat) == seat: return
		var id := int(row.seat)
		var elapsed := t-tick
		var same_sighting: bool = since[id]<=tick if since.has(id) else elapsed<=FRAME_TICKS
		continuous[id] = contacts.has(id) and same_sighting and elapsed*TICK<=LEASE
		if row.has("position_mm"):
			if not _pose(row) or not row.get("mode") is String: return
			shown[int(row.seat)] = row.duplicate(true)
		else:
			missing[id] = continuous[id]
	waiting_poses = missing
	arms.receive(frame.get("arms"))
	geometry.set_escudos(arms.escudos(),arms.escudo_heights())
	if tick>=0 and state_time>=0 and reconciling.has_connections():
		# Project the prior state to the incoming tick before reading its pose,
		# retiring commands or adopting its clock anchor.
		var span := (t-tick)/60.0
		var horizon := minf(span,LEASE)
		reconciling.emit(tick,t,_predict(state_time+horizon,horizon))
	if teams.size() > 2 or practice:
		var gone: bool = frame.mode in ["out","withdrew"]
		if gone: vision_mode = 0
		if gone and owner_rig.actor.alive:
			held.clear()
			scan_keys.clear()
			hand_held.fill(false)
			hand_alt.fill(false)
			tune_since.fill(-1.0)
			arms.close_panel(false)
			latched = 0
			crouching = false
			# More than one queued view can arrive before the first visible draw.
			if tick < 0 or Engine.get_frames_drawn() == reveal_frame:
				owner_rig.actor.alive = false
				owner_rig.rig.root.visible = false
			else:
				owner_rig.depart(frame.mode == "withdrew")
				owner_left_at = t
		elif not gone and not owner_rig.actor.alive:
			owner_rig.restore()
			_shoulder_angle = NAN
	tick = t
	hud.read_clock(tick)
	ack = a
	authority_feet = point(frame.position_mm)
	authority_facing = heading(frame.facing_milli)
	arms.snapshot(seat,authority_feet,authority_facing)
	# Jump can be acknowledged before a draw sees it pending.
	var missed_vault: bool = frame.mode=="vault" and mode!="vault" and render_mode!="vault"
	mode = "out" if frame.mode == "withdrew" else frame.mode
	motion = frame.motion
	transit = float(frame.transit_ms)/1000.0
	clock_offsets.append(clock-t/60.0)
	if clock_offsets.size()>80: clock_offsets.pop_front()
	received_at = clock
	# The steady clock: a view that came late does not set its rounds back.
	arms.rounds_at = t/60.0+float(clock_offsets.min())
	var jump := confirmed_input
	while not pending.is_empty() and pending[0].seq <= ack:
		confirmed_input = pending.pop_front()
		if missed_vault and int(confirmed_input.buttons)&2: jump = confirmed_input
		if confirmed_input.seq==int(frame.intent_seq):
			intent_anchor = confirmed_input
	if missed_vault:
		# Use the worker's contact and the move at jump, even if this view also acknowledges release.
		# After a stall the body is already past the sill, and the plan made at the jump still holds.
		var found: Dictionary = geometry.find_vault(authority_feet,jump.move,false)
		if not found.is_empty(): vault_plan = found
	if int(intent_anchor.seq)==int(frame.intent_seq):
		state_time = intent_anchor.at+(t-int(frame.intent_tick))/60.0
	elif int(confirmed_input.get("seq",-1))==ack:
		state_time = confirmed_input.at+(t-int(frame.applied))/60.0
	else:
		state_time = -1.0
	arms.claws.heed(arms.claw_rows,seat,tick,state_time,clock)
	# Multiple headers can arrive before the next draw retires a hidden rig.
	for id: int in shown:
		if rigs.has(id) and not continuous[id]: _rest_rig(id)
	contacts = shown
	_hear_told()
	# A rig no longer in view is kept until _process has read this view's events:
	# a fighter that fell is out of view at once, and its rig must be there to leave.
	for id: int in shown:
		_see(id,shown[id])

# What was heard since the last view. Only a fighter that this view does not show can be the one
# heard: the steps of those in it hide no other's.
func _hear_told() -> void:
	if heard.is_empty(): return
	var unseen := []
	for id in teams.size():
		if contacts.has(id) or waiting_poses.has(id): continue
		if rigs.has(id): unseen.append(rigs[id])
		elif kept.has(id): unseen.append(kept[id])
	for item in heard: hearing.hear(item,tick,camera,pictured,unseen,_world_bus)
	heard.clear()

# A fighter's pose from the worker: its rig, made when its look is known, starts toward it.
func _see(id: int, pose: Dictionary) -> void:
	arms.snapshot(id,point(pose.position_mm),heading(pose.facing_milli))
	# Back in view after a fall (Practice): it is shown as at any new sighting.
	if rigs.has(id) and not rigs[id].actor.alive: _rest_rig(id)
	if not rigs.has(id):
		# The look comes on the reliable stream with the first sight; a view can overtake it.
		if not looks[id] is Dictionary: return
		_show_rig(id,looks[id],point(pose.position_mm),heading(pose.facing_milli))
	rigs[id].origin = rigs[id].pictured
	rigs[id].origin_facing = rigs[id].actor.facing
	rigs[id].arrival = clock

# Frozen battle.gd:330: a fighter's place in its squad.
func _member(id: int) -> int:
	var place := 0
	for other in id:
		if int(teams[other]) == int(teams[id]): place += 1
	return place

# A fighter's rig is made once and kept, as frozen arena_view.gd::prepare_agent_model
# keeps its models (425-439): behind the transfer panel when this seat has its look by
# then, else at the first sight of it. It waits hidden, with no place, until the
# worker shows this seat the fighter.
func _form_rig(id: int, look: Dictionary) -> void:
	var rig := Actor.new()
	world.add_child(rig)
	rig.bind(id,int(teams[id]),_member(id),look,Vector3.ZERO,Vector2.UP)
	rig.wear(emblems.texture(look.get("emblem")))
	_on_river(rig)
	rig.rig.motion.ground_height = geometry.sole_height.bind(rig)
	rig.hide()
	kept[id] = rig

# An emblem has arrived: every body of its squad wears it, in view or not.
func _emblem_arrived(sha: String, texture: Texture2D) -> void:
	for rig: Actor in [owner_rig]+rigs.values()+kept.values():
		if rig.actor.get("appearance",{}).get("emblem") == sha: rig.wear(texture)

# This game's own, not frozen's, which draws before play only the bodies in its view
# (main.gd:321-324): under this renderer a program is built at the first draw, so each
# body formed behind the panel is drawn there once, before the eye. That draws what a
# body shows at rest; its blades, guns and cubes are first drawn in play. The bodies
# stand in two wings beside the line of sight, clear of the departure's core and wake
# and of the rupture warmed along it, and face the eye. Each chest is placed through
# the camera's own projection, so it is inside the frustum whatever the window's shape.
func _stage_rigs() -> void:
	var view: Vector2 = camera.get_viewport().get_visible_rect().size
	var slot := 0
	for rig: Actor in kept.values():
		# Four across each wing, a rank of eight and then a second one above it.
		var across := 0.05+0.22*((slot>>1)&3)/3.0
		if slot&1: across = 1.0-across
		var chest: Vector3 = camera.project_position(view*Vector2(across,0.52 if slot < 8 else 0.18),4.5)
		rig.appear(chest-Vector3.UP*1.2,-authority_facing)
		rig.present(rig.pictured,-authority_facing,"ground",0.0,0.0,TICK,[0,0,0,0,0,0,0,0,0],0)
		rig.seat()
		slot += 1

# Another fighter comes into view: its rig, drawn where the worker has it.
func _show_rig(id: int, look: Dictionary, feet: Vector3, facing: Vector2) -> void:
	# Frozen arena_view.gd:428-432: a model is kept while its fighter looks the same.
	if kept.has(id) and kept[id].actor.appearance != look:
		kept[id].queue_free()
		kept.erase(id)
	if not kept.has(id): _form_rig(id,look)
	var rig: Actor = kept[id]
	kept.erase(id)
	rig.appear(feet,facing)
	# The step it was just heard to take is not taken again in view.
	if hearing: rig.quiet_until = hearing.last_step+Hearing.SAME_STEP
	rigs[id] = rig
	arms.set_rig(id,rig)

# Out of view: this seat is sent nothing more of the fighter, so its rig waits hidden
# where it was last drawn. That is this game's own: frozen holds every fighter's state
# and hides a living model only for Chameleon (arena_view.gd:596). Kept rather than
# freed, the rig's own materials stay alive, and with them their programs.
func _rest_rig(id: int) -> void:
	rigs[id].hide()
	kept[id] = rigs[id]
	rigs.erase(id)
	arms.set_rig(id,null)

# Over the rows of those who are out, in the columns Standings draws.
func _shade_fallen(shade: Control) -> void:
	var columns: Array = scoreboard.teams
	var width: float = (scoreboard.size.x-(columns.size()-1)*12.0)/maxi(columns.size(),1)
	for team in columns.size():
		for row: int in columns[team].agents.size():
			if columns[team].agents[row].alive: continue
			shade.draw_rect(Rect2(team*(width+12.0)+4,65+29*row,width-8,28),Color(Color("#142838") if team==scoreboard.own else Color("#142332"),0.68))

# Frozen battle.scorecard in field order. The live feed grants the squads' totals
# and each fighter's points and departure. The survival bonus waits for the seal.
func card(official := {}) -> Array:
	var rows := []
	var by_squad := {}
	var by_agent := {}
	var duel := teams.size()==2
	for team in squads.size():
		var alias := ("fighter-" if duel else "squad-")+str(team+1)
		var total := 0 if live_scores.is_empty() else int(live_scores[team])
		if not official.is_empty(): total = int(official.scores[alias])
		var row := {"team":team,"name":squads[team],"bonus":0,"total":total,"agents":[]}
		rows.append(row)
		by_squad[alias] = row
	for id in teams.size():
		var agents: Array = rows[int(teams[id])].agents
		# Frozen's board uses zero to identify the local field player.
		var agent := {"id":0 if id==seat and not operating else id+1,"member":agents.size(),"name":fighters[id],"points":0,"alive":true}
		if official.is_empty() and not duel:
			agent.points = 0 if live_agents.is_empty() else int(live_agents[0][id])
			agent.alive = live_agents.is_empty() or int(live_agents[1][id])==0
		agents.append(agent)
		by_agent["fighter-"+str(id+1)] = agent
	for award: Dictionary in official.get("awards",[]):
		if award.kind=="sole_survivor":
			by_squad[award.seat].bonus = int(award.points)
			continue
		by_agent[award.get("target",award.seat)].alive = false
		if int(award.points)!=0:
			by_agent[award.get("credited_seat",award.seat)].points += int(award.points)
	return rows

func standings(official: Dictionary) -> Dictionary:
	var rows := card(official)
	var best: int = rows[0].total
	var leaders := PackedStringArray()
	var summary := tr("Time expired. No survival bonus.") if official.reason=="timeout" else tr("All agents bailed out")
	for row: Dictionary in rows:
		if row.bonus: summary = tr("%s secured the survival bonus (+2)") % row.name
		if row.total>best:
			best = row.total
			leaders.clear()
		if row.total==best: leaders.append(row.name)
	var words := tr("%s wins")
	match leaders.size():
		2: words = tr("%s and %s tie for first")
		3: words = tr("Three-way tie")
		4: words = tr("Four-way tie")
	var first := Array(leaders) if leaders.size()<3 else []
	return {"headline":words % first,"words":words,"leaders":first,"summary":summary,"card":rows}

func open_menu() -> void:
	_release()
	menu_open = true
	hud.paused = true
	if scoreboard: scoreboard.hide()
	if desk:
		desk.map.reset_gesture()
		desk.hide()
	menu_requested.emit()
	_cover_clock()

func resume() -> void:
	menu_open = false
	hud.paused = false
	if desk: desk.show()
	_capture()

# The paused clock lies under the page the shell draws over this field, which follows the
# field in the shell's stage. Settings and Controls replace the pause sheet, so this runs each frame.
func _cover_clock() -> void:
	if hud.paused and get_parent(): hud.cut_clock(get_parent().get_children().slice(get_index()+1))

# The worker committed the final record. Show who left as frozen _bail_out and
# main.gd::_finish do, then ask for the standings.
func finish(info: Dictionary) -> void:
	if not ending.is_empty(): return
	if not active:
		pending_ending = info
		return
	ending = info
	if bodyless or desk:
		_release()
		if desk: desk.hide()
		finished.emit()
		return
	ambience.silence()  # Frozen sound.gd::finish_round.
	_release()
	scoreboard.hide()
	# A roster's live notices identify squads alone. Hold only for the
	# owner's departure or one the seat actually saw at the ending.
	if teams.size()>2:
		if owner_left_at>=0 and int(info.tick)-owner_left_at<5: ending_hold = BAILOUT_HOLD
		if arms.latest:
			for item: Array in arms.latest.fx:
				if item[0]!="event" or item[1] not in ["bailout","withdrew"] or int(info.tick)-int(item[6])>=5: continue
				var seen = rigs.get(int(item[2]))
				if seen and camera.is_position_in_frustum(seen.pictured+Vector3.UP*1.1): ending_hold = BAILOUT_HOLD
	for row: Array in info.departed:
		var who := int(row[0])
		# Frozen battle.gd:1646: a squad mate's credit costs the squad a point.
		var credited := int(teams[int(row[2])]) if int(row[2])>=0 else -1
		hud.notice(_fall_notice(int(teams[who]),["impact","wound","voluntary"].find(row[1]),credited),2.4)
		var rig = owner_rig if who == seat else rigs.get(who)
		if rig:
			rig.depart(row[1] == "voluntary")
			arms.sound.play_at("bailout",rig.pictured+Vector3.UP*1.16)
			if who == seat or camera.is_position_in_frustum(rig.pictured+Vector3.UP*1.1): ending_hold = BAILOUT_HOLD
	# Frozen hides the HUD while the camera holds on a bailout in view.
	if ending_hold > 0.0: hud.hide()
	ended_at = Time.get_ticks_usec()/1000000.0

# --- Replay: the sealed audience keyframes, all fighters, no input sent. ---

func start_replay(record: Dictionary, looks: Array, chunks: Array) -> void:
	replaying = true
	vision_mode = 0
	camera.environment = null
	if desk: desk.hide()
	world.get_parent().show()
	world.audio_listener_enable_3d = true
	# The replay rebuilds the field from its own record of the match.
	_replay_field()
	if not ambience.playing: ambience.begin()
	replay_index = chunks
	menu_open = false
	replay_end = int(record.terminal_tick)
	replay_awards = record.get("official_result",{}).get("awards",[])
	replay_tick = 0.0
	replay_target = -1.0
	replay_playing = true
	replay_chunks.clear()
	replay_wanted.clear()
	replay_shown = -1
	replay_looks = looks
	_release()
	# The first chunk may take time to arrive. Never show a living model
	# at its last field position while waiting for its opening pose.
	for rig in [owner_rig]+rigs.values():
		rig.restore()
		rig.hide()
		rig.rig.body.show()
	arms.audience = true
	arms.rewind()
	_follow_scope()
	hud.show()
	scoreboard.hide()
	scoreboard.own = -1
	scoreboard.field_player = false
	hud.notice("")
	hud.close_tuning()
	hud.crosshair = false
	hud.clear_results()
	hud.water = ""
	for child in hud.stage.get_children(): child.hide()
	for key: String in hud.widgets:
		var readout: Control = hud.widgets[key]
		if key=="clock" or key.begins_with("SQUAD_SLOT_") or key.begins_with("alive") or key.begins_with("score"):
			readout.show()
		else: readout.hide()
	replay_score = _score_at({},0)
	_replay_plates(0)

# A key carries the score at its start and any changes before the next
# pose. Start at zero while the first chunk is in flight.
func _score_at(frame: Dictionary, at: int) -> Array:
	var rows: Array = frame.get("score",[])
	for i in range(rows.size()-1,-1,-1):
		if int(rows[i][0])<=at: return rows[i]
	var totals := []
	totals.resize(squads.size())
	totals.fill(0)
	var down := []
	down.resize(teams.size())
	down.fill(-1)
	return [at,totals,down,[]]

func _replay_card() -> Array:
	var scores := {}
	for i in squads.size():
		scores[("fighter-" if teams.size()==2 else "squad-")+str(i+1)] = int(replay_score[1][i])
	var awards := replay_awards.filter(func(a: Dictionary) -> bool: return a.tick<=replay_tick)
	return card({"scores":scores,"awards":awards})

func _replay_plates(at: int) -> void:
	var standing := hud.squad_sizes.duplicate()
	for who in teams.size():
		if int(replay_score[2][who])>=0: standing[int(teams[who])] -= 1
	hud.read_clock(at)
	hud.read_squads(replay_score[1],standing,true)
	if scoreboard and scoreboard.visible: scoreboard.refresh(_replay_card())
	if not hud.message: return
	var last: Array = replay_score[3]
	var text := ""
	if not last.is_empty() and at-int(last[0])<=144:
		text = _fall_notice(int(last[1]),int(last[2]),int(last[3]),hud.message.size.x).replace("     /     ","\n")
	if text!=hud.message.text:
		hud.message.text = text
		hud.message.visible = not text.is_empty()
		# Audience notices expire in recording time, including while paused.
		hud.timer.stop()

# The replay's header has one line of `width` for each half of a credited fall.
func _fall_notice(team: int, cause: int, credited: int, width := INF) -> String:
	if credited==team: return tr("%s  -1  FRIENDLY FIRE") % _short(squads[team])
	var fell := "%s "+tr(["AGENT BAILED OUT","TRION SUPPLY EXHAUSTED","WITHDREW"][cause])
	if credited<0: return fell % _short(squads[team])
	var font := hud.message.get_theme_font("font")
	var px := hud.message.get_theme_font_size("font_size")
	return Names.fit("%s  +1",[_short(squads[credited])],font,px,width)+"     /     "+Names.fit(fell,[_short(squads[team])],font,px,width)

# Two typed names and what happened share one line.
# Frozen shows the squad's whole name and its notice wraps (battle.gd:1639-1649); 40 holds the
# longest generated one, `Branch-n (Family Squad)`, and trims only a long typed name.
static func _short(squad: String) -> String:
	return squad if squad.length()<=40 else squad.left(39)+"…"

# Frozen main.gd:1515. A wall can push the eye all the way into the neck.
# Hide only the body. Its root also carries the bailout signal and trail.
func _frame_owner(optical_eye := false) -> void:
	owner_rig.rig.body.visible = not optical_eye and not camera.scoped and camera.arm_length>=0.74
	# Frozen arena_view.gd:596 hides a cloaked fighter, the player's own too.
	if owner_rig.actor.alive: owner_rig.rig.root.visible = not owner_rig.actor.has("chameleon_hand")

# Frozen arena_view.gd::sync, main.gd and sound.gd, once the camera is placed:
# the rain volume rides ahead of the eye, the river's surface changes the
# eye's environment, and the ambience listens from the eye.
func _follow_eye(dt: float) -> void:
	if precipitation: Conditions.place(precipitation,camera)
	var environment: Environment
	if vision_mode == 1: environment = assisted_night
	elif vision_mode == 2: environment = assisted_glare
	elif camera.projection == Camera3D.PROJECTION_ORTHOGONAL: environment = overview_air
	if underwater:
		var surface: Script = load("res://battle_frontend/field_surface.gd")
		var wet := Conditions.under_surface(camera.global_position,field_conditions.water_level(),surface)
		if wet: environment = assisted_water if vision_mode == 3 else underwater
		# Only a submerged eye changes sound buses. Night vision also supplies an environment.
		if wet != ear_wet:
			ear_wet = wet
			for rig in [owner_rig]+rigs.values():
				if rig.voice.playing: rig.voice.bus = _world_bus(rig.voice.global_position)
			for voice: AudioStreamPlayer3D in arms.sound.voices:
				if voice.playing: voice.bus = _world_bus(voice.global_position)
	if camera.environment != environment: camera.environment = environment
	ambience.advance(dt,camera.global_position,false)
	if terrain:
		# A new field is told all its damage at once, and a seek many changes: silent, as the pictures come first.
		if live_at<0.0 and active: live_at = clock
		var happening: bool = replay_playing and replay_target<0.0 if replaying and not watching else clock-live_at>1.5
		terrain.cue = arms.sound.play_at if active and happening else Callable()
		var now := replay_tick/60.0 if replaying else tick/60.0+_age()
		terrain.told_at = now if happening else -INF
		terrain.advance(dt,now)
	if snow_trail and clock >= next_tracks:
		# Frozen arena_view.gd::show_tracks, on the match clock: a print fades
		# over its last 45% and is gone after PRINT_LIFE.
		next_tracks = clock+0.085
		var now := replay_tick/60.0 if replaying else tick/60.0+_age()
		prints = prints.filter(func(mark: Dictionary) -> bool: return now-mark.born < field_conditions.PRINT_LIFE)
		snow_trail.display(prints,now)

# The stream is ordered and complete. Places rise, though not always by one: a
# pose that a newer one replaced is passed over. A line that does not continue
# the item being assembled, or returns to one already applied, is left.
func world_line(place: int, part: int, parts: int, text: String) -> void:
	if part == 1:
		if place <= world_seen: return
		world_text.clear()
		world_place = place
	elif place != world_place or part != world_text.size()+1: return
	if parts < part: return
	world_text.append(text)
	if part < parts: return
	var item: Variant = JSON.parse_string("".join(world_text))
	world_text.clear()
	world_seen = place
	if not item is Array or item.is_empty() or not item[0] is String: return
	if stage_ready: _apply_world(item)
	else: world_waiting.append(item)

# A tone for a report from the desk. One that a reconnect brings again is old by then, and stays silent.
func _hear_report(event: Dictionary) -> void:
	var at := int(event.time)
	if event.kind!="warning" or replaying or bodyless or at<=report_heard or tick-at>90: return
	report_heard = at
	report_tone.play("heard")

func _apply_world(item: Array) -> void:
	match item[0]:
		"desk":
			if int(item[1].team)==desk_team:
				desk_page = item[1]
				if desk: desk.receive(desk_page)
		"vision":
			if not replaying and not bodyless and mode not in ["out","withdrew"]:
				vision_mode = int(item[1])
		"heard":
			if active and hearing and not (replaying or bodyless or desk) and ending.is_empty() and mode not in ["out","withdrew"]:
				heard.append(item)
		"scan_hold":
			scan_hold = true
			arms.mole_claw = true  # The same servers have the Mole Claw.
		"scan_ask": hud.scan_ask = int(item[1])
		"mark_seen": hud.mark_seen = int(item[1])==1
		"assist":
			# A view may lie between the hit and this line. A line from before a rejoin says nothing.
			if tick-int(item[1])<120: hud.notice(tr("Assist"),1.5)
		"warning":
			hud.warning(item[1])
			_hear_report(item[1])
		"tune":
			if item.size() == 2 and item[1] is Array and item[1].size() == 8: arms.offer_tuning(item[1])
		"guide":
			if not replaying and not bodyless and mode not in ["out","withdrew"]:
				hud.guide_tick = int(item[1])
				hud.guide = PackedVector2Array([hud.operator.vector(item[2]),hud.operator.vector(item[3])])
				hud.guess = item.size() > 4
		"order":
			# The place that the Operator sent this fighter to, or nothing once that is over.
			if not replaying and not bodyless:
				hud.radar.order = [str(item[1]),hud.operator.vector(item[2])] if item.size() > 2 else []
				hud.radar.queue_redraw()
		"bearing":
			hud.report_tick = int(item[1])
			hud.report_pos = Vector2(item[2][0],item[2][1])/1000.0
		"print":
			# Frozen field_conditions.gd::footprint, made by the worker.
			if item.size() == 7:
				prints.append({"pos":Vector2(item[1],item[2])/1000.0,"feet":float(item[3])/1000.0,
					"dir":Vector2(item[4],item[5])/1000.0,"born":float(item[6])/60.0})
		"score":
			# The squads' points and fighters standing, after a fall or a return.
			if item.size() == 3 and item[1] is Array and item[2] is Array and item[1].size()==squads.size():
				live_scores = item[1]
				hud.read_squads(item[1],item[2])
				if scoreboard and scoreboard.visible: scoreboard.refresh(card())
		"agents":
			# Each fighter's points, and who is out, after a fall.
			if item.size() == 3 and item[1] is Array and item[2] is Array and item[1].size()==teams.size() and item[2].size()==teams.size():
				live_agents = [item[1],item[2]]
				if scoreboard and scoreboard.visible: scoreboard.refresh(card())
		"fell":
			# Frozen battle.gd::_bail_out's notice, by squad: [squad, cause, squad credited or -1, tick].
			if item.size() == 5 and int(item[1]) in range(squads.size()) and int(item[2]) in range(3) and int(item[3]) in range(-1,squads.size()):
				hud.notice(_fall_notice(int(item[1]),int(item[2]),int(item[3])),2.4)
		"met":
			# The first sight of a fighter: the look it shows.
			if item.size() == 3 and item[2] is Dictionary and int(item[1]) in range(looks.size()): looks[int(item[1])] = item[2]
		"change":
			if item.size() == 2 and item[1] is Dictionary: terrain.change(item[1])
		"shaft":
			if item.size() == 2 and item[1] is Dictionary: terrain.shaft(item[1])
		"cable":
			if item.size() == 2 and item[1] is Dictionary: terrain.cable(item[1])
		"door":
			if item.size() == 2 and item[1] is Dictionary: terrain.door(item[1])

func _world_bus(source: Vector3) -> StringName:
	if underwater:
		var bus := Conditions.world_bus(source,camera.global_position,field_conditions.water_level(),load("res://battle_frontend/field_surface.gd"))
		if bus!=&"Effects": return bus
	return Hearing.bus(source,camera,hearing!=null and hearing.walls.has(source))

# A rig is told the bus its sounds play through, and on the river what a swimmer's wake
# and stroke are told from: the water's shader, its level and its current.
func _on_river(rig: Actor) -> void:
	# Every field: its sounds, and the snow under its boots where no roof keeps it off.
	rig.cue = func(kind: String, at: Vector3) -> void: arms.sound.play_at(kind,at)
	rig.snowy = map_id.get_slice(".",1)=="snow"
	rig.under_sky = func(at: Vector3) -> bool: return not geometry.under_roof(at+Vector3.UP*0.1)
	rig.bus_for = _world_bus
	if not underwater: return
	rig.river_shader = river_shader
	rig.river_level = field_conditions.water_level()
	rig.drift_for = _drift

# The river's current at a point, as the prediction reads it (_predict).
func _drift(at: Vector3) -> Vector2:
	return field_conditions.water_current(load("res://battle_frontend/field_surface.gd").channel_x(at.x,at.z))

# A connection can end without the field's final packet. In that case
# the sealed result page still owns the pointer and keyboard.
func hush() -> void:
	_release()
	menu_open = true
	# A result page is no pause: the clock does not stand over it.
	hud.paused = false
	if desk:
		desk.map.reset_gesture()
		desk.hide()
	if ambience: ambience.silence()

func stop_replay() -> void:
	replaying = false
	# The standings keep this field alive. Drop playback data now, including
	# references into the manifest, without mutating the retained result.
	replay_chunks.clear()
	replay_wanted.clear()
	replay_index = []
	replay_looks = []
	replay_awards = []
	replay_score = []
	ambience.silence()
	arms.silence_replay()
	world.audio_listener_enable_3d = false
	hud.hide()
	if replay_views:
		replay_views.close()
		replay_views = null

func replay_frames(index: int, frames: Array) -> void:
	replay_chunks[index] = frames

func replay_seek(tick: float) -> void:
	# Leave the last complete scene intact while a cold seek buffers.
	replay_target = clampf(tick,0.0,float(replay_end))

# The field as authored, before any of the replay's world record is applied.
func _replay_field() -> void:
	prints.clear()
	if terrain: terrain.reset()
	geometry.restore()
	replay_world = -1.0
	replay_last_change = -1.0

func _replay_want(index: int) -> void:
	if not replay_wanted.has(index):
		replay_wanted[index] = true
		replay_chunk_needed.emit(index)

# Bring the field to the playhead: every lasting change the record holds up to
# it, in order. A chunk that changed the world is needed even when the playhead
# starts after it; a seek back starts again from the authored field.
func _replay_changes(target := replay_tick) -> bool:
	# Moving back inside the same unchanged interval needs no reconstruction.
	if target < replay_world and target >= replay_last_change and not snow_trail:
		replay_world = target
		return true
	var start := replay_world if target >= replay_world else -1.0
	var needed: Array[int] = []
	for index in replay_index.size():
		var piece: Dictionary = replay_index[index]
		if float(piece.first_tick) > target: break
		if not piece.has("world") or float(piece.last_tick) <= start: continue
		if not replay_chunks.has(index):
			_replay_want(index)
			return false
		needed.append(index)
	# A retry must neither duplicate the prefix nor reset a visible field.
	if target < replay_world: _replay_field()
	var frames: Array[Dictionary] = []
	var ruined := {}
	for index in needed:
		for frame: Dictionary in replay_chunks[index]:
			if float(frame.tick) > target: break
			if float(frame.tick) <= replay_world or not frame.get("world") is Array: continue
			frames.append(frame)
			if replay_target < 0.0: continue
			for item: Variant in frame.world:
				if not item is Array or item.size()!=2 or item[0]!="change" or not item[1] is Dictionary: continue
				var op: Variant = item[1].get("rupture")
				if op is Dictionary and op.get("op")=="destroyed" and op.get("owner") is Array:
					ruined[op.owner] = true
	for frame: Dictionary in frames:
		replay_last_change = float(frame.tick)
		if terrain: terrain.told_at = float(frame.tick)/60.0 if replay_target<0.0 else -INF
		for item: Variant in frame.world:
			if item is Array and not item.is_empty() and item[0] is String and terrain:
				if item[0]=="change" and item.size()==2 and item[1] is Dictionary and not ruined.is_empty():
					terrain.change(item[1],ruined)
				else: _apply_world(item)
	replay_world = target
	return true

func replay_segment(tick: float) -> int:
	# The first chunk whose last keyframe is at or after the tick. Keyframes
	# can be irregular after a late worker tick, so the table decides.
	for i in replay_index.size():
		if float(replay_index[i].last_tick) >= tick: return i
	return maxi(0,replay_index.size()-1)

# The keyframes before and after a tick, from the chunks loaded so far.
func _replay_pair(tick: float) -> Array:
	var at := replay_segment(tick)
	var waiting := false
	# A cold seek between chunks needs the preceding pose as well. Never
	# substitute a later pose or an unrelated chunk already in the cache.
	var start := at-1 if at>0 and tick<float(replay_index[at].first_tick) else at
	for index in range(start,at+1):
		if not replay_chunks.has(index):
			_replay_want(index)
			waiting = true
	if waiting: return [null,null]
	var before: Variant = null
	var after: Variant = null
	for index in range(start,mini(at+2,replay_index.size())):
		for frame: Dictionary in replay_chunks.get(index,[]):
			if float(frame.tick) <= tick: before = frame
			elif after == null: after = frame
	if at+1 < replay_index.size() and not replay_chunks.has(at+1): _replay_want(at+1)
	return [before if before != null else after,after]

# Unscored views can lack a departure tick. For a scored recording the
# award supplies the exact age, even after the short-lived effect expires.
func _replay_life(rig: Actor, state: String, sought: bool) -> void:
	if state != "out":
		if not rig.actor.alive: rig.restore()
	elif sought:
		if rig.departure: rig.restore()
		rig.actor.alive = false
		rig.rig.root.visible = false
	elif rig.actor.alive:
		rig.depart(false)

func _replay(dt: float) -> void:
	var target := replay_tick
	if replay_target >= 0.0: target = replay_target
	elif replay_sample>=0: target = replay_sample
	elif replay_playing and replay_shown >= 0: target = minf(replay_tick+dt*60.0,float(replay_end))
	var pair := _replay_pair(target)
	if pair[0] == null: return
	var score := _score_at(pair[0],int(target))
	var last_poses := {}
	if replay_target >= 0.0:
		# The worker clears equipment and wounds on departure. The dissolve
		# still shows the last living model, which can be in another chunk.
		for who in teams.size():
			var fallen := int(score[2][who])
			if fallen<0: continue
			var previous := _replay_pair(float(fallen)-1.0)
			if previous[0]==null: return
			last_poses[who] = previous[0]
	if not _replay_changes(target): return
	if replay_target >= 0.0:
		replay_target = -1.0
		replay_shown = -1
		arms.rewind()
		if replay_capture: replay_capture.clear_buffer()
	# A Practice landing and another fall can share a tick. A prior
	# departure cannot stand in for the new body's dissolve.
	if practice and not replay_score.is_empty() and replay_shown>=0:
		for who in teams.size():
			var previous := int(replay_score[2][who])
			var current := int(score[2][who])
			if previous>=0 and current!=previous:
				var rig: Actor = owner_rig if who==seat else rigs.get(who)
				if rig: rig.restore()
	var step := (target-replay_tick)/60.0 if replay_shown >= 0 else 0.0
	replay_tick = target
	replay_score = score
	pose_audience(pair[0],pair[1] if pair[1]!=null else pair[0],step,last_poses)

func _departure_step(who: int, rig: Actor, fallen: int) -> float:
	if rig.actor.alive:
		var voluntary := false
		for award: Dictionary in replay_awards:
			if award.kind=="voluntary_exit" and award.get("target",award.seat)=="fighter-%d" % (who+1):
				voluntary = true
		rig.depart(voluntary)
	if not rig.departure: return 0.0
	return maxf(0.0,(replay_tick-fallen)/60.0-float(rig.departure.age))

func pose_audience(a: Dictionary, b: Dictionary, dt: float, last_poses := {}) -> void:
	var span := float(int(b.tick)-int(a.tick))
	var w := clampf((replay_tick-float(a.tick))/span,0.0,1.0) if span > 0.0 else 0.0
	# The audience's keyframes hold every fighter, in view or not.
	for who in a.fighters.size():
		if who != seat and not rigs.has(who): _show_rig(who,replay_looks[who],point(a.fighters[who][0]),heading(a.fighters[who][1]))
	var sought := replay_shown < 0
	if int(a.tick) != replay_shown:
		replay_shown = int(a.tick)
		if sought and not watching:
			for who in a.fighters.size():
				var rig: Actor = owner_rig if who == seat else rigs[who]
				rig.appear(point(a.fighters[who][0]),heading(a.fighters[who][1]))
				if last_poses.has(who):
					var last: Dictionary = last_poses[who]
					var pose: Array = last.fighters[who]
					if last.arms != null: arms.dress_departing(rig,who,last.arms)
					rig.present(point(pose[0]),heading(pose[1]),pose[2],0.0,float(pose[3][7])/1000.0,TICK,pose[3],0)
		if a.arms != null:
			var others: Array = []
			for who in a.arms.hands.size():
				if who != seat: others.append([who,a.arms.hands[who]])
			if sought and not watching:
				# Reconstruct the pose without replaying a prior departure.
				for item: Array in a.arms.fx:
					if item[0]!="event": continue
					if item[1] in ["bailout","withdrew"] or (replay_capture and int(item[6])<replay_sample):
						arms.applied[JSON.stringify(item)] = int(item[6])
			arms.receive({"tick":a.arms.tick,"trion":[0,0,0,0],"hands":a.arms.hands[seat],"peers":others,"fx":a.arms.fx},
				clock-(replay_tick-float(a.tick))/60.0)
			for who in a.fighters.size():
				arms.snapshot(who,point(a.fighters[who][0]),heading(a.fighters[who][1]))
			if b.arms != null: arms.lead_rounds(b.arms)
	# A paused replay's rounds stand still.
	arms.rounds_at = clock-(replay_tick-float(a.tick))/60.0
	arms.apply(clock)
	geometry.set_escudos(arms.escudos(),arms.escudo_heights())
	# Frozen agent_motion.pose returns before dressing a subject at dt=0.
	# Pose a new subject exactly once even if the slider is paused.
	var step := TICK if sought and not watching else (dt if replay_playing else 0.0)
	for who in a.fighters.size():
		var from: Array = a.fighters[who]
		var to: Array = b.fighters[who]
		var feet := point(from[0]).lerp(point(to[0]),w)
		var facing := heading(from[1]).slerp(heading(to[1]),w)
		var rig: Actor = owner_rig if who == seat else rigs[who]
		var elapsed := step
		var fallen := int(replay_score[2][who]) if not watching and not replay_score.is_empty() else -1
		if fallen>=0:
			elapsed = _departure_step(who,rig,fallen)
		elif not watching and not replay_score.is_empty():
			if not rig.actor.alive: rig.restore()
		elif teams.size()>2:
			_replay_life(rig,from[2],sought)
		rig.present(feet,facing,from[2],0.0,float(from[3][7])/1000.0,elapsed,from[3],0)
		if rig.actor.alive: rig.rig.root.visible = not rig.actor.has("chameleon_hand")
		if who == seat: pictured = feet
	# The audience's keyframes hold every fighter: each rig was posed above.
	_blade_contacts([owner_rig]+rigs.values())
	arms.draw(clock)
	if not watching and not replay_score.is_empty():
		_replay_plates(int(replay_tick))
		if replay_views: replay_views.recorded_frame(a,sought)

func _capture() -> void:
	if bodyless or desk: return
	if not active or menu_open or replaying or not ending.is_empty() or not is_visible_in_tree() or not window.has_focus(): return
	captured = true
	skip_motion = true
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _release() -> void:
	if captured: Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	captured = false
	held.clear()
	scan_keys.clear()
	hand_held.fill(false)
	hand_alt.fill(false)
	tune_since.fill(-1.0)
	# On the way out the hands or their display may be gone already.
	if is_instance_valid(arms) and is_instance_valid(arms.hud): arms.close_panel(false)
	latched = 0
	bailout_until = 0.0
	if is_instance_valid(scoreboard): scoreboard.hide()
	input_changed_at = Time.get_ticks_usec()/1000000.0
	next_send = clock

func _visibility() -> void:
	if not is_visible_in_tree(): _release()

func _exit_tree() -> void:
	_release()
	active = false
	# The scene's shared meshes go back as they were, for a rematch or a rejoin.
	if terrain: terrain.reset()
	# Nodes normally belong to the viewport. Dispose also on aborted setup.
	for node in [camera,owner_rig,arms,hud,scenery,world,scope_view]:
		if is_instance_valid(node) and not node.get_parent(): node.free()

func _input(event: InputEvent) -> void:
	if not active or menu_open or not is_visible_in_tree(): return
	if replaying:
		if event is InputEventKey and event.keycode==KEY_TAB:
			if not event.echo and not practice:
				scoreboard.visible = event.pressed
				if event.pressed: scoreboard.refresh(_replay_card())
			get_viewport().set_input_as_handled()
		return
	if not ending.is_empty(): return
	if desk and event is InputEventKey and desk.handle_key(event):
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		# With a Shooter's triangle open Esc only drops the change.
		if arms.panel_hand()>=0: arms.close_panel(false)
		else: open_menu()
		return
	if desk or bodyless: return
	if event is InputEventKey and event.pressed and not event.echo and (event.keycode==KEY_QUOTELEFT or event.physical_keycode==KEY_QUOTELEFT):
		hud.details = not hud.details
		details_changed.emit(hud.details)
		get_viewport().set_input_as_handled()
		return
	# Frozen main.gd: hold Tab for the scoreboard.
	if event is InputEventKey and event.keycode == KEY_TAB:
		# Frozen main.gd: no scoreboard in Practice.
		if not event.echo and not practice:
			scoreboard.visible = event.pressed
			if event.pressed: scoreboard.refresh(card())
		get_viewport().set_input_as_handled()
		return
	if mode == "out": return
	if event is InputEventKey and not event.echo:
		var key: Key = event.physical_keycode if event.physical_keycode else event.keycode
		if event.pressed: held[key] = true
		else:
			held.erase(key)
			scan_keys.erase(key)
		input_changed_at = Time.get_ticks_usec()/1000000.0
		if not event.pressed and key in [KEY_Z,KEY_C]: _tune_released(0 if key==KEY_Z else 1)
		if event.pressed:
			match key:
				KEY_P: camera.shoulder_side *= -1.0
				KEY_Z, KEY_C:
					var side := 0 if key==KEY_Z else 1
					var optic: bool = camera.scoped and arms.own_chip(side) in Arms.RIFLES
					if not (event.alt_pressed or event.meta_pressed or (event.shift_pressed and (event.ctrl_pressed or optic))):
						_hand_key(side,event.ctrl_pressed)
				KEY_R, KEY_T, KEY_Y, KEY_F, KEY_G, KEY_H, KEY_V, KEY_B, KEY_N:
					if key==KEY_B and event.alt_pressed and not (event.ctrl_pressed or event.shift_pressed or event.meta_pressed):
						bailout_until = input_changed_at+BAILOUT_SECONDS
					elif not (event.alt_pressed or event.meta_pressed):
						# With a Shooter's triangle open G scatters its formed pieces and H
						# switches together and waves; the other keys keep their own use.
						if arms.panel_hand()>=0 and key in [KEY_G,KEY_H]:
							_panel_key(4 if key==KEY_G else 5)
						elif key==KEY_R:
							send_call.call(-camera.global_basis.z,camera.shoulder_side<0)
						elif key==KEY_F:
							if send_panel.is_valid(): send_panel.call(96)
						elif key in RESERVE_KEYS:
							var index := RESERVE_KEYS.find(key)
							if send_panel.is_valid() and send_panel.call(107+index):
								arms.local_cycle(0 if index<3 else 1,input_changed_at,index%3)
						elif arms.panel_hand()<0: _scan_key(key)
				# Frozen main.gd: Ctrl+J switches the fighter's own radar; J alone asks for a
				# fine scan, as V does. The worker decides both.
				KEY_J:
					if not (event.alt_pressed or event.meta_pressed):
						if not event.ctrl_pressed: _scan_key(key)
						elif not event.shift_pressed: send_panel.call(105)
				# Frozen main.gd: Q and E cycle the physical left and right hands.
				KEY_Q, KEY_E:
					var side := 0 if key==KEY_Q else 1
					hand_cycles[side] = (hand_cycles[side]+1)%16
					arms.local_cycle(side,input_changed_at)
				KEY_X: crouching = not crouching
				# A jump or a dash stands the fighter up.
				KEY_SPACE:
					latched |= 2
					crouching = false
				KEY_SHIFT:
					latched |= 1
					crouching = false
		return
	if not captured:
		if event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_RIGHT]:
			_capture()
			get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseMotion:
		if skip_motion: skip_motion = false
		elif arms.panel_hand()>=0: hud.editor.nudge(event.relative*sensitivity/hud.stage.scale.x)
		else: camera.input_look(owner_rig.actor,event.relative*sensitivity)
	elif event is InputEventMouseButton and event.button_index in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_RIGHT,MOUSE_BUTTON_XBUTTON1,MOUSE_BUTTON_XBUTTON2]:
		var side := 0 if event.button_index in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_XBUTTON1] else 1
		# A hand has two buttons: the one that pressed it holds it until it is let go.
		if hand_held[side]==event.pressed or (not event.pressed and hand_button[side]!=event.button_index): return
		hand_held[side] = event.pressed
		hand_button[side] = event.button_index
		input_changed_at = Time.get_ticks_usec()/1000000.0
		if event.pressed:
			# Ctrl at the press selects the hand's alternate use until release, and so does its side button.
			var alternate: bool = event.ctrl_pressed or event.button_index in [MOUSE_BUTTON_XBUTTON1,MOUSE_BUTTON_XBUTTON2]
			hand_alt[side] = alternate
			hand_presses[side] = (hand_presses[side]+1)%16
			_sample_sight()
			arms.local_press(side,alternate,_field_origin().direction_to(aimed_point),input_changed_at)
	elif event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
		# Frozen main.gd: with Z or C held on a Grasshopper hand the wheel turns that hand's
		# last placed pad (arena.rs edges 101 to 104); else it steps the scoped rifle's magnification.
		var up: bool = event.button_index==MOUSE_BUTTON_WHEEL_UP
		if arms.panel_hand()>=0:
			hud.editor.cut(1 if up else -1)
			get_viewport().set_input_as_handled()
			return
		var turn_left: bool = held.has(KEY_Z) and arms.own_chip(0)==Arms.GRASSHOPPER
		var turn_right: bool = held.has(KEY_C) and arms.own_chip(1)==Arms.GRASSHOPPER
		if turn_left or turn_right:
			if turn_left!=turn_right and send_panel.is_valid(): send_panel.call(101+(2 if turn_right else 0)+(0 if up else 1))
		elif camera.scoped and scope_shown>=0: _zoom(scope_shown,1 if up else -1,false)
	else: return
	get_viewport().set_input_as_handled()

# Frozen main.gd Z and C, and with Ctrl. Ctrl on a loose Shooter hand sets its bullets
# (_hold_tuning, _tune_released); every other use is the worker's (arena.rs HAND_KEY 97, HAND_KEY_CTRL 99): a
# scoped rifle's optic and marks, a Kogetsu's option, a Scorpion's form and leg, a
# Raygust's shield. The magnification of the rifle already at the eye is this camera's.
func _hand_key(h: int, ctrl: bool) -> void:
	if ctrl and arms.can_tune(h):
		tune_since[h] = input_changed_at
		return
	if not ctrl and camera.scoped and scope_shown==h:
		_zoom(h,1,true)
		return
	if not send_panel.is_valid(): return
	var claw: bool = ctrl and arms.mole_claw and arms.own_chip(h)==Arms.SCORPION
	if claw or (ctrl and camera.scoped and arms.own_chip(h) in Arms.RIFLES):
		# Like R, a pin or a Mole Claw belongs to this sight line even if the next look
		# datagram is delayed or overtakes the reliable key.
		var sight := _sample_sight()
		if send_panel.call(99+h,sight.vector,sight.range) and claw:
			arms.claws.pressed(h,input_changed_at,mode=="ground" and render_mode=="ground" and arms.can_claw(h) and _claw_has_way())
	else: send_panel.call((99 if ctrl else 97)+h)

# Whether the crosshair gives a Mole Claw somewhere to go, as mole_claw.rs::claw_key has it: a rival on its feet,
# or the floor the sight rests on, within 7 m (the worker decides).
func _claw_has_way() -> bool:
	var chest := pictured+Vector3.UP*1.16
	var far := Vector2(aimed_point.x-pictured.x,aimed_point.z-pictured.z).length()
	if far>=0.5 and far<=7.0 and aimed_point.distance_to(chest)<=8.0 and absf(geometry.support(aimed_point,0.05)-aimed_point.y)<=0.05: return true
	for id: int in contacts:
		var feet: Vector3 = point(contacts[id].position_mm)
		if int(teams[id])==int(teams[seat]) or contacts[id].mode!="ground" or Vector2(feet.x-pictured.x,feet.z-pictured.z).length()>7.0: continue
		for height: float in [0.0,1.0,1.6]:
			if (aimed_point-chest).angle_to(feet+Vector3.UP*height-chest)<=deg_to_rad(12.0): return true
	return false

# Held past a tap, the key opens the hand's triangle once; letting go applies it.
func _hold_tuning() -> void:
	for h in 2:
		if tune_since[h]<=0.0 or clock-tune_since[h]<TAP_SECONDS or arms.panel_hand()>=0: continue
		tune_since[h] = 0.0
		if mode!="out" and arms.can_tune(h): arms.open_panel(h)

func _tune_released(h: int) -> void:
	var since := tune_since[h]
	tune_since[h] = -1.0
	if since>0.0 and input_changed_at-since<TAP_SECONDS and arms.can_tune(h): arms.next_preset(h)
	elif since==0.0 and arms.panel_hand()==h: arms.close_panel(true)

# Sample the view before kick and round once, as WALKINPUT does. Raising
# this ray keeps its convergence depth across a recoil-induced skyline change.
func _sample_sight() -> Dictionary:
	camera.present(pictured,Vector2.ZERO)
	var front: Vector3 = -camera.global_basis.z
	var sight := geometry.aim(camera,pictured,_bodies(),arms.sight_cubes(),_sight_reach())
	var rounded := (sight*1000.0).round()
	var cm := clampi(roundi(geometry.aim_range*100.0),0,65535)
	aim = sight
	var stated := rounded.normalized()
	if recoil_shown>0.0:
		var flat := Vector2(stated.x,stated.z)
		var pitch := minf(PI*0.5,atan2(stated.y,flat.length())+recoil_shown)
		flat = flat.normalized()*cos(pitch)
		stated = Vector3(flat.x,sin(pitch),flat.y)
		aim = stated
		camera.present(pictured,Vector2(0,-recoil_shown))
	aimed_point = pictured+Vector3.UP*1.16+stated*(cm/100.0)
	return {"front":[roundi(front.x*1000),roundi(front.z*1000),roundi(front.y*1000)],
		"vector":[int(rounded.x),int(rounded.z),int(rounded.y)],"range":cm}

func _field_origin(h := -1) -> Vector3:
	var speed := Vector2(render_motion[0],render_motion[1]).length()/1000.0
	var drop := 0.64 if owner_rig.body_drop()>0 else crouch*(0.80-0.26*smoothstep(0.12,1.10,speed))
	var origin := pictured+Vector3.UP*(1.16-drop)
	if h>=0 and arms.usable_rifle(h) and arms.usable_rifle(1-h):
		var sight := Vector2(aim.x,aim.z).normalized()
		if sight.is_zero_approx(): sight = authority_facing
		origin += Vector3(-sight.y,0,sight.x)*(-0.21 if h==0 else 0.21)
	return origin

func _project_aim(target: Vector3) -> Vector2:
	return Vector2.INF if camera.is_position_behind(target) else camera.unproject_position(target)

# The same for a place on what stands there, as far as nothing hides it.
func _spot(at: Vector3) -> Vector2:
	return Vector2.INF if _blocked(camera.global_position,at) else _project_aim(at)

# Frozen shoulder_camera.gd::change_zoom: the hand's key turns through the rifle's
# magnifications, the wheel steps and stops at either end.
func _zoom(h: int, step: int, cycle: bool) -> void:
	var rifle: String = Arms.CHIPS[arms.own_chip(h)]
	if not Optics.LEVELS.has(rifle): return
	var levels: Array = Optics.LEVELS[rifle]
	var index: int = levels.find(int(scope_zooms[h][rifle]))+step
	scope_zooms[h][rifle] = levels[posmod(index,levels.size()) if cycle else clampi(index,0,levels.size()-1)]

# Crossing the edge of nearby cover can swing the chest-to-target line even
# with a steady camera. Ease only that offset in the pose. Keep the full camera
# turn on this frame and leave the reticle and the sight sent to play untouched.
func _pictured_facing(dt: float) -> Vector2:
	var sight := Vector2(aim.x,aim.z).normalized()
	if sight.is_zero_approx(): return authority_facing
	var ray: Vector3 = -camera.global_basis.z
	var forward := Vector2(ray.x,ray.z).normalized()
	var offset := forward.angle_to(sight)
	_shoulder_angle = offset if is_nan(_shoulder_angle) else rotate_toward(_shoulder_angle,offset,3.5*dt)
	return forward.rotated(_shoulder_angle)

# How far the reticle's sight runs (frozen shoulder_camera.gd): the camera's far
# plane through a scope, 560 m with a rifle in hand, else 55 m.
func _sight_reach() -> float:
	if camera.scoped: return minf(camera.far,655.0)
	return 560.0 if arms.holds_rifle() else 55.0

# The scope follows the worker's own state for this seat: the hand whose rifle is at
# the eye. The picture through it (frozen shoulder_camera.gd::set_scope, sync_optic)
# and the overlay (frozen reticle.gd, client/fitting_reticle.gd) are this game's.
func _follow_scope() -> void:
	var h: int = arms.scope_hand()
	var rifle: String = Arms.CHIPS[arms.own_chip(h)] if h>=0 else ""
	if h>=0 and not Optics.LEVELS.has(rifle): h = -1
	# Frozen ui.gd:2191: the crosshair stands with the fighter, whatever its hands hold.
	hud.crosshair = active and h<0 and mode!="out" and not menu_open and ending.is_empty() and arms.latest != null and not arms.audience
	if h!=scope_shown or (h>=0 and (camera.scope_rifle!=rifle or camera.scope_zoom!=int(scope_zooms[h][rifle]))):
		# Frozen main.gd: the scope raised or lowered answers as a pressed button.
		if (scope_shown==-1)!=(h==-1): arms.sound.play_cue("ui_press",0.5)
		scope_shown = h
		if h>=0:
			camera.scope_arm = h
			camera.scope_rifle = rifle
			camera.scope_zoom = int(scope_zooms[h][rifle])
		camera.set_scope(h>=0)
	# Frozen's scope overlay is its reticle's (ui.gd:1856-1858), which goes with the match page while
	# paused (ui.gd:187-191).
	scope_view.visible = scope_shown>=0 and not hud.paused

func _project_reticle() -> void:
	if not active or arms.audience or not camera.is_inside_tree(): return
	var h := scope_shown
	var point := aimed_point
	var screen := _project_aim(point)
	if h<0:
		if hud.crosshair:
			hud.aim_screen = screen
			_unaided_brackets(point)
		return
	scope_view.aim_screen = screen
	scope_view.power = camera.scope_zoom
	var stats := {"stats":arms.fitting.get("stats",{})}
	for arm in 2:
		var chip: String = Arms.CHIPS[arms.own_chip(arm)]
		var rifle_held := arms.usable_rifle(arm)
		scope_view.scope_names[arm] = chip if rifle_held else ""
		if not rifle_held:
			scope_view.scope_rings[arm].clear()
			scope_view.scope_distances[arm] = -1
			continue
		scope_view.scope_zooms[arm] = int(scope_zooms[arm][chip])
		var muzzle := _field_origin(arm)
		var mark: Variant = _scope_mark(arm)
		var pinned := mark!=null
		var target: Vector3 = mark if pinned else point
		var axis := muzzle.direction_to(target)
		scope_view.scope_turn_needed[arm] = pinned and axis.dot(_field_origin().direction_to(point))<0.5
		scope_view.scope_mark_screen[arm] = _project_aim(target) if pinned else Vector2.INF
		scope_view.scope_unaided[arm] = arm!=h or axis.dot(muzzle.direction_to(point))<cos(deg_to_rad(0.12))
		var slope := _unaided_slope(chip) if scope_view.scope_unaided[arm] else 0.0
		scope_view.apply_scope_slice(camera,arm,Readout.rifle(stats,chip),muzzle,target,slope)
	scope_view.scope_arm = h
	scope_view.queue_redraw()

# Frozen rank_armory.gd::unaided_slope: how fast a rifle's spread grows off its optic, by
# Skill and the fighter's speed.
func _unaided_slope(rifle: String) -> float:
	var stats := {"stats":arms.fitting.get("stats",{})}
	var speed := maxf(Vector2(render_motion[0],render_motion[1]).length(),absf(render_motion[2]))/1000.0
	var handling := float({"Egret":1.0,"Lightning":0.70,"Ibis":1.35}[rifle])
	return 0.01*handling*pow(0.5,(Readout.level(stats,"skill")-5.0)/4.0)*(1.0+0.6*minf(1.6,speed/4.3))

# Frozen reticle.gd::read_unaided (main.gd:1414-1415): at the hip, each usable rifle's unaided
# spread around the sight point, widened by its reach's spread when the sight rests on
# something, and whether the rifle's own line to it is blocked. None while cloaked.
func _unaided_brackets(point: Vector3) -> void:
	var rings: Array[PackedVector2Array] = [PackedVector2Array(),PackedVector2Array()]
	var blocked := [false,false]
	var stats := {"stats":arms.fitting.get("stats",{})}
	var shown: bool = not arms.cloaked() and not camera.is_position_behind(point)
	for arm in 2:
		if not shown or not arms.usable_rifle(arm): continue
		var chip: String = Arms.CHIPS[arms.own_chip(arm)]
		var muzzle := _field_origin(arm)
		var depth := muzzle.distance_to(point)
		blocked[arm] = _blocked(muzzle,point)
		if depth<0.01: continue
		var radius := _unaided_slope(chip)*depth
		if geometry.aim_contact:
			# Beyond reach the last apparent spread stays: unaided, no range band shows.
			var profile: Dictionary = Readout.rifle(stats,chip)
			var slice := minf(depth,float(profile.reach))
			radius += Readout.rifle_spread_radius(profile,slice)*depth/slice
		rings[arm] = Reticle.project_disk(camera,Transform2D.IDENTITY,muzzle,point,radius)
	hud.show_unaided(rings,blocked)

# A key of the hand whose triangle is open: arena.rs edge 56 + 18*hand + 2*key.
func _panel_key(index: int) -> void:
	if send_panel.is_valid() and send_panel.call(56+18*arms.panel_hand()+2*index): arms.panel_pressed(index)

# A rifle's pinned mark (frozen reticle.gd:147-148, shoulder_camera.gd scope_marks): where its
# scope's sight stays while the aim moves on.
func _scope_mark(arm: int) -> Variant:
	var choices := arms.own_choices()
	return Arms.point(choices.pins[arm]) if int(choices.mark[arm])!=0 and choices.pins.size()==2 else null

# Frozen main.gd:1406-1427 and 1437-1440: whether the crosshair, at the hip or through the
# scope, is amber and shows the Hound lock. Judged after this frame's Viper course is shown
# and the fighters in view are posed, as frozen overrides it after showing the course.
func _sight_marks() -> void:
	if not active or arms.audience or not camera.is_inside_tree(): return
	if scope_shown<0 and not hud.crosshair: return
	var point := aimed_point
	# Frozen main.gd:1398-1405: cloaked, the crosshair is neither amber nor locked.
	var cloaked: bool = arms.cloaked()
	var obstructed := not cloaked and _muzzle_obstructed(point)
	var locked: bool = not cloaked and arms.hound_lock(_field_origin(),_field_origin().direction_to(point),held.has(KEY_CTRL),_chests(),geometry,_under_crosshair())
	if scope_shown>=0:
		scope_view.obstructed = obstructed
		scope_view.locked = locked
	else:
		hud.obstructed = obstructed
		hud.locked = locked

# Frozen main.gd:1406-1426 and 1438-1440: whether the line from the muzzle to the aim meets
# cover, in this seat's copy of the field. A rifle's runs from its own shoulder (through the
# scope, to its pinned mark), and the hand pressed (or both) decides, else the scoped hand or
# the main one; while a Viper cube's course is shown, its block decides.
func _muzzle_obstructed(point: Vector3) -> bool:
	var blocked := [-1,-1]
	for arm in 2:
		if not arms.usable_rifle(arm): continue
		var mark: Variant = _scope_mark(arm) if scope_shown>=0 else null
		blocked[arm] = int(_blocked(_field_origin(arm),point if mark==null else mark))
	# Frozen main.gd:1205: a hand without a rifle is judged against the frame's own sight,
	# which ends 55 m from the eye unless scoped (shoulder_camera.gd RAY_LENGTH); only the
	# rifles' lines run on to the rifle sight's point (reticle.gd::read_unaided).
	var eye: Vector3 = camera.global_position
	var sight := point if camera.scoped or eye.distance_to(point)<=55.0 else eye+eye.direction_to(point)*55.0
	var obstructed := false
	if blocked==[-1,-1]: obstructed = _blocked(_field_origin(),sight)
	else:
		var arm := scope_shown if scope_shown>=0 else (0 if arms.fitting.get("main_on_left",false) else 1)
		if blocked[arm]<0: arm = 1-arm
		if hand_held[0]!=hand_held[1]: arm = int(hand_held[1])
		if hand_held[0] and hand_held[1]: obstructed = 1 in blocked or (mini(blocked[0],blocked[1])<0 and _blocked(_field_origin(),sight))
		else: obstructed = blocked[arm]==1 if blocked[arm]>=0 else _blocked(_field_origin(),sight)
	var h: int = arms.course_hand
	if h>=0 and arms.guide.visible:
		var other: int = arms.own_chip(1-h)
		if other not in Arms.SHOOTER_ROUNDS+Arms.RIFLES or other==Arms.VIPER or hand_held[h]: obstructed = arms.guide.obstructed
	return obstructed

# Frozen reticle.gd::muzzle_obstructed: met more than 0.2 m short of the point. Its
# FieldSurface.obstruction passes window glass, so a line into a room through an intact pane
# is clear.
func _blocked(origin: Vector3, point: Vector3) -> bool:
	return geometry.clear_length(origin,point,true)<origin.distance_to(point)-0.2

# The fighter in view the crosshair rests on, else -1 (frozen shoulder_camera.gd::_sight_hit
# `target_id`), as this frame's sight found it.
func _under_crosshair() -> int:
	for id: int in contacts:
		if rigs.has(id) and rigs[id]==geometry.aim_subject: return id
	return -1

# The fighters in view, at the chest a Hound seeks (contact_motion.rs `center`, joint 9).
func _chests() -> Dictionary:
	var chests := {}
	for id: int in contacts:
		if rigs.has(id) and rigs[id].actor.alive:
			var subject: Actor = rigs[id]
			chests[id] = subject.contact_joints()[9] if subject.visible else subject.pictured+Vector3.UP*1.16
	return chests

# Where each other fighter in view is drawn: what the reticle can rest on.
func _bodies() -> Array:
	var bodies := []
	for id: int in contacts:
		if rigs.has(id) and rigs[id].actor.alive:
			var subject: Actor = rigs[id]
			# Before the first pose only the position is current. Never reuse a
			# hidden rig's last limbs after it re-enters view.
			bodies.append(subject if subject.visible else subject.pictured)
	return bodies

# Only a centered Kogetsu stroke is carried to a jacket. Predict the worker's
# contact_line from visible poses until the beat or an earlier edge contact.
# A precision hit names the actual part when the worker reports it.
func _closing_on(attacker: Actor, hand: String, by_seat: Dictionary) -> int:
	var a: Dictionary = attacker.actor
	var body: Script = load("res://battle_frontend/trion_body.gd")
	var base := Vector3(a.pos.x,float(a.elevation)+1.16-body.posture_drop(a)-body.crouch_drop(a),a.pos.y)
	var forward: Vector2 = a.get(hand+"_cut_direction",a.facing)
	var pitch: float = a.get(hand+"_cut_pitch",0.0)
	var found := -1
	var nearest := INF
	for id: int in by_seat:
		var t: Dictionary = by_seat[id].actor
		# The worker looks for nobody who has fallen (rig.rs:329).
		if by_seat[id] == attacker or not t.alive: continue
		var center := Vector3(t.pos.x,float(t.elevation)+1.16-body.posture_drop(t)-body.crouch_drop(t),t.pos.y)
		if by_seat[id].visible: center = by_seat[id].contact_joints()[9]
		var offset := Vector2(center.x,center.z)-Vector2(a.pos)
		var span := offset.length()
		# The lateral assist uses the lane, even when the jacket leans to one side.
		var lane := Vector2(t.pos)-Vector2(a.pos)
		if span > 2.05 or forward.dot(offset) <= 0.0 or absf(forward.cross(lane)) > Arms.JACKET_HALF_WIDTH: continue
		var projected := base.y+tan(pitch)*span
		if projected < center.y-0.37: continue
		var jacket: Vector3 = center+Vector3.UP*[0.02,-0.14,0.16][int(a.get(hand+"_cut_stage",0))]
		var reach := base.distance_to(jacket)
		if reach > 2.05 or reach >= nearest or absf(projected-jacket.y) > 0.64: continue
		# A stroke that would stop on a guard or on cover first is not carried to the jacket.
		if arms.guard_between(int(a.id),base,jacket) or not geometry.cover_hit(base,jacket,0.0).is_empty(): continue
		found = id
		nearest = reach
	return found

# Frozen arena_view.gd::sync (519-552), once every rig in `cast` is posed: the edge of an
# ordinary Kogetsu stroke is carried to the jacket of the fighter it meets, then every hand
# is seated on its Trigger, then the fit is finished. `cast` is the rigs posed this frame
# and no other: a rig kept out of view holds a stale pose. A fighter the stroke has felled
# is still met while its body leaves, as frozen's is (539 takes any victim with a model;
# only a fallen attacker is passed over, 523-524).
func _blade_contacts(cast: Array) -> void:
	var by_seat := {}
	for rig: Actor in cast: by_seat[int(rig.actor.id)] = rig
	var cuts: Array = []
	for attacker: Actor in cast:
		var a: Dictionary = attacker.actor
		if not a.alive or attacker.rig.paired_cut: continue
		for side in 2:
			# A rig whose hands this seat has not been sent yet has no handedness (city_arms.gd::_dress).
			var hand: String = arms.Hands.role_at(side,a.get("main_on_left",false))
			if not Arms.plain_cut(a,hand) or not a.has(hand+"_cut_at"): continue
			# Until the worker's beat, by this machine's clock, or its word on what the edge met.
			if float(a.pose_clock)-float(a[hand+"_cut_at"]) < CONTACT_SECONDS and not a.has(hand+"_cut_settled"): a[hand+"_cut_target"] = _closing_on(attacker,hand,by_seat)
			if attacker.rig.motion.contact_weight(side) <= 0.0: continue
			var victim: Actor = by_seat.get(int(a.get(hand+"_cut_target",-1)))
			if victim and victim != attacker: cuts.append([attacker.rig,side,victim.rig,a.get(hand+"_cut_part","torso")])
	for cut: Array in cuts: cut[0].motion.meet_jacket(cut[0],cut[1],cut[2],cut[3])
	for rig: Actor in cast: rig.seat()
	for cut: Array in cuts: cut[0].motion.finish_jacket_contact(cut[0],cut[1],cut[2],cut[3])

# Whether the fighter crouches, or dives.
func _low() -> bool:
	if mode not in ["swim","dive"]: return crouching
	crouching = false
	return held.has(KEY_X)

func _key(code: Key) -> int:
	return int(held.has(code))

func factor(strength: float) -> float:
	return 1.0+strength*mobility_offset/(absf(mobility_offset)+9.0)

func _age() -> float:
	if tick<0 or clock_offsets.is_empty() or clock-received_at>LEASE: return 0.0
	if state_time>=0: return clampf(clock-state_time,0.0,LEASE)
	return clampf(clock-(tick/60.0+float(clock_offsets.min()))+transit,0.0,LEASE)

# Frozen battle.gd::move_actor: snow slows a grounded fighter with open sky
# above its boots (conditions.weathered_speed). The worker applies the same.
func _footing(p: Vector3) -> float:
	if field_conditions.weather != "Snow": return 1.0
	var boots := p+Vector3.UP*0.04
	if geometry.under_roof(boots): return 1.0
	return field_conditions.weathered_speed() if geometry.cover_hit(boots,boots+Vector3.UP*70.0,0.0).is_empty() else 1.0

# Rust Fighter::step: a walking fighter follows the support under it within a
# 20 cm step (slopes, kerbs, stairs). A longer drop is the worker's to announce.
func _settle(p: Vector3) -> Vector3:
	var floor_y := geometry.support(p,0.20)
	if absf(floor_y-p.y) <= 0.201: p.y = floor_y
	return p

# Rust Fighter::advance_vault, frozen window_vault.gd: tuck, rise to the sill at
# 4.4 m a second, then through at 3.7. The opening had room when the vault
# began. Returns the feet, the tuck, the time left and whether the vault ended.
# With no plan (a vault this seat never saw begin) the worker's views carry it.
func _vault(p: Vector3, bend: float, plan: Dictionary, elapsed: float) -> Array:
	while not plan.is_empty() and elapsed>.000001:
		var step := minf(elapsed,TICK)
		geometry.stand(p,step)
		bend = move_toward(bend,1.0,step/0.15)
		p.y = move_toward(p.y,plan.sill,4.4*step)
		var ready := is_equal_approx(p.y,plan.sill) and bend >= 0.999999
		var flat := Vector2(p.x,p.z).move_toward(plan.end if ready else plan.lane,3.7*step)
		p.x = flat.x
		p.z = flat.y
		elapsed -= step
		if ready and flat.distance_squared_to(plan.end) < 0.00001: return [p,bend,elapsed,true]
	return [p,bend,elapsed,false]

# Rust Fighter::step walks and swims once a tick, each tick from where the last one
# ended (Field::step; a door leaf stops a body by where it is then): the part of the
# worker's tick left at `elapsed` before `end`. Its ticks fall every TICK from the
# view the prediction starts at (`origin`).
func _tick_part(end: float, elapsed: float, origin: float) -> float:
	var into := fposmod(end-elapsed-origin,TICK)
	return minf(elapsed,TICK if into<.00001 or TICK-into<.00001 else TICK-into)

# Rust Fighter::step: a rising head stops just under the first solid above it.
func _risen(p: Vector3, y: float) -> float:
	if y <= p.y: return y
	var reach := geometry.overhead(p+Vector3.UP*geometry.HEIGHT,y-p.y)
	return y if reach >= 1.0 else p.y+maxf((y-p.y)*reach-0.005,0.0)

func _predict(target_time: float, age: float, present := false) -> Vector3:
	var p := authority_feet
	if present:
		render_mode = mode
		render_motion = motion.duplicate()
	if age<=0 or tick<0 or mode == "out": return p
	geometry.predict_doors()
	var cursor := target_time-age
	var input := confirmed_input
	var commands: Array = pending
	var root: Dictionary = arms.claws.hold(arms.claws_told(),seat,tick,cursor) if mode=="ground" else MoleClaw.NONE
	if not root.is_empty():
		commands = MoleClaw.held(input,pending,cursor,root)
		input = commands.pop_front()
	var state := mode
	var velocity := Vector2(motion[0],motion[1])/1000.0
	var vertical := float(motion[2])/1000.0
	var floor_y := p.y-float(motion[3])/1000.0
	var dash_dir := Vector2(motion[5],motion[6])/1000.0
	var phase := float(motion[4])/1000.0 if state=="dash" else 0.0
	# Fighter::step uses all of tick 17 for the last fraction of the dash.
	# Recover the whole ticks already spent from the rounded wire phase.
	var dash_time := (DASH_TICKS if phase>=1.0 else roundi(phase*DASH_SECONDS/TICK))*TICK
	var dash_serial := int(motion[8])
	var origin := cursor
	var bend := float(motion[7])/1000.0
	# A vault the worker reports is continued on the plan this seat made for it.
	var plan := {}
	if state=="vault" and not vault_plan.is_empty() and Vector2(p.x,p.z).distance_to(vault_plan.end) < 3.0: plan = vault_plan
	var piston: Dictionary = arms.piston_under(p,Vector3(velocity.x,vertical,velocity.y)) if state=="pad" else {}
	var carried: float = piston.get("ticks",0)*TICK
	# A walking tick that an input splits, its part before the input: walked whole with the rest.
	var stride := Vector3.ZERO
	var stride_time := 0.0
	for index in range(commands.size()+1):
		var end: float = target_time if index==commands.size() else clampf(commands[index].at,cursor,target_time)
		var elapsed := end-cursor
		var dir: Vector2 = input.move
		var desired := dir*(1.5 if int(input.buttons)&4 else 4.3)*factor(1.02)
		if stride_time>0 and (state!="ground" or int(input.buttons)&2):
			# The input left the ground (a dash or a jump), or may (jump held at a
			# window or a wall): the split tick ends there.
			p = _settle(geometry.walk(p,stride,false,stride_time))
			stride = Vector3.ZERO
			stride_time = 0.0
		while state=="dash" and elapsed>.000001:
			var step := minf(TICK,minf(elapsed,DASH_TICKS*TICK-dash_time))
			dash_time += step
			var next := minf(1.0,dash_time/DASH_SECONDS)
			var distance := 3.85*factor(1.26)*(sin(next*PI/2)-sin(phase*PI/2))
			var previous := p
			p = _settle(geometry.walk(p,Vector3(dash_dir.x,0,dash_dir.y)*distance*_footing(p),false,step))
			if step>0: velocity = dash_dir*distance/step
			phase = next
			elapsed -= step
			if dash_time>=DASH_TICKS*TICK-.000001 or Vector2(p.x-previous.x,p.z-previous.z).length()<distance*.53: state = "ground"
		# Rust Fighter::step: jump held before a window opening vaults it; held at
		# a wall it kicks upward again, from the ground or once the rise has slowed
		# to 1 m a second. The worker tests both at each of its ticks, so the
		# flight advances in those steps.
		if state=="ground" and int(input.buttons)&2 and elapsed>0:
			var opening: Dictionary = geometry.find_vault(p,dir,true)
			if not opening.is_empty():
				state = "vault"
				plan = opening
				if present: vault_plan = opening
			elif geometry.wall(p,dir) and geometry.body_clear(p,geometry.HEIGHT):
				state = "air"
				vertical = 9.8*sqrt(factor(.60))
		if state=="vault":
			var through: Array = _vault(p,bend,plan,elapsed)
			p = through[0]
			bend = through[1]
			elapsed = through[2]
			velocity = Vector2.ZERO
			vertical = 0.0
			if through[3]:
				state = "air"
				floor_y = geometry.support(p,0.0)
		while state=="pad" and elapsed>.000001 and carried>.000001:
			# An Escudo still growing takes the fighter along at its own pace, over the walk it
			# had (arena.rs::step_panels), and throws it on when it is whole.
			var hop := minf(elapsed,minf(TICK,carried))
			var stated := Vector3(velocity.x,vertical,velocity.y)
			var step: Vector3 = (stated+piston.growth*(arms.ESCUDO_PACE-stated.dot(piston.growth)))*hop
			var up := _risen(p,p.y+step.y)
			p = geometry.walk(p,Vector3(step.x,0,step.z),true,hop)
			p.y = up
			carried -= hop
			elapsed -= hop
			if carried<=.000001:
				velocity = Vector2(piston.growth.x,piston.growth.z)*ESCUDO_LAUNCH
				vertical = piston.growth.y*ESCUDO_LAUNCH
		while state=="pad" and elapsed>.000001:
			# A Grasshopper pad carries the fighter (worker motion.rs::advance_pad): the
			# stated velocity, unsteered, and gravity once it has left the ground.
			var hop := minf(elapsed,TICK)
			var before := p.y
			p = geometry.walk(p,Vector3(velocity.x,0,velocity.y)*hop,vertical!=0.0 or p.y>floor_y+0.002,hop)
			p.y = before
			floor_y = geometry.support(p,0.0)
			if vertical!=0.0 or p.y>floor_y+0.002:
				var y := p.y+vertical*hop-9.25*hop*hop
				vertical -= 18.5*hop
				var risen := _risen(p,y)
				if risen<y or y<=floor_y: vertical = 0.0
				p.y = maxf(floor_y,risen)
			else: p.y = floor_y
			elapsed -= hop
		while state in ["air","climb"] and elapsed>.000001:
			var into := fposmod(end-elapsed-origin,TICK)
			var on_tick := into<.00001 or TICK-into<.00001
			if on_tick and int(input.buttons)&2:
				var opening: Dictionary = geometry.find_vault(p,dir,false)
				if not opening.is_empty():
					state = "vault"
					plan = opening
					if present: vault_plan = opening
					break
				if vertical<=1.0 and geometry.wall(p,dir) and geometry.body_clear(p,geometry.HEIGHT):
					vertical = 12.2*sqrt(factor(.60))
					state = "climb"
			var step := minf(elapsed,TICK if on_tick else TICK-into)
			var ramp := minf(step,velocity.distance_to(desired)/9.0)
			var next := velocity.move_toward(desired,9.0*ramp)
			var travel := (velocity+next)*(.5*ramp)+next*(step-ramp)
			var y := p.y+vertical*step-9.25*step*step
			p = geometry.walk(p,Vector3(travel.x,0,travel.y),true,step)
			floor_y = geometry.support(p,0.0)
			velocity = next
			vertical -= 18.5*step
			elapsed -= step
			var risen := _risen(p,y)
			if risen<y: vertical = 0.0
			y = risen
			p.y = maxf(floor_y,y)
			if y<=floor_y:
				vertical = 0.0
				state = "ground"
		if state=="vault" and elapsed>.000001:
			# Entered from the air just now: the rest of this span is spent in the window.
			var through: Array = _vault(p,bend,plan,elapsed)
			p = through[0]
			bend = through[1]
			elapsed = through[2]
			velocity = Vector2.ZERO
			vertical = 0.0
			if through[3]: state = "air"
		if state in ["swim","dive"] and elapsed>0:
			# Rust Fighter::swim, frozen battle.gd: the stroke, the river's current,
			# and the rise or dive toward its depth. The worker decides the mode.
			var surface: Script = load("res://battle_frontend/field_surface.gd")
			while elapsed>.000001:
				var step := _tick_part(end,elapsed,origin)
				var bed: float = surface.bed_height(p.x,p.z)
				var depth: float = bed+0.47 if int(input.buttons)&4 else field_conditions.water_level()-1.10
				p.y = move_toward(p.y,maxf(depth,bed),2.8*step)
				var stroke: Vector2 = dir*field_conditions.swimming_speed()+field_conditions.water_current(surface.channel_x(p.x,p.z))
				var level := p.y
				p = geometry.walk(p,Vector3(stroke.x,0,stroke.y)*step,false,step)
				p.y = level
				velocity = stroke
				elapsed -= step
		if state=="ground" and elapsed>0:
			# Rust Fighter::step: each tick the crouch moves first (0.22 s each way),
			# and the whole tick goes at the pace of the crouch it reaches.
			var target := 1.0 if int(input.buttons)&4 else 0.0
			while elapsed>.000001:
				var step := _tick_part(end,elapsed,origin)
				var begun := fposmod(end-elapsed-origin,TICK)
				if begun<.00001 or TICK-begun<.00001: bend = move_toward(bend,target,TICK/0.22)
				stride += Vector3(dir.x,0,dir.y)*(4.3-2.8*bend)*step*factor(1.02)*_footing(p)
				stride_time += step
				elapsed -= step
				# The worker takes a tick's step whole: one an input splits is walked when
				# it ends, or where the prediction does (below).
				var into := fposmod(end-origin,TICK)
				if elapsed>.000001 or into<.00001 or TICK-into<.00001:
					p = _settle(geometry.walk(p,stride,false,stride_time))
					stride = Vector3.ZERO
					stride_time = 0.0
			velocity = dir*(4.3-2.8*bend)*factor(1.02)
		elif state not in ["ground","vault"]: bend = 0.0  # A vault keeps its tuck from one input sample to the next.
		# A leap that a claw still holds back comes after the moment asked for.
		if index==commands.size() or float(commands[index].at)>target_time: break
		var cmd: Dictionary = commands[index]
		var pressed := int(cmd.buttons) & ~int(input.buttons)
		if state=="ground":
			if pressed&1 and not cmd.move.is_zero_approx() and not (int(cmd.buttons)&4):
				state = "dash"
				dash_serial += 1
				phase = 0
				dash_time = 0.0
				dash_dir = cmd.move.normalized()
			elif pressed&2:
				# The worker looks for a window before it jumps.
				var opening: Dictionary = geometry.find_vault(p,cmd.move,true)
				if not opening.is_empty():
					state = "vault"
					plan = opening
					if present: vault_plan = opening
					input = cmd
					cursor = end
					continue
				state = "air"
				vertical = 9.8*sqrt(factor(.60))
				velocity = cmd.move*4.3*factor(1.02)
		input = cmd
		cursor = end
	if stride_time>0: p = _settle(geometry.walk(p,stride,false,stride_time))
	if present:
		render_mode = state
		render_motion = [roundi(velocity.x*1000),roundi(velocity.y*1000),roundi(vertical*1000),
			roundi(maxf(0.0,p.y-floor_y)*1000) if state in ["air","climb","pad"] else (roundi(maxf(0.0,p.y-geometry.support(p,0.0))*1000) if state=="vault" else 0),
			roundi(phase*1000),roundi(dash_dir.x*1000),roundi(dash_dir.y*1000),motion[7],dash_serial]
	return p

# Acknowledging a change of course can add or remove a tick of travel.
# Carry the current stride through small corrections on level ground. Never
# smooth a take-off, a landing, a height change or a move back out of cover.
func _ground_picture(target: Vector3, dt: float, age: float) -> Vector3:
	if tick<0 or render_mode!="ground" or owner_rig.mode!="ground" or absf(target.y-pictured.y)>.001: return target
	var velocity := Vector2(render_motion[0],render_motion[1])/1000.0
	var previous: Vector2 = owner_rig.actor.travel_velocity
	if previous.is_zero_approx()!=velocity.is_zero_approx(): return target
	var stride := Vector3(velocity.x,0,velocity.y)*dt
	if not velocity.is_zero_approx():
		if age<=0.0 or age>=LEASE: return target
		if not geometry.body_clear(pictured+stride,geometry.HEIGHT): return target
	var error := pictured+stride-target
	error.y = 0.0
	if error.length_squared()<.002**2 or error.length_squared()>.16**2: return target
	var corrected := target+error*exp(-24.0*dt)
	if not geometry.body_clear(corrected,geometry.HEIGHT): return target
	if absf(geometry.support(corrected,0.0)-target.y)>.001: return target
	return corrected

func _scan_key(key: Key) -> void:
	if not scan_hold:
		if send_panel.is_valid(): send_panel.call(106)
		return
	scan_keys[key] = true
	latched |= SCAN  # A tap shorter than a sample still asks.

func _buttons() -> int:
	# A Shooter panel opened over a held V takes the key.
	if arms.panel_hand()>=0: scan_keys.erase(KEY_V)
	return latched | (0 if scan_keys.is_empty() else SCAN) | _key(KEY_SHIFT) | (_key(KEY_SPACE)<<1) | (int(_low())<<2)

func _process(dt: float) -> void:
	if not is_visible_in_tree() or not (active or staged): return
	clock = Time.get_ticks_usec()/1000000.0
	if not active:
		for part in revealed: part.hide()
		revealed.clear()
		owner_rig.actor.pos = Vector2(pictured.x,pictured.z)
		owner_rig.actor.elevation = pictured.y
		camera.follow(owner_rig.actor,dt)
		_follow_eye(dt)
		camera.present(pictured,Vector2.ZERO)
		owner_rig.present(pictured,authority_facing,render_mode,camera.pitch,0.0,dt,render_motion,0)
		owner_rig.seat()
		if not watching: _frame_owner()
		if revealing: revealed = owner_rig.reveal_parts()
		# Batch the public chart's thousands of walls during the existing
		# transfer draw. Only a live worker view can supply contacts.
		if not arms.audience and hud.radar:
			hud.radar.read_eye(camera,pictured,RADAR_RANGE,[],Vector2.INF)
		return
	if watching: return
	if replaying:
		_replay(dt)
		return
	if desk or bodyless: return
	_cover_clock()
	if mode=="out" and not practice and not desk_page.is_empty() and ending.is_empty():
		if owner_left_at<0 or (tick-owner_left_at)*TICK>=BAILOUT_HOLD:
			_show_desk()
			return
	if ended_at >= 0.0 and clock-ended_at >= ending_hold:
		ended_at = -1.0
		finished.emit()
	_hold_tuning()
	var turn := Vector2(_key(KEY_RIGHT)-_key(KEY_LEFT),_key(KEY_DOWN)-_key(KEY_UP)).limit_length()
	camera.look(turn*dt*2.35*sensitivity/camera.SENSITIVITY)
	var keys := Vector2(_key(KEY_D)-_key(KEY_A),_key(KEY_S)-_key(KEY_W))
	var move: Vector2 = camera.movement(keys)
	var buttons := _buttons()
	var hands := 0
	for side in 2:
		if hand_held[side]: hands |= 1<<side
		# Ctrl at the hand's latest press, kept after a quick release.
		if hand_alt[side]: hands |= 4<<side
	var presses := hand_presses[0] | (hand_presses[1]<<4)
	var cycles := hand_cycles[0] | (hand_cycles[1]<<4)
	var axes := [roundi(move.x*1000),roundi(move.y*1000)]
	while not pending.is_empty() and clock-pending[0].at > 2.0: pending.pop_front()
	var changed := not move.is_equal_approx(last_move) or buttons!=last_buttons
	var look := Vector2(camera.yaw,camera.pitch)
	var bailing := clock < bailout_until
	var left_shoulder: bool = camera.shoulder_side<0
	var digital_edge := keys!=last_keys or buttons!=last_buttons or latched!=0 or hands!=last_hands or presses!=last_presses or cycles!=last_cycles or bailing!=last_bailing or left_shoulder!=last_left_shoulder
	# Bits 2 and 3 remember Ctrl at the press, even after both hands let go.
	var held_control := not move.is_zero_approx() or buttons!=0 or (hands & 3)!=0
	# A neutral input needs acknowledgement, but an acknowledged stop cannot
	# expire into movement. The worker keeps streaming its clock and contacts.
	var renew := clock>=next_send and (sequence==0 or held_control or ack<sequence)
	var due := renew or digital_edge or ((changed or not look.is_equal_approx(last_look)) and clock>=last_send+PERIOD)
	# At a building's entrance the closed volume gives way to its rooms, as on the worker.
	geometry.approach(pictured)
	var age := _age()
	arms.claws.overdue(clock)
	var predicted := _predict(clock,age,true)
	pictured = _ground_picture(predicted,dt,age)
	# The body tucks through a window (0.15 s), as it does for the crouch key (0.22 s).
	var tucked := render_mode == "vault"
	crouch = move_toward(crouch,1.0 if tucked or (mode == "ground" and buttons & 4 and clock-received_at < LEASE) else 0.0,dt/(0.15 if tucked else 0.22))
	if owner_rig.body_drop()>0: crouch = 0.0
	owner_rig.actor.pos = Vector2(pictured.x,pictured.z)
	owner_rig.actor.elevation = pictured.y
	owner_rig.actor.crouch_amount = crouch
	hud.water = ""
	if render_mode=="dive": hud.water = "under" if terrain.iced(Vector2(pictured.x,pictured.z)) else "dive"
	elif render_mode=="swim":
		var limbs: Dictionary = owner_rig.actor.lost_limbs
		hud.water = "ice" if terrain.iced() and not (limbs.has("left_leg") and limbs.has("right_leg")) else "swim"
	# Select the optic before placing the camera and sampling the press.
	var optical_eye: bool = camera.scoped
	arms.apply(clock)
	_follow_scope()
	camera.follow(owner_rig.actor,dt)
	_follow_eye(dt)
	recoil_shown = arms.recoil_pitch(clock)
	var sight := _sample_sight()
	if due and ending.is_empty() and mode != "out":
		if send_move.call(sequence+1,axes,sight.front,buttons | (16 if left_shoulder else 0) | (32 if bailing else 0),hands,presses,cycles,sight.vector,sight.range):
			sequence += 1
			command_time = clampf(input_changed_at,clock-minf(dt,PERIOD),clock) if digital_edge else clock
			var before: Dictionary = confirmed_input if pending.is_empty() else pending.back()
			pending.append({"seq":sequence,"at":command_time,"move":Vector2(axes[0],axes[1])/1000.0,"buttons":buttons})
			if not arms.claws.own.is_empty() and command_time<arms.claws.hold(arms.claws_told(),seat,tick,state_time).loose:
				arms.claws.keep(before,pending.back())
			last_move = move
			last_keys = keys
			last_buttons = buttons
			last_bailing = bailing
			last_left_shoulder = left_shoulder
			var released := last_hands & ~hands & 3
			if released: arms.release_panels(released,sequence)
			last_hands = hands
			last_presses = presses
			last_cycles = cycles
			last_look = look
			last_send = clock
			next_send = clock+(.09 if held_control else .36)
			latched = 0
	var facing := _pictured_facing(dt)
	arms.settle_panels(ack,dt)
	_project_reticle()
	# render_motion is this seat's own prediction whenever one was made (_predict); with no
	# fresh view to predict from it is the worker's last sample, as another fighter's is.
	owner_rig.present(pictured,facing,render_mode,camera.pitch,crouch,dt,render_motion,0,age > 0.0)
	var cast: Array = [owner_rig]  # The rigs posed this frame.
	for id: int in rigs.keys():
		var rig: Actor = rigs[id]
		if not contacts.has(id):
			# Out of view. One that fell is drawn where it fell until its departure is over,
			# and is posed this frame: the blade that felled it stays in its jacket.
			if not rig.actor.alive: rig.present(rig.pictured,Vector2.DOWN,"ground",0.0,0.0,dt,[0,0,0,0,0,0,0,0,0],0)
			if rig.departure == null: _rest_rig(id)
			else: cast.append(rig)
			continue
		var pose: Dictionary = contacts[id]
		rig.pose_blend = clampf((clock-rig.arrival)/.05,0.0,1.0)
		var direction := rig.origin_facing.slerp(heading(pose.facing_milli),rig.pose_blend)
		rig.present(rig.origin.lerp(point(pose.position_mm),rig.pose_blend),direction,pose.mode,0.0,pose.motion[7]/1000.0,dt,pose.motion,0)
		cast.append(rig)
	_blade_contacts(cast)
	arms.draw(clock)
	hud.arcs.stand(owner_rig.actor.pos,owner_rig.actor.facing)
	cover.read(arms.latest,clock,camera.global_position,_spot,hud.bars)
	_frame_owner(optical_eye)
	# The seat's own radar: what the worker returned, about the fighter as it is pictured.
	if hud.radar:
		var radio: Dictionary = arms.radar()
		hud.radar.read_eye(camera,pictured,RADAR_RANGE,radio.grants,radio.mark)
		if mode!="out":
			hud.read_reports(tick)
			hud.read_signs(tick,"J" if arms.panel_hand()>=0 else "V")
		if not radio.notice.is_empty() and int(radio.notice[0])>last_call_notice:
			last_call_notice = int(radio.notice[0])
			match radio.notice[1]:
				"enemy": hud.notice(tr("Enemy marked"),1.5)
				"rally": hud.notice(tr("Rally point marked"),1.5)
				"captain": hud.notice(tr("Only the captain can call a rally point"),1.5)
			if radio.notice[1]!="captain": call_accepted.emit()
	arms.show_course(camera,geometry,pictured,_bodies(),held.has(KEY_CTRL),dt)
	_sight_marks()

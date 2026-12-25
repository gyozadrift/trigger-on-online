# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Node

const Studio := preload("res://client/group_studio.gd")
const Fit := preload("res://shell/uniform_fit.gd")
const Jacket := preload("res://shell/jacket_emblem.gd")
const Emblem := preload("res://shell/emblem.gd")
const EMBLEM_TEXT := 1240    # An emblem's bytes in base64.
const REQUEST_BYTES := 4096
const MAX_SIDE := 1024
const VIBES := ["Cool","Fun","Cute","Edgy","Sporty","Shy","Elegant","Laid-back","Studious","Bold"]
const LOOK_CHOICES := {"face":6,"body":6,"skin":5,"hair":10,"hair_tone":10,"iris":7,"frames":7}
const OUTFIT_CHOICES := {"cut":10,"dye":30,"headwear":7,"comms":4}

var studio: Control

func _ready() -> void:
	serve.call_deferred()

func serve() -> void:
	if OS.get_stdin_type()!=OS.STD_HANDLE_PIPE or OS.get_stdout_type()!=OS.STD_HANDLE_PIPE:
		get_tree().quit(2)
		return
	while true:
		var line := _read_line()
		if line.is_empty(): break
		var request: Variant = JSON.parse_string(line)
		if not request is Dictionary or not _integer(request.get("id"),1,2147483647): break
		var result: Dictionary = {"error":"invalid_request"}
		if _valid_request(request): result = await _photograph(request)
		result.id = int(request.id)
		print("STUDIO ",JSON.stringify(result))
	get_tree().quit()

func _read_line() -> String:
	# This process can sleep on stdin while idle. Reading to the delimiter leaves
	# the next request in the pipe, including when two arrive in the same write.
	var line := PackedByteArray()
	while line.size()<REQUEST_BYTES:
		var byte := OS.read_buffer_from_stdin(1)
		if byte.is_empty(): break
		if byte[0]==10: return line.get_string_from_utf8()
		line.append(byte[0])
	return ""

func _integer(value: Variant, minimum: int, maximum: int) -> bool:
	return (value is int or value is float) and value>=minimum and value<=maximum and value==floorf(value)

func _valid_request(request: Dictionary) -> bool:
	if request.has("type"):
		if request.get("type")!="wardrobe" or request.size()!=8: return false
		if not _integer(request.get("width"),1,MAX_SIDE) or not _integer(request.get("height"),1,MAX_SIDE): return false
		if not _integer(request.get("quarter"),0,3) or not (request.get("portrait") is bool): return false
		if request.get("vibe") not in VIBES: return false
		var appearance: Variant = request.get("appearance")
		if not appearance is Dictionary: return false
		for key: String in appearance:
			if not LOOK_CHOICES.has(key) or not _integer(appearance[key],0,LOOK_CHOICES[key]-1): return false
		return true
	var members: Variant = request.get("members")
	if request.has("emblem") and (not request.emblem is String or request.emblem.length()!=EMBLEM_TEXT): return false
	if request.size()!=(8 if request.has("emblem") else 7) or not members is Array or members.size()<1 or members.size()>5: return false
	if not _integer(request.get("width"),1,MAX_SIDE) or not _integer(request.get("height"),1,MAX_SIDE): return false
	var ids := []
	for i in members.size():
		var member: Variant = members[i]
		if not member is Dictionary or member.size()!=2 or member.get("id")!=str(i): return false
		var profile: Variant = member.get("profile")
		if not profile is Dictionary or profile.size()!=2 or profile.get("vibe") not in VIBES: return false
		var look: Variant = profile.get("appearance")
		if not look is Dictionary: return false
		for key: String in look:
			if not LOOK_CHOICES.has(key) or not _integer(look[key],0,LOOK_CHOICES[key]-1): return false
		ids.append(str(i))
	if request.get("captain") not in ids or (request.get("operator")!="" and request.get("operator") not in ids): return false
	var uniform: Variant = request.get("uniform")
	if not uniform is Dictionary: return false
	for key: String in uniform:
		match key:
			"cut","dye","headwear","comms":
				if not _integer(uniform[key],0,OUTFIT_CHOICES[key]-1): return false
			"captain_shoulder","operator_uniform":
				if not uniform[key] is bool: return false
			"member_headwear","member_comms":
				var overrides: Variant = uniform[key]
				if not overrides is Dictionary: return false
				for id: String in overrides:
					if id not in ids or not _integer(overrides[id],0,OUTFIT_CHOICES[key.trim_prefix("member_")]-1): return false
			_:
				return false
	return true

func _photograph(request: Dictionary) -> Dictionary:
	if DisplayServer.get_name()=="headless": return {"error":"renderer_unavailable"}
	if not studio:
		var photographer := Studio.open(true)
		if not photographer: return {"error":"studio_unavailable"}
		# The roster card slices fitting across UI frames and paints a loading
		# card. This private worker can fit the same native pose in one pass.
		studio = photographer.get_base_script().new()
		add_child(studio)
	studio.size = Vector2(request.width,request.height)
	if request.get("type")=="wardrobe":
		await studio.show_agent({"id":"","profile":{"appearance":request.appearance,"vibe":request.vibe}})
		if studio.actors.is_empty() or not studio.camera.is_inside_tree(): return {"error":"capture_failed"}
		var center := Vector3(0,studio.frame_center_y,0)
		if request.portrait:
			center = studio.actors[0].model.head.global_position + Vector3.UP*0.09
			studio.camera.size = 0.63
		else:
			var aspect := maxf(0.25,studio.size.x/maxf(1,studio.size.y))
			studio.camera.size = maxf(studio.headroom,studio.half_width*2.12/aspect)
		var angle: float = int(request.quarter)*PI*0.5
		studio.camera.look_at_from_position(center+Vector3(sin(angle)*5,0.25,-cos(angle)*5),center)
		studio.viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	else:
		var ids := []
		var agents := {}
		for member: Dictionary in request.members:
			ids.append(member.id)
			agents[member.id] = member
		studio.show_squad({"agents":agents},{"members":ids,"captain":request.captain,
			"operator":request.operator,"uniform":studio.Appearance.uniform_from(request.uniform)})
	for actor: Dictionary in studio.actors: Fit.wear(actor.model)
	if request.has("emblem"):
		var drawing := Emblem.crest(Marshalls.base64_to_raw(request.emblem),Emblem.CLOTH)
		if not drawing: return {"error":"invalid_request"}
		for actor: Dictionary in studio.actors:
			Jacket.prepare(actor.model.kit)
			Jacket.wear(actor.model.kit,drawing)
	await RenderingServer.frame_post_draw
	var frame: Image = studio.viewport.get_texture().get_image()
	if not frame or frame.get_size()!=Vector2i(request.width,request.height): return {"error":"capture_failed"}
	var png := frame.save_png_to_buffer()
	if png.is_empty(): return {"error":"capture_failed"}
	return {"png":Marshalls.raw_to_base64(png),"camera_size":studio.camera.size,"actors":_projected_actors()}

func _projected_actors() -> Array:
	var actors := []
	for sitter: Dictionary in studio.actors:
		var model: Dictionary = sitter.model
		var head: Vector2 = studio.camera.unproject_position(model.head.global_position)
		var actor := {"head":[head.x,head.y],"vibe":sitter.vibe,"role":sitter.role,"support":model.has("portrait_support")}
		for joint in ["wrists","elbows","arms"]:
			var points := []
			for node: Node3D in model[joint]:
				var p: Vector2 = studio.camera.unproject_position(node.global_position)
				points.append([p.x,p.y])
			actor[joint] = points
		actors.append(actor)
	return actors

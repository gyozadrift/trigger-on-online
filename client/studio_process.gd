# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Node

const PROGRAM := "account/TriggerOnAccount.exe"
const MAX_LINE := 8*1024*1024
const PREFIX := "STUDIO "
static var instance

var pipe: FileAccess
var diagnostics: FileAccess
var pid := -1
var next_id := 0
var queued := []
var active := {}
var incoming := PackedByteArray()
var deadline := 0

static func for_window(window: Window):
	if not is_instance_valid(instance):
		instance = new()
		window.add_child(instance)
	return instance

func _ready() -> void:
	set_process(false)

func open() -> bool:
	if pid>=0: return true
	var program := OS.get_executable_path().get_base_dir().path_join(PROGRAM)
	if not FileAccess.file_exists(program): return false
	var args := preload("res://shell/service_binding.gd").arguments()
	args.append("--squad-studio")
	var process := OS.execute_with_pipe(program,args,false)
	if process.is_empty(): return false
	pipe = process.stdio
	diagnostics = process.stderr
	pid = process.pid
	return true

func close_if_unused() -> void:
	if next_id==0: _stop()

func request(owner_node: Control, shot: Dictionary) -> int:
	if not open(): return -1
	cancel(owner_node)
	next_id+=1
	shot.id = next_id
	queued.append({"owner":weakref(owner_node),"shot":shot})
	set_process(true)
	return next_id

func cancel(owner_node: Control) -> void:
	for i in range(queued.size()-1,-1,-1):
		if queued[i].owner.get_ref()==owner_node: queued.remove_at(i)

func _process(_dt: float) -> void:
	if not OS.is_process_running(pid):
		_fail()
		return
	if active.is_empty():
		while not queued.is_empty():
			var job: Dictionary = queued.pop_front()
			if not job.owner.get_ref(): continue
			active = job
			pipe.store_string(JSON.stringify(job.shot)+"\n")
			if pipe.get_error()!=OK:
				_fail()
				return
			deadline = Time.get_ticks_msec()+60000
			break
		if active.is_empty():
			set_process(false)
			return
	if Time.get_ticks_msec()>deadline:
		_fail()
		return
	diagnostics.get_buffer(4096)
	# Nonblocking pipe reads are deliberately bounded per frame. The worker
	# can write a full PNG while the lobby continues polling its connection.
	for batch in 8:
		var bytes := pipe.get_buffer(65536)
		if bytes.is_empty(): break
		var start := incoming.size()
		incoming.append_array(bytes)
		if incoming.size()>MAX_LINE:
			_fail()
			return
		var end := incoming.find(10,start)
		while end>=0:
			var line := incoming.slice(0,end).get_string_from_utf8()
			incoming = incoming.slice(end+1)
			if line.begins_with(PREFIX):
				_deliver(line.substr(PREFIX.length()))
				return
			end = incoming.find(10)

func _deliver(line: String) -> void:
	var result: Variant = JSON.parse_string(line)
	if not result is Dictionary or result.get("id")!=active.shot.id:
		_fail()
		return
	var owner_node: Control = active.owner.get_ref()
	var shot: Dictionary = active.shot
	active = {}
	if not owner_node or owner_node.group_request!=shot.id: return
	var picture := Image.new()
	if result.get("png") is String:
		var png := Marshalls.base64_to_raw(result.png)
		# PNG IHDR stores dimensions big-endian. Check them before decoding.
		if png.size()>=33 and png.slice(0,8).hex_encode()=="89504e470d0a1a0a" and png.slice(12,16).get_string_from_ascii()=="IHDR":
			var header := StreamPeerBuffer.new()
			header.big_endian = true
			header.data_array = png.slice(16,24)
			if header.get_u32()==shot.width and header.get_u32()==shot.height:
				if picture.load_png_from_buffer(png)!=OK: picture = Image.new()
	if picture.is_empty():
		owner_node.studio_result(shot.id,null,{})
	else:
		owner_node.studio_result(shot.id,ImageTexture.create_from_image(picture),
			{"camera_size":result.get("camera_size",0),"actors":result.get("actors",[])})

func _fail() -> void:
	var jobs := queued.duplicate()
	if not active.is_empty(): jobs.append(active)
	queued.clear()
	active = {}
	_stop()
	for job: Dictionary in jobs:
		var owner_node: Control = job.owner.get_ref()
		if owner_node: owner_node.studio_result(job.shot.id,null,{})

func _stop() -> void:
	set_process(false)
	if pid>=0 and OS.is_process_running(pid): OS.kill(pid)
	pid = -1
	pipe = null
	diagnostics = null
	incoming.clear()

func _exit_tree() -> void:
	_stop()

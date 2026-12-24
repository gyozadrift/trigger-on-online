# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Node

signal event(message: Dictionary)

const PROGRAM := "account/TriggerOnAccount.exe"
const LIMIT := 4096

var launcher := Thread.new()
var pid := -1
var pipe: FileAccess
var diagnostics: FileAccess
var incoming := PackedByteArray()
var deadline := 0
var operation := ""

func _ready() -> void:
	set_process(false)

func start(action: String) -> bool:
	stop()
	var path := OS.get_executable_path().get_base_dir().path_join(PROGRAM)
	if not FileAccess.file_exists(path):
		return false
	var binding := preload("res://shell/service_binding.gd").arguments()
	var hosted := not binding.is_empty()
	var args := arguments(binding, action, TranslationServer.get_locale())
	operation = action
	deadline = Time.get_ticks_msec() + ((616000 if hosted else 136000) if action == "signin" else 15000)
	# Windows can spend several frames opening an executable on first use.
	if launcher.start(_launch.bind(path, args)) != OK:
		operation = ""
		return false
	set_process(true)
	return true

# The helper's arguments. A hosted sign-in names the game's language, which the managed login pages follow;
# the unbound helper takes no language.
static func arguments(binding: PackedStringArray, action: String, locale: String) -> PackedStringArray:
	var args := binding.duplicate()
	args.append_array(PackedStringArray(["--identity", action]))
	if not binding.is_empty() and action == "signin":
		args.append_array(PackedStringArray(["--lang", "ja" if locale.begins_with("ja") else "en"]))
	return args

func _launch(path: String, args: PackedStringArray) -> Dictionary:
	return OS.execute_with_pipe(path, args, false)

func _collect_launch() -> void:
	var process: Dictionary = launcher.wait_to_finish()
	if not process.is_empty():
		pid = process.pid
		pipe = process.stdio
		diagnostics = process.stderr

func _process(_delta: float) -> void:
	if launcher.is_started():
		if launcher.is_alive():
			return
		_collect_launch()
		if pid == -1:
			stop()
			event.emit({"event":"unavailable"})
			return
	diagnostics.get_buffer(256)
	var message: Variant = _written_message()
	if message != null:
		stop(false)
		event.emit(message)
		return
	var newline := incoming.find(10)
	if newline >= 0 or incoming.size() > LIMIT or not OS.is_process_running(pid) or Time.get_ticks_msec() >= deadline:
		stop()
		event.emit({"event":"unavailable"})

# Delivers the message the running helper has already written, as the next frame would, and returns whether there was
# one. Sign In Again asks before ending the helper, so a sign-in that has just finished is kept.
func deliver_written() -> bool:
	if launcher.is_started() or pid == -1:
		return false
	var message: Variant = _written_message()
	if message == null:
		return false
	stop(false)
	event.emit(message)
	return true

# The helper's first line once it is whole and a JSON object, else null.
func _written_message() -> Variant:
	incoming.append_array(pipe.get_buffer(LIMIT + 1))
	var newline := incoming.find(10)
	if newline >= 0 and newline <= LIMIT:
		var json := JSON.new()
		if json.parse(incoming.slice(0, newline).get_string_from_utf8()) == OK and json.data is Dictionary:
			return json.data
	return null

func stop(terminate := true) -> void:
	if launcher.is_started():
		_collect_launch()
	set_process(false)
	operation = ""
	if pid == -1:
		return
	if terminate and OS.is_process_running(pid):
		OS.kill(pid)
	pipe.close()
	diagnostics.close()
	pipe = null
	diagnostics = null
	pid = -1
	incoming.clear()

func _exit_tree() -> void:
	# Revocation still completes if the window closes immediately after sign-out.
	stop(operation != "logout")

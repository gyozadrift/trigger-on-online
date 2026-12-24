# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Node

# No replay reader. Use the already rendered cameras and the local game mix.
const Video = preload("res://shell/clip_video.gd")
const LENGTH := 10*Video.FPS

var views
var record: Button
var mark: Button
var folder: Button
var status: Label
var note: Label
var video: Video
var pending := {}
var last_sample := 0
var ready_at := 0
var until := 0

func t(en: String, ja: String) -> String:
	return views.t(en,ja)

func setup(viewer, footer: Control) -> void:
	views = viewer
	record = views.button(footer,"Capture","",Rect2(12,5,159,40),start)
	views.word(record,"Record 10 s","10秒録画")
	record.pressed.disconnect(views.ui.button_activated.emit)
	mark = views.button(footer,"Bookmark","",Rect2(180,5,145,40),bookmark)
	views.word(mark,"Bookmark","しおり")
	status = views.label(footer,"",Rect2(342,0,740,50),17,views.ui.MINT)
	# Below Stop observing, which follows the menu's Settings.
	folder = views.button(views.menu,"Clips","",Rect2(440,516,400,52),open_folder)
	views.word(folder,"Open clips folder","動画フォルダーを開く")
	folder.visible = DirAccess.dir_exists_absolute(Video.DIRECTORY)
	note = views.label(views.menu,"",Rect2(300,575,780,52),17,views.ui.MUTED)
	relabel()

# The tooltips and the menu's note, again after Settings (watch_views.relabel).
func relabel() -> void:
	record.tooltip_text = views.watch.flow.recordings.clip_notice()
	mark.tooltip_text = t("Opens after the match if a participant shares the replay.","試合後に参加者がリプレイを共有すると開けます。")
	note.text = record.tooltip_text

func current() -> bool:
	var watch = views.watch
	return watch.viewer==views and watch.active and not watch.leaving and not watch.awaiting_result \
		and watch.flow._owns_session() and views.ui.page=="watch_live" and views.is_visible_in_tree() \
		and Time.get_ticks_msec()-last_sample<=1500

func open_folder() -> void:
	OS.shell_open(ProjectSettings.globalize_path(Video.DIRECTORY))

func bookmark() -> void:
	if video or mark.disabled or not current(): return
	pending = {"tick":int(views.field.replay_tick),"views":views.selection(),"before":180,"after":420}
	record.disabled = true
	mark.disabled = true

func acknowledged(ok: bool) -> void:
	record.disabled = false
	mark.disabled = false
	message(t("Saved. Open it when a participant shares the replay.","保存しました。参加者がリプレイを共有すると開けます。") if ok else t("Could not save bookmark","しおりを保存できませんでした"))

func message(value: String) -> void:
	status.text = value
	until = Time.get_ticks_msec()+4500

func _process(_dt: float) -> void:
	status.visible = Time.get_ticks_msec()<until
	views.hint.visible = views.ui.field_details and not status.visible

func start() -> void:
	if video or record.disabled or not current(): return
	video = Video.new()
	ready_at = Time.get_ticks_msec()+350
	mark.disabled = true
	record.disabled = true
	RenderingServer.frame_post_draw.connect(drawn)

func drawn() -> void:
	var now := Time.get_ticks_msec()
	if not current() or now>ready_at+12000:
		stop(false)
		return
	if now<ready_at: return
	if not video.tap:
		video.start()
		return
	# Use the mix clock. Never fabricate frames to cover a long render stall.
	var available := video.tap.get_frames_available()
	if video.tap.get_discarded_frames()>0 or available>video.rate*0.25:
		stop(false)
		return
	var needed := video.samples(video.frames.size())
	if available<needed: return
	if not video.push(Video.picture(views),video.tap.get_buffer(needed)):
		stop(false)
		return
	record.text = t("Recording %d s","録画中 %d秒")%ceili((LENGTH-video.frames.size())/float(Video.FPS))
	if video.frames.size()==LENGTH:
		stop(not video.save().is_empty())

func stop(saved: bool) -> void:
	release()
	record.text = t("Record 10 s","10秒録画")
	record.disabled = false
	mark.disabled = false
	if saved: folder.show()
	message(t("Clip saved. Open the folder from Menu.","動画を保存しました。メニューからフォルダーを開けます。") if saved else t("Recording interrupted","録画を中断しました"))

func _exit_tree() -> void:
	release()

func release() -> void:
	if RenderingServer.frame_post_draw.is_connected(drawn): RenderingServer.frame_post_draw.disconnect(drawn)
	if video: video.stop()
	video = null

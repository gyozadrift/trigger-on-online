# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const Video = preload("res://shell/clip_video.gd")
enum {IDLE, ENTER, SEEK, DRAW, FINISH}

var bar
var state := IDLE
var requested := false
var first := 0
var count := 0
var original := 0.0
var ready_at := 0
var views := []
var video: Video
var progress: Label
var deadline := 0
var image: Image

func t(en: String, ja: String) -> String:
	return bar.t(en,ja)

func controls(timeline) -> void:
	bar = timeline
	var at := int(bar.flow.field.replay_tick)
	first = maxi(0,at-60*bar.bookmarks.before)
	var last := mini(bar.flow.field.replay_end,at+60*bar.bookmarks.after)
	count = floori((last-first)/2.0)
	var valid := count>0 and count<=Video.MAX_FRAMES
	bar.label(bar.flow.recordings.clip_notice(),82,544,1090,16,bar.ui.INK)
	var export_clip: Button = bar.button(t("Export clip","動画を書き出す"),Rect2(82,588,180,40),start)
	export_clip.disabled = not valid
	export_clip.pressed.disconnect(bar.ui.button_activated.emit)
	var length := t("Up to 30 seconds","最長30秒")
	if valid: length = "%s   -   %s    •    %.2f s"%[bar.stamp(first),bar.stamp(first+count*2),count/30.0]
	bar.label(length,279,592,388,16,bar.ui.MUTED)
	if DirAccess.dir_exists_absolute(Video.DIRECTORY):
		bar.button(t("Open folder","フォルダーを開く"),Rect2(698,588,191,40),open_folder)

func open_folder() -> void:
	OS.shell_open(ProjectSettings.globalize_path(Video.DIRECTORY))

func current() -> bool:
	var flow = bar.flow
	return flow.ui.page=="replay" and flow.timeline==bar and is_instance_valid(flow.field) \
		and flow.field.replaying and not flow.field.watching and not flow.sealed.is_empty() \
		and flow.sealed.fixture==flow.result_fixture

func start() -> void:
	if state!=IDLE or not current() or not bar.bookmarks.available(): return
	original = bar.flow.field.replay_tick
	ready_at = Time.get_ticks_msec()+350
	views = bar.flow.field.replay_views.selection()
	state = ENTER
	requested = true
	var back: Button = bar.sheet(t("Export clip","動画を書き出す"))
	back.focus_neighbor_left = ^"."
	back.focus_neighbor_right = ^"."
	back.focus_neighbor_top = ^"."
	back.focus_neighbor_bottom = ^"."
	back.focus_next = ^"."
	back.focus_previous = ^"."
	progress = bar.label(t("Preparing…","準備中…"),82,176,1000,20,bar.ui.INK)
	deadline = Time.get_ticks_msec()+90000
	RenderingServer.frame_post_draw.connect(drawn)
	bar.flow._next_chunk()

func request() -> bool:
	if not requested: return false
	requested = false
	bar.flow.session._request("rank_clip","/v1/replays/"+bar.flow.result_fixture,HTTPClient.METHOD_GET)
	return true

func authorized() -> void:
	if not current() or requested: return
	if state==ENTER:
		state = SEEK
		var field = bar.flow.field
		var start_piece := maxi(0,field.replay_segment(first)-1)
		for i in range(start_piece,field.replay_segment(first+count*2-2)+1):
			if not field.replay_chunks.has(i): field._replay_want(i)
	elif state==FINISH:
		done(not video.save().is_empty())

func cancel(restore := false) -> void:
	if state==IDLE: return
	if RenderingServer.frame_post_draw.is_connected(drawn): RenderingServer.frame_post_draw.disconnect(drawn)
	var moved := state in [DRAW,FINISH]
	if video: video.stop()
	video = null
	image = null
	requested = false
	state = IDLE
	if is_instance_valid(bar.flow.field):
		var field = bar.flow.field
		field.replay_capture = null
		field.replay_sample = -1
		field.replay_playing = false
		if restore and moved and current():
			field.replay_target = -1
			bar.flow._seek(original,restored)

func restored() -> void:
	bar.flow.field.replay_views.restore_selection(views)
	if bar.bookmarks.active: bar.bookmarks.draw_page()

func done(saved: bool) -> void:
	bar.bookmarks.notice = t("Clip saved","動画を保存しました") if saved else t("Export failed. Try a shorter clip.","書き出し失敗。長さを短くしてください")
	var moved := state in [DRAW,FINISH]
	cancel(true)
	if not moved: bar.bookmarks.draw_page()

func drawn() -> void:
	if not current():
		cancel()
		return
	if Time.get_ticks_msec()>deadline:
		done(false)
		return
	var field = bar.flow.field
	if state==SEEK:
		if not bar.flow.chunk_queue.is_empty() or Time.get_ticks_msec()<ready_at: return
		video = Video.new()
		video.start()
		field.replay_capture = video.tap
		field.replay_sample = first
		field.replay_playing = true
		field.replay_views.follow_after_seek = -1
		bar.flow.seek_action = field.replay_views.restore_selection.bind(views)
		bar.flow._commit_seek(first)
		state = DRAW
		return
	if state!=DRAW or field.replay_target>=0 or field.replay_tick!=field.replay_sample or field.replay_world!=field.replay_sample: return
	if not image: image = Video.picture(field.replay_views)
	# Fail closed on a stalled renderer before game sounds drift out of step.
	if video.tap.get_discarded_frames()>0 or video.tap.get_frames_available()>video.rate*0.25:
		done(false)
		return
	var needed := video.samples(video.frames.size())
	if video.tap.get_frames_available()<needed: return
	if not video.push(image,video.tap.get_buffer(needed)):
		done(false)
		return
	image = null
	progress.text = t("Rendering  %d / %d","書き出し中  %d / %d")%[video.frames.size(),count]
	if video.frames.size()<count:
		field.replay_sample += 2
		return
	field.replay_capture = null
	video.stop()
	state = FINISH
	requested = true
	field.replay_playing = false
	bar.flow._next_chunk()

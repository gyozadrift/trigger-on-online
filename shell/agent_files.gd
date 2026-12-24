# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Node

# The result's child page. Never entered through the replay library.
const Choices := preload("res://client/build_choices.gd")
const Reach := preload("res://client/equipment_range.gd")
const Chart := preload("res://client/parameter_chart.gd")
const Arms := preload("res://shell/city_arms.gd")
const Names := preload("res://shell/agent_names.gd")
const COLORS := [Color("#78e9be"),Color("#ff947f"),Color("#f5cc73"),Color("#c0a1ff")]

var flow
var ui
var fixture := ""
var expires := 0
var fighters := []
var button: Button

func _init(rooms) -> void:
	flow = rooms
	ui = flow.ui
	set_process(false)

func clear() -> void:
	set_process(false)
	fixture = ""
	expires = 0
	fighters = []
	button = null

func offer(fid: String, seconds: int, box: Rect2) -> void:
	if fixture != fid:
		clear()
		fixture = fid
		expires = Time.get_ticks_msec()+maxi(seconds,0)*1000
	if Time.get_ticks_msec() >= expires: return
	button = ui._button("Agent files",box,open)
	button.name = "RankAgentFiles"
	set_process(true)

func _process(_dt: float) -> void:
	if Time.get_ticks_msec() < expires: return
	set_process(false)
	if ui.page == "agents": back()
	if is_instance_valid(button): button.hide()
	fighters = []

func open() -> void:
	if flow.busy or Time.get_ticks_msec() >= expires: return
	button.disabled = true
	flow._request("agents","/v1/fixtures/"+fixture+"/agents")

func completed(status: int, code: int, reply: Variant) -> void:
	if not is_instance_valid(button) or not button.is_inside_tree(): return
	button.disabled = false
	if Time.get_ticks_msec() >= expires or ui.page not in ["results","watch_result"]: return
	if status != HTTPRequest.RESULT_SUCCESS or code != 200 or not reply is Dictionary or reply.get("fixture") != fixture or not reply.get("fighters") is Array or reply.fighters.size() not in range(2,17):
		if code == 404:
			expires = 0
			button.hide()
		else:
			button.text = flow.menu.t("Retry","再試行")
		return
	fighters = reply.fighters
	show_file(0)

# Frozen ui.gd:1818 close_subpanel redraws show_results, which focuses Rematch (ui.gd:2492): the
# result page keeps its own focus. Watch's result has no Rematch; it returns to Agent files as before.
func back() -> void:
	fighters = []
	if flow.watch.active:
		flow.watch.finish()
		if is_instance_valid(button) and button.is_inside_tree() and button.visible: button.grab_focus()
	else: flow._show_result()

func show_file(index: int) -> void:
	if fighters.is_empty(): return
	ui._begin("agents")
	var entry: Dictionary = fighters[index]
	var ja: bool = ui.language == "ja"
	var title: String = entry.fighter_ja if ja else entry.fighter
	var squad: String = entry.squad_ja if ja else entry.squad
	# Frozen ui.gd:2499: frozen's sheet, the squad in mint over the name.
	ui._sheet(title,squad,true)
	var step := minf(75.0,1016.0/float(fighters.size()))
	var members := [0,0,0,0]
	# Frozen ui.gd:2501-2503 places a tab by seat id, which runs squad by squad;
	# the service lists people first, so the tabs regroup by squad in its order.
	var order: Array = range(fighters.size())
	order.sort_custom(func(a: int, b: int) -> bool: return [int(fighters[a].team),a]<[int(fighters[b].team),b])
	for slot in order.size():
		var i: int = order[slot]
		var team := int(fighters[i].team)
		members[team] += 1
		if members[team]==1:
			# Each squad's name stands over its agents' tabs.
			var count := fighters.filter(func(row: Dictionary) -> bool: return int(row.team)==team).size()
			var whole: String = fighters[i].squad_ja if ja else fighters[i].squad
			var width := count*step-8
			var label: Label = ui._text(Names.fit("%s",[Names.squad_short(whole)],ui.regular_font,14,width),134+slot*step,198,width,20,14,COLORS[team])
			label.name = "RankSquad"+str(team)
			label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
			label.mouse_filter = Control.MOUSE_FILTER_PASS
			label.tooltip_text = whole
		var tab: Button = ui._button(str(members[team]),Rect2(134+slot*step,220,step-5,34),show_file.bind(i),false,i==index)
		tab.tooltip_text = fighters[i].fighter_ja if ja else fighters[i].fighter
		tab.name = "RankAgent"+str(i)
		tab.add_theme_color_override("font_color",COLORS[team])
	if entry.has("build"):
		own_file(entry.build,ja)
	else:
		ui._text(flow.menu.t("Equipment seen in play","試合中に確認した装備"),134,279,986,47,26,ui.INK,"display")
		for side in 2:
			var chips := PackedStringArray()
			for chip in entry.hands[side]:
				chips.append(ui.tr(Arms.CHIPS[int(chip)]))
			var label: String = flow.menu.t("Left hand","左手") if side==0 else flow.menu.t("Right hand","右手")
			hand(label,chips,side,1000)
	var points := int(entry.points)
	var hits := int(entry.hits)
	var saves := int(entry.saves)
	var line := "   ·   ".join([ui.tr("%d point" if absi(points)==1 else "%d points")%points,
		ui.tr("%d hit" if hits==1 else "%d hits")%hits,ui.tr("%d ally save" if saves==1 else "%d ally saves")%saves])
	ui._text(line,134,517,527,37,18,ui.MUTED).name = "RankAgentCounts"
	# Frozen ui.gd:2524.
	var end_card: Button = ui._button(flow.menu.t("Standings","試合結果"),Rect2(134,572,200,50),back)
	end_card.name = "RankAgentBack"
	end_card.grab_focus()

func hand(bank: String, chips: PackedStringArray, side: int, width: int) -> void:
	ui._text(bank,134,339+side*83,width,29,17,ui.MINT,"mono")
	var line := "  /  ".join(chips) if not chips.is_empty() else "―"
	ui._text(line,134,368+side*83,width,50,17,ui.INK,"body",HORIZONTAL_ALIGNMENT_LEFT,true).name = "RankAgentHand"+str(side)

func own_file(build: Dictionary, ja: bool) -> void:
	# Frozen ui.gd:2505, under the tabs.
	ui._text(Choices.field_position(build),134,279,458,47,29,ui.INK,"display").name = "RankAgentRole"
	for side in 2:
		var bank := "main" if side==0 else "sub"
		var label: String = flow.menu.t("Main","メイン") if side==0 else flow.menu.t("Sub","サブ")
		var chips := PackedStringArray()
		var forms := PackedStringArray()
		for i in build[bank].size():
			var chip: String = build[bank][i]
			var form: String = build[bank+"_forms"][i]
			if not chip.is_empty(): chips.append(ui.tr(chip))
			if not form.is_empty() and not forms.has(ui.tr(form)): forms.append(ui.tr(form))
		if not forms.is_empty(): label += " · "+" / ".join(forms)
		hand(label,chips,side,474)
	var chart := Chart.new()
	chart.name = "RankAgentChart"
	chart.font = ui.regular_font
	chart.japanese = ja
	var stats: Dictionary = build.stats
	var axes := [stats.trion,stats.attack,stats.support,stats.mobility,stats.skill,Reach.grade(build)]
	axes.append_array(Reach.field_ratings(stats))
	chart.values = axes
	ui._place(chart,Rect2(607,253,538,312))

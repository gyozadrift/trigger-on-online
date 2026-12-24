# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const Chart := preload("res://client/parameter_chart.gd")
const Reach := preload("res://client/equipment_range.gd")
const STAT_AXES := ["trion", "attack", "support", "mobility", "skill"]
const LABELS := {"trion":"Trion", "attack":"Attack", "support":"Defence / Support", "mobility":"Mobility", "skill":"Skill"}

var owner_ref: WeakRef
var session: Variant:
	get: return owner_ref.get_ref()
var ui: Variant:
	get: return session.ui

var rules: Dictionary = {}
var draft_build: Dictionary = {}
var explained := "trion"
var sliders := {}
var readings := {}
var total: Label
var hint: Label
var detail: Label
var chart: Chart
var done: Button

func _init(connection: Node) -> void:
	owner_ref = weakref(connection)

func open() -> void:
	if session == null or session.design.is_empty():
		return
	ui._begin("parameters")
	rules = session.rules
	# Reach needs the fitted build, including its slot forms and handedness.
	# Never lend a slider a reference into the outer recruit draft.
	draft_build = session.design.build.duplicate(true)
	explained = "trion"
	sliders.clear()
	readings.clear()
	ui._sheet("Agent parameters")
	total = ui._text("",133,200,480,36,24,ui.MINT,"display")
	total.add_to_group("build_points")
	hint = ui._text("",133,240,500,35,17,ui.MUTED)
	hint.add_to_group("parameter_hint")
	for i: int in rules.stats.size():
		var key: String = rules.stats[i]
		var caption: String = LABELS[key]
		var y := 284+54*i
		ui._text(caption,134,y,172,32,19,ui.INK)
		var slider := HSlider.new()
		slider.name = "Stat_"+key
		slider.add_to_group("build_stat_"+key)
		slider.min_value = 1
		slider.max_value = rules.prices.size()-1
		slider.step = 1
		slider.value = draft_build.stats[key]
		slider.focus_mode = Control.FOCUS_ALL
		slider.tooltip_text = ui.tr(caption)
		slider.accessibility_name = slider.tooltip_text
		slider.value_changed.connect(_adjust.bind(key))
		slider.focus_entered.connect(_explain.bind(key))
		ui._place(slider,Rect2(303,y+3,215,26))
		sliders[key] = slider
		readings[key] = ui._text("",526,y,48,32,19,ui.MINT,"mono",HORIZONTAL_ALIGNMENT_RIGHT)
	chart = Chart.new()
	chart.name = "ParameterChart"
	chart.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chart.font = ui.regular_font
	chart.japanese = TranslationServer.get_locale().begins_with("ja")
	chart.add_to_group("parameter_chart")
	ui._place(chart,Rect2(602,195,550,337))
	var note: Label = ui._text("Range reflects your Trigger Loadout and Skill.\nCommand extends calls. Special Tactics adds scan time and wires.",613,528,529,59,15,ui.MUTED,"body",HORIZONTAL_ALIGNMENT_LEFT,true)
	note.name = "FieldRatings"
	detail = ui._text("",134,531,463,44,15,ui.MUTED,"body",HORIZONTAL_ALIGNMENT_LEFT,true)
	detail.add_to_group("parameter_detail")
	var balanced: Button = ui._button("Balanced build",Rect2(134,590,210,50),_balanced)
	balanced.add_to_group("parameters_balanced")
	done = ui._button("Done",Rect2(918,590,215,50),back,true)
	done.add_to_group("build_confirm")
	done.add_theme_stylebox_override("disabled",ui._style(Color("#393d42"),Color("#565b60")))
	done.add_theme_color_override("font_disabled_color",Color("#b4b9bd"))
	_refresh()
	sliders.trion.grab_focus()

func _adjust(value: float, key: String) -> void:
	explained = key
	draft_build.stats[key] = roundi(value)
	_refresh()

func _balanced() -> void:
	for key: String in rules.stats:
		draft_build.stats[key] = mini(6,rules.prices.size()-1)
	_refresh()

func _refresh() -> void:
	var spent := 0
	for key: String in rules.stats:
		var rating := int(draft_build.stats[key])
		spent += int(rules.prices[rating])
		sliders[key].set_value_no_signal(rating)
		readings[key].text = str(rating)
	var budget := int(rules.budget)
	total.text = ui.tr("%d / %d points") % [spent,budget]
	done.disabled = spent > budget
	done.mouse_default_cursor_shape = Control.CURSOR_ARROW if done.disabled else Control.CURSOR_POINTING_HAND
	total.add_theme_color_override("font_color",Color("#ffc1a1") if done.disabled else ui.MINT)
	if done.disabled:
		hint.text = ui.tr("%d over budget. Lower a rating.") % (spent-budget)
	else:
		hint.text = ui.tr("Cost per level   1–5: 1   ·   6–10: 2   ·   11–15: 3   ·   16–20: 4")
		session.design.build.stats = draft_build.stats.duplicate()
	# Chart axes have a fixed order, independent of slider display order.
	var axes := []
	for key: String in STAT_AXES:
		axes.append(int(draft_build.stats[key]))
	axes.append(Reach.grade(draft_build))
	axes.append_array(Reach.field_ratings(draft_build.stats))
	chart.values = axes
	_explain(explained)

func _explain(key: String) -> void:
	explained = key
	if detail == null or draft_build.is_empty():
		return
	var stats: Dictionary = draft_build.stats
	match key:
		"trion":
			var reserve := preload("res://client/build_choices.gd").reserve_hundredths(draft_build,rules)/100.0
			if reserve <= 0.0:
				detail.text = ui.tr("No field trion. Remove chips or raise Trion to deploy.")
			else:
				var radius := maxf(2.2,6.0*pow(float(stats.trion)/6.0,0.94))
				detail.text = ui.tr("Field trion %.2f   ·   Meteor radius %.1f m") % [reserve,radius]
		"attack":
			detail.text = ui.tr("%.0f%% torso damage at close range against an unshielded agent.") % (100.0*Reach.factor(stats.attack,1.32))
		"support":
			var cost := 0.26*1.55/Reach.factor(stats.support,0.85)/36.0
			var display := "<0.01" if cost < 0.005 else "%.2f" % cost
			detail.text = ui.tr("Wide Shield: %s trion to open\nSupport extends ally Shield range.") % display
		"mobility":
			detail.text = ui.tr("Walk %.2f m/s   ·   Dash %.2f m\nAlso affects swimming and Grasshopper.") % [4.3*Reach.factor(stats.mobility,1.02),3.85*Reach.factor(stats.mobility,1.26)]
		"skill":
			var skill := float(stats.skill)
			var bends := clampi(2+floori(skill/2.0),2,8)
			var seconds := 0.29/Reach.factor(skill,1.0)
			var limb := 100.0*lerpf(0.5,1.0,clampf(inverse_lerp(1.0,9.0,skill),0.0,1.0))
			detail.text = ui.tr("%d Viper bends · Steadier focused Shield · Mantis %.2f s\nScorpion: Split 4 · Fan and roll 8 · Limb power %.0f%%") % [bends,seconds,limb]

func back() -> void:
	draft_build = {}
	rules = {}
	sliders.clear()
	readings.clear()
	total = null
	hint = null
	detail = null
	chart = null
	done = null
	session.menu.show_design("Agent parameters")

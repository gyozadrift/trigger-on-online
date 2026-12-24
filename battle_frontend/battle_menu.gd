# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

static func draw(sheet, focus_caption: String) -> void:
	sheet._begin("pause")
	sheet._rect(0, 0, 1280, 720, Color("#09131fae"))
	sheet._rect(389, 81, 502, 558, sheet.NAVY)
	sheet._rect(389, 81, 502, 3, sheet.MINT)
	sheet._text("PRACTICE" if false else "RANK WAR", 434, 114, 410, 30, 17, sheet.MINT, "mono")
	sheet._text("Paused", 431, 147, 412, 71, 59, sheet.INK, "display")
	sheet._rect(434, 234, 412, 1, sheet.LINE)
	sheet._button("Resume", Rect2(434, 259, 412, 53), func(): sheet.choose("resume"), true)
	sheet._button("Trigger Loadout", Rect2(434, 324, 412, 48), sheet._pause_trigger_set)
	sheet._button("Settings",Rect2(434,383,201,48),sheet.settings_requested.emit).name="SettingsButton"
	sheet._button("Controls", Rect2(645,383,201,48), sheet._open_help.bind("pause"))
	sheet._button("Restart practice" if false else "Restart match", Rect2(434, 442, 412, 48),
		func(): sheet.choose("reset" if false else "rematch"))
	sheet._button("Return to menu", Rect2(434, 521, 412, 49), func(): sheet.choose("menu"))
	sheet._focus_button(focus_caption)

static func controls() -> Dictionary:
	return {
		"Movement":[["W A S D","Move or swim."],["Hold X on land","Crouch. Use WASD to move."],["Shift + direction","Dash."],["Space","Jump or vault through a broken window."],["Hold Space","Move into a wall to bound up it."],["Hold X in water","Dive. Release in open water to surface."],["Space at ice edge","Swim toward the rim to climb out."]],
		"Camera":[["Mouse / arrows","Look and aim."],["P","Swap shoulders."],["F","Toggle rifle scope."],["Wheel","Adjust the active scope's zoom."],["Z / C","While scoped, select the left / right rifle. Press again to cycle its zoom."],["Ctrl+Z / Ctrl+C","With two rifles scoped, pin or clear the left / right hand's aim point for its next shot."],["Rifle sights","The ring shows where your shot can land. Red means out of range. The brackets show your spread without the scope."],["Twin rifles","Only the selected rifle firing through the center of its scope gains scoped accuracy."]],
		"Triggers":[["LMB / RMB","Use left / right trigger."],["Ctrl + click","Use that hand's alternate action."],["Q / E","Cycle left / right trigger."],["T / G / B","Switch to another left-hand slot, in slot order. Empty slots keep their key."],["Y / H / N","Switch to another right-hand slot in the same order."],["Z / C","Change left / right trigger mode."]],
		"Grasshopper":[["Ctrl + click","Place a pad with that hand. Repeat to place more. Each lasts 4 seconds."],["Z / C + Wheel","Hold Z for the left hand or C for the right. Scroll up to turn its latest pad clockwise, down to turn it back."]],
		"Shield":[["Hold LMB / RMB","Raise that hand's Shield. Release a Fixed Shield to move again."],["Ctrl+Z / Ctrl+C","Switch the left / right normal Shield between panel and sphere. The sphere covers every direction while moving and breaks most easily."],["Ctrl + click","Widen a panel or aim at a teammate to project a Shield."],["Z / C","Switch the left / right Shield between normal and Fixed. Fixed braces you inside a stronger enclosure."]],
		"Kogetsu":[["Z / C","With Genyo fitted, cycle the left / right blade through Genyo L, Genyo R and Senku if fitted."],["Ctrl + click","Use the selected option. Genyo curves left or right from your aim. Higher Skill shapes a tighter hook sooner."]],
		"Scorpion":[["Click / Ctrl + click","Cut with the compact blade or the selected shape. With a missing arm, Skill sets the shoulder blade's power."],["Ctrl+Z / Ctrl+C","Cycle the left / right shape. Straight reaches farthest. Split (Skill 4) has two edges. Fan (Skill 8) has three. Wider shapes hit less hard. Each cut can score one hit."],["Z / C","Brace a missing leg with the left / right Scorpion. Press again to release. A second support moves you faster."],["Click support side","With one leg lost, kick with the supported leg. Skill improves kick power."],["WASD","With both legs lost, walk on your supports. Skill 8 unlocks the roll. Skill 9 gives full roll speed."],["LMB + RMB","Release all supports, then press both buttons for Mantis. Skill extends it faster. Stagger clicks for independent cuts."]],
		"Shooter cubes":[["LMB / RMB","Click the same hand once to form and again to fire."],["Ctrl+Z / Ctrl+C","Adjust the left / right Shooter. Repeat to finish or select the other hand directly."]],
		"Bullet adjustment":[["R / T / Y","Raise power / speed / range. Hold Ctrl to lower. Set these before forming."],["F / Ctrl+F","Choose the next / previous piece count before forming."],["G","Scatter formed pieces at your aim."],["H","Switch between a single volley and waves."],["V / Ctrl+V","Raise / lower Hound tracking. Level 0 flies straight."],["B","Cycle Hound's pattern or Viper's programmed path."],["N","Reset power, speed and range to even."]],
		"Hound guidance":[["Z / C","Cycle the left / right Hound pattern. Seek turns immediately, Late seek delays, Straight flies unguided, and Arc turns hardest in midflight."],["Ctrl + fire","Designate by sight when releasing a Hound."]],
		"Composite bullets":[["Hold LMB + RMB","Start composing both active Shooter rounds. You can let go. Hold both again to cancel."],["LMB or RMB","Click to fire the finished Shooter composite."],["Composite-only gun","Select its preset round and the matching round on the other hand. Fire the gun normally."]],
		"Match":[["R","Mark a rival or rally point."],["Ctrl + J","Toggle personal radar. Leave it off to save trion and receive shared scans."],["J","Share a finer radar scan. Higher resolution costs more. Special Tactics extends it."],["Hold Tab","Show scoreboard."],["` (backquote)","Show or hide field control hints."],["Alt + B","Bail out of a Rank War if all rivals are over 60 m away."],["Esc","Pause."]]
	}

class Standings extends Control:
	var japanese := false


	const CODES := ["A","E","S","V"]
	const COLORS := [Color("#78e9be"),Color("#ff947f"),Color("#f5cc73"),Color("#c0a1ff")]
	const TEXT := Color("#f1f4e9")
	const SECONDARY := Color("#b1c3c9")
	const LINE := Color("#395263")
	var teams: Array = []
	var heading: Font
	var body: Font
	var numbers: Font
	var own := -1
	var field_player := true

	func refresh(card: Array) -> void:
		if card!=teams:
			teams = card
			queue_redraw()

	static func _cut(text: String, font: Font, px: int, width: float) -> String:
		var line := text
		var kept := text.length()
		while kept>1 and font.get_string_size(line,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x>width:
			kept -= 1
			line = text.left(kept)+"\u2026"
		return line

	# After a match the pointer is free: the name under it in full.
	func _get_tooltip(at: Vector2) -> String:
		if teams.is_empty(): return ""
		var width := (size.x-(teams.size()-1)*12.0)/teams.size()
		var column: Dictionary = teams[clampi(floori(at.x/(width+12.0)),0,teams.size()-1)]
		if at.y<40.0: return column.name
		var row := floori((at.y-64.0)/29.0)
		return column.agents[row].name if row>=0 and row<column.agents.size() else ""

	func _draw() -> void:
		if not heading or teams.is_empty():
			return
		var gap := 12.0
		var width := (size.x-(teams.size()-1)*gap)/teams.size()
		for team in teams.size():
			var column: Dictionary = teams[team]
			var x := team*(width+gap)
			var right := x+width-18.0
			var muted := SECONDARY
			draw_rect(Rect2(x,0,width,size.y),Color("#142838") if team==own else Color("#142332"))
			draw_rect(Rect2(x,0,width,4),COLORS[team])
			var squad: String = column.name
			var title_size := 23
			while title_size>12 and heading.get_string_size(squad,HORIZONTAL_ALIGNMENT_LEFT,-1,title_size).x>width-28:
				title_size-=1
			draw_string(heading,Vector2(x+14,32),_cut(squad,heading,title_size,width-28),HORIZONTAL_ALIGNMENT_LEFT,width-28,title_size,COLORS[team])
			draw_string(numbers,Vector2(x+14,54),("隊員" if japanese else "AGENT"),HORIZONTAL_ALIGNMENT_LEFT,-1,13,muted)
			draw_string(numbers,Vector2(right-74,54),("得点" if japanese else "POINTS"),HORIZONTAL_ALIGNMENT_RIGHT,74,13,muted)
			for row: int in column.agents.size():
				var agent: Dictionary = column.agents[row]
				var y := 64.0+29.0*row
				draw_line(Vector2(x+14,y),Vector2(right,y),LINE)
				var code: String = CODES[team]+str(row+1)
				var label: String = "%s   %s"%[code,agent.name]
				# A long name gives way to the mark behind it.
				var you := "   "+("（自分）" if japanese else "(you)") if field_player and own==team and agent.id==0 else ""
				var room := width-51-body.get_string_size(you,HORIZONTAL_ALIGNMENT_LEFT,-1,17).x
				label = _cut(label,body,17,room)
				draw_string(body,Vector2(x+14,y+21),label,HORIZONTAL_ALIGNMENT_LEFT,room,17,TEXT)
				if not you.is_empty():
					var written := minf(room,body.get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,17).x)
					draw_string(body,Vector2(x+14+written,y+21),you,HORIZONTAL_ALIGNMENT_LEFT,-1,17,TEXT)
				draw_string(numbers,Vector2(right-29,y+21),str(agent.points),HORIZONTAL_ALIGNMENT_RIGHT,29,17,TEXT)
			draw_line(Vector2(x+14,size.y-79),Vector2(right,size.y-79),LINE)
			draw_string(body,Vector2(x+14,size.y-55),("生存点" if japanese else "Survival bonus"),HORIZONTAL_ALIGNMENT_LEFT,-1,16,muted)
			draw_string(numbers,Vector2(right-70,size.y-55),"+%d"%column.bonus,HORIZONTAL_ALIGNMENT_RIGHT,70,17,muted)
			draw_rect(Rect2(x,size.y-39,width,39),Color("#203746"))
			draw_string(heading,Vector2(x+14,size.y-13),("部隊の合計" if japanese else "SQUAD TOTAL"),HORIZONTAL_ALIGNMENT_LEFT,-1,17,TEXT)
			draw_string(numbers,Vector2(right-70,size.y-11),str(column.total),HORIZONTAL_ALIGNMENT_RIGHT,70,22,COLORS[team])

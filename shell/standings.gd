# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends "res://battle_frontend/battle_menu.gd".Standings
# Frozen's match scoreboard (scoreboard.gd) without its squad letters: each column is headed by its squad's name,
# so a row starts with the agent.

func _draw() -> void:
	if not heading or teams.is_empty(): return
	var gap := 12.0
	var width := (size.x-(teams.size()-1)*gap)/teams.size()
	for team in teams.size():
		var column: Dictionary = teams[team]
		var x := team*(width+gap)
		var right := x+width-18.0
		draw_rect(Rect2(x,0,width,size.y),Color("#142838") if team==own else Color("#142332"))
		draw_rect(Rect2(x,0,width,4),COLORS[team])
		var squad: String = column.name
		var title_size := 23
		while title_size>12 and heading.get_string_size(squad,HORIZONTAL_ALIGNMENT_LEFT,-1,title_size).x>width-28: title_size -= 1
		draw_string(heading,Vector2(x+14,32),_cut(squad,heading,title_size,width-28),HORIZONTAL_ALIGNMENT_LEFT,width-28,title_size,COLORS[team])
		draw_string(numbers,Vector2(x+14,54),"隊員" if japanese else "AGENT",HORIZONTAL_ALIGNMENT_LEFT,-1,13,SECONDARY)
		draw_string(numbers,Vector2(right-74,54),"得点" if japanese else "POINTS",HORIZONTAL_ALIGNMENT_RIGHT,74,13,SECONDARY)
		for row: int in column.agents.size():
			var agent: Dictionary = column.agents[row]
			var y := 64.0+29.0*row
			draw_line(Vector2(x+14,y),Vector2(right,y),LINE)
			# A long name gives way to the mark behind it.
			var you := "   "+("（自分）" if japanese else "(you)") if field_player and own==team and agent.id==0 else ""
			var room := width-51-body.get_string_size(you,HORIZONTAL_ALIGNMENT_LEFT,-1,17).x
			var label: String = _cut(agent.name,body,17,room)
			draw_string(body,Vector2(x+14,y+21),label,HORIZONTAL_ALIGNMENT_LEFT,room,17,TEXT)
			if not you.is_empty():
				var written := minf(room,body.get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,17).x)
				draw_string(body,Vector2(x+14+written,y+21),you,HORIZONTAL_ALIGNMENT_LEFT,-1,17,TEXT)
			draw_string(numbers,Vector2(right-29,y+21),str(agent.points),HORIZONTAL_ALIGNMENT_RIGHT,29,17,TEXT)
		draw_line(Vector2(x+14,size.y-79),Vector2(right,size.y-79),LINE)
		draw_string(body,Vector2(x+14,size.y-55),"生存点" if japanese else "Survival bonus",HORIZONTAL_ALIGNMENT_LEFT,-1,16,SECONDARY)
		draw_string(numbers,Vector2(right-70,size.y-55),"+%d"%column.bonus,HORIZONTAL_ALIGNMENT_RIGHT,70,17,SECONDARY)
		draw_rect(Rect2(x,size.y-39,width,39),Color("#203746"))
		draw_string(heading,Vector2(x+14,size.y-13),"部隊の合計" if japanese else "SQUAD TOTAL",HORIZONTAL_ALIGNMENT_LEFT,-1,17,TEXT)
		draw_string(numbers,Vector2(right-70,size.y-11),str(column.total),HORIZONTAL_ALIGNMENT_RIGHT,70,22,COLORS[team])

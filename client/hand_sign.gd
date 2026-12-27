# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends Control

# One hand's Trigger as a sign: its shape says what is held and in which mode, the ring
# refills with the hand's recovery, and a stroke through it says that the hand cannot use it.
const INK := Color("#f1f4e9")
const LINES := Color("#395263")
const MINT := Color("#78e9be")
const AMBER := Color("#ffa46d") # The guard's own tint while it waits.
const FORMS := ["Straight","Split","Fan"]

var shown := {"trigger":"","gun":"","mode":"","ready":1.0,"lost":false}

func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE

func show_hand(hand: Dictionary) -> void:
	if hand==shown: return
	shown = hand
	queue_redraw()

func _draw() -> void:
	var middle := size*0.5
	var radius := size.x*0.5-2.0
	var ready := clampf(shown.ready,0.0,1.0)
	draw_circle(middle,radius,Color("#0b1520"))
	draw_arc(middle,radius,0,TAU,48,LINES,2.5,true)
	if shown.lost: pass
	elif ready<1.0: draw_arc(middle,radius,-PI*0.5,-PI*0.5+TAU*ready,48,AMBER,3.5,true)
	else: draw_arc(middle,radius,0,TAU,48,MINT,2.0,true)
	_sign(middle,radius*0.62,Color(INK,0.45) if shown.lost else INK)
	if shown.lost: draw_line(middle+Vector2(-0.72,0.72)*radius,middle+Vector2(0.72,-0.72)*radius,Color("#ff7c70"),3.5,true)

func _path(middle: Vector2, unit: float, points: Array, tint: Color, wide := 2.0) -> void:
	var line := PackedVector2Array()
	for at: Vector2 in points: line.append(middle+at*unit)
	draw_polyline(line,tint,wide,true)

func _sign(at: Vector2, unit: float, tint: Color) -> void:
	var mode: String = shown.mode
	var bright := Color(MINT,tint.a)
	var on := mode in ["On","Shield"]
	if not shown.gun.is_empty():
		_gun(at,unit,tint)
		return
	match shown.trigger:
		"Kogetsu":
			_path(at,unit,[Vector2(-0.9,0.9),Vector2(-0.45,0.45)],tint,4.0)
			_path(at,unit,[Vector2(-0.7,0.2),Vector2(-0.2,0.7)],tint)
			match mode:
				"Genyo L": _path(at,unit,[Vector2(-0.45,0.45),Vector2(-0.35,-0.25),Vector2(0.1,-0.75),Vector2(0.9,-0.95)],tint,2.5)
				"Genyo R": _path(at,unit,[Vector2(-0.45,0.45),Vector2(0.25,0.35),Vector2(0.75,-0.1),Vector2(0.95,-0.9)],tint,2.5)
				_: _path(at,unit,[Vector2(-0.45,0.45),Vector2(0.55,-0.55)],tint,2.5)
			if mode=="Senku":
				for i in 2: _path(at,unit,[Vector2(0.68+i*0.24,-0.68-i*0.24),Vector2(0.8+i*0.24,-0.8-i*0.24)],bright,2.5)
			elif mode!="Genyo L" and mode!="Genyo R": _path(at,unit,[Vector2(0.55,-0.55),Vector2(0.9,-0.9)],tint,2.5)
		"Scorpion" when mode=="Covering":
			# Bands across a wound.
			for i in 4: _path(at,unit,[Vector2(-0.85,-0.62+i*0.42),Vector2(0,-0.42+i*0.42),Vector2(0.85,-0.72+i*0.42)],bright if i%2==0 else tint,3.5)
		"Scorpion" when mode=="Claw":
			# The floor, broken, and the blade out of it.
			_path(at,unit,[Vector2(-1.0,0.45),Vector2(-0.6,0.62),Vector2(-0.25,0.4),Vector2(0.1,0.6)],tint)
			_path(at,unit,[Vector2(0.1,0.6),Vector2(0.18,-0.2),Vector2(0.62,-0.95),Vector2(0.58,-0.1),Vector2(0.55,0.6),Vector2(1.0,0.45)],bright,2.5)
		"Scorpion":
			var edges := maxi(0,FORMS.find(mode))+1
			for i in edges:
				var lean := (i-(edges-1)*0.5)*0.5
				_path(at,unit,[Vector2(lean*0.3,0.9),Vector2(lean*0.9-0.12,0.1),Vector2(lean*1.7+0.1,-0.95)],tint,2.5)
		"Raygust":
			if on: _guard(at,unit,tint,1.0)
			else: _path(at,unit,[Vector2(-0.35,0.95),Vector2(-0.35,-0.5),Vector2(0.35,-0.95),Vector2(0.35,0.95),Vector2(-0.35,0.95)],tint)
		"Shield":
			if mode=="Sphere": draw_arc(at,unit*0.9,0,TAU,32,tint,2.0,true)
			else: _guard(at,unit,tint,1.35 if mode=="Wide" else 1.0)
			if mode=="Sphere" or mode=="Ally": draw_circle(at,unit*0.22,bright if mode=="Ally" else tint)
			if mode=="Fixed": _path(at,unit,[Vector2(-0.95,1.05),Vector2(0.95,1.05)],bright,3.0)
		"Escudo":
			for row in 3: draw_rect(Rect2(at+Vector2(-0.75,-0.9+row*0.62)*unit,Vector2(1.5,0.5)*unit),tint)
		"Grasshopper":
			_path(at,unit,[Vector2(-0.95,0.7),Vector2(0.95,0.7)],tint,3.0)
			_path(at,unit,[Vector2(-0.45,0.1),Vector2(0,-0.35),Vector2(0.45,0.1)],bright)
			_path(at,unit,[Vector2(-0.45,-0.4),Vector2(0,-0.85),Vector2(0.45,-0.4)],bright)
		"Bagworm","Bagworm Tag":
			var cloak := [Vector2(-0.85,0.95),Vector2(-0.55,-0.35),Vector2(0,-0.95),Vector2(0.55,-0.35),Vector2(0.85,0.95),Vector2(-0.85,0.95)]
			if on: draw_colored_polygon(PackedVector2Array(cloak.slice(0,5).map(func(p: Vector2) -> Vector2: return at+p*unit)),bright)
			_path(at,unit,cloak,tint)
		"Chameleon":
			for i in 8:
				if on or i%2==0: draw_arc(at,unit*0.85,i*TAU/8.0,(i+1)*TAU/8.0,8,bright if on else tint,2.0,true)
			draw_circle(at,unit*0.25,bright if on else tint)
		"Spider":
			for i in 3: _path(at,unit,[Vector2.RIGHT.rotated(i*PI/3.0),Vector2.LEFT.rotated(i*PI/3.0)],tint,1.5)
			for ring in [0.45,0.85]: draw_arc(at,unit*ring,0,TAU,7,tint,1.5,true)
		"Lead Bullet": draw_circle(at,unit*0.75,tint,true,-1.0,true)
		"Starmaker":
			var star := PackedVector2Array()
			for i in 10: star.append(at+Vector2.UP.rotated(i*TAU/10.0)*unit*(0.95 if i%2==0 else 0.42))
			draw_colored_polygon(star,tint)
		"Egret","Lightning","Ibis":
			var barrel: float = {"Egret":3.0,"Lightning":2.0,"Ibis":5.0}[shown.trigger]
			_path(at,unit,[Vector2(-0.4,0.1),Vector2(0.75 if shown.trigger=="Lightning" else 1.05,0.1)],tint,barrel)
			_path(at,unit,[Vector2(-1.0,0.45),Vector2(-0.35,0.1)],tint,4.0)
			_path(at,unit,[Vector2(-0.3,-0.35),Vector2(0.3,-0.35)],bright,2.5)

func _guard(at: Vector2, unit: float, tint: Color, wide: float) -> void:
	var half := 0.7*wide
	_path(at,unit,[Vector2(-half,-0.8),Vector2(half,-0.8),Vector2(half,0.2),Vector2(0,0.9),Vector2(-half,0.2),Vector2(-half,-0.8)],tint)

func _gun(at: Vector2, unit: float, tint: Color) -> void:
	_path(at,unit,[Vector2(-0.5,-0.2),Vector2(-0.65,0.75)],tint,4.0)
	match shown.gun:
		"Handgun": _path(at,unit,[Vector2(-0.65,-0.2),Vector2(0.65,-0.2)],tint,4.0)
		"Shotgun":
			for y in [-0.35,0.0]: _path(at,unit,[Vector2(-0.8,y),Vector2(1.0,y)],tint,2.0)
		"Gatling Cannon":
			for y in [-0.5,-0.2,0.1]: _path(at,unit,[Vector2(-0.6,y),Vector2(1.0,y)],tint,2.0)
		"Grenade Gun":
			_path(at,unit,[Vector2(-0.8,-0.2),Vector2(0.4,-0.2)],tint,3.0)
			draw_circle(at+Vector2(0.7,-0.2)*unit,unit*0.3,tint)
		_:
			_path(at,unit,[Vector2(-0.95,-0.2),Vector2(1.0,-0.2)],tint,3.0)
			_path(at,unit,[Vector2(0.15,-0.15),Vector2(0.3,0.55)],tint,3.0)

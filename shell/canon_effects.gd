# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends "res://battle_frontend/trigger_effects.gd"
# The original's effects in the anime's colors: by what made them, never by squad (a list
# of its own). Shapes, sizes and timing stay the original's, but for a round with its tail
# and a Meteor's blast, which are drawn here.

const SHOOTER := Color("#7df5c4")
const GUN := Color("#f6ee9c")
const BLAST := Color("#ffe3a0")
const PAD_CYAN := Color("#45e6f2")
const SWING := Color("#f3f1c4")
const STEEL_WIRE := Color("#c4c6cc")
const LEAD := Color("#5f6874")
const SHIELD_FACE := Color("#54dcb0")
# Both shield shaders mix 18% of a light blue into their tint; this one comes out as SHIELD_FACE.
const SHIELD_TINT := Color("#00d897")
# What made a round, a flash or a spark (city_arms.gd::source).
const SOURCES := {"shooter":SHOOTER,"gun":GUN,"blade":SWING,"egret":Color("#e1f1cc"),"lightning":Color("#a4f2d0"),"ibis":Color("#f3e2b4")}
# A guard that breaks keeps its orange shards, and a grenade its ring, whoever fired.
const KEPT := [Color("#ffcc98"),Color("#ffdeb0"),Color("#fff3cb")]
# The own squad's wires speed a fighter up and a rival's catch it, so ours carry beads.
const BEAD_GAP := 1.5
const BEADS := 8

# What the original's shaders hold as constants, colors mostly: the shader, its text and ours.
static var _retints := [
	[Sheet,"vec3 flame = mix(vec3(0.90,0.26,0.065),vec3(1.0,0.68,0.24),","vec3 flame = mix(vec3(0.93,0.62,0.22),vec3(1.0,0.86,0.50),"],
	[FixedShield,"mix(vec3(0.36, 0.80, 0.18), tint.rgb, 0.075)","tint.rgb"],
	[FixedShield,"vec3(0.86, 1.0, 0.74)","vec3(0.62, 1.0, 0.83)"],
	[Props.CUBE_SHADER,"vec3(0.56,0.98,0.70)","vec3(0.47,0.98,0.76)"],
	[Props.cube_glow.shader,"vec3(0.50,1.0,0.67)","vec3(0.40,1.0,0.73)"],
	[Props.BladeLight.halo.shader,"vec3(1.0, 0.85, 0.45)","vec3(1.0, 0.91, 0.66)"],
	# Not a color: an Escudo short of its height shows the top of its pattern, not all of it squeezed.
	[PanelSurface,"uniform float age = 0.0;","uniform float age;\nuniform float rise = 1.0;"],
	[PanelSurface,"local = VERTEX;","local = vec3(VERTEX.x,0.5-(0.5-VERTEX.y)*rise,VERTEX.z);"],
]
static var _retinted := false

# A round drags its tail: the tail is as wide as the head where it leaves it, with the same light at
# its middle, and thins and fades from there. The original's narrows to a point before the head.
const COMET := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
uniform vec4 tint : source_color;
uniform vec2 ends = vec2(0.0,1.0); // Meters behind the head's middle, at the quad's two ends.
uniform float reach = 1.0;
uniform float radius = 0.05;
uniform float nose = 1.0; // How far the head runs ahead of its middle, in radii.
uniform float spread = 2.4; // Half the quad's width, in radii.
uniform float fade = 1.0;
uniform bool ball = false;
void fragment() {
	float across = (UV.y*2.0-1.0)*spread;
	float behind = mix(ends.x,ends.y,UV.x)/radius;
	float along = clamp(behind*radius/reach,0.0,1.0);
	float d;
	float left = 1.0;
	if (ball) {
		d = length(vec2(UV.x*2.0-1.0,UV.y*2.0-1.0))*spread;
	} else if (behind<0.0) {
		d = length(vec2(behind/nose,across));
	} else {
		d = abs(across)/max(0.02,mix(1.0-along,pow(1.0-along,3.0),0.45));
		left = pow(1.0-along,1.35);
	}
	float soft = max(fwidth(d),0.06);
	float body = 1.0-smoothstep(1.0-soft,1.0+soft,d);
	// White hot in the middle of the head; the middle cools into the round's color down the tail.
	float heat = (1.0-smoothstep(0.22,0.74,d))*mix(1.0,0.12,smoothstep(0.0,0.55,along));
	vec3 hue = tint.rgb;
	vec3 color = mix(mix(hue*0.62,hue,1.0-smoothstep(0.74,1.0,d)),mix(hue,vec3(1.0),0.86),heat);
	float glow = exp(-1.5*d*d)*0.42*left;
	ALBEDO = mix(hue,color,body);
	ALPHA = clamp(max(body*left,glow),0.0,1.0)*fade;
}
"""
# One ball of a blast. It is lit as a ball with rolling folds, burns from white through gold to amber,
# and is eaten away into smoke, so no flat edge is left standing.
const FIRE := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
uniform vec4 tint : source_color;
uniform float burn = 0.0;  // 0 white hot, 1 all smoke.
uniform float thin = 0.0;  // 0 solid, 1 gone.
uniform float seed = 0.0;
uniform float ground = -1000.0;
varying vec3 world;
void vertex() { world = (MODEL_MATRIX*vec4(VERTEX,1.0)).xyz; }
float dot_noise(vec3 p) { p = fract(p*0.3183099+0.1); p *= 17.0; return fract(p.x*p.y*p.z*(p.x+p.y+p.z)); }
float value(vec3 p) {
	vec3 i = floor(p); vec3 f = fract(p); f = f*f*(3.0-2.0*f);
	return mix(mix(mix(dot_noise(i),dot_noise(i+vec3(1,0,0)),f.x),mix(dot_noise(i+vec3(0,1,0)),dot_noise(i+vec3(1,1,0)),f.x),f.y),
		mix(mix(dot_noise(i+vec3(0,0,1)),dot_noise(i+vec3(1,0,1)),f.x),mix(dot_noise(i+vec3(0,1,1)),dot_noise(i+vec3(1,1,1)),f.x),f.y),f.z);
}
float folds(vec3 p) { return value(p)*0.55+value(p*2.1+3.7)*0.29+value(p*4.3+9.1)*0.16; }
void fragment() {
	vec2 p = vec2(UV.x*2.0-1.0,1.0-UV.y*2.0);
	float r = length(p);
	vec3 ball = vec3(p,sqrt(max(0.0,1.0-r*r)));
	vec3 at = ball*2.1+vec3(seed*3.1,seed*1.7-burn*1.1,seed*2.3);
	float n = folds(at);
	float m = folds(at*1.35+vec3(n*2.2,-n*1.6,burn*0.8));
	// The outline swells and dents with the folds.
	float rim = 0.72+0.62*(n-0.42)+0.22*(m-0.42);
	float inside = 1.0-r/rim;
	float edge = smoothstep(0.0,0.07+0.16*burn+fwidth(r),inside);
	// Hotter in the middle and in the creases.
	float heat = 1.18-1.55*burn+0.55*clamp(inside,0.0,1.0)-0.95*(m-0.32);
	vec3 gold = tint.rgb;
	vec3 smoke = mix(vec3(0.30,0.29,0.32),vec3(0.74,0.72,0.69),clamp(0.42+0.55*dot(normalize(ball),vec3(-0.35,0.80,0.45))+0.5*(m-0.5),0.0,1.0))*(1.0-0.32*thin);
	vec3 color = mix(smoke,vec3(0.72,0.40,0.18),smoothstep(0.02,0.22,heat));
	color = mix(color,vec3(1.0,0.72,0.32),smoothstep(0.16,0.34,heat));
	color = mix(color,gold,smoothstep(0.34,0.56,heat));
	color = mix(color,vec3(1.0,0.99,0.93),smoothstep(0.66,0.95,heat));
	float eaten = smoothstep(thin*1.15-0.22,thin*1.15+0.10,m*0.75+0.30*clamp(inside*1.4,0.0,1.0));
	ALBEDO = color;
	ALPHA = edge*eaten*(1.0-smoothstep(0.45,1.0,thin))*smoothstep(0.0,0.55,world.y-ground);
}
"""
# The soft shading in the fields' corners is laid over the finished picture by its depth, so the edges of
# a house would show through the smoke before it. While the smoke is thick this gives it a depth.
const VEILED := """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_always, shadows_disabled, fog_disabled;
void fragment() {
	if (length(UV*2.0-1.0)>0.98) { discard; }
	ALBEDO = vec3(0.0);
	ALPHA = 0.01;
}
"""
# The light a blast throws, and the ring of air it pushes over the ground.
const BURST := """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
uniform vec4 tint : source_color;
uniform float strength = 1.0;
uniform float ground = -1000.0;
varying vec3 world;
void vertex() { world = (MODEL_MATRIX*vec4(VERTEX,1.0)).xyz; }
uniform float ring = -1.0; // The ring's place from the middle, or less than 0 for a glow.
void fragment() {
	float r = length(UV*2.0-1.0);
	float light = pow(max(0.0,1.0-r),2.2);
	if (ring>=0.0) {
		float d = (r-ring)/0.10;
		light = exp(-d*d*(d>0.0 ? 9.0 : 1.4))*(1.0-smoothstep(0.93,1.0,r));
	}
	ALBEDO = mix(tint.rgb,vec3(1.0),light*0.5)*light*strength*smoothstep(0.0,0.9,world.y-ground);
}
"""
# The original's blast is over in 0.48 s, smoke and all. The fire still is; thin smoke stays a moment more.
const BLAST_SECONDS := 0.80
const FIRE_SECONDS := 0.42
const PUFFS := [Vector3(-0.40,0.20,0.16),Vector3(0.42,0.14,-0.12),Vector3(0.06,0.46,0.10)]
const SPARKS := 7
# After the fields' own see-through surfaces and outlines, which else show on top of a fire behind them.
const AHEAD := 5
static var _drawn := {} # A shader's text -> the shader.

var _paint: Variant # The color this event's pieces take, or null for the original's.
var _event := {}

# Shaders are shared, so one change serves every blade, cube and panel. A text that is not
# there leaves the original's color.
static func retint() -> void:
	if _retinted: return
	_retinted = true
	for change: Array in _retints:
		var shader: Shader = change[0]
		if shader.code.count(change[1])!=1:
			push_error("Unexpected effect shader "+shader.resource_path)
			continue
		shader.code = shader.code.replace(change[1],change[2])

func _ready() -> void:
	retint()
	super()

static func paint_of(f: Dictionary) -> Variant:
	if f.get("weighted",false): return null
	match f.kind:
		"asteroid","viper","hound","meteor","egret","lightning","ibis","impact","discharge": return SOURCES.get(f.get("source",""))
		"meteor_blast": return BLAST
		"grasshopper","shared_pad": return PAD_CYAN
		"kogetsu": return SWING
		"spider","anchor": return STEEL_WIRE
		"escudo": return SHOOTER
		"shield": return null if f.get("raygust",false) else (SHIELD_FACE if f.get("fixed",false) else SHIELD_TINT)
	return null

func _draw_event(f: Dictionary, models: Dictionary) -> void:
	_event = f
	_paint = paint_of(f)
	var first := used
	if f.kind=="meteor_blast" and not f.get("weighted",false): _blast(f)
	else: super(f,models)
	# These set their tint on the material itself, after _batch.
	if _paint!=null and f.kind in ["shield","escudo","shared_pad"]:
		for i in range(first,used): nodes[i].material_override.set_shader_parameter("tint",_paint)
	if f.kind=="escudo":
		for i in range(first,used): nodes[i].material_override.set_shader_parameter("rise",f.get("rise",1.0))
	if f.kind=="spider" and f.get("own",false) and f.age>=Combat.SPIDER_ATTACH_SECONDS: _beads(f)
	_paint = null
	_event = {}

func _sheet(shape: int, placement: Transform3D, tint: Color, phase := 0.0, seed := 0.0, ends := Vector2(0,1)) -> void:
	if _paint!=null and tint not in KEPT:
		# An own wire's pins are marked too.
		tint = SHOOTER if shape in [PIN,RIPPLE] and _event.get("own",false) else _paint
	super(shape,placement,tint,phase,seed,ends)

func _beads(f: Dictionary) -> void:
	var a := Vector3(f.a.x,f.ay,f.a.y)
	var b := Vector3(f.b.x,f.by,f.b.y)
	var count := clampi(roundi(a.distance_to(b)/BEAD_GAP),1,BEADS)
	_paint = SHOOTER
	for i in count:
		var spot := a.lerp(b,(i+1.0)/(count+1.0))
		var size_m := clampf(viewer.global_position.distance_to(spot)*0.018,0.10,0.24)
		_sprite(CHIP,spot,Vector2.ONE*size_m,SHOOTER)

func _shader(text: String) -> Shader:
	if not _drawn.has(text):
		_drawn[text] = Shader.new()
		_drawn[text].code = text
	return _drawn[text]

# The original's round, with its head and tail in one light. Where it flies and how long its trail is are unchanged.
func _projectile(f: Dictionary, tint: Color, models: Dictionary) -> void:
	var weighted: bool = f.kind=="lead" or f.get("weighted",false)
	if _paint==null and not weighted: return super(f,tint,models)
	var hue: Color = LEAD if weighted else _paint
	var rifle: bool = Combat.RIFLE_TRAIL.has(f.kind) or f.kind=="lead"
	var trail: PackedVector3Array = f.trail
	if f.has("launch"):
		var length: float = Combat.VIPER_TRAIL if f.kind=="viper" else (Combat.HOUND_TRAIL if f.kind=="hound" else Combat.ASTEROID_TRAIL)
		if rifle: length = Combat.RIFLE_TRAIL.get(f.kind,4.4)
		trail = _launch_trail(trail,f.launch,models,length,f.get("water_flight",-1.0))
	var head := trail[0]
	var scale_m := sqrt(float(f.get("piece_scale",1.0)))
	var radius: float = {"ibis":0.068,"egret":0.040,"lightning":0.040,"lead":0.040}.get(f.kind,0.052)*scale_m
	var pixel := _pixel_span(head)
	if rifle: radius = maxf(radius,(2.6 if f.kind=="ibis" else 1.5)*minf(0.30,pixel))
	elif viewer.projection==Camera3D.PROJECTION_ORTHOGONAL: radius = maxf(radius,2.4*pixel*scale_m)
	else: radius = maxf(radius,1.1*pixel)
	var cube: bool = f.kind=="meteor" and f.get("launch",{}).get("gun","")!="Grenade Gun"
	var edge: float = f.get("cube_edge",0.0)
	if f.kind=="meteor": radius = maxf(edge*(0.42 if cube else 0.5),2.0*pixel)
	var whole := 0.0
	for i in range(1,trail.size()): whole += trail[i-1].distance_to(trail[i])
	# The head lies under its tail, so its rim never cuts across the tail's light.
	if not cube: _comet(Transform3D(_facing(head)*Basis.from_scale(Vector3.ONE*radius*4.8),head),hue,Vector2.ZERO,maxf(whole,0.01),radius,1.0,AHEAD,true)
	# The tail's front end is drawn out as far as the eye looks along it, so it fills the head's circle and no more.
	var across := trail[1].direction_to(head).cross(head.direction_to(viewer.global_position)).length() if trail.size()>1 else 1.0
	var nose := (4.5 if f.get("gimlet",false) else 1.0)/maxf(0.12,across)
	var gone := 0.0
	for i in range(1,trail.size()):
		var front := trail[i-1]
		var step := front.distance_to(trail[i])
		if step<0.001: continue
		var ahead := nose*1.6*radius if i==1 and not cube else 0.0
		front += trail[i].direction_to(front)*ahead
		_comet(_strip(trail[i],front,radius*4.8),hue,Vector2(gone+step,gone-ahead),whole,radius,nose,AHEAD+1)
		gone += step
	if cube:
		_meteor_cube(Transform3D(Basis.from_euler(Vector3(0.24,0.57,-0.19)).scaled(Vector3.ONE*edge),head),0.0,weighted)
	elif f.kind=="meteor":
		_sprite(RIPPLE,head,Vector2.ONE*maxf(edge,7.0*pixel)*1.42,Color("c8c5d0") if weighted else KEPT[2],0.41)
	if f.kind=="hound" and f.locked: _sprite(RIPPLE,head,Vector2.ONE*0.38*scale_m,hue,0.42)

# A quad from a to b that turns its face to the eye, as the original's _stroke places it.
func _strip(a: Vector3, b: Vector3, width: float) -> Transform3D:
	var axis := a.direction_to(b)
	var middle := (a+b)*0.5
	var toward := viewer.global_basis.z if viewer.projection==Camera3D.PROJECTION_ORTHOGONAL else middle.direction_to(viewer.global_position)
	var up := toward.cross(axis).normalized()
	if up.length_squared()<0.001: up = viewer.global_basis.y.slide(axis).normalized()
	if up.length_squared()<0.001: up = viewer.global_basis.x.slide(axis).normalized()
	return Transform3D(Basis(axis*a.distance_to(b),up*width,axis.cross(up)),middle)

func _comet(placement: Transform3D, hue: Color, ends: Vector2, reach: float, radius: float, nose: float, order: int, ball := false, fade := 1.0) -> void:
	var paint := _batch(quad,_shader(COMET),placement,order)
	for row: Array in [["tint",hue],["ends",ends],["reach",reach],["radius",radius],["nose",nose],["ball",ball],["fade",fade]]:
		paint.set_shader_parameter(row[0],row[1])

func _fire(at: Vector3, across: float, burn: float, thin: float, seed: float, order: int) -> void:
	var paint := _batch(quad,_shader(FIRE),Transform3D(_facing(at)*Basis.from_scale(Vector3.ONE*across),at),order)
	for row: Array in [["tint",_paint],["burn",burn],["thin",thin],["seed",seed],["ground",_event.get("ground",-1000.0)]]: paint.set_shader_parameter(row[0],row[1])

func _burst(placement: Transform3D, strength: float, ring: float, order: int) -> void:
	var paint := _batch(quad,_shader(BURST),placement,order)
	for row: Array in [["tint",_paint],["strength",strength],["ring",ring],["ground",_event.get("ground",-1000.0) if ring<0.0 else -1000.0]]: paint.set_shader_parameter(row[0],row[1])

# A Meteor going off: a flash, a ball of fire that opens and burns out into smoke, the ring it pushes
# over the ground and sparks thrown clear. It reaches as far as the original's, which is the blast's own radius.
func _blast(f: Dictionary) -> void:
	var at := Vector3(f.a.x,f.ay,f.a.y)
	var size_m: float = f.radius
	var clock: float = f.t*BLAST_SECONDS
	var fire := clampf(clock/FIRE_SECONDS,0.0,1.0)
	var swell := 1.0-pow(1.0-fire,2.8)
	var late := smoothstep(FIRE_SECONDS*0.40,BLAST_SECONDS,clock)
	var seed := fposmod(at.dot(Vector3(5.17,3.53,2.31)),TAU)
	var plume := at+Vector3.UP*size_m*(0.17*swell+0.16*late)
	var across := size_m*lerpf(0.55,1.55,swell)
	if clock<0.20: _burst(Transform3D(_facing(plume)*Basis.from_scale(Vector3.ONE*size_m*3.4),plume),0.85*pow(1.0-clock/0.20,1.6),-1.0,AHEAD+3)
	if fire<1.0:
		var flat := Basis(Vector3.RIGHT,Vector3.FORWARD,Vector3.UP)
		_burst(Transform3D(flat*Basis.from_scale(Vector3.ONE*size_m*2.3),at+Vector3.UP*0.06),0.85*pow(1.0-fire,1.3),0.12+0.80*swell,AHEAD)
	_fire(plume,across,fire*0.92,late,seed,AHEAD+1)
	for i in PUFFS.size():
		var turn := Basis(Vector3.UP,seed+i*0.4)
		var from: Vector3 = plume+turn*PUFFS[i]*size_m*(0.35+0.75*swell+0.25*late)
		_fire(from,across*(0.76-0.08*i),clampf(fire*(1.0+0.12*i)+0.05,0.0,1.0),clampf(late*1.1,0.0,1.0),seed+2.3*(i+1),AHEAD+2)
	if clock<FIRE_SECONDS: _batch(quad,_shader(VEILED),Transform3D(_facing(plume)*Basis.from_scale(Vector3.ONE*across*0.62),plume),AHEAD+9)
	if clock>=FIRE_SECONDS: return
	for i in SPARKS:
		var angle := seed+i*TAU/SPARKS+0.5*sin(i*4.1+seed)
		var rise := 0.35+0.55*absf(sin(i*2.7+seed))
		var out := Vector3(cos(angle),rise,sin(angle)).normalized()
		var pace := size_m*(1.02+0.22*sin(i*5.3))
		var place := func(share: float) -> Vector3: return at+out*pace*(1.0-pow(1.0-share,2.2))-Vector3.UP*size_m*0.34*share*share
		var head: Vector3 = place.call(fire)
		var tail: Vector3 = place.call(maxf(0.0,fire-0.22))
		var radius := size_m*0.024*(1.0-0.6*fire)
		if head.distance_to(tail)<radius: continue
		var front := head+tail.direction_to(head)*radius*1.6
		_comet(_strip(tail,front,radius*4.8),_paint,Vector2(head.distance_to(tail),-radius*1.6),head.distance_to(tail),radius,1.0,AHEAD+2,false,1.0-smoothstep(0.6,1.0,fire))

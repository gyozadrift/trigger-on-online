# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted
## A squad's drawn emblem on its jackets, where frozen sews its three-bar mark. Without one the
## three bars stay. The emblem is added here to frozen's own garment shader, so that this game carries no second copy
## of it. It must stay that very shader: frozen's bailout.gd knows a garment by it, and keeps a lost limb's cloth away.
## Every garment uses it, emblem or not: an emblem that arrives in play changes two parameters and builds nothing.
const BARS := "base = mix(base,braid.rgb,front*badge*slash);"
const SEAM := "float seam = 1.0-smoothstep(0.002,0.010,edge);"
const START := "void vertex() {"
# The grey levels go in as they are stored: under a field's light the four stay evenly apart, where a sRGB curve drew
# the two dark ones alike. The emblem is black outside its shield, so a filtered sample is already weighted by its
# cover. What it has of emblem.gd's CLOTH, red without blue, is the jacket's own dye. The track jacket (cut 7) has a
# round badge of its own, and the emblem covers it.
const SEWN := """if (piece==1 && emblem_sewn) {
		vec2 at = team==7 && !border_uniform ? vec2(0.078,1.289) : vec2(0.083,1.257);
		vec2 cell = (at-p.xy)/vec2(0.0456,0.0625)+0.5;
		vec4 drawn = texture(emblem,cell);
		vec2 reach = abs(cell-0.5);
		float cover = drawn.a*step(max(reach.x,reach.y),0.5)*(1.0-smoothstep(-0.064,-0.035,p.z));
		vec3 thread = (drawn.bbb*0.9+squad.rgb*(drawn.r-drawn.b))/max(drawn.a,0.004);
		base = mix(base,thread*(0.43+0.75*pow(value,0.84)),cover);
	}
	"""
static var sewn: Shader    # Frozen's garment shader once the emblem is in it.

static func prepare(kit: RefCounted) -> void:
	for garment: ShaderMaterial in kit.textile:
		if garment.shader != sewn: _sew(garment.shader)

static func wear(kit: RefCounted, texture: Texture2D) -> void:
	for garment: ShaderMaterial in kit.textile:
		if garment.get_shader_parameter("piece") == 1:
			garment.set_shader_parameter("emblem",texture)
			garment.set_shader_parameter("emblem_sewn",texture != null)

static func _sew(garment: Shader) -> void:
	var code := garment.code
	assert(code.count(BARS) == 1 and code.count(SEAM) == 1 and code.count(START) == 1)
	code = code.replace(START,"uniform sampler2D emblem : filter_linear_mipmap_anisotropic,repeat_disable;\nuniform bool emblem_sewn = false;\n"+START)
	garment.code = code.replace(BARS,"if (!emblem_sewn) { "+BARS+" }").replace(SEAM,SEWN+SEAM)
	sewn = garment

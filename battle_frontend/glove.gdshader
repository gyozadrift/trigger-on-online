// GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
shader_type spatial;
render_mode cull_disabled, specular_disabled;
#include "res://battle_frontend/lead_film.gdshaderinc"

uniform sampler2D skin_paint : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec4 complexion : source_color = vec4(1.0);
uniform int glove_part = 4;
uniform bool full_glove = false;
varying float coverage;
varying float from_wrist;

void vertex() {
	coverage = full_glove ? 1.0 : COLOR.r;
	from_wrist = COLOR.g;
}

void fragment() {
	float cloth = smoothstep(0.44,0.56,coverage);
	float binding = smoothstep(0.51,0.64,coverage)*(1.0-smoothstep(0.67,0.82,coverage));
	float strap = 1.0-smoothstep(0.04,0.07,abs(from_wrist-0.20));
	vec3 glove = mix(vec3(0.022,0.029,0.045),vec3(0.046,0.058,0.075),max(binding,strap));
	if (full_glove) { glove = mix(vec3(.105,.116,.125),vec3(.14,.15,.16),strap); }
	ALBEDO = mix(texture(skin_paint,UV).rgb*complexion.rgb,glove,cloth);
	ALBEDO = lead_coated_color(ALBEDO,NORMAL,UV,VIEW_MATRIX,glove_part);
	ROUGHNESS = 1.0;
}

void light() {
	float key = dot(normalize(NORMAL),LIGHT);
	vec3 shadow = mix(vec3(0.55,0.42,0.41),vec3(0.34,0.36,0.45),coverage);
	vec3 day = mix(vec3(0.78,0.76,0.74),vec3(0.88),coverage);
	DIFFUSE_LIGHT += ATTENUATION*LIGHT_COLOR*mix(shadow,day,smoothstep(-0.16,0.19,key))/PI;
}

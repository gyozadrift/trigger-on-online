// GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
shader_type spatial;
render_mode cull_back, specular_disabled;
#include "res://battle_frontend/lead_film.gdshaderinc"

void fragment() {
	vec2 p = UV*2.0-1.0;
	float broad = lead_grain(p*3.4);
	float fine = lead_grain(p*29.0);
	float edge = 0.75-length(p)+0.43*(broad-0.5)+0.095*(fine-0.5);
	float coverage = smoothstep(-0.035,0.19,edge)*smoothstep(0.12,0.55,fine+broad*0.28);
	if (coverage<0.025) discard;
	ALBEDO = mix(vec3(0.11,0.12,0.15),vec3(0.27,0.29,0.32),fine);
	ALPHA = 0.75*coverage;
	ROUGHNESS = 0.83;
}

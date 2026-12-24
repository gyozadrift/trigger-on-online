// GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec4 tint : source_color;
uniform float age = 0.0;
uniform float remaining = 0.33;
uniform float charge = 1.0;
uniform float radius = 0.72;

float hex_line(vec2 p) {
	const vec2 period = vec2(1.73205,3.0);
	vec2 a = mod(p,period)-period*0.5;
	vec2 b = mod(p-period*0.5,period)-period*0.5;
	vec2 cell = abs(dot(a,a)<dot(b,b) ? a : b);
	float dist = max(cell.x,dot(cell,vec2(0.5,0.866025)));
	float aa = max(fwidth(dist),0.009);
	return smoothstep(0.808-aa,0.830+aa,dist);
}

void vertex() {
	vec2 p = UV*2.0-1.0;
	VERTEX.z -= 0.15*p.x*p.x+0.036*p.y*p.y;
}

void fragment() {
	vec2 p = UV*2.0-1.0;
	vec2 q = abs(p);
	float rim_pos = max(max(q.x,q.y),(q.x+q.y)*0.632);
	float aa = max(fwidth(rim_pos),0.002);
	float outline = 1.0-smoothstep(0.96-aa,0.96+aa,rim_pos);
	float band = smoothstep(0.925-aa,0.925+aa,rim_pos);
	float inner = 1.0-smoothstep(0.006,0.006+aa,abs(rim_pos-0.873));
	float grid = hex_line(vec2(p.x*radius,p.y*0.62)*8.2);
	float wave = abs(rim_pos-fract(age*0.61)*1.18);
	float pulse = 1.0-smoothstep(0.018,0.13,wave);
	float slant = pow(max(0.0,1.0-abs(p.x*0.72+p.y-0.48)),6.0);
	float ignition = (1.0-smoothstep(0.0,0.16,age));
	float revealed = smoothstep(rim_pos-0.16,rim_pos+0.02,min(1.2,0.25+age*15.0));
	vec3 hue = mix(tint.rgb,vec3(0.62,0.84,1.0),0.18);
	vec3 edge_color = mix(hue,vec3(1.0),0.66);
	ALBEDO = mix(hue,edge_color,clamp(band+0.28*inner+0.4*pulse+slant*0.25,0.0,1.0));
	ALPHA = outline*revealed*smoothstep(0.0,0.10,remaining)*clamp(
		0.07+0.04*slant+0.10*rim_pos*rim_pos+0.66*band+0.31*inner+
		grid*(0.31+0.25*pulse+0.25*ignition)+0.12*pulse+0.11*(1.0-charge),0.0,0.95);
}

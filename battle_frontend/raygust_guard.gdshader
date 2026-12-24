// GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
uniform float integrity = 1.0;

void fragment() {
	vec2 p = UV;
	vec2 inset = (1.0-abs(p))*vec2(.385,1.0);
	float edge = min(inset.x,inset.y);
	float aa = max(fwidth(edge),.001);
	float lip = 1.0-smoothstep(.004-aa,.006+aa,edge);
	float sheen = 1.0-smoothstep(.0,.14,abs(p.x+.62-.28*p.y*p.y));
	float rim = COLOR.r;
	ALBEDO = mix(vec3(.04,.91,.66),vec3(.46,1.0,.83),.34*p.y*p.y+.56*sheen);
	ALBEDO = mix(ALBEDO,vec3(.82,1.0,.94),mix(lip,.42,rim));
	ALPHA = mix(.52+.06*sheen+.33*lip,.38,rim)+.07*(1.0-integrity);
}

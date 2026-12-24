// GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
shader_type spatial;
render_mode unshaded, cull_back, depth_draw_never, shadows_disabled;

uniform vec4 tint : source_color;
uniform float charge = 1.0;
uniform float age = 0.0;

void fragment() {
	float rim = pow(1.0 - abs(dot(normalize(NORMAL), normalize(VIEW))), 2.3);
	vec2 p = UV * vec2(18.0, 8.0);
	vec2 period = vec2(1.73205, 3.0);
	vec2 a = mod(p, period) - period * 0.5;
	vec2 b = mod(p - period * 0.5, period) - period * 0.5;
	vec2 cell = abs(dot(a, a) < dot(b, b) ? a : b);
	float edge = max(cell.x, dot(cell, vec2(0.5, 0.866025)));
	float seams = smoothstep(0.827 - fwidth(edge), 0.855, edge);
	vec3 hue = mix(tint.rgb, vec3(0.62, 0.84, 1.0), 0.18);
	ALBEDO = mix(hue, vec3(1.0), 0.48 * rim + 0.16 * seams);
	ALPHA = (0.055 + rim * 0.52 + seams * 0.14 + (1.0 - charge) * 0.05)
		* smoothstep(-0.08, 0.12, age);
}

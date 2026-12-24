// GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

uniform float contact : hint_range(0.0, 1.0) = 1.0;

void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	float core = max(0.0, 1.0 - dot(p, p));
	ALBEDO = vec3(0.054, 0.064, 0.083);
	ALPHA = 0.32 * contact * core * core;
}

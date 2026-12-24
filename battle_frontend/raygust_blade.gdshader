// GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
shader_type spatial;
render_mode unshaded, cull_back, depth_draw_never, shadows_disabled;

void fragment() {
	float rim = smoothstep(0.0, 1.0, UV.x);
	float turn = 1.0 - abs(dot(normalize(NORMAL), VIEW));
	float shade = smoothstep(-0.15, 0.08, UV.y);
	float gleam = smoothstep(0.56, 0.94, turn);
	vec3 tint = mix(vec3(1.0, 0.75, 0.24), vec3(1.0, 0.88, 0.45), shade);
	ALBEDO = mix(tint, vec3(1.0, 0.99, 0.82), max(gleam, rim));
	ALPHA = 0.50 + 0.10 * shade + 0.28 * rim + 0.10 * gleam;
	if (UV.x > 1.5) {
		ALBEDO = vec3(1.0, 0.85, 0.39);
		ALPHA = 0.16 * smoothstep(2.0, 3.0, UV.x);
	}
}

// GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec4 tint : source_color;
uniform float charge = 1.0;
uniform float age = 0.0;

varying float facet;

void vertex() {
	facet = dot(NORMAL, vec3(-0.60, 0.63, 0.49));
}

void fragment() {
	// The perimeter of each flat facet is inked; quads have no diagonal.
	vec2 edge = min(UV, 1.0 - UV) / max(fwidth(UV), vec2(0.0001));
	float pixels = min(edge.x, edge.y);
	if (UV2.x > 0.5) {
		float third = 1.0 - UV.x - UV.y;
		pixels = min(pixels, third / max(fwidth(third), 0.0001));
	}
	float seam = 1.0 - smoothstep(0.18, 1.80, pixels);
	float grazing = 1.0 - abs(dot(normalize(NORMAL), normalize(VIEW)));
	vec3 jade = mix(vec3(0.36, 0.80, 0.18), tint.rgb, 0.075);
	float film = 0.14 + grazing * 0.075 + facet * 0.045;
	float stroke = FRONT_FACING ? 0.82 : 0.48;
	ALBEDO = mix(jade * (0.93 + 0.10 * facet), vec3(0.86, 1.0, 0.74), seam);
	ALPHA = mix(film, stroke, seam) * (FRONT_FACING ? 1.0 : 0.80)
		* smoothstep(-0.08, 0.12, age) * (0.78 + 0.22 * charge);
}

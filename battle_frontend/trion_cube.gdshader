// GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
shader_type spatial;
render_mode unshaded, cull_back;

uniform float division : hint_range(0.0, 1.0) = 0.0;
uniform float layers : hint_range(1.0,3.0) = 1.0;
uniform bool lead = false;
varying vec2 face;
varying float light;

void vertex() {
	vec3 n = abs(NORMAL);
	face = (n.x > 0.5 ? VERTEX.zy : (n.y > 0.5 ? VERTEX.xz : VERTEX.xy)) + 0.5;
	if (layers > 1.0) {
		face = (fract(face * layers) - 0.07) / 0.86;
	}
	vec3 world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	light = dot(world_normal, normalize(vec3(-0.47, 0.88, 0.27))) * 0.5 + 0.5;
}

void fragment() {
	vec2 outer = min(face, 1.0 - face);
	float edge = min(outer.x, outer.y);
	float aa = clamp(fwidth(edge), 0.002, 0.12);
	float rim = 1.0 - smoothstep(0.004, 0.014 + aa, edge);
	vec3 ivory = mix(vec3(0.37,0.59,0.48), vec3(0.95,0.99,0.93), light);
	float glow = clamp(rim + 0.20 * division, 0.0, 1.0);
	if (lead) {
		vec3 graphite = mix(vec3(0.024,0.021,0.035), vec3(0.15,0.14,0.20), light);
		ALBEDO = mix(graphite, vec3(0.43,0.39,0.53), rim);
	} else {
		ALBEDO = mix(ivory, vec3(0.56,0.98,0.70), glow);
	}
}

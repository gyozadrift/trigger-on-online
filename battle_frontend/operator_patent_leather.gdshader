// GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
shader_type spatial;
render_mode cull_disabled;

uniform float roughness : hint_range(0.0, 1.0) = 0.21;

void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = roughness;
	SPECULAR = UV.x;
}

void light() {
	vec3 n = normalize(NORMAL);
	float diffuse = max(dot(n, LIGHT), 0.0);
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * diffuse / PI;
	if (diffuse > 0.0) {
		// Smooth varnish has a crisp surface reflection over a much wider
		// reflection from the leather beneath. Both follow the scene lights.
		vec3 half_angle = normalize(VIEW + LIGHT);
		float incidence = max(dot(n, half_angle), 0.0);
		float fresnel = 0.045 + 0.65 * pow(1.0 - max(dot(VIEW, half_angle), 0.0), 5.0);
		float gloss = 12.0 * pow(incidence, 5.5 / (ROUGHNESS * ROUGHNESS)) + 1.20 * pow(incidence, 18.0);
		SPECULAR_LIGHT += LIGHT_COLOR * ATTENUATION * fresnel * gloss * SPECULAR_AMOUNT * smoothstep(0.0, 0.2, diffuse) * UV.x;
	}
}

// GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;

varying vec2 studio_position;

void vertex() {
	studio_position = VERTEX.xy;
}

void fragment() {
	vec2 offset = (studio_position - vec2(-0.4, .18)) / vec2(3.25, 1.9);
	float bounce = exp(-dot(offset, offset));
	ALBEDO = mix(vec3(.125, .19, .24), vec3(.30, .38, .42), bounce);
}

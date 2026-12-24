// GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
shader_type spatial;
render_mode cull_disabled, specular_disabled;
varying float studio_depth;
void vertex() {
	studio_depth = (MODEL_MATRIX * vec4(VERTEX,1.0)).z;
}
void fragment() {
	ALBEDO = vec3(0.14,0.21,0.245);
	ROUGHNESS = 1.0;
	ALPHA = 1.0 - smoothstep(0.3,5.4,studio_depth);
}

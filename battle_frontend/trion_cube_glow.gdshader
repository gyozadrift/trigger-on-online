// GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
shader_type spatial;
render_mode unshaded, blend_add, cull_back, depth_draw_never, shadows_disabled;

varying vec3 cube_point;
varying flat vec3 eye;
const float outer_radius = 0.56;

void vertex() {
	VERTEX *= 2.0 * outer_radius;
	cube_point = VERTEX;
	eye = (inverse(MODELVIEW_MATRIX) * vec4(0.0,0.0,0.0,1.0)).xyz;
}

// Entry/exit separation along a view ray. Zero traces the silhouette.
float overlap(vec3 inverse_ray, float extent) {
	vec3 a = (-vec3(extent)-eye)*inverse_ray;
	vec3 b = (vec3(extent)-eye)*inverse_ray;
	vec3 entry = min(a,b);
	vec3 exit_point = max(a,b);
	return min(exit_point.x,min(exit_point.y,exit_point.z))-max(entry.x,max(entry.y,entry.z));
}

void fragment() {
	vec3 ray = normalize(cube_point-eye);
	vec3 inverse_ray = mix(vec3(-1.),vec3(1.),step(vec3(0.),ray)) / max(abs(ray),vec3(0.00001));
	float inner = overlap(inverse_ray,0.5);
	if (inner >= 0.0) discard;
	float outer = overlap(inverse_ray,outer_radius);
	float glow = clamp(outer / max(0.00001,outer-inner),0.0,1.0);
	ALBEDO = vec3(0.50,1.0,0.67);
	ALPHA = 0.37*glow*glow;
}

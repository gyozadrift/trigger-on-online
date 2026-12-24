// GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

varying float lateral_distance;
varying float face_radius;
varying float feather_width;

void vertex() {
	vec3 center = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 axis = normalize(mat3(MODELVIEW_MATRIX) * NORMAL);
	vec3 eye = PROJECTION_MATRIX[3][3] == 0.0 ? normalize(-center) : vec3(0.0, 0.0, 1.0);
	vec3 side = cross(axis, eye);
	float side_length = length(side);
	side = side_length > 0.0001 ? side / side_length : vec3(1.0, 0.0, 0.0);
	vec3 across = mat3(MODELVIEW_MATRIX) * TANGENT;
	face_radius = UV2.x * max(abs(dot(across, side)), 0.12 * length(across));
	feather_width = min(0.023, UV2.x * 1.65) * length(across);
	lateral_distance = (UV.y * 2.0 - 1.0) * (face_radius + feather_width);
	POSITION = PROJECTION_MATRIX * vec4(center + side * lateral_distance, 1.0);
}

void fragment() {
	float rim = clamp((abs(lateral_distance) - face_radius) / max(feather_width, 0.0001), 0.0, 1.0);
	float fade = (1.0 - rim) * (1.0 - rim);
	ALBEDO = vec3(1.0, 0.85, 0.45);
	ALPHA = 0.56 * fade * smoothstep(0.76 * face_radius, face_radius, abs(lateral_distance)) * smoothstep(0.0, 0.035, UV.x);
}

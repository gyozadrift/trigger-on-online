// GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
// xyz points toward the blast in world space. w is the coating still attached.
uniform vec4 lead_film = vec4(0.0);
uniform int lead_film_parts = 0;

float lead_grain_value(vec2 p) {
	return fract(sin(dot(p,vec2(27.1,61.7)))*4375.6);
}

float lead_grain(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = smoothstep(vec2(0.0),vec2(1.0),fract(p));
	return mix(mix(lead_grain_value(cell),lead_grain_value(cell+vec2(1,0)),f.x),
		mix(lead_grain_value(cell+vec2(0,1)),lead_grain_value(cell+vec2(1,1)),f.x),f.y);
}

vec3 lead_coated_color(vec3 base, vec3 normal, vec2 uv, mat4 view, int part) {
	if ((lead_film_parts & part) == 0) return base;
	vec3 toward_blast = mat3(view) * lead_film.xyz;
	float exposed = smoothstep(-0.12, 0.58, dot(normal, toward_blast));
	vec2 grain = uv * vec2(41.0, 35.0);
	grain.x += grain.y * 0.37;
	float fleck = lead_grain(grain);
	float coat = smoothstep(fleck * 0.75, fleck * 0.75 + 0.20, lead_film.w);
	vec3 graphite = mix(vec3(0.10,0.12,0.15),vec3(0.23,0.24,0.27),fleck);
	return mix(base, graphite, 0.70 * exposed * coat);
}

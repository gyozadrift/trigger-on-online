// GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
shader_type spatial;
render_mode cull_back, diffuse_lambert, specular_disabled;
void fragment() {
	vec3 plate = normalize(cross(dFdx(VERTEX),dFdy(VERTEX)));
	float facet = 0.5+0.5*dot(plate,normalize(vec3(0.3,0.8,0.35)));
	ALBEDO = mix(vec3(0.009,0.013,0.024),vec3(0.095,0.11,0.14),facet);
	ROUGHNESS = 0.78;
}

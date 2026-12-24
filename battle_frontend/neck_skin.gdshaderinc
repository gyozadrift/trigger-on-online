// GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
// The field body atlas already has bright tendons painted down the throat.
// Keep a little of that variation and let the head and neck share a light ramp.
uniform vec4 neck_midtone : source_color = vec4(.94,.78,.71,1.);
uniform mat4 mesh_to_chin = mat4(1.);
varying vec3 throat_position;
varying vec3 throat_direction;

vec3 neck_section_normal(vec3 at_chin) {
	// The two skin sheets overlap at the base of the skull. They need
	// the same tangent plane there even when their triangle fans differ.
	return normalize(vec3(at_chin.x/.046,.10,(at_chin.z-.010)/.033));
}

vec3 neck_pigment(vec3 painting,vec3 complexion,vec3 at_chin) {
	// On both sides of the mesh join, the jaw shades the upper throat
	// most strongly in front; the collar end stays in the ambient light.
	float front = 1.-smoothstep(-.028,.038,at_chin.z);
	float under_jaw = smoothstep(-.063,.027,at_chin.y)*mix(.46,1.,front);
	float up = smoothstep(-.040,.012,at_chin.y);
	vec3 albedo = mix(neck_midtone.rgb,painting,.16*(1.-up));
	return albedo*complexion*mix(vec3(1.),vec3(.88,.77,.74),under_jaw);
}

vec3 skin_light(float incidence) {
	return mix(vec3(.55,.42,.41),vec3(.78,.76,.74),smoothstep(-.16,.20,incidence));
}

// A round neck turns through a broad half-tone. The tighter face ramp
// is for the planes of the cheeks and nose.
vec3 throat_light(float incidence) {
	return mix(vec3(.60,.51,.50),vec3(.78,.76,.74),smoothstep(-.75,.78,incidence));
}

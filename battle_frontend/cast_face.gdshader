// GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
shader_type spatial;
render_mode cull_disabled, specular_disabled;
#include "res://battle_frontend/lead_film.gdshaderinc"
#include "res://battle_frontend/neck_skin.gdshaderinc"
#include "res://battle_frontend/headwear_fit.gdshaderinc"

uniform sampler2D illustration : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec4 tint : source_color = vec4(1.0);
uniform bool skin = false;
uniform bool nape = false;
uniform bool studio_skin = false;
uniform bool hair = false;
uniform bool colored_iris = false;
uniform vec4 iris_tone : source_color = vec4(1.);
// Midtone of the original painted hair in sRGB. Zero retains the original painting.
uniform float hair_midtone = 0.;
uniform bool hooded = false;
uniform bool undercut = false;
uniform float nape_overlap = 0.0;
uniform vec4 scalp_tint : source_color = vec4(1.0);
uniform vec2 sway = vec2(0.0);
varying vec3 head_position;

void vertex() {
	head_position = VERTEX;
	if (nape) NORMAL=normalize(mix(neck_section_normal(head_position),NORMAL,smoothstep(.038,.073,head_position.y)));
	if (undercut) {
		VERTEX += NORMAL*0.0045;
	} else if (hair) {
		// The crown follows the skull. Long locks lag at the tips.
		float loose = 1.0-smoothstep(-0.055,0.17,VERTEX.y);
		// The short inner cards continue behind the longer crown strands.
		VERTEX.y += nape_overlap*smoothstep(0.055,0.098,VERTEX.y)*smoothstep(0.025,0.064,VERTEX.z);
		VERTEX.xz += sway*loose*loose;
		if ((headwear>0 || comms>0) && !hooded) { VERTEX = tucked_hair(VERTEX); }
	}
}

void fragment() {
	// Tuck long locks inside the hood, leaving the fringe in the face opening.
	if (hooded && hair && (head_position.z>-0.056 || abs(head_position.x)>0.098 || head_position.y>0.212 || head_position.y<0.039)) { discard; }
	vec2 uv = UV;
	if (undercut) {
		vec2 radial = normalize(head_position.xz-vec2(0.0,0.027));
		float front = -radial.y;
		float hairline = mix(0.037+0.016*abs(radial.x),0.160,smoothstep(-0.65,0.73,front));
		float above_ear = (front+0.12)/0.36;
		hairline += 0.040*exp(-above_ear*above_ear);
		float temple = (front-0.68)/0.18;
		hairline += 0.024*exp(-temple*temple) + 0.002*sin(radial.x*31.0+0.9);
		// The fitted cap shares the facial skin mesh, including protruding ears.
		// Stop the fade at the skull so a detached patch cannot land on the helix.
		if ((abs(head_position.x)>0.092 && head_position.y<0.136) || head_position.y<hairline) { discard; }
		uv = vec2(fract(0.5+atan(radial.x,radial.y)*0.64),clamp(0.84-head_position.y*2.15,0.14,0.78));
	}
	vec4 painted = texture(illustration, uv);
	ALPHA = painted.a * tint.a;
	ALPHA_SCISSOR_THRESHOLD = 0.18;
	ALBEDO = painted.rgb * tint.rgb;
	float junction = nape ? 1.-smoothstep(.038,.073,head_position.y) : 0.;
	if (nape) {
		// The nape and the torso carry two different painted skin atlases.
		ALBEDO = mix(ALBEDO,neck_pigment(painted.rgb,tint.rgb,head_position),junction);
		vec3 curve=normalize(mat3(VIEW_MATRIX)*MODEL_NORMAL_MATRIX*neck_section_normal(head_position));
		throat_direction=curve;
		NORMAL=normalize(mix(NORMAL,curve,junction));
	}
	if (colored_iris || hair_midtone>0.) {
		vec3 pigment = painted.rgb;
		if (!OUTPUT_IS_SRGB) { pigment = pow(max(vec3(0.),pigment),vec3(1./2.2)); }
		float value = max(max(pigment.r,pigment.g),pigment.b);
		if (colored_iris) {
			// Preserve the dark pupil, limbal ring and specular flecks in the painting.
			vec3 dye = !OUTPUT_IS_SRGB ? pow(iris_tone.rgb,vec3(1./2.2)) : iris_tone.rgb;
			pigment = mix(vec3(.045),dye,smoothstep(.08,.44,value));
			pigment = mix(pigment,vec3(1.),smoothstep(.55,1.,value));
			ALBEDO = OUTPUT_IS_SRGB ? pigment : pow(pigment,vec3(2.2));
		} else {
			float texture_light = clamp(value/hair_midtone,.18,1.25);
			ALBEDO = tint.rgb * pow(texture_light,OUTPUT_IS_SRGB ? .82 : 1.80);
		}
	}
	if (studio_skin) {
		// The painted face supplies the small planes of the nose, cheeks and
		// lips. Broad studio fill keeps the live shadow map out of those lines.
		float turn = clamp(dot(normalize(NORMAL),normalize(vec3(-0.36,0.5,0.8))),-1.0,1.0);
		EMISSION = ALBEDO * vec3(0.97,0.94,0.92) * (0.95+0.05*turn) * (1.-junction);
		ALBEDO *= mix(vec3(.10),vec3(.82,.80,.80),junction);
	}
	if (undercut) {
		float fade = 1.0-smoothstep(0.045,0.17,head_position.y);
		ALBEDO = mix(ALBEDO,scalp_tint.rgb*vec3(0.67,0.51,0.45),0.03+0.19*fade);
	}
	ALBEDO = lead_coated_color(ALBEDO,NORMAL,UV,VIEW_MATRIX,2);
	ROUGHNESS = 1.0;
}

void light() {
	float key = dot(normalize(NORMAL), LIGHT);
	float band = smoothstep(-0.16,-0.02,key);
	vec3 value = skin ? skin_light(key) : mix(vec3(0.34,0.36,0.45),vec3(0.88),band);
	if (nape) value=mix(throat_light(dot(throat_direction,LIGHT)),value,smoothstep(.038,.073,head_position.y));
	if (hair) {
		value += vec3(0.11,0.10,0.09) * smoothstep(0.64,0.77,key);
	}
	DIFFUSE_LIGHT += ATTENUATION * LIGHT_COLOR * value / PI;
}

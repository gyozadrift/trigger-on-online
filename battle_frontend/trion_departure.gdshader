// GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
shader_type spatial;
render_mode unshaded, cull_disabled;
#include "res://battle_frontend/trion_cut.gdshaderinc"
#include "res://battle_frontend/headwear_fit.gdshaderinc"

uniform float ground;
uniform float progress;
uniform vec4 team_color : source_color;
uniform vec4 lost_limbs = vec4(0.0);
uniform int kit_piece = -1;
uniform bool hooded_hair = false;
uniform sampler2D cutout : hint_default_white, repeat_disable, filter_linear_mipmap;
varying vec3 world;
varying vec3 kit_vertex;
varying vec3 head_vertex;

void vertex() {
	head_vertex = VERTEX;
	if ((headwear>0 || comms>0) && !hooded_hair) { VERTEX = tucked_hair(VERTEX); }
	world = (MODEL_MATRIX * vec4(VERTEX,1.0)).xyz;
	kit_vertex = vec3(UV2,COLOR.g);
}

void fragment() {
	if (hooded_hair && (head_vertex.z>-0.056 || abs(head_vertex.x)>0.098 || head_vertex.y>0.212 || head_vertex.y<0.039)) { discard; }
	if (texture(cutout, UV).a < 0.18 || trion_edge(kit_vertex.xy,kit_vertex.z,kit_piece,lost_limbs)<0.0) {
		discard;
	}
	vec3 tile = floor(world * vec3(24.0, 38.0, 24.0));
	float variation = fract(sin(dot(tile,vec3(13.7,41.3,22.9))) * 4375.31);
	float front = (world.y-ground) * 0.48 + variation * 0.15 - progress * 1.35;
	if (front < 0.0) {
		discard;
	}
	float edge = 1.0 - smoothstep(0.01,0.12,front);
	float facing = abs(dot(normalize(NORMAL),normalize(VIEW)));
	vec3 body = mix(team_color.rgb * 0.45,team_color.rgb,1.0-facing);
	ALBEDO = mix(body,vec3(0.91,1.0,1.0),max(edge,1.0-smoothstep(0.0,0.16,progress)));
}

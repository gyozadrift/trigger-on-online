// GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
shader_type canvas_item;
render_mode unshaded, blend_premul_alpha;

uniform bool black_cube = false;
uniform float elapsed = 0.0;

// The projection of a cube is bounded by three pairs of parallel edges.
float outside_edge(vec2 p, vec2 axis, vec2 b, vec2 c, float h) {
	vec2 n = vec2(-axis.y, axis.x) / max(length(axis), 0.0001);
	return abs(dot(p,n)) - h * (abs(dot(b,n)) + abs(dot(c,n)));
}

// Measure to the ends of each visible outline segment so the halo curves around corners.
float edge_distance(vec2 p, vec2 axis, vec2 b, vec2 c, float h) {
	vec2 n = vec2(-axis.y,axis.x);
	vec2 center = h * (sign(dot(n,b))*b + sign(dot(n,c))*c);
	vec2 half_edge = axis*h;
	vec2 a = p - center, other = p + center;
	float k = max(dot(half_edge,half_edge),0.000001);
	a -= half_edge * clamp(dot(a,half_edge)/k,-1.0,1.0);
	other -= half_edge * clamp(dot(other,half_edge)/k,-1.0,1.0);
	return min(length(a),length(other));
}

void fragment() {
	float turn = elapsed * 1.25 + 0.63;
	float tilt = 0.38 + 0.07 * sin(elapsed * 0.85 + 0.4);
	float s = sin(turn), c = cos(turn), st = sin(tilt), ct = cos(tilt);
	vec3 x = vec3(c, -s*st, s*ct);
	vec3 y = vec3(0.0, ct, st);
	vec3 z = vec3(-s, -c*st, c*ct);
	vec2 p = vec2(UV.x - 0.5, 0.5 - UV.y) * 2.0;
	p.y -= 0.012 * sin(0.85 * elapsed);
	float h = 0.372;
	float hull = max(max(outside_edge(p,x.xy,y.xy,z.xy,h),
	                     outside_edge(p,y.xy,x.xy,z.xy,h)),outside_edge(p,z.xy,x.xy,y.xy,h));
	float aa = max(fwidth(hull), 0.002);
	float solid = 1.0 - smoothstep(-aa*0.6, aa*0.6, hull);

	vec3 depth = vec3(x.z,y.z,z.z);
	vec3 projected = vec3(dot(p,x.xy), dot(p,y.xy), dot(p,z.xy));
	vec3 sign_normal = mix(vec3(-1.0),vec3(1.0),step(vec3(0.0),depth));
	vec3 plane = (vec3(h) - sign_normal * projected) / max(abs(depth),vec3(0.00001));
	float front = min(plane.x,min(plane.y,plane.z));
	vec3 normal;
	if (front == plane.y) {
		normal = y * sign_normal.y;
	} else if (front == plane.x) {
		normal = x * sign_normal.x;
	} else {
		normal = z * sign_normal.z;
	}
	vec3 local = abs(projected + front*depth);
	float second_axis = max(min(local.x,local.y), min(max(local.x,local.y),local.z));
	float crease = 1.0 - smoothstep(0.0,0.011,h-second_axis);
	float light = clamp(dot(normal,normalize(vec3(-0.64,0.80,0.30)))*0.55+0.5,0.0,1.0);
	vec3 face = mix(vec3(0.88,0.79,0.70),vec3(1.0,0.992,0.953),light);
	vec3 rim = vec3(1.0,0.956,0.872);
	vec3 aura = vec3(1.0,0.85,0.67);
	float glow = 0.49;
	if (black_cube) {
		face = mix(vec3(0.027,0.027,0.042),vec3(0.145,0.101,0.121),light);
		rim = vec3(0.84,0.55,0.60);
		aura = vec3(0.89,0.48,0.54);
		glow = 0.40;
	}
	// Both appearances share the pearlescent first frame baked into the native splash.
	float reveal = smoothstep(0.0,0.20,elapsed);
	vec3 pearl = mix(vec3(0.43,0.54,0.64),vec3(0.87,0.90,0.92),light);
	face = mix(pearl,face,reveal);
	rim = mix(vec3(0.85,0.91,0.96),rim,reveal);
	aura = mix(vec3(0.64,0.79,0.90),aura,reveal);
	glow = mix(0.42,glow,reveal);
	face = mix(face,rim,mix(0.24,black_cube ? 0.19 : 0.29,reveal)*crease);
	float edge = 1.0-smoothstep(0.0,mix(0.018,black_cube ? 0.021 : 0.015,reveal),abs(hull));
	face = mix(face,rim,edge*mix(0.78,black_cube ? 0.83 : 0.73,reveal));
	float d = hull <= 0.0 ? 0.0 : min(min(edge_distance(p,x.xy,y.xy,z.xy,h),
		edge_distance(p,y.xy,x.xy,z.xy,h)),edge_distance(p,z.xy,x.xy,y.xy,h));
	float halo = glow*(0.56*exp(-d*31.0) + 0.35*exp(-d*9.0) + 0.09*exp(-d*4.5));
	halo *= 1.0 - smoothstep(0.82,1.0,max(abs(p.x),abs(p.y)));
	COLOR = vec4(face*solid + aura*halo*(1.0-solid), solid + halo*(1.0-solid));
}

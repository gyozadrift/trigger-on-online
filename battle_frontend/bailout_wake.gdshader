// GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;

uniform float front = 0.0;

void vertex() {
	float behind = max(0.0,front-UV.y);
	float taper = 1.0-smoothstep(0.01,0.42,behind);
	VERTEX -= NORMAL*(1.0-taper)*(0.043+0.10*UV.y)*0.85;
	if (PROJECTION_MATRIX[3][3]>0.5) { VERTEX += NORMAL*(0.58*taper); }
}

void fragment() {
	float behind = front-UV.y;
	float tail = mix(0.15,0.48,front);
	if (behind<0.0 || behind>tail) { discard; }
	float edge = abs(dot(normalize(NORMAL),normalize(VIEW)));
	float strength = smoothstep(0.0,0.8,edge)*(1.0-smoothstep(0.02,tail,behind));
	ALBEDO = mix(vec3(1.0,0.42,0.10),vec3(1.0,0.97,0.81),sqrt(strength));
	ALPHA = (0.36+0.63*strength)*(1.0-smoothstep(tail*0.55,tail,behind))*(1.0-smoothstep(0.88,1.0,front));
}

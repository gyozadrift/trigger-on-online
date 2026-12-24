// GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

// A camera-facing stroke, an impact flare, an arc along the blade, or a launch seal.
uniform int shape = 0;
uniform vec4 tint : source_color;
uniform float progress = 0.0;
uniform vec2 ends = vec2(0.0,1.0);
uniform float seed = 0.0;

float edge(float distance_to_edge) {
	return 1.0-smoothstep(-max(fwidth(distance_to_edge),0.0007),max(fwidth(distance_to_edge),0.0007),distance_to_edge);
}

void fragment() {
	vec2 p = UV*2.0-1.0;
	float t = clamp(progress,0.0,1.0);
	vec3 hue = tint.rgb;
	vec3 pearl = mix(hue,vec3(1.0),0.84);
	vec3 ink = mix(vec3(0.018,0.048,0.068),hue,0.17);
	vec3 fringe = mix(hue*0.53,hue,0.17);
	vec3 color = hue;
	float alpha = 0.0;
	if (shape==0 || shape==1) {
		// UV.x follows distance along the entire shot, including Viper's corners.
		float u = mix(ends.x,ends.y,UV.x);
		float w = (shape==1 ? 0.21 : 0.09) + u*(shape==1 ? 0.37 : 0.58);
		w *= 1.0-0.98*smoothstep(0.88,1.0,u);
		float d = abs(p.y)/w;
		float envelope = smoothstep(0.0,0.21,u);
		float body = edge(d - 0.73);
		float core = edge(d - (0.25 + 0.19*u));
		float aura = exp(-1.6*d*d);
		color = mix(mix(fringe,hue,body),pearl,core);
		alpha = max(aura*0.41,edge(d-0.85)*0.94)*envelope;
		if (shape==1) { alpha *= 1.0-smoothstep(0.0,1.0,t); }
	} else if (shape==2) {
		// A taut Spider filament catches light in short traveling bands.
		float d = abs(p.y);
		float u = mix(ends.x,ends.y,UV.x);
		float glint = pow(max(0.0,cos((u*2.3-progress*0.85)*6.283185)),10.0);
		color = mix(ink,mix(hue,pearl,0.40+0.60*glint),edge(d-0.55));
		alpha = edge(d-0.85)*(0.94+0.06*glint);
	} else if (shape==3) {
		// Pointed animation-cel star. The long rays clear first, then small chips.
		float angle = atan(p.y,p.x)+seed;
		float r = length(p);
		float rays = pow(max(0.0,cos(angle*5.0+0.68*sin(angle*2.0))),7.0);
		float short_rays = pow(max(0.0,cos(angle*7.0-1.15)),12.0)*0.43;
		float span = (0.17+max(rays*(0.63+0.17*cos(angle)),short_rays))*(1.0-0.61*t);
		float outline = edge(r-span);
		float light = edge(r-span*0.77);
		float hot = edge(r-span*0.47);
		float haze = exp(-r*r*13.0)*(1.0-t);
		color = mix(mix(fringe,hue,light),pearl,hot);
		alpha = max(outline*(1.0-t*t),haze*0.50);
	} else if (shape==4) {
		// Phase sweeps along the curved mesh. Broad translucent body, fine cutting edge.
		float visible = smoothstep(0.0,0.52,UV.x);
		float w = 0.10+0.90*pow(UV.x,0.69);
		float radial = (1.0-UV.y)/max(w,0.001);
		float inner = edge(radial-1.0);
		float lip = edge(radial-0.16);
		float white = edge(radial-0.054);
		float strand = edge(abs(radial-0.58)-0.033)*smoothstep(0.23,0.56,UV.x);
		color = mix(mix(hue,pearl,lip),vec3(1.0),white);
		alpha = visible*inner*(0.15+0.52*lip+0.24*strand)*(1.0-smoothstep(0.82,1.0,t));
	} else if (shape==5) {
		// A springboard assembled from four cut corners and a pair of launch chevrons.
		vec2 q = abs(p);
		float d = max(max(q.x,q.y), (q.x+q.y-0.39)*0.708);
		float rim = edge(abs(d-0.84)-0.032);
		float bevel = edge(abs(d-0.74)-0.015);
		float core = edge(d-0.84);
		float dash = edge(abs(p.y+(0.20-abs(p.x)*0.62))-0.037)*edge(q.x-0.42);
		dash += edge(abs(p.y+(0.43-abs(p.x)*0.62))-0.017)*edge(q.x-0.28);
		float wave = edge(abs(d-(0.25+0.63*t))-0.029);
		color = mix(mix(ink,hue,edge(d-0.80)),pearl,clamp(rim+dash+0.35*wave,0.0,1.0));
		alpha = (rim*0.97+bevel*0.68+core*(0.24+0.62*dash+0.27*wave))*(1.0-smoothstep(0.64,1.0,t));
	} else if (shape==6) {
		// A fine partial ring expanding away from a shield intercept.
		float r = length(p);
		float wave = 0.16+0.67*t;
		float line = edge(abs(r-wave)-0.034*(1.0-t));
		float arc = smoothstep(-0.66,-0.08,cos(atan(p.y,p.x)*3.0+seed));
		alpha = line*(0.36+0.64*arc)*(1.0-t);
		color = pearl;
	} else if (shape==7) {
		float r = abs(p.x)+abs(p.y);
		float outer = edge(r-0.94);
		float core = edge(r-0.58);
		color = mix(fringe,mix(hue,pearl,UV.x*0.85),core);
		alpha = outer*(1.0-smoothstep(0.48,1.0,t));
	} else if (shape==8) {
		float r = length(p);
		float core = edge(r-0.43);
		color = mix(hue,pearl,core);
		alpha = max(core,exp(-r*r*4.7)*0.77);
	} else if (shape==9) {
		float r = length(p);
		float core = edge(abs(p.x)+abs(p.y)-0.37);
		float socket = edge(abs(r-0.70)-0.085)*smoothstep(0.12,0.46,abs(p.x));
		color = mix(hue,pearl,core);
		alpha = max(core,max(0.89*socket,exp(-r*r*6.5)*0.52));
	} else if (shape==10) {
		float u = mix(ends.x,ends.y,UV.x);
		float w = 0.09+0.37*sin(3.14159*u);
		float d = abs(p.y)/w;
		color = mix(hue,pearl,edge(d-0.39));
		alpha = edge(d-1.0)*smoothstep(0.0,0.16,u)*(0.71-0.23*u);
	} else if (shape==11) {
		float w = mix(0.88,0.16,smoothstep(0.70,1.0,UV.x));
		float d = abs(p.y)/w;
		color = mix(vec3(0.045,0.085,0.13),vec3(0.89,0.96,1.0),edge(d-0.55));
		alpha = edge(d-0.98)*smoothstep(0.0,0.09,UV.x);
	} else if (shape==12) {
		// An ink rim keeps the guided curve legible over sunlit pavement.
		float u = mix(ends.x,ends.y,UV.x);
		float w = mix(0.27,0.82,u)*(1.0-0.72*smoothstep(0.93,1.0,u));
		float d = abs(p.y)/w;
		color = mix(mix(ink,hue,edge(d-0.60)),pearl,edge(d-0.22));
		alpha = edge(d-1.0)*smoothstep(0.0,0.18,u);
	} else if (shape==13) {
		// A compact trion core fragments into a lobed, ink-edged cloud.
		float angle = atan(p.y,p.x)+seed;
		float r = length(p);
		float contour = 0.76+0.12*sin(5.0*angle+2.0*t)+0.054*cos(9.0*angle-4.0*t)+0.019*sin(13.0*angle);
		float d = r/max(0.01,contour);
		float rim = edge(d-1.0);
		float hot = edge(d-(0.73-0.34*t));
		float core = edge(d-(0.46-0.37*t+0.06*cos(4.0*angle)));
		vec3 smoke = mix(vec3(0.12,0.17,0.23),vec3(0.44,0.42,0.40),0.45+0.25*sin(angle)+0.14*cos(3.0*angle));
		float folds = 0.5+0.5*cos(4.0*angle+7.0*d-4.0*t);
		vec3 flame = mix(vec3(0.90,0.26,0.065),vec3(1.0,0.68,0.24),0.42+0.35*folds);
		color = mix(mix(smoke,mix(hue,flame,0.86),hot),vec3(1.0,0.93,0.72),core);
		alpha = rim*(1.0-smoothstep(0.40,1.0,t));
	} else if (shape==15) {
		// A solid ivory cutting edge cools to amber along the inside of the crescent.
		float lip = smoothstep(0.0,0.30,UV.y);
		color = mix(vec3(1.0,0.84,0.58),vec3(1.0,0.99,0.92),lip);
		float fade = 1.0-smoothstep(0.38+0.16*UV.x,1.0,t);
		alpha = (0.68+0.26*lip)*fade;
	} else if (shape==17) {
		// The bright horizontal flare and amber rim stay legible on pale façades.
		vec2 q = abs(p)/(1.0-0.65*t);
		float star = min(q.x+5.0*q.y,q.y+4.2*q.x);
		float radius = length(q);
		float contour = min(star,radius/0.39);
		color = mix(vec3(0.52,0.19,0.045),hue,edge(contour-0.86));
		color = mix(color,vec3(1.0,0.98,0.85),edge(contour-0.59));
		alpha = max(edge(contour-0.98),0.30*exp(-4.8*radius*radius))*(1.0-smoothstep(0.28,1.0,t));
	} else if (shape==18) {
		// Contrasting facets keep the pad's launch tip legible against both a
		// dark roof and a bright wall, including views straight down the axis.
		float facet = abs(dot(normalize(NORMAL),vec3(-0.36,0.80,0.48)));
		color = mix(mix(ink,hue,0.42),pearl,smoothstep(0.26,0.82,facet));
		alpha = 0.96;
	}
	ALBEDO = color;
	ALPHA = clamp(alpha,0.0,1.0);
}

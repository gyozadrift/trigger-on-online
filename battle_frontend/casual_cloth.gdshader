// GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
shader_type spatial;
render_mode cull_disabled, specular_disabled;
#include "res://battle_frontend/neck_skin.gdshaderinc"

uniform vec4 outer : source_color;
uniform vec4 inner : source_color;
uniform vec4 bottom : source_color;
uniform vec4 trim : source_color;
uniform vec4 leather : source_color;
uniform vec4 hosiery : source_color = vec4(0.36,0.335,0.365,1.0);
uniform vec4 complexion : source_color = vec4(1.0);
uniform sampler2D weave : source_color, filter_linear_mipmap_anisotropic,repeat_disable;
uniform int look;
uniform int piece;
uniform int shoe;
varying vec3 rest;
varying float arm;
varying float ankle;
varying vec3 patch_color;

void vertex() {
	rest = vec3(UV2,COLOR.r*0.6-0.3);
	if (piece==0) {
		throat_position = (mesh_to_chin*vec4(VERTEX,1.)).xyz;
		NORMAL=normalize(transpose(mat3(mesh_to_chin))*neck_section_normal(throat_position));
	}
	arm = smoothstep(0.23,0.76,COLOR.g);
	ankle = COLOR.b;
	patch_color = COLOR.rgb;
}

float stripe(float d,float width) {
	return 1.0-smoothstep(width,width+max(fwidth(d),0.001),abs(d));
}
float cord(float p,float period,float width) {
	float dist = abs(fract(p/period+0.5)-0.5)*period;
	return 1.0-smoothstep(width,width+max(fwidth(p),0.001),dist);
}
float spot(vec2 p,vec2 center,float radius) {
	float d = length(p-center);
	return 1.0-smoothstep(radius,radius+max(fwidth(d),0.001),d);
}
float stitch(vec2 p,vec2 a,vec2 b,float width) {
	vec2 delta = b-a;
	return stripe(length(p-a-delta*clamp(dot(p-a,delta)/dot(delta,delta),0.0,1.0)),width);
}
float buttons(vec2 p,float column,float high,float low,float spacing,float radius) {
	float y = high-floor((high-p.y)/spacing+0.5)*spacing;
	return spot(p,vec2(column,y),radius)*step(low,y)*step(y,high);
}
float window_check(vec2 p) {
	return max(cord(p.x,0.070,0.003),cord(p.y,0.068,0.003))*0.54
		+max(cord(p.x+0.009,0.070,0.001),cord(p.y+0.009,0.068,0.001))*0.23;
}

// Distance inside the cut edge of the outer pattern. Its opening exposes
// a second skinned garment, with its own hem, material and sleeve diameter.
float opening(vec3 p) {
	float x = abs(p.x);
	float y = p.y;
	float neck = max(0.0,(y-1.405)*0.9);
	if (look==0) return 0.028+max(y-1.23,0.0)*0.31-x;
	if (look==1) return max(0.007,(y-1.14)*0.32)-x;
	if (look==3 || look==16) return max(0.0,(y-1.225)*0.40)-x;
	if (look==4 || look==10) return (look==4 ? max(0.006,(y-1.07)*0.25) : 0.048+max(y-1.19,0.0)*0.20)-x;
	if (look==6 || look==7) return max(0.0,(y-1.16)*0.39)-x;
	if (look==12) return max(0.012,(y-1.085)*0.21)-x;
	if (look==13) return max(0.0,(y-1.26)*0.28)-abs(p.x+0.015);
	if (look==14 || look==15) return 0.042+max(0.0,y-1.22)*0.20-x;
	if (look==17 || look==19) return max(0.0,(y-1.19)*0.36)-x;
	if (look==20) return max(0.0,(y-1.245)*0.33)-x;
	if (look==21) {
		float front_edge = max(0.0,(y-1.217)*.40);
		return front_edge*(1.0-smoothstep(-.052,.003,p.z))-x;
	}
	return neck-x;
}

vec3 upper_fabric(vec3 p) {
	float x = abs(p.x);
	float y = p.y;
	float front = (1.0-smoothstep(-0.048,-0.014,p.z))*(1.0-arm);
	float cuff = arm*(1.0-smoothstep(0.936,0.973,y));
	float hem = (1.0-arm)*(1.0-smoothstep(0.89,0.906,y));
	float chest = 1.0-arm;
	vec3 base = outer.rgb;
	vec3 facing = inner.rgb;
	vec3 hardware = trim.rgb;
	float open_front = 0.0;
	float edge = 0.0;
	float buttons_mask = 0.0;
	if (look==0) { // Half-open city blouson, ribbed wrist and side welt.
		edge = 0.018+max(0.0,y-1.21)*0.42;
		open_front = front;
		base = mix(base,outer.rgb*0.64,max(cuff,hem));
		base = mix(base,trim.rgb*0.65,front*stitch(vec2(x,y),vec2(0.067,0.968),vec2(0.124,1.034),0.003));
	} else if (look==1) { // Sleeveless side-split tunic over a chalk rollneck.
		base = mix(base,inner.rgb,arm);
		edge = max((y-1.19)*0.41,0.0);
		open_front = front;
		base = mix(base,trim.rgb,front*stripe(x-0.095,0.003)*smoothstep(1.0,1.13,y));
	} else if (look==2) { // Three-colour rugby bands and a white turnover collar.
		float band = mod(y-0.87,0.145);
		base = mix(base,inner.rgb,step(0.059,band)*step(band,0.092));
		base = mix(base,trim.rgb,step(0.103,band)*step(band,0.114));
		base = mix(base,inner.rgb,max(cuff,front*smoothstep(1.347+x*0.29,1.358+x*0.29,y)));
		buttons_mask = buttons(p.xy,0.0,1.34,1.235,0.037,0.004)*front;
	} else if (look==3) { // Checked slipover over a long white blouse.
		float horizontal = step(0.51,fract(y/0.070));
		float vertical = step(0.51,fract(p.x/0.076));
		base = mix(outer.rgb,trim.rgb,(horizontal+vertical)*0.245);
		base = mix(base,inner.rgb,0.35*max(cord(p.x,0.076,0.003),cord(y,0.070,0.003)));
		base = mix(base,inner.rgb,max(arm,(1.0-smoothstep(0.935,0.946,y))*chest));
		edge = max((y-1.24)*0.5,0.0);
		open_front = front;
	} else if (look==4 || look==10) { // Honey cable cardigan or a long shawl cardigan.
		float cable = max(stripe(x-0.096-0.0035*sin(y*94.0),0.002),stripe(x-0.096+0.0035*sin(y*94.0),0.002));
		base *= look==4 ? 0.975+0.12*cable*front : 0.975+0.025*cord(p.x,0.014,0.002);
		base *= 1.0-(0.11-0.08*cord(p.x,0.011,0.002))*max(hem,cuff);
		edge = look==4 ? max(0.006,(y-1.05)*0.28) : 0.052+max(y-1.18,0.0)*0.26;
		open_front = front;
		base = mix(base,outer.rgb*0.70,front*stripe(x-edge-0.014,0.011));
		buttons_mask = buttons(p.xy,look==4 ? 0.015 : 0.079,1.13,0.90,0.076,0.009)*front;
	} else if (look==5) { // Broad sailor collar, double piping and tied bow.
		float collar = y-(1.19+1.06*x);
		base = mix(base,inner.rgb,front*smoothstep(-0.005,0.002,collar));
		base = mix(base,trim.rgb,front*(stripe(collar-0.011,0.003)+stripe(collar-0.025,0.002)));
		float bow = step(x,0.057)*step(abs(y-1.226),0.008+x*0.39);
		base = mix(base,trim.rgb,front*bow);
		base = mix(base,inner.rgb,max(cuff,hem));
	} else if (look==6 || look==7) { // Offset zipped leather, triangular lapels and hardware.
		float zip_x = 0.045-(y-1.12)*0.26;
		edge = max(0.0,(y-1.14)*0.43);
		open_front = front;
		base = mix(base,trim.rgb,front*stripe(p.x-zip_x,0.004)*step(y,1.27));
		base = mix(base,outer.rgb*1.6,front*step(x,0.113)*step(1.18+x*0.9,y)*step(y,1.405-x*0.37));
		buttons_mask = front*(spot(p.xy,vec2(-0.09,1.30),0.008)+spot(p.xy,vec2(0.081,1.295),0.008));
		base = mix(base,trim.rgb*0.83,front*stitch(vec2(x,y),vec2(0.075,1.01),vec2(0.117,1.05),0.0035));
		base = mix(base,outer.rgb*0.55,hem);
	} else if (look==8 || look==9) { // Track-jacket chevron or colour-block running shell.
		float seam = y-(look==8 ? 1.22+0.45*x : 1.17+0.75*p.x);
		base = mix(base,look==8 ? outer.rgb*0.66 : inner.rgb,smoothstep(-0.004,0.004,seam));
		base = mix(base,trim.rgb,stripe(seam,look==8 ? 0.004 : 0.006));
		base = mix(base,trim.rgb,arm*stripe(p.z+0.032,0.004));
		base = mix(base,outer.rgb*0.47,max(cuff,hem));
		base = mix(base,inner.rgb*0.82,front*stripe(p.x,0.0035));
	} else if (look==11) { // Roomy duffle, dark throat and three horn toggles.
		edge = 0.008+max(y-1.32,0.0)*0.40;
		open_front = front;
		for(int i=0;i<3;i++){
			float h = 1.285-float(i)*0.092;
			base = mix(base,outer.rgb*0.42,front*stripe(y-h,0.005)*step(x,0.058));
			base = mix(base,trim.rgb,front*stitch(p.xy,vec2(-0.014,h-0.005),vec2(0.022,h+0.005),0.008));
		}
	} else if (look==12 || look==13 || look==19) { // Notched wool lapels, wrap/belt or brass double-breasted buttons.
		edge = max(0.001,(y-(look==12 ? 1.055 : 1.14))*0.31);
		open_front = front;
		float lapel = smoothstep(0.002,0.007,x-edge)*(1.0-smoothstep(0.028,0.035,x-edge));
		base = mix(base,outer.rgb*1.32,front*lapel*smoothstep(1.05,1.13,y));
		if (look==13) {
			base = mix(base,trim.rgb,front*stripe(y-1.045-0.07*p.x,0.023));
			base = mix(base,outer.rgb*0.75,front*stitch(p.xy,vec2(0.063,1.048),vec2(0.091,0.945),0.014));
		} else {
			buttons_mask = buttons(vec2(x,y),0.065,1.18,0.90,0.09,look==19 ? 0.010 : 0.006)*front;
		}
	} else if (look==14 || look==15) { // Unbuttoned short-sleeve camp shirt or washed denim chore coat.
		edge = 0.043+max(0.0,y-1.20)*0.30;
		open_front = front;
		if (look==14) {
			base *= 0.92+0.12*cord(p.x,0.043,0.002);
			base = mix(base,inner.rgb,arm*(1.0-smoothstep(1.13,1.15,y)));
		} else {
			facing = mix(inner.rgb,trim.rgb*0.55,cord(y,0.046,0.005));
			float pocket = step(abs(x-0.087),0.031)*step(abs(y-1.21),0.038);
			base = mix(base,outer.rgb*0.73,front*pocket);
		}
		buttons_mask = buttons(p.xy,0.065,1.22,0.90,0.079,0.0055)*front;
	} else if (look==16 || look==17) { // Argyle waistcoat over an Oxford or button cardigan with a neck ribbon.
		edge = max(0.0,(y-(look==16 ? 1.20 : 1.18))*0.34);
		open_front = front;
		if (look==16) {
			vec2 diamond = abs(fract(vec2(p.x/0.105,y/0.092))-0.5);
			float motif = 1.0-smoothstep(0.45,0.49,diamond.x+diamond.y);
			base = mix(base,trim.rgb,0.44*motif);
			base = mix(base,inner.rgb*0.87,0.42*stripe(diamond.x+diamond.y-0.52,0.025));
			base = mix(base,inner.rgb,arm);
		} else {
			edge = max(edge,0.007);
			buttons_mask = front*buttons(p.xy,0.014,1.17,0.88,0.066,0.006);
			facing = mix(facing,trim.rgb*0.5,step(x,0.048)*step(abs(y-1.326),0.004+0.3*x));
		}
	} else if (look==20 || look==21) { // Border desk jacket, shirt front and twin gold sleeve tape.
		float outside = smoothstep(0.16,0.20,x);
		float bands = max(stripe(p.z+0.021,0.004),stripe(p.z+0.008,0.0018));
		base = mix(base,trim.rgb,arm*outside*bands);
		base = mix(base,trim.rgb,front*stripe(p.x,0.0027)*step(y,look==21 ? 1.220 : 1.247));
		float waist_dart = stitch(vec2(x,y),vec2(.125,1.212),vec2(.095,1.061),.0016);
		float welt = stitch(vec2(x,y),vec2(.062,1.030),vec2(.125,1.050),.0028);
		if (look==21) {
			float seam_y = 1.065+.015*smoothstep(.015,.15,x);
			base *= 1.0-(1.0-arm)*.18*stripe(y-seam_y,.0013);
			base *= 1.0-front*.095*waist_dart*smoothstep(seam_y,seam_y+.01,y);
		} else {
			base *= 1.0-front*(.16*waist_dart+.31*welt);
		}
		base *= 1.0-.08*cuff;
		float cuff_edge = look==21 ? .880 : .901;
		base = mix(base,inner.rgb,arm*(1.0-smoothstep(cuff_edge,cuff_edge+.003,y)));
	} else { // Grain-leather varsity sleeves, chenille lightning patch, knit stripes.
		base = mix(base,inner.rgb,arm);
		base = mix(base,outer.rgb*0.54,max(cuff,hem));
		base = mix(base,trim.rgb,(arm*stripe(y-0.941,0.004)+chest*stripe(y-0.881,0.005)));
		float bolt = stitch(p.xy,vec2(0.085,1.294),vec2(0.058,1.247),0.009)+stitch(p.xy,vec2(0.058,1.247),vec2(0.085,1.253),0.007)+stitch(p.xy,vec2(0.085,1.253),vec2(0.063,1.215),0.008);
		base = mix(base,trim.rgb,front*min(bolt,1.0));
		buttons_mask = front*buttons(p.xy,0.0,1.34,0.90,0.08,0.006);
	}
	// Soft shadow where the folded facing turns back at the opening.
	float gap = opening(p);
	base *= 1.0-0.24*front*stripe(gap+0.004,0.004);
	base = mix(base,facing,open_front*front*stripe(gap+0.011,0.0015)*0.22);
	base = mix(base,hardware,min(buttons_mask,1.0));
	return base;
}

void fragment(){
	vec3 p = rest;
	vec3 base = bottom.rgb;
	vec4 textile = texture(weave,UV);
	if (piece<4 && textile.a<0.18) discard;
	float value = dot(textile.rgb,vec3(0.22,0.65,0.13));
	if (piece==0) {
		NORMAL=normalize(mat3(VIEW_MATRIX)*MODEL_NORMAL_MATRIX*transpose(mat3(mesh_to_chin))*neck_section_normal(throat_position));
		throat_direction=NORMAL;
		base = mix(inner.rgb,neck_pigment(textile.rgb,complexion.rgb,throat_position),smoothstep(1.395,1.411,p.y));
	} else if (piece==1) {
		if ((look==12 || look==13) && arm<0.45 && ankle+0.55<0.998) discard;
		if (arm<0.60 && (look==21 || p.z<-0.024) && opening(p)>0.0) discard;
		if ((look==1 || look==3 || look==16) && arm>0.47 && p.y<1.342) discard;
		if (look==14 && arm>0.6 && p.y<1.143) discard;
		float underarm = arm*(1.0-smoothstep(0.11,0.205,abs(p.x)))*smoothstep(1.004,1.23,p.y);
		float fold = 0.10*underarm+0.065*arm*stripe(p.y-1.116-0.27*p.z,0.010);
		float weave_light = 0.68+0.44*sqrt(max(0.0,value))-fold;
		if (look==20 || look==21) weave_light = .87+.18*sqrt(max(0.,value))-.42*fold;
		base = upper_fabric(p)*weave_light;
	} else if (piece==2) {
		bool skirt = look==3 || look==5 || look==7 || look==13 || look==17 || look==21;
		if (skirt || look==9) discard;
		if (look==20 && ankle>.5) discard;
		if (look==8) base = mix(base,trim.rgb,stripe(p.z+0.019,0.005)*step(0.095,abs(p.x)));
		if (look==19) base = mix(base,trim.rgb,window_check(p.xy)*0.60);
		if (look==10) base *= 0.95+0.08*cord(p.x,0.013,0.002);
		if (shoe==3 && p.y<0.152) discard;
		if (shoe!=3) base = mix(base,bottom.rgb*0.84,ankle);
		float side = smoothstep(0.023,0.073,abs(abs(p.x)-0.093));
		float crease = abs(abs(p.x)-0.093-0.018*sin(6.0*p.y));
		float drape = (1.0-smoothstep(-0.06,0.0,p.z))*smoothstep(0.14,0.27,p.y)*(1.0-smoothstep(0.79,0.85,p.y));
		if (look==20) {
			float ridge = abs(p.x)-.093;
			base *= .90+.15*sqrt(max(0.,value))-side*.075
				+drape*(.10*stripe(ridge-.003,.005)-.09*stripe(ridge+.006,.0035));
		} else {
			base *= 0.77+0.39*sqrt(max(0.0,value))-side*0.105+0.074*stripe(crease,0.006)*drape;
		}
	} else if(piece==4) { // Skirts have their own pleated geometry and circumferential cloth UVs.
		base = look==12 || look==13 ? outer.rgb : bottom.rgb;
		if (look==17) base = mix(base,trim.rgb,window_check(UV*vec2(1.18,0.43))*0.77);
		if (look==3) base = mix(base,inner.rgb,0.72*stripe(UV.y-0.92,0.012));
		if (look==5) base = mix(base,outer.rgb,0.30*stripe(UV.y-0.94,0.010));
		if (look==7) base = mix(base,leather.rgb*0.65,0.80*cord(UV.x,1.0/12.0,0.004));
		if (look==21) {
			float side_seam = stripe(abs(UV.x-.5)-.25,.001);
			float back_vent = stripe(UV.x-.50,.0015)*smoothstep(.66,.69,UV.y);
			base *= 1.0-.08*smoothstep(.986,1.,UV.y)-.12*side_seam-.24*back_vent;
		} else {
			base *= 0.94+0.07*cos(UV.x*87.965)*smoothstep(0.18,0.80,UV.y);
		}
		if (look==13) {
			base *= 0.73+0.27*smoothstep(0.0,0.022,UV.x);
			base = mix(base,trim.rgb,0.55*stripe(UV.x-0.010,0.002));
		}
	} else if(piece==5) {
		base = patch_color;
	} else if(piece==7) {
		// Under a closed sleeve the lining ends at the armhole. Leave the
		// shirt front, collar, hem and visible blouse sleeves in the pattern.
		bool exposed_sleeve = look==1 || look==3 || look==14 || look==16;
		if (!exposed_sleeve && p.y>0.995 && p.y<1.408 && abs(p.x)>0.090 && opening(p)<-0.014) discard;
		if ((look==12 || look==13) && arm<0.45 && ankle+0.55<1.002) discard;
		base = inner.rgb*(0.69+0.29*sqrt(max(0.0,value)));
		if (look==20 || look==21) {
			// White shirt points frame the dark knot under the collar. The lower
			// blade ends inside the jacket opening like Usami's production sheet.
			vec2 shirt = vec2(abs(p.x),p.y);
			float fold = stitch(shirt,vec2(.010,1.392),vec2(.039,1.356),.0015)
				+stitch(shirt,vec2(.039,1.356),vec2(.054,1.399),.0012);
			if (look==20) base *= 1.0-.42*min(1.0,fold)*(1.0-smoothstep(-.030,.0,p.z));
			float knot = smoothstep(1.367,1.369,p.y)*(1.-smoothstep(1.389,1.391,p.y));
			float tie_width = .009+.008*smoothstep(1.368,1.388,p.y)
				+.006*(1.-smoothstep(1.282,1.365,p.y));
			if (look==21) {
				// Only the blade lies on the shirt. Its knot is folded above
				// this line between the two sewn collar points.
				tie_width = .0075+.010*(1.-smoothstep(1.282,1.387,p.y));
				knot = 0.0;
			}
			float tie = (1.-smoothstep(tie_width-.001,tie_width+.001,shirt.x))
				*smoothstep(look==21 ? 1.201 : 1.231,look==21 ? 1.211 : 1.241,p.y)*(1.-smoothstep(1.389,1.391,p.y))*
				(1.-smoothstep(-.026,-.006,p.z));
			base = mix(base,outer.rgb*(.48+.24*knot+.10*smoothstep(-.012,.006,p.x)),tie);
			if (look==21) {
				float facing_edge = .052+1.2*abs(shirt.y-1.408);
				float lapel_join = smoothstep(facing_edge,facing_edge+max(fwidth(shirt.x),.0006),shirt.x);
				base = mix(base,outer.rgb,lapel_join);
			}
		}
		if (look==15) base = mix(base,trim.rgb*0.60,cord(p.y,0.047,0.004));
		if (look==10) base *= 0.92+0.10*cord(p.x,0.015,0.0025);
		if (look==14) base = mix(base,trim.rgb,0.31*cord(p.y,0.049,0.0025));
		if (look==16 || look==17 || look==3) {
			base *= 0.89+0.11*cord(p.x,0.021,0.003);
			base = mix(base,trim.rgb*0.72,0.60*buttons(p.xy,0.0,1.37,1.20,0.043,0.004));
		}
	} else { // Hosiery and fitted running tights, UV.y is height on the leg.
		base = look==9 ? bottom.rgb : mix(vec3(0.055,0.043,0.048),bottom.rgb,0.22);
		if(look==21) base = hosiery.rgb;
		if(look==9 && UV.y>=0.641) {
			base = outer.rgb*0.62;
			base *= 0.82+0.18*smoothstep(0.641,0.657,UV.y);
			base = mix(base,trim.rgb,smoothstep(0.641,0.643,UV.y)*(1.0-smoothstep(0.645,0.647,UV.y))*0.72);
		}
		if(look==7 && UV.y<0.246) discard;
		if(look==17) base = mix(inner.rgb*0.65,base,smoothstep(0.179,0.183,UV.y));
	}
	ALBEDO = base;
	ROUGHNESS = 0.94;
}

void light() {
	float incidence = dot(normalize(NORMAL),LIGHT);
	float diffuse = smoothstep(-0.19,0.27,incidence);
	vec3 tones = mix(vec3(0.42,0.44,0.50),vec3(0.92,0.90,0.87),diffuse);
	if (piece==0) tones=throat_light(dot(throat_direction,LIGHT));
	DIFFUSE_LIGHT += ATTENUATION*LIGHT_COLOR*tones/PI;
}

// GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
shader_type spatial;
render_mode cull_disabled, specular_disabled;
#include "res://battle_frontend/trion_cut.gdshaderinc"
#include "res://battle_frontend/lead_film.gdshaderinc"
#include "res://battle_frontend/neck_skin.gdshaderinc"

uniform sampler2D weave : source_color,filter_linear_mipmap_anisotropic,repeat_disable;
uniform sampler2D panels : source_color,filter_linear_mipmap_anisotropic,repeat_disable;
uniform vec4 squad : source_color;
uniform vec4 complexion : source_color = vec4(1.0);
uniform vec4 navy : source_color = vec4(0.105,0.143,0.209,1.0);
uniform vec4 braid : source_color = vec4(0.83,0.88,0.88,1.0);
uniform int piece;
uniform int team;
uniform int jersey_number;
uniform bool border_uniform = false;
uniform vec4 lost_limbs = vec4(0.0);
varying vec3 bind_position;
varying float arm_weight;
varying float sock;

void vertex() {
	// Bind-space coordinates keep the cut and insignia attached to animated cloth.
	bind_position = vec3(UV2.x,UV2.y,COLOR.r*0.6-0.3);
	if (piece==0) {
		throat_position = (mesh_to_chin*vec4(VERTEX,1.)).xyz;
		NORMAL=normalize(transpose(mat3(mesh_to_chin))*neck_section_normal(throat_position));
	}
	arm_weight = COLOR.g;
	sock = COLOR.b;

}

float line(float distance, float width) {
	return 1.0-smoothstep(width,width+max(fwidth(distance),0.0005),abs(distance));
}

float segment(vec2 p, vec2 a, vec2 b) {
	vec2 axis = b-a;
	return length(p-a-axis*clamp(dot(p-a,axis)/dot(axis,axis),0.0,1.0));
}

#include "res://battle_frontend/squad_textiles.gdshaderinc"

void fragment() {
	vec4 sample_color = texture(weave,UV);
	float edge = trion_edge(bind_position.xy,arm_weight,piece,lost_limbs);
	if (sample_color.a < 0.18 || edge<0.0) {
		discard;
	}
	float value = dot(sample_color.rgb,vec3(0.23,0.65,0.12));
	vec3 p = bind_position;
	float x = abs(p.x);
	vec3 base;
	if (piece==0) {
		NORMAL=normalize(mat3(VIEW_MATRIX)*MODEL_NORMAL_MATRIX*transpose(mat3(mesh_to_chin))*neck_section_normal(throat_position));
		throat_direction=NORMAL;
		base = neck_pigment(sample_color.rgb,complexion.rgb,throat_position);
		base = mix(navy.rgb*0.75,base,smoothstep(1.403,1.408,p.y));
	} else if (border_uniform) {
		base = border_fabric(p,value,piece,squad.rgb,arm_weight);
	} else if (team>=4) {
		base = squad_fabric(p,value,piece,team,squad.rgb,arm_weight,sock);
	} else if (piece==1) {
		// Raglan panels meet the back yoke above the shoulder blades. A narrow
		// fitted side panel runs beneath each arm and follows the rib cage.
		float back = smoothstep(-0.008,0.040,p.z);
		float yoke = mix(1.306+0.013*cos(x*19.0),1.258+0.32*x,back);
		float team_panel = smoothstep(yoke-0.004,yoke+0.004,p.y);
		float side_panel = smoothstep(0.105,0.136,x)*(1.0-smoothstep(0.018,0.075,abs(p.z)));
		base = mix(navy.rgb,squad.rgb*0.67,side_panel);
		base = mix(base,squad.rgb,team_panel);
		float sleeve = smoothstep(0.143,0.180,x);
		float outer_arm = sleeve*smoothstep(1.025,1.17,p.y);
		base = mix(base,team==2 ? navy.rgb*1.32 : squad.rgb*0.75,outer_arm);
		float welt = line(p.y-yoke,0.0015)*(1.0-smoothstep(0.13,0.18,x));
		base = mix(base,braid.rgb,0.68*welt);
		if (team==1) {
			// A varsity warm-up with ecru sleeves, knitted waist and double cuff stripes.
			vec3 bone = vec3(0.63,0.61,0.55);
			// The inside of a bent sleeve belongs to the same fabric panel
			// as the outside. Follow the sewn sleeve mask around the arm.
			base = mix(squad.rgb*0.87,bone,smoothstep(0.14,0.75,arm_weight));
			float rib = max((1.0-smoothstep(0.895,0.910,p.y))*(1.0-sleeve),
				sleeve*(1.0-smoothstep(0.956,0.975,p.y)));
			base = mix(base,navy.rgb*0.75,rib);
			float stripes = line(p.y-0.888,0.0025)*(1.0-sleeve)
				+sleeve*(line(p.y-0.935,0.003)+line(p.y-0.950,0.003));
			base = mix(base,braid.rgb,clamp(stripes,0.0,1.0));
			base = mix(base,navy.rgb*0.7,smoothstep(1.382,1.412,p.y)*(1.0-sleeve));
			// Stitched seat numbers identify teammates from behind.
			vec2 mark = vec2(p.x-(p.y-1.23)*0.14,p.y-1.23);
			float glyph;
			if (jersey_number==1) {
				glyph = min(segment(mark,vec2(-0.019,0.027),vec2(0.004,0.045)),
					segment(mark,vec2(0.004,0.045),vec2(0.004,-0.045)));
			} else if (jersey_number==2) {
				glyph = min(segment(mark,vec2(-0.024,0.043),vec2(0.021,0.043)),
					segment(mark,vec2(0.021,0.043),vec2(0.021,0.004)));
				glyph = min(glyph,segment(mark,vec2(0.021,0.004),vec2(-0.022,-0.020)));
				glyph = min(glyph,segment(mark,vec2(-0.022,-0.020),vec2(-0.022,-0.044)));
				glyph = min(glyph,segment(mark,vec2(-0.022,-0.044),vec2(0.024,-0.044)));
			} else if (jersey_number==3) {
				glyph = segment(mark,vec2(-0.024,0.044),vec2(0.021,0.044));
				glyph = min(glyph,segment(mark,vec2(0.021,0.044),vec2(0.021,-0.044)));
				glyph = min(glyph,segment(mark,vec2(-0.014,0.0),vec2(0.021,0.0)));
				glyph = min(glyph,segment(mark,vec2(-0.024,-0.044),vec2(0.021,-0.044)));
			} else {
				glyph = segment(mark,vec2(0.015,0.044),vec2(-0.023,-0.010));
				glyph = min(glyph,segment(mark,vec2(-0.023,-0.010),vec2(0.026,-0.010)));
				glyph = min(glyph,segment(mark,vec2(0.015,0.044),vec2(0.015,-0.044)));
			}
			base = mix(base,navy.rgb*0.76,back*line(glyph,0.011));
			base = mix(base,bone,back*line(glyph,0.0073));
		} else if (team==2) {
			// A long warm-up shell with a tapered gold plastron over dark compression sleeves.
			float plastron = smoothstep(1.015+1.95*x,1.024+1.95*x,p.y)*(1.0-sleeve);
			base = mix(navy.rgb*0.93,squad.rgb,plastron);
			float piping = line(p.y-(1.015+1.95*x),0.0035)*(1.0-sleeve);
			base = mix(base,braid.rgb,0.85*piping);
			base = mix(base,squad.rgb*0.88,sleeve*line(p.y-1.13-x*0.16,0.014));
			base = mix(base,navy.rgb*0.57,1.0-smoothstep(0.89,0.91,p.y));
			float vent = line(p.y-1.290-0.36*x,0.006)+line(p.y-1.267-0.36*x,0.003);
			base = mix(base,navy.rgb*1.18,clamp(vent,0.0,1.0)*back*(1.0-smoothstep(0.046,0.060,x)));
		} else if (team==3) {
			float diagonal = p.y-(1.19+0.66*p.x);
			base = mix(navy.rgb,squad.rgb*0.90,smoothstep(-0.012,0.008,diagonal));
			base = mix(base,braid.rgb,line(diagonal+0.012,0.0035)*(1.0-sleeve));
			base = mix(base,navy.rgb*0.82,sleeve*(1.0-smoothstep(1.01,1.10,p.y)));
		}
		float front = 1.0-smoothstep(-0.064,-0.035,p.z);
		base = mix(base,navy.rgb*0.42,front*line(p.x,0.0053));
		base = mix(base,braid.rgb*0.70,front*line(p.x,0.0009));
		// A compact three-bar squad mark on the left breast.
		vec2 crest = vec2((p.x-0.083)/0.021,(p.y-1.262)/0.023);
		float badge = step(abs(crest.x),0.88)*step(abs(crest.y),0.84);
		float slash = step(0.47,fract((crest.y-crest.x*0.32+1.0)*1.65));
		base = mix(base,braid.rgb,front*badge*slash);
		float wrist = smoothstep(0.13,0.16,x)*(1.0-smoothstep(0.915,0.938,p.y));
		base = mix(base,navy.rgb*0.58,wrist);
		base *= 0.43+0.75*pow(value,0.84);
		float jacket_y = clamp((1.427-p.y)/0.561,0.065,0.989);
		float half_panel = mix(219.0,171.0,smoothstep(0.29,0.61,jacket_y)*(1.0-smoothstep(0.73,0.92,jacket_y)));
		vec2 panel_uv = vec2((mix(552.0,1218.0,back)+p.x*half_panel/0.170)/1774.0,
			(74.0+781.0*jacket_y)/887.0);
		vec4 ink = texture(panels,panel_uv);
		float teal = smoothstep(0.006,0.042,ink.g-ink.r);
		vec3 print_color = mix(ink.rgb,squad.rgb*max(ink.g,ink.b)*2.05,teal);
		float torso = (1.0-smoothstep(0.143,0.181,x))*smoothstep(0.028,0.072,abs(p.z));
		torso *= smoothstep(0.435,0.485,UV.y);
		torso *= 1.0-smoothstep(1.374,1.42,p.y);
		// Preserve the blue hoodie's printed torso. The other uniforms use
		// their own woven panels and keep the underlying garment's painted folds.
		if (team==0) {
			base = mix(base,print_color*(0.64+0.53*value),ink.a*torso*0.94);
		}
	} else if (piece==2) {
		base = navy.rgb*0.27+sample_color.rgb*vec3(0.86,1.0,1.38);
		// The source painting supplies the belt, fly, folds and back-pocket seams.
		float outseam = line(abs(p.z+0.002)-0.005,0.0023)*smoothstep(0.091,0.128,x);
		base = mix(base,squad.rgb*0.72,outseam);
		if (team==1) {
			base *= vec3(1.23,1.07,0.85);
			base = mix(base,navy.rgb*0.50,1.0-smoothstep(0.155,0.163,p.y));
		}
		base = mix(base,navy.rgb*0.54,sock);
	} else {
		base = mix(navy.rgb*0.48,navy.rgb*1.94,clamp(value*3.3,0.0,1.0));
		float sole = 1.0-smoothstep(0.021,0.024,p.y);
		base = mix(base,braid.rgb*0.70,sole);
		float heel = smoothstep(0.015,0.060,p.z)*smoothstep(0.029,0.045,p.y);
		base = mix(base,squad.rgb,0.85*heel);
		float across = abs(x-0.096);
		float lace_rows = abs(fract((-p.z-0.079+across*0.35)/0.015)-0.5);
		float laces = (1.0-smoothstep(0.08,0.20,lace_rows))*(1.0-smoothstep(0.017,0.021,across));
		laces *= smoothstep(0.052,0.062,p.y)*smoothstep(0.076,0.081,-p.z)*(1.0-smoothstep(0.133,0.139,-p.z));
		base = mix(base,braid.rgb*0.64,laces);
	}

	float seam = 1.0-smoothstep(0.002,0.010,edge);
	int part = piece>=2 ? (p.x<0.0 ? 16 : 32) : (arm_weight>0.49 ? (p.x<0.0 ? 4 : 8) : 1);
	ALBEDO = mix(lead_coated_color(base,NORMAL,UV,VIEW_MATRIX,part),vec3(0.28,0.87,0.83),seam*0.8);
	EMISSION = vec3(0.10,0.42,0.38)*seam;
	ROUGHNESS = 0.95;
}

void light() {
	float incidence = dot(normalize(NORMAL),LIGHT);
	float sun = smoothstep(-0.21,0.10,incidence);
	vec3 tones = mix(vec3(0.40,0.45,0.54),vec3(0.89,0.87,0.83),sun);
	if (piece==0) tones=throat_light(dot(throat_direction,LIGHT));
	DIFFUSE_LIGHT += tones*ATTENUATION*LIGHT_COLOR/PI;
}

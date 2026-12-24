// GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
shader_type spatial;
render_mode cull_disabled, specular_disabled;
#include "res://battle_frontend/lead_film.gdshaderinc"

uniform float build = 0.0;
uniform float crouch = 0.0;
uniform vec2 drag = vec2(0.0);
uniform vec2 rifle_side;
uniform int scabbards = 0;
uniform mat4 sheath_left;
uniform mat4 sheath_right;
uniform vec3 arm_l;
uniform vec3 arm_r;
uniform mat4 shoulder_l;
uniform mat4 shoulder_r;
uniform vec3 elbow_l;
uniform vec3 elbow_r;
uniform vec3 wrist_l;
uniform vec3 wrist_r;
uniform vec3 palm_l;
uniform vec3 palm_r;
uniform vec3 hip_l;
uniform vec3 hip_r;
uniform vec3 knee_l;
uniform vec3 knee_r;
uniform vec3 ankle_l;
uniform vec3 ankle_r;
uniform vec3 spine;
uniform vec3 chest;
uniform vec3 ribcage;
uniform float departure = -1.0;
varying float rest_height;
varying float panel_angle;
varying float fold_shadow;
varying vec3 worn_cloth;

// Project a limb onto the vertical plane facing this cloth strip. The
// sloping support lets cloth hang from a bent knee without following the
// crease underneath. Its radius encloses the whole rounded joint.
float clearance(vec3 p, vec3 a, vec3 b, vec2 normal, float radius) {
	float a_radius = dot(a.xz-p.xz,normal);
	float b_radius = dot(b.xz-p.xz,normal);
	// A free panel hangs from the elbow or knee. A symmetric falloff
	// pulls it sharply back underneath horizontal limbs like a fitted sleeve.
	vec2 dy = vec2(p.y-a.y,p.y-b.y);
	vec2 drop = max(0.22*(-dy),1.42*dy);
	float depth = max(a_radius-drop.x, b_radius-drop.y);
	if ((p.y-a.y)*(p.y-b.y)<0.0) {
		depth = max(depth,mix(a_radius,b_radius,(p.y-a.y)/(b.y-a.y)));
	}
	return max(0.0,depth+1.14*radius);
}

vec3 drape_panels(vec3 vertex, mat4 model) {
	vec3 p = vertex;
	float height = vertex.y;
	float side = smoothstep(-0.17,0.17,p.x);
	vec2 normal = normalize(p.xz-vec2(0.0,0.025));
	vec3 shoulders = (arm_l+arm_r)*0.5;
	vec2 shoulder_axis = normalize(arm_r.xz-arm_l.xz);
	vec2 back = vec2(-shoulder_axis.y,shoulder_axis.x);
	// Gather the front below the shoulder. Keeping the yoke around the
	// deltoid leaves a continuous cap while the forearm exits the slit.
	float stock_side = p.x<0.0 ? rifle_side.x : rifle_side.y;
	vec3 palm = p.x<0.0 ? palm_l : palm_r;
	float reach = smoothstep(0.24,0.47,length(palm.xz-shoulders.xz))*smoothstep(0.98,1.18,palm.y);
	float angle = atan(normal.x,normal.y);
	float gather = max(stock_side*smoothstep(1.14,1.35,height),
			reach*smoothstep(0.86,1.12,height));
	angle *= (1.0+0.11*smoothstep(0.88,1.10,height))
		*(1.0-(0.63+0.08*stock_side)*gather*(1.0-smoothstep(0.89,1.10,height)));
	// An arm swinging forward draws the front binding aside at wrist height.
	float walking = clamp(length(drag)*6.0,0.0,1.0);
	vec3 hand_wrist = vertex.x<0.0 ? wrist_l : wrist_r;
	float front_edge = smoothstep(0.48,1.65,abs(angle));
	float forward_swing = smoothstep(-0.02,0.14,dot(shoulders.xz-palm.xz,back));
	float at_wrist = 1.0-smoothstep(0.09,0.35,abs(height-hand_wrist.y));
	float stride = walking*smoothstep(0.50,0.84,normalize(model[1].xyz).y);
	angle *= 1.0-0.43*stride*forward_swing*front_edge*at_wrist;
	normal = vec2(sin(angle),cos(angle));
	p.xz = vec2(0.0,0.025)+normal*length(p.xz-vec2(0.0,0.025));
	// Part the front edges where the wearer brings a hand out to aim. The
	// forearm exits through the opening while the yoke stays on the shoulder.
	vec3 elbow = mix(elbow_l,elbow_r,side);
	vec3 wrist = mix(wrist_l,wrist_r,side);
	float opening = smoothstep(0.035,0.22,dot(elbow.xz-wrist.xz,back))*smoothstep(0.10,0.74,-normal.y);
	opening *= smoothstep(0.76,0.91,height)*(1.0-smoothstep(0.98,1.13,height));
	p.xz += vec2(sign(p.x)*0.085,0.085)*opening;
	normal = normalize(p.xz-vec2(0.0,0.025));
	float shoulder_cap = smoothstep(0.075,0.18,abs(p.x))*smoothstep(1.20,1.35,height)*(1.0-smoothstep(1.415,1.48,height));
	p.y += 0.018*shoulder_cap;
	p.xz += normal*(0.014*shoulder_cap);
	// Turn the yoke with both clavicles. In a cross-body rifle pose the
	// throwing shoulder can rotate past the center of the resting jacket.
	float yoke = smoothstep(0.72,1.30,height);
	float yaw = atan(shoulder_axis.y,shoulder_axis.x)*yoke;
	mat2 turn = mat2(vec2(cos(yaw),sin(yaw)),vec2(-sin(yaw),cos(yaw)));
	p.xz = turn*p.xz;
	normal = turn*normal;
	p += (shoulders-vec3(0.0,1.368,0.0))*yoke;
	p.y += (0.018+0.017*stock_side-0.052*smoothstep(0.18,0.92,-normal.y))*smoothstep(1.36,1.47,height);
	float free = 1.0-smoothstep(0.30,1.40,p.y);
	vec3 hips = (hip_l+hip_r)*0.5;
	vec3 knee = mix(knee_l,knee_r,side);
	vec3 leg_shift = knee-vec3(mix(-0.093,0.093,side),0.44,-0.003);
	p += mix(leg_shift*0.63,hips-vec3(0.0,0.855,0.01),smoothstep(0.30,0.94,height))*free;
	// The backs separate over the advancing calves instead of enclosing
	// the stride in a cylinder. The free cloth flares and clears each boot.
	float rear_flare = smoothstep(0.1,0.6,normal.y)*smoothstep(0.0,0.115,abs(vertex.x));
	p.x += sign(vertex.x)*0.11*rear_flare*walking*free*free;
	p.xz += normal * (0.015+0.018*build) * (1.0-smoothstep(1.30,1.47,p.y));
	p.xz += drag*free*free;
	p.y += length(drag)*free*0.28;
	// Measure contact at the hem's actual height after its boot clearance.
	// A low panel can be lifted as far as the knee in a compressed dash.
	if (height<0.79) {
		float boot_y = (model*vec4(mix(ankle_l,ankle_r,side),1.0)).y;
		float world_y = (model*vec4(p,1.0)).y;
		p += inverse(mat3(model))*vec3(0.0,max(0.0,boot_y+0.008+0.035*walking-world_y),0.0);
	}
	float contact = max(clearance(p,arm_l,elbow_l,normal,0.123),clearance(p,arm_r,elbow_r,normal,0.123));
	// A hand carried behind or alongside the body stays under the fabric.
	// Hands reaching through the front opening can work outside it.
	float back_l = 1.0-smoothstep(0.98,1.18,palm_l.y)*smoothstep(0.08,0.23,dot(shoulders.xz-palm_l.xz,back));
	float back_r = 1.0-smoothstep(0.98,1.18,palm_r.y)*smoothstep(0.08,0.23,dot(shoulders.xz-palm_r.xz,back));
	contact = max(contact,back_l*clearance(p,elbow_l,wrist_l,normal,0.083));
	contact = max(contact,back_r*clearance(p,elbow_r,wrist_r,normal,0.083));
	contact = max(contact,back_l*clearance(p,wrist_l,palm_l,normal,0.087));
	contact = max(contact,back_r*clearance(p,wrist_r,palm_r,normal,0.087));
	contact = max(contact,max(clearance(p,hip_l,knee_l,normal,0.135),clearance(p,hip_r,knee_r,normal,0.135)));
	contact = max(contact,max(clearance(p,knee_l,ankle_l,normal,0.108),clearance(p,knee_r,ankle_r,normal,0.108)));
	p.xz += normal*contact*(1.0-smoothstep(1.32,1.49,p.y));
	// The jacket's spine bends differently from its independently braced
	// shoulders. Keep the two front panels outside the waist and ribcage.
	if (height>0.69 && height<1.47) {
		vec3 center = mix(hips,spine,smoothstep(hips.y,spine.y,p.y));
		center = mix(center,chest,smoothstep(spine.y,chest.y,p.y));
		center = mix(center,ribcage,smoothstep(chest.y,ribcage.y,p.y));
		vec2 radii = mix(vec2(0.246,0.190),vec2(0.258,0.202),smoothstep(spine.y,ribcage.y,p.y))+vec2(0.016,0.015)*build;
		float jacket = 1.0/length(normal/radii);
		float overlap = max(0.0,jacket - dot(p.xz-center.xz,normal));
		p.xz += normal*overlap*smoothstep(0.69,0.81,height)*(1.0-smoothstep(1.34,1.47,height));
	}
	if (crouch>0.0 && height<1.43) {
		// A crouch pitches the chest nearly horizontal. Below the waist
		// the rear panels fall over the seat and shins toward the boots.
		vec3 up = normalize(inverse(mat3(model))*vec3(0.0,1.0,0.0));
		vec3 axis = arm_r-arm_l;
		vec3 right = normalize(axis-up*dot(axis,up));
		vec3 rear = cross(right,up);
		vec3 ankles = (ankle_l+ankle_r)*0.5;
		float level = clamp((height-0.08)/0.80,0.0,1.0);
		vec3 center = mix(ankles,hips,level);
		vec2 ring = vertex.xz-vec2(0.0,0.025);
		// At a deep hip bend the vent needs to open around the heels only.
		float vent = 1.0-smoothstep(0.0,0.085,abs(ring.x));
		ring.x *= 1.0-vent*smoothstep(0.16,0.42,height);
		vec3 radial = normalize(right*ring.x+rear*ring.y);
		// Wrap both legs as one drape. The outside knee follows its own
		// side while the back of the cloak stays behind the hips.
		float leg = max(dot(mix(ankle_l,knee_l,level)-center,radial),
			dot(mix(ankle_r,knee_r,level)-center,radial))+0.102;
		float radius = max(length(ring)+0.032+0.018*build,leg);
		float seat = dot(hips-center,radial)+0.20;
		radius = max(radius,seat*smoothstep(0.20,0.64,level));
		vec3 hanging = center+radial*radius + up*0.018;
		p = mix(p,hanging,crouch*(1.0-smoothstep(0.80,1.15,height)));
		// Run the rear warp continuously from the hem, over the seat, to the
		// inclined shoulders. Two tangent controls round the change of support.
		float t = clamp((height-0.08)/1.29,0.0,1.0);
		float scallop = 0.038+0.032*cos(4.0*angle-0.6)+0.075*exp(-5.0*abs(sin(angle)));
		float pleat = 0.035*sin(7.0*angle+0.8)+0.014*cos(11.0*angle-0.4);
		vec3 hem = ankles+up*scallop+radial*(length(ring)+0.035+pleat);
		vec3 hip = hips+radial*(0.22+0.04*build);
		vec3 shoulder = shoulders+radial*(0.17+0.04*build);
		vec3 lower = hem+up*(0.65*dot(hip-hem,up))+rear*0.035;
		vec3 upper = hip+rear*0.19+up*(0.65*dot(shoulder-hip,up)+0.35);
		float u = 1.0-t;
		vec3 back_warp = u*u*u*hem+3.0*u*u*t*lower+3.0*u*t*t*upper+t*t*t*shoulder;
		float rear_cloth = smoothstep(-0.15,0.50,dot(radial,rear));
		p = mix(p,back_warp,crouch*rear_cloth*(1.0-smoothstep(0.79,1.20,height)));
	}
	if (crouch>0.0) {
		// In the low ready position both palms come through the opening.
		// Let the front edge fall behind each glove and its curled fingers.
		vec2 delta = p.xz-palm.xz;
		float along = dot(delta,back);
		float width = abs(dot(delta,shoulder_axis));
		float hand = (1.0-smoothstep(0.12,0.27,abs(p.y-palm.y)))
			*(1.0-smoothstep(0.13,0.27,width))*smoothstep(0.10,0.20,dot(shoulders.xz-palm.xz,back));
		p.xz += back*crouch*hand*clamp(0.185-along,0.0,0.36);
	}
	return p;
}

void vertex() {
	rest_height = VERTEX.y;
	panel_angle = UV.x;
	fold_shadow = 0.0;
	if (UV.y>0.5) {
		mat4 sleeve = UV.x<0.0 ? shoulder_l : shoulder_r;
		vec3 panel = VERTEX-vec3(UV.x*0.169,1.368,0.0);
		vec3 upper_arm = UV.x<0.0 ? arm_l : arm_r;
		vec3 palm = UV.x<0.0 ? palm_l : palm_r;
		vec2 across = normalize(arm_r.xz-arm_l.xz);
		vec2 back = vec2(-across.y,across.x);
		float stride = clamp(length(drag)*6.0,0.0,1.0)*smoothstep(0.50,0.84,normalize(MODEL_MATRIX[1].xyz).y);
		float swing = stride*smoothstep(0.02,0.18,dot(upper_arm.xz-palm.xz,back));
		float aiming = max(rifle_side.x,rifle_side.y);
		// The gathered underarm facing sits inside the opened outer panels.
		panel.xz *= 1.0-0.35*max(aiming,swing);
		panel.xz *= 1.0+0.07*build;
		VERTEX = (sleeve*vec4(panel,1.0)).xyz;
		NORMAL = normalize(mat3(sleeve)*NORMAL);
	} else {
		VERTEX = drape_panels(VERTEX,MODEL_MATRIX);
		// Folds fan from the yoke, run across the weight-bearing arms,
		// then fall closer to vertical where the ankle panels hang free.
		float low = 1.0-smoothstep(0.64,1.42,rest_height);
		float a = UV.x + 0.82*(1.0-low)*sin(UV.x+0.5)
			+0.18*sin(rest_height*3.8+UV.x)+0.16*sin(rest_height*2.1-UV.x*2.0);
		float primary = 5.0*a+0.8+0.50*sin(rest_height*3.0+2.0*UV.x);
		float secondary = 9.0*a-0.5-0.35*cos(rest_height*2.0-UV.x);
		float folds = 0.5+0.34*sin(primary)+0.16*sin(secondary);
		float amplitude = (0.030+0.038*low)*smoothstep(0.0,0.19,1.49-rest_height);
		vec2 radial = normalize(VERTEX.xz-(arm_l.xz+arm_r.xz)*0.5);
		VERTEX.xz += radial*amplitude*folds;
		vec2 tangent = vec2(radial.y,-radial.x);
		float slope = (1.70*cos(primary)+1.44*cos(secondary))*amplitude;
		NORMAL.xz -= tangent*slope/(0.22+0.075*low);
		NORMAL = normalize(NORMAL);
		fold_shadow = amplitude*3.5*pow(1.0-folds,1.5);
	}
	worn_cloth = VERTEX;
}

// A bound side vent opens around a formed hip scabbard. Below the rigid
// casing, its two lips taper back together under their hanging weight.
float sheath_vent(vec3 p) {
	float width = mix(0.003,0.039,smoothstep(-0.26,-0.025,p.y));
	float slit = length(vec2(p.x,max(p.y-0.012,0.0)))-width;
	return max(slit,max(p.z-0.30,-p.z-0.89));
}

void fragment() {
	vec3 base = COLOR.rgb;
	if (scabbards!=0 && UV.y<0.5) {
		float edge = 1.0;
		if ((scabbards & 1)!=0) edge = sheath_vent((sheath_left*vec4(worn_cloth,1.0)).xyz);
		if ((scabbards & 2)!=0) edge = min(edge,sheath_vent((sheath_right*vec4(worn_cloth,1.0)).xyz));
		if (edge<0.0) { discard; }
		float binding = 1.0-smoothstep(0.003,0.012,edge);
		base = mix(base,vec3(0.25,0.32,0.27),0.72*binding);
	}
	// Use the dressed surface for lighting, including the folds introduced
	// by the moving arms and legs. The bind normals supply the smooth base.
	vec3 cloth_normal = normalize(cross(dFdx(VERTEX),dFdy(VERTEX)));
	if (dot(cloth_normal,NORMAL)<0.0) cloth_normal = -cloth_normal;
	NORMAL = normalize(mix(NORMAL,cloth_normal,0.21));
	if (UV.y<0.5) {
		float angle = abs(panel_angle);
		float yoke = 1.323+0.071*pow(max(0.0,1.0-cos(angle)),0.7);
		float welt = 1.0-smoothstep(0.0016,0.0035+fwidth(rest_height),abs(rest_height-yoke));
		float binding = smoothstep(2.55,2.60,angle);
		float facing = smoothstep(1.405,1.45,rest_height);
		base *= 1.0-0.12*welt-0.15*binding-0.06*facing-fold_shadow;
	}
	if (departure>=0.0) {
		float edge = rest_height*0.52-departure*1.28;
		if (edge<0.0) { discard; }
		base = mix(vec3(0.23,0.56,0.72),vec3(0.95,1.0,1.0),max(1.0-smoothstep(0.01,0.14,edge),1.0-smoothstep(0.0,0.15,departure)));
		EMISSION = base*0.75;
	}
	int part = UV.y>0.5 ? (UV.x<0.0 ? 4 : 8) : (rest_height>0.9 ? 1 : (sin(panel_angle)<0.0 ? 16 : 32));
	ALBEDO = lead_coated_color(base,NORMAL,UV,VIEW_MATRIX,part);
	ROUGHNESS = 0.93;
}

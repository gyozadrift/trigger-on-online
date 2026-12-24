// GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
// All motifs use bind-space measurements and are carried by the fabric's skin.
float sewn_disc(vec2 p,vec2 center,float radius) {
	return 1.0-smoothstep(radius,radius+max(fwidth(p.x),.0007),length(p-center));
}

vec3 border_fabric(vec3 p,float value,int piece_id,vec3 dyed,float arm) {
	vec3 ink = vec3(.085,.097,.105);
	vec3 piping = vec3(.89,.91,.88);
	float grain = sqrt(value);
	float front = 1.-smoothstep(-.050,-.025,p.z);
	if (piece_id==2) {
		vec3 trousers = vec3(.15,.16,.17)*(.64+.95*grain);
		float belt = smoothstep(.890,.892,p.y)*(1.-smoothstep(.917,.919,p.y));
		trousers = mix(trousers,ink*1.12,belt);
		float buckle = max(abs(p.x)-.018,abs(p.y-.904)-.010);
		return mix(trousers,vec3(.54,.56,.55),front*line(buckle,.0019));
	}
	if (piece_id==3) {
		float upper = smoothstep(.017,.024,p.y);
		return ink*(.69+upper*(.31+.68*grain));
	}
	float x = abs(p.x);
	float body = 1.-smoothstep(.35,.78,arm);
	vec3 cloth = dyed*vec3(.74,.85,.80);
	// Twin tapes follow each armhole from the shoulder crown down towards the underarm.
	float armhole = x-(.100+.41*(1.394-p.y));
	float shoulder = smoothstep(1.244,1.292,p.y)*(1.-smoothstep(.21,.59,arm));
	cloth = mix(cloth,ink,line(armhole,.0105*shoulder)*shoulder);
	cloth = mix(cloth,piping,line(abs(armhole)-.0054*shoulder,.0028*shoulder)*shoulder);
	float collar_edge = 1.389+.037*smoothstep(-.055,.052,p.z);
	float collar = smoothstep(collar_edge,collar_edge+.003,p.y)*(1.-smoothstep(.056,.071,x));
	cloth = mix(cloth,ink*1.38,collar);
	float zip = line(p.x,.008)*front*body;
	float pockets = line(segment(vec2(x,p.y),vec2(.055,1.039),vec2(.125,1.054)),.0038)*front*body;
	float hem = .878+.043*(1.-smoothstep(.009,.087,x))*front;
	if (body>.9 && p.y<hem-.002) { discard; }
	float seams = line(p.y-hem,.0024)*body+line(p.y-.938,.0026)*arm;
	cloth = mix(cloth,ink,clamp(zip+pockets+seams,0.,1.));
	// Osamu's short chest bar sits on the wearer's left; his lower front has only slant welts.
	vec2 breast = p.xy-vec2(-.073,1.307);
	float tab = max(abs(breast.x)-.028,abs(breast.y)-.006);
	cloth = mix(cloth,ink,front*(1.-smoothstep(0.,.002,tab)));
	float stitch = line(breast.y,.0019)*step(abs(breast.x),.023);
	cloth = mix(cloth,piping,front*stitch);
	// The sleeve patch wraps the outside face of the upper arm.
	vec2 badge = vec2(p.z+.003,p.y-1.293);
	float shield = max(max(abs(badge.x)-.021,badge.y-.024),abs(badge.x)*.50-badge.y-.028);
	float sleeve = smoothstep(.167,.191,x)*arm;
	cloth = mix(cloth,piping,sleeve*(1.-smoothstep(0.,.002,shield)));
	cloth = mix(cloth,ink,sleeve*(1.-smoothstep(-.004,-.002,shield)));
	float diamond = abs(badge.x)*.76+abs(badge.y)-.011;
	cloth = mix(cloth,dyed*1.50,sleeve*(1.-smoothstep(0.,.002,diamond)));
	return cloth*(.76+.35*grain);
}

vec3 formal_coat(vec3 p,float front,vec3 dyed) {
	float x = abs(p.x);
	vec3 wool = mix(vec3(.13,.15,.19),dyed,.18);
	float notch = abs((p.y-1.365)/.022);
	float lapel_width = clamp((p.y-1.144)*.37,.0,.093)-.018*max(0.,1.-notch);
	float outer = 1.-smoothstep(lapel_width-.001,lapel_width+.002,x);
	float shirt_width = clamp((p.y-1.163)*.19,.0,.049);
	float shirt = 1.-smoothstep(shirt_width-.001,shirt_width+.001,x);
	vec3 cloth = mix(wool,wool*1.48,outer*front);
	cloth = mix(cloth,vec3(.88,.89,.87),shirt*front);
	float knot = 1.-smoothstep(.011,.015,abs(x)+abs(p.y-1.399)*.52);
	float tie_width = clamp((p.y-1.172)*.20,.0,.012);
	tie_width *= 1.-.34*smoothstep(1.32,1.38,p.y);
	float tie = (1.-smoothstep(tie_width-.0005,tie_width+.001,x))*step(1.174,p.y)*step(p.y,1.393);
	float diagonal = p.y+p.x*.48;
	float regimental = line(diagonal-1.356,.0027)+line(diagonal-1.341,.0014);
	vec3 silk = mix(dyed*.65,vec3(.76,.78,.77),regimental);
	cloth = mix(cloth,silk,front*max(knot,tie));
	float collar_tab = line(segment(vec2(x,p.y),vec2(.049,1.371),vec2(.058,1.390)),.0016);
	collar_tab += line(segment(vec2(x,p.y),vec2(.054,1.368),vec2(.063,1.387)),.0016);
	cloth = mix(cloth,vec3(.65,.67,.66),front*clamp(collar_tab,0.,1.));
	float welt = line(segment(vec2(x,p.y),vec2(.058,1.03),vec2(.120,1.039)),.0025);
	float overlap = line(segment(p.xy,vec2(-.018,.878),vec2(.011,1.166)),.0018);
	float button = sewn_disc(p.xy,vec2(.009,1.132),.005)+sewn_disc(p.xy,vec2(.003,1.065),.005);
	return mix(cloth,wool*.46,front*clamp(welt+overlap+button,0.,1.));
}

vec3 tunic(vec3 p,float front,float arm,vec3 dyed) {
	vec3 serge = mix(vec3(.135,.14,.165),dyed,.33);
	vec3 metal = vec3(.78,.72,.48);
	float stand = smoothstep(1.397,1.423,p.y)*(1.-arm);
	vec3 cloth = mix(serge,serge*.58,stand);
	float fly = line(p.x-.011,.0018)*front*(1.-arm);
	float stud = 0.;
	for (int i=0;i<5;i++) {
		stud += sewn_disc(p.xy,vec2(.012,1.383-float(i)*.071),.0045);
	}
	float welt = line(segment(vec2(abs(p.x),p.y),vec2(.070,1.022),vec2(.125,1.044)),.0025);
	cloth = mix(cloth,serge*.48,clamp(fly+welt*front,0.,1.));
	cloth = mix(cloth,metal,front*stud);
	float cuff = line(p.y-.939,.004)*arm;
	return mix(cloth,mix(serge,metal,.48),cuff);
}

vec3 open_blouson(vec3 p,float front,float arm,vec3 dyed) {
	float x = abs(p.x);
	vec3 shell = mix(vec3(.84,.84,.80),dyed,.23);
	float opening = .040+.024*(1.-smoothstep(.92,1.38,p.y));
	// The two edges roll wider towards the untucked black shirt.
	float under = (1.-smoothstep(opening,opening+.003,x))*front*(1.-arm);
	vec3 cloth = mix(shell,vec3(.09,.105,.13),under);
	float edge = line(x-opening-.005,.0022)*front;
	float warm_welt = line(segment(vec2(x,p.y),vec2(.086,.985),vec2(.140,1.056)),.0038)*front;
	cloth = mix(cloth,shell*.54,clamp(edge+warm_welt,0.,1.));
	float rib = max(arm*(1.-smoothstep(.94,.953,p.y)),(1.-arm)*(1.-smoothstep(.892,.91,p.y))*(1.-under));
	return mix(cloth,shell*.73,rib);
}

vec3 track_jacket(vec3 p,float arm,vec3 dyed) {
	float front = 1.-smoothstep(-.060,-.028,p.z);
	float top = smoothstep(1.261,1.265,p.y);
	float band = smoothstep(1.035,1.039,p.y)*(1.-smoothstep(1.197,1.202,p.y));
	vec3 dark = vec3(.105,.12,.14);
	vec3 cloth = mix(dyed,dark,mix(top,1.-band,arm));
	float piping = line(p.y-1.263,.0017)*(1.-arm);
	float pocket = line(segment(vec2(abs(p.x),p.y),vec2(.084,.990),vec2(.135,1.045)),.003);
	cloth = mix(cloth,dark*.55,pocket*front);
	cloth = mix(cloth,dyed*.62,piping);
	cloth = mix(cloth,vec3(.76,.77,.73),line(p.x,.0018)*front*(1.-arm));
	vec2 badge = p.xy-vec2(.078,1.289);
	float rim = line(length(badge)-.018,.0017)+line(badge.y,.0015)*step(abs(badge.x),.014);
	return mix(cloth,vec3(.77,.74,.63),clamp(rim,0.,1.)*front);
}

vec3 contoured_top(vec3 p,float arm,vec3 dyed) {
	float x = abs(p.x);
	// The curved inserts follow the side seams. A generous center panel
	// carries the color over the ribs and pelvis without drawing a corset.
	float flank = .082+.010*smoothstep(1.10,1.25,p.y)+.006*smoothstep(-.01,.06,p.z);
	float insert = smoothstep(flank,flank+.003,x);
	vec3 dark = mix(vec3(.13,.12,.17),dyed,.14);
	vec3 cloth = mix(dark,dyed,max(insert,arm));
	float binding = line(x-flank,.0018)*(1.-arm);
	cloth = mix(cloth,mix(dyed,vec3(.83,.81,.80),.65),binding);
	float sleeve_band = arm*line(p.y-1.244,.005);
	float waist_tab = line(segment(vec2(x,p.y),vec2(.089,.916),vec2(.135,.948)),.007)*(1.-arm);
	return mix(cloth,mix(dyed,vec3(.87,.83,.75),.68),clamp(sleeve_band+waist_tab,0.,1.));
}

vec3 stealth_jacket(vec3 p,float arm,vec3 dyed) {
	float x = abs(p.x);
	vec3 dark = vec3(.105,.13,.16);
	float shoulder = smoothstep(.061,.067,x)*smoothstep(1.163+.65*x,1.168+.65*x,p.y);
	float crossbar = (line(p.y-1.245,.009)+line(p.x,.010))*(1.-arm);
	vec3 cloth = mix(dyed,dark,clamp(shoulder+crossbar,0.,1.));
	float collar = smoothstep(1.396,1.421,p.y)*(1.-arm);
	cloth = mix(cloth,dark,collar*line(p.y-1.433,.005));
	vec2 at = vec2(x,p.y);
	float piping = min(segment(at,vec2(.057,1.420),vec2(.070,1.314)),
		segment(at,vec2(.070,1.314),vec2(.090,1.197)));
	piping = min(piping,segment(at,vec2(.090,1.197),vec2(.144,1.145)));
	cloth = mix(cloth,vec3(.88,.89,.84),line(piping,.0026)*(1.-arm));
	float disk = sewn_disc(at,vec2(.070,1.314),.014);
	cloth = mix(cloth,vec3(.84,.87,.85),disk*(1.-arm));
	cloth = mix(cloth,vec3(.35,.63,.24),sewn_disc(at,vec2(.070,1.314),.0095)*(1.-arm));
	float cuff = arm*line(p.y-.933,.009);
	return mix(cloth,vec3(.81,.84,.83),cuff);
}

vec3 squad_fabric(vec3 p,float value,int piece_id,int cut_id,vec3 dyed,float arm,float sock_mask) {
	float front = 1.-smoothstep(-.060,-.030,p.z);
	vec3 cloth;
	if (piece_id==1) {
		if (cut_id==4) { cloth = formal_coat(p,front,dyed); }
		else if (cut_id==5) { cloth = tunic(p,front,arm,dyed); }
		else if (cut_id==6) { cloth = open_blouson(p,front,arm,dyed); }
		else if (cut_id==7) { cloth = track_jacket(p,arm,dyed); }
		else if (cut_id==8) { cloth = contoured_top(p,arm,dyed); }
		else { cloth = stealth_jacket(p,arm,dyed); }
		return cloth*(cut_id==8 ? .88+.22*value : .66+.54*pow(value,.78));
	}
	vec3 ink = cut_id==4 ? mix(vec3(.13,.15,.19),dyed,.18) : vec3(.15,.155,.18);
	if (piece_id==2) {
		cloth = ink*(.66+.93*sqrt(value));
		if (cut_id==4 || cut_id==6) {
			float crease = line(abs(p.x)-.094,.0025)*front*(1.-smoothstep(.73,.84,p.y));
			cloth = mix(cloth,cloth*1.26,crease);
			if (cut_id==6) {
				float belt = smoothstep(.865,.870,p.y)*(1.-smoothstep(.905,.910,p.y));
				cloth = mix(cloth,vec3(.29,.25,.22),belt);
				float buckle = max(abs(p.x)-.025,abs(p.y-.889)-.014);
				cloth = mix(cloth,vec3(.68,.67,.62),front*line(buckle,.003));
				float flap = line(segment(vec2(abs(p.x),p.y),vec2(.074,.818),vec2(.138,.787)),.004);
				cloth = mix(cloth,ink*.48,front*flap);
			}
		} else if (cut_id==5 || cut_id==7 || cut_id==8) {
			float top = cut_id==8 ? .681+.19*abs(p.x) : .345;
			vec3 leather = cut_id==8 ? dyed : (cut_id==5 ? vec3(.29,.22,.19) : vec3(.23,.25,.215));
			if (cut_id==8) {
				float exposed = smoothstep(top-.003,top,p.y)*(1.-smoothstep(top+.019,top+.022,p.y));
				cloth = mix(cloth,vec3(.85,.65,.56)*complexion.rgb,exposed);
			}
			cloth = mix(cloth,leather*(.71+.55*sqrt(value)),max(1.-smoothstep(top,top+.003,p.y),sock_mask));
			cloth = mix(cloth,leather*.60,line(p.y-top+.006,.003));
		} else {
			vec2 pos = vec2(abs(p.x),p.y);
			float conduit = min(segment(pos,vec2(.110,.823),vec2(.118,.685)),segment(pos,vec2(.118,.685),vec2(.145,.610)));
			cloth = mix(cloth,vec3(.87,.86,.81),front*line(conduit,.002));
			cloth = mix(cloth,vec3(.42,.66,.26),front*sewn_disc(pos,vec2(.118,.685),.010));
		}
	} else {
		vec3 leather = cut_id==8 ? dyed : (cut_id==5 ? vec3(.24,.18,.15) : ink*.8);
		cloth = leather*(.61+value*1.31);
		cloth = mix(cloth,ink*.43,1.-smoothstep(.018,.023,p.y));
	}
	return cloth;
}

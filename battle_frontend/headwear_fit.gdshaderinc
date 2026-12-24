// GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
// Map the donor's hair into the wearer's head socket for fitting.
uniform int headwear = 0;
uniform int comms = 0;
uniform vec3 hair_offset = vec3(0.);
uniform vec3 hair_scale = vec3(1.);
uniform vec3 band_ring = vec3(.102,.118,.017);

vec3 tucked_hair(vec3 vertex) {
	vec3 p = vertex * hair_scale + hair_offset;
	vec2 radial = (p.xz-vec2(0.,band_ring.z))/band_ring.xy;
	float radius = max(length(radial),.0001);
	float front = -radial.y/radius;
	if (headwear==5) {
		float flap = (1.-smoothstep(.038,.079,abs(p.z-band_ring.z-.008)))
			*smoothstep(.033,.058,p.y)*(1.-smoothstep(.16,.19,p.y));
		radial *= mix(1.,min(1.,.935/radius),flap);
		p.xz = radial*band_ring.xy+vec2(0.,band_ring.z);
		radius = max(length(radial),.0001);
	}
	if (comms==1 || comms==2) {
		// Compress locks under the ear cushions. A rear band seats across
		// the nape; the other mounting crosses only a narrow strip of crown.
		float cup = 1.-smoothstep(.83,1.45,length((p.yz-vec2(.099,band_ring.z-.002))/vec2(.045,.043)));
		float rear_band = smoothstep(-.06,.19,-front)*(1.-smoothstep(.009,.036,abs(p.y-.110+.007*front)));
		float compression = comms==1 ? max(cup,rear_band) : cup;
		radial *= mix(1.,min(1.,.91/radius),compression);
		p.xz = radial*band_ring.xy+vec2(0.,band_ring.z);
		if (comms==2) {
			float strip = 1.-smoothstep(.010,.036,abs(p.z-band_ring.z-.014));
			vec2 cross_section = vec2(p.x/(band_ring.x+.003),(p.y-.104)/.151);
			float depth = length(cross_section);
			float fit = mix(1.,min(1.,.99/max(.001,depth)),strip*smoothstep(.099,.14,p.y));
			p.xy = vec2(p.x*fit,.104+(p.y-.104)*fit);
			radial = (p.xz-vec2(0.,band_ring.z))/band_ring.xy;
		}
		radius = max(length(radial),.0001);
	}
	if (headwear==0) { return (p-hair_offset)/hair_scale; }
	if (headwear==3) { front = -front; }
	float base = .153+.013*front;
	float height = p.y-base;
	// Tuck pointed nape cards before they reach a backward bill. Its free
	// edge curves lower than the sweatband, especially at the sides.
	float brim = smoothstep(-.2,.55,front);
	float influence = smoothstep(-.032-.035*brim,-.007-.014*brim,height);
	float limit = .955;
	if (headwear==1) {
		// An open crown lets the part and upper locks keep their individual silhouette.
		influence *= 1.-smoothstep(.026,.060,height);
	} else {
		float dome = .103-.013*front;
		float above_band = max(0.,height-.022);
		float t = min(above_band*.90/dome,.96);
		p.y = min(p.y,base+.022+dome*t);
		limit *= sqrt(max(.0,1.-t*t));
	}
	radial *= mix(1.,min(1.,limit/radius),influence);
	p.xz = radial*band_ring.xy + vec2(0.,band_ring.z);
	return (p-hair_offset)/hair_scale;
}

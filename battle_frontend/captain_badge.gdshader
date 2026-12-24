// GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
shader_type spatial;
render_mode cull_disabled, specular_disabled;
#include "res://battle_frontend/lead_film.gdshaderinc"

void fragment() {
    vec3 ink = vec3(.105,.119,.142);
    vec3 piping = vec3(.92,.93,.88);
    vec3 lime = vec3(.46,.68,.055);
    vec3 pigment = ink*1.18;
    if (UV2.x>.5) {
        float aa = max(.00045,fwidth(UV.x)*.65);
        float stripe = 1.-smoothstep(.004,.004+aa,abs(UV.x));
        pigment = mix(ink,piping,stripe);
        vec2 p = vec2(UV.x,UV.y-1.359);
        // A white-bordered, clipped shield sits over the vertical tape.
        float shield = max(abs(p.x)-.025,abs(p.y)-.037);
        shield = max(shield,abs(p.x)*.82+p.y-.044);
        shield = max(shield,abs(p.x)*.73-p.y-.037);
        pigment = mix(pigment,piping,1.-smoothstep(-aa,aa,shield));
        pigment = mix(pigment,ink,1.-smoothstep(-aa,aa,shield+.0035));
        float diamond = abs(p.x)*.83+abs(p.y+.002)-.019;
        pigment = mix(pigment,lime,1.-smoothstep(-aa,aa,diamond));
        float bar = max(abs(p.y+.002)-.0025,abs(p.x)-.021);
        pigment = mix(pigment,piping,1.-smoothstep(-aa,aa,bar));
        vec2 studs = vec2(min(abs(p.x),abs(abs(p.x)-.010)),p.y-.025);
        pigment = mix(pigment,lime,1.-smoothstep(.002,.002+aa,length(studs)));
    }
    ALBEDO = lead_coated_color(pigment,NORMAL,UV*6.,VIEW_MATRIX,4);
    ROUGHNESS = .88;
}

void light() {
    float lit = smoothstep(-.24,.18,dot(normalize(NORMAL),LIGHT));
    DIFFUSE_LIGHT += mix(vec3(.45,.47,.54),vec3(.95,.96,.95),lit)*ATTENUATION*LIGHT_COLOR/PI;
}

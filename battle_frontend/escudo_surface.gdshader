// GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
shader_type spatial;
render_mode cull_back, diffuse_lambert, specular_disabled;

uniform vec4 tint : source_color;
uniform float age = 0.0;
varying vec3 local;

void vertex() {
    local = VERTEX;
}

const int LETTERS[6] = int[6](15083,31599,23275,15211,29391,23275);

float lettering(vec2 p) {
    vec2 uv=vec2(p.x+0.142,0.024-p.y)/0.012;
    if (uv.x<0.0 || uv.x>=23.0 || uv.y<0.0 || uv.y>=5.0) return 0.0;
    ivec2 cell=ivec2(floor(uv));
    int col=cell.x%4;
    if (col>2) return 0.0;
    return float((LETTERS[cell.x/4] >> (cell.y*3+col)) & 1);
}

void fragment() {
    vec3 ceramic = mix(vec3(0.48,0.57,0.64),vec3(0.77,0.83,0.85),local.y+0.5);
    vec3 ink = vec3(0.041,0.065,0.090);
    float side = smoothstep(0.468,0.492,abs(local.x));
    float belt = 1.0-smoothstep(0.028,0.036,abs(local.y-0.27));
    float foot = 1.0-smoothstep(0.012,0.025,local.y+0.5);
    vec3 shell = mix(ceramic,ink,max(belt,foot));
    shell = mix(shell,shell*0.74,side);
    // The inset Border crest is bilaterally readable on either face.
    vec2 p=vec2(local.x*1.2,local.y+0.073);
    vec2 a=abs(p);
    float distance=max(a.x,max(a.y*0.91+a.x*0.38,a.x*0.82+a.y*0.39));
    float seal=1.0-smoothstep(0.169,0.172,distance);
    float double_rule=smoothstep(0.153,0.155,distance)*(1.0-smoothstep(0.162,0.164,distance));
    float stroke=1.0-smoothstep(0.033,0.038,abs(p.y));
    float node=1.0-smoothstep(0.013,0.017,min(length(p-vec2(-0.052,0.078)),length(p-vec2(0.082,-0.065))));
    vec3 badge=mix(ink,ceramic,max(double_rule,max(stroke,node)));
    vec2 badge_uv = vec2(p.x*sign(local.z),p.y);
    badge=mix(badge,ink,lettering(badge_uv));
    float broad=step(0.49,abs(local.z));
    shell=mix(shell,badge,seal*broad);
    float forming=(1.0-smoothstep(0.13,0.42,age))*(belt+foot);
    vec3 flash=mix(vec3(0.78,1.0,0.85),tint.rgb,0.12);
    ALBEDO=mix(shell,flash,clamp(forming,0.0,1.0));
    EMISSION=flash*forming*0.55;
    ROUGHNESS=0.87;
}

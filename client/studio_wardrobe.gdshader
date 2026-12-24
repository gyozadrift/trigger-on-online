// GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
shader_type canvas_item;

#include "res://client/portrait_depth.gdshaderinc"

uniform vec4 dye : source_color;
uniform vec4 complexion : source_color = vec4(1.0);
uniform vec4 iris_color : source_color = vec4(1.0);
uniform bool head = false;
uniform bool headwear = false;
uniform bool plain_color = false;
uniform bool change_eyes = false;

void fragment() {
	vec4 base = texture(TEXTURE, UV);
	vec4 channels = texture(TEXTURE, UV + vec2(0.5, 0.0));
	vec3 mask = channels.rgb;
	vec3 color = base.rgb;
	if (headwear) {
		// The frozen headwear shader colors a grayscale cloth/cup pigment
		// with squad dye. Hardware and cushioning retain their own color.
		vec3 azure = vec3(48.0,136.0,156.0)/255.0;
		float cloth = clamp(min((base.g-base.r)/(azure.g-azure.r),
			(base.b-base.r)/(azure.b-azure.r)),0.0,1.0);
		color += cloth*(dye.rgb-azure);
	} else if (head) {
		color = mix(color, color * complexion.rgb, mask.g);
		float value = max(max(base.r, base.g), base.b);
		if (change_eyes) {
			vec3 iris = mix(vec3(0.035), iris_color.rgb, smoothstep(0.12, 0.62, value));
			color = mix(color, mix(iris, vec3(1.0), smoothstep(0.8, 0.98, value)), mask.b);
		}
	} else if (!depth_clipped && !plain_color) {
		color += mask * (dye.rgb - vec3(48.0,136.0,156.0)/255.0);
		color = mix(color,color * complexion.rgb,max(0.,(channels.a*255.-1.)/254.));
	}
	COLOR = vec4(color, base.a * (depth_clipped || neighbor_count > 0 ? visible_fraction() : 1.0));
}

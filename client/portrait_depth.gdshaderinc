// GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
// Exposure coordinates are native photograph pixels, before zoom or squad layout.
// Proximity increases towards the camera and is measured from the sitter's head pivot.
uniform bool depth_clipped = false;
uniform sampler2D surface_depth : filter_nearest, repeat_disable;
uniform sampler2D body_depth : filter_nearest, repeat_disable;
uniform vec2 tile_origin;
uniform vec2 surface_origin;
uniform vec2 pivot_in_body_map;
uniform vec4 head_axes;
uniform int prior_count = 0;
uniform sampler2D prior_depth_0 : filter_nearest, repeat_disable;
uniform sampler2D prior_depth_1 : filter_nearest, repeat_disable;
uniform sampler2D prior_depth_2 : filter_nearest, repeat_disable;
uniform vec2 prior_origin_0;
uniform vec2 prior_origin_1;
uniform vec2 prior_origin_2;
uniform int neighbor_count = 0;
uniform float depth_offset;
uniform sampler2D neighbor_body : filter_nearest, repeat_disable;
uniform vec4 neighbor_body_axes;
uniform vec2 neighbor_body_offset;
uniform vec4 neighbor_head_axes;
uniform sampler2D neighbor_head_0 : filter_nearest, repeat_disable;
uniform sampler2D neighbor_head_1 : filter_nearest, repeat_disable;
uniform sampler2D neighbor_head_2 : filter_nearest, repeat_disable;
uniform sampler2D neighbor_head_3 : filter_nearest, repeat_disable;
uniform vec2 neighbor_offset_0;
uniform vec2 neighbor_offset_1;
uniform vec2 neighbor_offset_2;
uniform vec2 neighbor_offset_3;
varying vec2 tile_pixel;

void vertex() {
	tile_pixel = VERTEX;
}

vec4 depth_at(sampler2D depth_map, vec2 pixel) {
	vec2 extent = vec2(textureSize(depth_map, 0));
	if (any(lessThan(pixel, vec2(0.0))) || any(greaterThanEqual(pixel, extent))) {
		return vec4(0.0);
	}
	return texture(depth_map, pixel / extent);
}

float front_coverage(vec4 blocker, float proximity) {
	return blocker.r > proximity + 0.5 / 255.0 ? blocker.a : 0.0;
}

float visible_fraction() {
	vec2 in_head = tile_pixel + tile_origin;
	vec4 surface = depth_at(surface_depth, in_head - surface_origin);
	if (surface.a == 0.0) {
		return 1.0;
	}
	float covered = 0.0;
	if (depth_clipped) {
		vec2 in_body = pivot_in_body_map + head_axes.xy * in_head.x + head_axes.zw * in_head.y;
		covered = front_coverage(depth_at(body_depth, in_body), surface.r);
	}
	if (prior_count > 0) {
		covered = max(covered, front_coverage(depth_at(prior_depth_0, in_head - prior_origin_0), surface.r));
	}
	if (prior_count > 1) {
		covered = max(covered, front_coverage(depth_at(prior_depth_1, in_head - prior_origin_1), surface.r));
	}
	if (prior_count > 2) {
		covered = max(covered, front_coverage(depth_at(prior_depth_2, in_head - prior_origin_2), surface.r));
	}
	if (neighbor_count > 0) {
		float z = surface.r + depth_offset;
		vec2 body = neighbor_body_axes.xy * in_head.x + neighbor_body_axes.zw * in_head.y;
		covered = max(covered, front_coverage(depth_at(neighbor_body, body + neighbor_body_offset), z));
		vec2 head_point = neighbor_head_axes.xy * in_head.x + neighbor_head_axes.zw * in_head.y;
		covered = max(covered, front_coverage(depth_at(neighbor_head_0, head_point + neighbor_offset_0), z));
		if (neighbor_count > 1) {
			covered = max(covered, front_coverage(depth_at(neighbor_head_1, head_point + neighbor_offset_1), z));
		}
		if (neighbor_count > 2) {
			covered = max(covered, front_coverage(depth_at(neighbor_head_2, head_point + neighbor_offset_2), z));
		}
		if (neighbor_count > 3) {
			covered = max(covered, front_coverage(depth_at(neighbor_head_3, head_point + neighbor_offset_3), z));
		}
	}
	return 1.0 - covered;
}

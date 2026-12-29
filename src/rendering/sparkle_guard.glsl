#[compute]
#version 450
// Takes the sparkles off distant hulls. A panel edge or bevel thinner than a pixel is caught by one pixel in one frame and by none in the
// next, so its highlight blinks. A hull pixel may be no brighter than the second brightest of its eight neighbors, so lone pixels go down
// while lines, edges and faces stay; the light taken off is spread over the pixels around it (`sparkle_guard_share.glsl`), as a finer
// picture would show it. Near hulls, whose pixels are smaller than their details, are left alone.
// A pixel that is no number or infinite is not shared but replaced by the middle of its sound neighbors, wherever it is: the glow would
// make a white ball with a black heart of it, and the sharing a block of nine.
// This pass writes what each pixel gives away, and in the alpha the share of its light it keeps; -1 there marks a replaced pixel, with its new color.

layout(local_size_x = 16, local_size_y = 16, local_size_z = 1) in;

#define MAX_VIEWS 2
#include "godot/scene_data_inc.glsl"

layout(set = 0, binding = 0, std140) uniform SceneDataBlock {
	SceneData data;
	SceneData prev_data;
} scene;

layout(rgba16f, set = 0, binding = 1) uniform restrict writeonly image2D scratch;
layout(set = 0, binding = 2) uniform sampler2D depth_tex;
layout(set = 0, binding = 3) uniform sampler2D color_tex;

layout(push_constant, std430) uniform Params {
	vec2 size;
	float from_m;  // a pixel this wide on the hull starts to be guarded
	float full_m;  // and from this width it is guarded fully
} params;

// The most light a pixel hands on: a glint of the sun itself is many times brighter than white and would leave a bright patch.
const float MOST_GIVEN = 0.15;

// The test reads the bits: a compiler may drop an isnan().
bool broken(vec3 color) {
	return any(equal(floatBitsToUint(color) & 0x7f800000u, uvec3(0x7f800000u)));
}

float light(vec3 color) {
	return dot(color, vec3(0.2126, 0.7152, 0.0722));
}

void main() {
	ivec2 pos = ivec2(gl_GlobalInvocationID.xy);
	if (any(greaterThanEqual(vec2(pos), params.size))) {
		return;
	}
	ivec2 last = ivec2(params.size) - 1;
	vec3 color = texelFetch(color_tex, pos, 0).rgb;
	if (broken(color)) {
		vec4 sound = vec4(0.0);
		for (int y = -1; y <= 1; y++) {
			for (int x = -1; x <= 1; x++) {
				vec3 near = texelFetch(color_tex, clamp(pos + ivec2(x, y), ivec2(0), last), 0).rgb;
				sound += broken(near) ? vec4(0.0) : vec4(near, 1.0);
			}
		}
		imageStore(scratch, pos, vec4(sound.rgb / max(sound.a, 1.0), -1.0));
		return;
	}
	vec4 given = vec4(0.0, 0.0, 0.0, 1.0);
	float depth = texelFetch(depth_tex, pos, 0).r;
	if (depth > 0.0) {
		vec4 view = scene.data.inv_projection_matrix * vec4((vec2(pos) + 0.5) / params.size * 2.0 - 1.0, depth, 1.0);
		float pixel_m = 2.0 * abs(view.z / view.w / (scene.data.projection_matrix[1][1] * params.size.y));
		float share = smoothstep(params.from_m, params.full_m, pixel_m);
		if (share > 0.0) {
			float first = 0.0;
			float second = 0.0;
			for (int y = -1; y <= 1; y++) {
				for (int x = -1; x <= 1; x++) {
					if (x != 0 || y != 0) {
						vec3 beside = texelFetch(color_tex, clamp(pos + ivec2(x, y), ivec2(0), last), 0).rgb;
						float near = broken(beside) ? 0.0 : light(beside);
						second = max(second, min(first, near));
						first = max(first, near);
					}
				}
			}
			float own = light(color);
			float over = (own - second) * share;
			if (over > 0.0) {
				given = vec4(color / own * min(over, MOST_GIVEN), 1.0 - over / own);
			}
		}
	}
	imageStore(scratch, pos, given);
}

#[compute]
#version 450
// The second half of `sparkle_guard.glsl`: each pixel keeps its share of its own light and gets a part of what it and its neighbors
// gave away (a quarter of its own, an eighth from beside it, a sixteenth from the corners), so a distant hull stays as bright as it was.
// A replaced pixel (alpha -1) takes its new color and hands nothing on.

layout(local_size_x = 16, local_size_y = 16, local_size_z = 1) in;

layout(rgba16f, set = 0, binding = 0) uniform restrict image2D color_image;
layout(set = 0, binding = 1) uniform sampler2D given_tex;

layout(push_constant, std430) uniform Params {
	vec2 size;
	vec2 pad;
} params;

void main() {
	ivec2 pos = ivec2(gl_GlobalInvocationID.xy);
	ivec2 size = ivec2(params.size);
	if (any(greaterThanEqual(pos, size))) {
		return;
	}
	vec4 own = texelFetch(given_tex, pos, 0);
	if (own.a < 0.0) {
		imageStore(color_image, pos, vec4(own.rgb, imageLoad(color_image, pos).a));
		return;
	}
	vec3 got = vec3(0.0);
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			ivec2 at = pos + ivec2(x, y);
			if (all(greaterThanEqual(at, ivec2(0))) && all(lessThan(at, size))) {
				vec4 given = texelFetch(given_tex, at, 0);
				got += given.a < 0.0 ? vec3(0.0) : given.rgb / float(4 << (abs(x) + abs(y)));
			}
		}
	}
	float kept = own.a;
	if (kept < 1.0 || got != vec3(0.0)) {
		vec4 color = imageLoad(color_image, pos);
		imageStore(color_image, pos, vec4(color.rgb * kept + got, color.a));
	}
}

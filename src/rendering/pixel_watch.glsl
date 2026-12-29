#[compute]
#version 450
// Counts the pixels of the picture that are no number, infinite or brighter than a limit, and notes where the first of them are
// (`PixelWatchEffect`). The test reads the bits, since a compiler may drop an isnan().

layout(local_size_x = 16, local_size_y = 16, local_size_z = 1) in;

layout(set = 0, binding = 0) uniform sampler2D color_tex;
layout(set = 0, binding = 1) uniform sampler2D depth_tex;
layout(set = 0, binding = 2, std430) restrict buffer Found {
	uint broken;
	uint bright;
	uint brightest;  // a float's bits: positive floats sort as their bits do
	uint noted;
	vec4 at[];  // per note two: x, y, depth, kind (1 no number, 2 infinite, 3 bright), then the color's red, green, blue, 0
} found;

layout(push_constant, std430) uniform Params {
	ivec2 size;
	float limit;
	uint room;
} params;

bool special(float v) {
	return (floatBitsToUint(v) & 0x7f800000u) == 0x7f800000u;
}

bool no_number(float v) {
	return special(v) && (floatBitsToUint(v) & 0x007fffffu) != 0u;
}

void main() {
	ivec2 pos = ivec2(gl_GlobalInvocationID.xy);
	if (any(greaterThanEqual(pos, params.size))) {
		return;
	}
	vec3 color = texelFetch(color_tex, pos, 0).rgb;
	float kind = 0.0;
	if (no_number(color.r) || no_number(color.g) || no_number(color.b)) {
		kind = 1.0;
	} else if (special(color.r) || special(color.g) || special(color.b)) {
		kind = 2.0;
	} else {
		float most = max(color.r, max(color.g, color.b));
		atomicMax(found.brightest, floatBitsToUint(max(most, 0.0)));
		if (most > params.limit) {
			kind = 3.0;
		}
	}
	if (kind == 0.0) {
		return;
	}
	if (kind < 3.0) {
		atomicAdd(found.broken, 1u);
	} else {
		atomicAdd(found.bright, 1u);
	}
	uint i = atomicAdd(found.noted, 1u);
	if (i < params.room) {
		found.at[i * 2u] = vec4(vec2(pos), texelFetch(depth_tex, pos, 0).r, kind);
		found.at[i * 2u + 1u] = vec4(color, 0.0);
	}
}

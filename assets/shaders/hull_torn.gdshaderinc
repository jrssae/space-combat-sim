// The inside and the torn edges of a break-up chunk (`tools/procgen/core/chunk_walls.py`): burnt bare metal, laid in the chunk's own
// space, with no maps, so every hull's chunks share it. UV's u is how near the torn lip a point is: 0 on the inner wall, 1 on
// the lip, where the metal broke and is bare. The wall carries the frames the skin was hung on. What is finer than a pixel fades
// out, so nothing shimmers from afar. `TornMetalMaterial` makes the material. Two shaders draw it: `hull_torn.gdshader`, and
// `hull_torn_burning.gdshader` for a chunk the fire is eating.
uniform vec3 burnt : source_color = vec3(0.075, 0.07, 0.068);
uniform vec3 soot : source_color = vec3(0.018, 0.017, 0.018);
uniform vec3 lip : source_color = vec3(0.20, 0.19, 0.18);
uniform float wall_metal = 0.35;
uniform float lip_metal = 0.6;
uniform float wall_rough = 0.85;
uniform float lip_rough = 0.6;
uniform float frame_m = 12.0;

const mat3 TURN = mat3(vec3(0.36, 0.48, -0.8), vec3(-0.8, 0.6, 0.0), vec3(0.48, 0.64, 0.6));

varying vec3 v_at;
varying vec3 v_way;
#ifdef HULL_BURNS
#include "res://assets/shaders/hull_burn.gdshaderinc"
#endif

float hash(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

float noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1.0, 0.0, 0.0)), f.x), mix(hash(i + vec3(0.0, 1.0, 0.0)), hash(i + vec3(1.0, 1.0, 0.0)), f.x), f.y),
			mix(mix(hash(i + vec3(0.0, 0.0, 1.0)), hash(i + vec3(1.0, 0.0, 1.0)), f.x), mix(hash(i + vec3(0.0, 1.0, 1.0)), hash(i + vec3(1.0)), f.x), f.y), f.z);
}

// Frames across the wall every `frame_m`: 1 on a frame. A frame that would be finer than a pixel fades to its share of the wall.
float frames(float x, float pixel) {
	float width = 0.07;
	float d = abs(fract(x) - 0.5) * 2.0;
	float line = smoothstep(1.0 - width - pixel * 2.0, 1.0 - width + pixel * 2.0, d);
	return mix(line, width, clamp(pixel * 3.0, 0.0, 1.0));
}

void vertex() {
	v_at = VERTEX;
	v_way = NORMAL;
}

void fragment() {
	float pixel = length(fwidth(v_at));
	// Turned off the hull's axes, or the noise's cells read as tiles on flat walls.
	vec3 at = TURN * v_at;
	float mid = mix(noise(at / 2.3), 0.5, clamp(pixel / 1.6, 0.0, 1.0));
	float wide = noise(at / 14.0 + mid * 0.35);
	float broad = noise(at / 5.5 + 7.0);
	float fine = mix(noise(at / 0.4), 0.5, clamp(pixel / 0.28, 0.0, 1.0));
	float grime = clamp(wide * 0.45 + broad * 0.25 + mid * 0.2 + fine * 0.1, 0.0, 1.0);
	float torn = smoothstep(0.1, 0.9, UV.x) * mix(0.6, 1.0, mid);

	// Rings along the ship; none on a wall that lies across it.
	float ribs = frames(v_at.z / frame_m, pixel / frame_m) * (1.0 - smoothstep(0.75, 0.95, abs(normalize(v_way).z))) * (1.0 - smoothstep(0.0, 0.3, UV.x));

	vec3 wall = mix(soot, burnt, smoothstep(0.3, 0.7, grime));
	wall *= 1.0 + 0.9 * ribs;
	ALBEDO = mix(wall, lip * mix(0.65, 1.15, fine), torn);
	METALLIC = mix(wall_metal, lip_metal, torn);
	ROUGHNESS = clamp(mix(wall_rough, lip_rough, torn) + (mid - 0.5) * 0.2, 0.2, 1.0);
#ifdef HULL_BURNS
	if (burn > 0.0) {
		float left = burn_left(v_at + piece_offset);
		if (left < 0.0) {
			discard;
		}
		float rim = 1.0 - smoothstep(0.0, BURN_RIM, left);
		EMISSION = burn_rim * burn_energy * rim * rim;
	}
#endif
}

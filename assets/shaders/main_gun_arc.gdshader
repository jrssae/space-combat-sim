// The big gun's arcs and its shot (`MainGun`): strips turned to the eye, white inside with a colored edge, swelling at both ends. As they
// fade they break up: the strip thins, jumps about as lightning does and turns orange. Added light only.
// A vertex is a point of the line, its normal the line's way there, UV.x how far along and UV.y which side.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform float width_m = 24.0;
uniform vec3 edge = vec3(2.2, 3.2, 0.8);
uniform vec3 edge_fading = vec3(3.2, 1.1, 0.12);
const vec3 CORE = vec3(4.0);
const vec3 CORE_FADING = vec3(4.0, 1.9, 0.45);
// How bright, how much of its length it has grown to, and how far it is broken up, all 0 to 1.
uniform float power = 0.0;
uniform float reach = 1.0;
uniform float broken = 0.0;

const float KINKS = 26.0; // the corners of the lightning along a line
const float JUMPS_S = 18.0; // new lightning so many times a second

float dice(float a, float b) {
	return fract(sin(a * 127.1 + b * 311.7) * 43758.5453) * 2.0 - 1.0;
}

// A line that jumps from corner to corner.
float jagged(float along, float seed) {
	float at = along * KINKS;
	return mix(dice(floor(at), seed), dice(floor(at) + 1.0, seed), fract(at));
}

void vertex() {
	vec3 way = normalize(NORMAL);
	vec3 across = normalize(cross(way, abs(way.y) < 0.9 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0)));
	vec3 over = cross(way, across);
	float seed = floor(TIME * JUMPS_S) + floor(float(VERTEX_ID) / 130.0) * 17.0;
	float loose = smoothstep(0.0, 0.08, UV.x) * smoothstep(1.0, 0.92, UV.x);
	vec3 at = VERTEX + (across * jagged(UV.x, seed) + over * jagged(UV.x, seed + 5.0)) * broken * loose * width_m * 1.6;
	vec3 eye = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
	vec3 wide = normalize(cross(way, eye - at) + across * 1e-4);
	float swell = 1.0 + 0.8 * exp(-UV.x * 14.0) + 0.8 * exp((UV.x - 1.0) * 14.0);
	VERTEX = at + wide * (UV.y - 0.5) * 2.0 * width_m * swell * mix(1.0, 0.45, broken) * smoothstep(-0.012, 0.035, UV.x);
}

void fragment() {
	float off = min(abs(UV.y - 0.5) * 2.0, 1.0);  // under MSAA an edge pixel may lie outside
	float core = 1.0 - smoothstep(0.12, 0.42, off);
	float glow = pow(1.0 - off, 2.0);
	// The near end also narrows to a point inside the glow that sits on it, so no square end shows.
	float grown = (1.0 - smoothstep(reach - 0.03, reach + 0.001, UV.x * 0.999)) * smoothstep(0.0, 0.025, UV.x);
	float turned = smoothstep(0.05, 0.6, broken);
	ALBEDO = (mix(CORE, CORE_FADING, turned) * core + mix(edge, edge_fading, turned) * glow) * power * grown;
}

shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, skip_vertex_transform;
// The burst of a jump vortex that was shot down (`VortexRuin`), in the funnel's unit frame: a flash deep in its throat, a shock ring
// racing out from the rim, and burning shreds thrown outward and forward. The mesh only numbers the vertices: UV2.y the kind, UV2.x the
// piece's number, UV its place in the piece.
#include "res://src/props/vortex_wound.gdshaderinc"

uniform vec3 flash_color = vec3(1.0, 0.42, 0.68);
uniform vec3 fading_color = vec3(1.0, 0.36, 0.56);
uniform vec3 ring_color = vec3(1.0, 0.45, 0.16);
uniform vec3 shred_color = vec3(1.0, 0.62, 0.22);
const float FLASH = 0.0;
const float RING = 1.0;
const float SHRED = 2.0;

varying flat float v_kind;
varying float v_level;

float rnd(float n, float salt) {
	return hash2(vec2(n * 0.731 + salt * 3.17, n * 0.173 + salt));
}

// Where shred `n` is, `out_way` (0 to 1) along its flight.
vec3 shred_at(float n, float out_way, float across) {
	float a = rnd(n, 1.0) * TAU;
	float r = mix(0.25, 0.95, sqrt(rnd(n, 2.0)));
	float speed = mix(0.7, 1.75, rnd(n, 3.0));
	a += (0.9 * (rnd(n, 11.0) - 0.2) + 0.5 * (1.2 - r)) * out_way;
	return vec3(vec2(cos(a), sin(a)) * (r + 1.25 * speed * out_way), profile_z(r) - out_way * across * (0.6 + 2.1 * speed * rnd(n, 4.0)));
}

void vertex() {
	float x = vortex_wound.x;
	float b = clamp(x - 1.0, 0.0, 1.0);
	float mouth = length(MODEL_MATRIX[1].xyz);
	float across = mouth / max(length(MODEL_MATRIX[2].xyz), 1.0);
	float out_way = burst_way();
	v_kind = UV2.y;
	VERTEX = vec3(0.0);
	if (v_kind == FLASH) {
		// It swells as the ball reaches the base, bursts, and is soon gone.
		v_level = x < 1.0 ? 0.35 * pow(smoothstep(0.8, 1.0, x), 2.0) : exp(-6.0 * b) * (1.0 - smoothstep(0.6, 0.9, b));
		float size = mouth * (x < 1.0 ? 0.3 : 0.75 + 0.7 * out_way);
		vec3 middle = (MODELVIEW_MATRIX * vec4(0.0, 0.0, mix(0.8, 0.45, out_way), 1.0)).xyz;
		VERTEX = middle + vec3((UV * 2.0 - 1.0) * size, 0.0);
	} else if (x >= 1.0) {
		if (v_kind == RING) {
			// A thin streaked ring, bright at its leading edge, that flares forward a little as it races out.
			v_level = smoothstep(0.0, 0.06, b) * pow(1.0 - b, 1.8);
			float size = 0.95 + 1.5 * out_way;
			size *= 1.0 + 0.1 * out_way * (pnoise(vec2(UV.x * 9.0, 0.5), 9.0) - 0.5);
			float back = 1.0 - UV.y;
			vec2 flat_at = vec2(cos(UV.x * TAU), sin(UV.x * TAU)) * size * (1.0 - 0.3 * out_way * back);
			VERTEX = (MODELVIEW_MATRIX * vec4(flat_at, -across * out_way * (0.35 + 0.22 * back), 1.0)).xyz;
		} else {
			float n = UV2.x;
			float life = mix(0.5, 1.0, rnd(n, 5.0));
			v_level = smoothstep(0.02, 0.12, b) * (1.0 - smoothstep(0.55 * life, life, b)) * mix(0.25, 1.0, rnd(n, 6.0));
			float tail = mix(0.02, 0.13, rnd(n, 7.0) * rnd(n, 10.0)) * min(3.0 * out_way, 1.0);
			vec3 at = (MODELVIEW_MATRIX * vec4(shred_at(n, out_way - tail * UV.x, across), 1.0)).xyz;
			vec3 ahead = (MODELVIEW_MATRIX * vec4(shred_at(n, out_way - tail * UV.x + 0.01, across), 1.0)).xyz;
			vec3 side = cross(ahead - at, at);
			float px = 2.0 * max(-at.z, 0.0) / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y);
			float wide = max(mouth * mix(0.006, 0.018, rnd(n, 8.0) * rnd(n, 9.0)), 0.9 * px);
			VERTEX = at + side / max(length(side), 1e-6) * (UV.y * 2.0 - 1.0) * wide * (1.0 - 0.7 * UV.x);
		}
	} else {
		v_level = 0.0;
	}
}

void fragment() {
	vec3 light;
	vec2 at = clamp(UV, 0.0, 1.0);  // under MSAA an edge pixel may lie outside
	if (v_kind == FLASH) {
		vec2 p = UV * 2.0 - 1.0;
		float d = length(p);
		float soft = 1.0 - smoothstep(0.7, 1.0, d);
		vec3 glow = mix(fading_color, flash_color, smoothstep(0.02, 0.4, v_level));
		light = (mix(glow, vec3(1.0, 0.93, 0.97), smoothstep(0.1, 0.6, v_level)) * 3.2 * exp(-d * d * 42.0) + glow * (1.5 * exp(-d * d * 9.0) + 0.42 * exp(-d * 3.2))) * soft;
	} else if (v_kind == RING) {
		float streaks = pnoise(vec2(at.x * 220.0, 0.5), 220.0) * pnoise(vec2(at.x * 23.0, at.y * 2.0 + 5.0), 23.0);
		float front = (1.0 - at.y) / 0.07;
		light = ring_color * (1.5 * exp(-front * front) * smoothstep(0.0, 0.03, 1.0 - at.y) + 0.4 * pow(at.y, 3.0) * (0.4 + streaks));
	} else {
		float across = 1.0 - abs(at.y * 2.0 - 1.0);
		light = mix(vec3(1.0, 0.72, 0.38) * 1.5, shred_color, smoothstep(0.0, 0.5, at.x)) * across * (1.0 - at.x);
	}
	ALBEDO = light * v_level;
}

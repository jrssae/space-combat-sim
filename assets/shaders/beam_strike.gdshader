// Where a pulsing beam strikes a hull (`BeamDraw`): a white flash that flares as each pulse arrives, and the sparks and glowing chips of
// hull each one throws, in a quad that faces the eye. The instance's scale is its size, its color the halo's. INSTANCE_CUSTOM.x: how many
// pulses have arrived, with the share of the wait for the next. Every spark's way comes from its pulse's number. Added light only.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

const float NEARER = 0.12;
const int SPARKS = 30;
const int CHIPS = 9;
const float LIFE = 2.0;  // how long what a pulse throws is seen, in waits between pulses

varying flat float arrived;

void vertex() {
	arrived = INSTANCE_CUSTOM.x;
	float size = length(MODEL_MATRIX[0].xyz);
	vec3 centre = (VIEW_MATRIX * vec4(MODEL_MATRIX[3].xyz, 1.0)).xyz;
	centre -= normalize(centre) * min(size * NEARER, length(centre) * 0.5);
	MODELVIEW_MATRIX = mat4(vec4(size, 0.0, 0.0, 0.0), vec4(0.0, size, 0.0, 0.0), vec4(0.0, 0.0, size, 0.0), vec4(centre, 1.0));
}

// Three even numbers from 0 to 1 for spark `k` of pulse `n`.
vec3 roll(int n, int k) {
	uvec3 v = uvec3(uint(n + 7), uint(k + 11), uint(n * 31 + k)) * 1664525u + 1013904223u;
	v.x += v.y * v.z; v.y += v.z * v.x; v.z += v.x * v.y;
	v ^= v >> 16u;
	v.x += v.y * v.z; v.y += v.z * v.x; v.z += v.x * v.y;
	return vec3(v >> 8u) / 16777216.0;
}

// The light of what pulse `n` threw, `age` of its life later.
vec3 thrown(vec2 at, int n, float age) {
	vec3 light = vec3(0.0);
	float gone = 1.0 - (1.0 - age) * (1.0 - age);
	float dim = (1.0 - age) * (1.0 - age);
	for (int k = 0; k < SPARKS; k++) {
		vec3 r = roll(n, k);
		vec2 way = vec2(cos(6.28318 * r.x), sin(6.28318 * r.x));
		float far = (0.2 + 0.8 * r.y * r.y) * gone;
		float tail = (0.02 + 0.09 * r.z) * (1.0 - age);
		float on = clamp(dot(at, way), far - tail, far);
		float d = length(at - way * on);
		light += vec3(1.0, 0.86, 0.66) * smoothstep(0.007, 0.001, d) * dim * 6.0;
	}
	for (int k = 0; k < CHIPS; k++) {
		vec3 r = roll(n, k + 64);
		vec2 way = vec2(cos(6.28318 * r.x), sin(6.28318 * r.x));
		vec2 p = at - way * (0.15 + 0.75 * r.y) * age;
		float turn = 6.28318 * r.z + age * (r.y - 0.5) * 9.0;
		p = vec2(p.x * cos(turn) + p.y * sin(turn), p.y * cos(turn) - p.x * sin(turn));
		vec2 half_size = vec2(0.012 + 0.020 * r.z, 0.007 + 0.008 * r.y);
		vec2 out_by = abs(p) - half_size;
		light += vec3(1.0, 0.9, 0.78) * smoothstep(0.004, -0.002, max(out_by.x, out_by.y)) * (1.0 - age) * 1.6;
	}
	return light;
}

void fragment() {
	vec2 at = UV * 2.0 - 1.0;
	float r = length(at);
	int number = int(floor(arrived));
	float share = fract(arrived);
	float flare = arrived < 0.0 ? 0.0 : exp(-share * 4.5);
	float rise = smoothstep(0.88, 1.0, share);  // the head of the next pulse
	flare = max(flare, arrived < -1.0 ? 0.0 : rise);

	float core = exp(-pow(r / (0.05 + 0.10 * flare), 2.0)) * (2.5 + 5.0 * flare);
	float halo = exp(-r * mix(12.0, 6.0, flare)) * (0.5 + 1.0 * flare);
	float angle = atan(at.y, at.x);
	float rays = pow(abs(cos(angle * 3.0 + float(number) * 2.4) * cos(angle * 5.0 - float(number) * 1.7)), 8.0) * exp(-r * 5.0) * flare * 2.5;
	vec3 light = vec3(1.0) * (core + rays) + mix(COLOR.rgb, vec3(1.0, 0.95, 0.85), 0.6) * halo;
	for (int back = 0; back < int(LIFE); back++) {
		if (number - back >= 0) {
			light += thrown(at, number - back, (share + float(back)) / LIFE);
		}
	}
	ALBEDO = light * smoothstep(1.0, 0.45, r) * COLOR.a;
}

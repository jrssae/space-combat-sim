shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled, ambient_light_disabled;
// One glowing bit of a burst, a spray or a bolt's strike: a small ragged splinter of hot metal, no two alike. Some lie along
// their way out as streaks, the others tumble. It cools with its own age from `hot` through `warm` to `ember`. Seen from far
// enough it is a point that never gets thinner than `min_px`, dimmed for what it is drawn too large.

uniform vec3 hot = vec3(4.6, 2.7, 3.8);
uniform vec3 warm = vec3(3.0, 1.0, 1.8);
uniform vec3 ember = vec3(0.9, 0.12, 0.22);
uniform float along = 0.3; // the share that are streaks (their material aligns Y with their way)
uniform vec2 slim = vec2(0.14, 0.4); // width over length, least and most
uniform float min_px = 1.6;
uniform float tumble = 5.0; // turns of the head over, radians a life
// A strike's own first color in place of `hot` (a: 1 to use it).
instance uniform vec4 strike_color = vec4(0.0);

varying flat vec3 glow;
varying flat float seed_at;
varying flat float roundness;

float rand(float n) {
	return fract(sin(n * 91.3458) * 47453.5453);
}

// A smooth wander along `x`, 0 to 1.
float wander(float x) {
	float i = floor(x);
	float f = fract(x);
	return mix(rand(i), rand(i + 1.0), f * f * (3.0 - 2.0 * f));
}

void vertex() {
	float seed = float(INSTANCE_ID) + 17.0 * floor(INSTANCE_CUSTOM.z * 64.0);
	float life = clamp(INSTANCE_CUSTOM.y / max(INSTANCE_CUSTOM.w, 0.05), 0.0, 1.0);
	float size = length(MODEL_MATRIX[0].xyz);
	vec4 eye = VIEW_MATRIX * vec4(MODEL_MATRIX[3].xyz, 1.0);
	float per_m = abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y * 0.5 / max(-eye.z, 0.01);
	vec2 way;
	float foreshortened;
	if (rand(seed + 9.0) < along) {
		vec3 out_way = normalize((VIEW_MATRIX * vec4(MODEL_MATRIX[1].xyz, 0.0)).xyz);
		float shown = length(out_way.xy);
		way = out_way.xy / max(shown, 0.001);
		foreshortened = max(shown, 0.4);
	} else {
		float turn = 6.2832 * rand(seed) + tumble * life * (rand(seed + 3.0) - 0.5);
		way = vec2(cos(turn), sin(turn));
		foreshortened = mix(0.4, 1.0, abs(cos(6.2832 * rand(seed + 1.0) + tumble * life * rand(seed + 5.0))));
	}
	float wide = size * mix(slim.x, slim.y, rand(seed + 2.0));
	float grow = max(1.0, min_px / max(wide * per_m, 0.0001));
	wide *= grow;
	float tall = max(size * foreshortened, wide);
	eye.xy += way * VERTEX.y * tall + vec2(way.y, -way.x) * VERTEX.x * wide;
	POSITION = PROJECTION_MATRIX * eye;
	roundness = 1.0 - smoothstep(1.5, 4.0, tall * per_m);
	seed_at = 40.0 * rand(seed + 6.0);
	vec3 first = mix(hot, strike_color.rgb, strike_color.a);
	vec3 c = mix(first, warm, smoothstep(0.1, 0.6, life));
	c = mix(c, ember, smoothstep(0.55, 1.0, life));
	glow = c * (0.6 + 0.8 * rand(seed + 7.0)) * (1.0 - smoothstep(0.75, 1.0, life)) / pow(grow, 1.2);
}

void fragment() {
	float x = UV.x * 2.0 - 1.0;
	float y = UV.y * 2.0 - 1.0;
	float taper = 1.0 - pow(abs(y), 1.6);
	float bend = 0.5 * (wander(seed_at + y * 1.7) - 0.5);
	float left = taper * mix(0.12, 0.85, wander(seed_at + 11.0 + y * 4.0));
	float right = taper * mix(0.12, 0.85, wander(seed_at + 23.0 + y * 4.6));
	float across = x - bend;
	float edge = across < 0.0 ? left : right;
	float splinter = (1.0 - smoothstep(edge * 0.55, edge + 0.08, abs(across))) * mix(0.35, 1.3, wander(seed_at + 31.0 + y * 6.0));
	float point = 1.0 - smoothstep(0.1, 1.0, length(vec2(x, y)));
	ALBEDO = glow * mix(splinter, point, roundness);
}

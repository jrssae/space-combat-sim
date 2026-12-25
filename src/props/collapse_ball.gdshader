shader_type spatial;
render_mode unshaded, depth_draw_never, cull_disabled, shadows_disabled, skip_vertex_transform;
// A battlecrab's ball of energy: a white-hot round core in a blue-white glow with a ragged fringe of short, uneven spikes that flicker.
// The bright parts cover what is behind them, so the ball stays blue-white before an orange funnel. A quad that faces the camera, sized by the node's scale.

instance uniform float level = 1.0;
instance uniform float seconds = 0.0;
uniform vec3 core_color : source_color = vec3(0.93, 0.95, 1.0);
uniform vec3 glow_color : source_color = vec3(0.42, 0.5, 1.0);
uniform float brightness = 6.0;
// The core's radius in the quad, and how far past it the longest spikes reach.
uniform float core_at = 0.2;
uniform float spike_reach = 0.22;
uniform float spikes = 34.0;

varying float v_turn;

float hash(float n) {
	return fract(sin(n * 127.1) * 43758.5453);
}

void vertex() {
	vec3 middle = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float size = length(MODEL_MATRIX[0].xyz);
	VERTEX = (VIEW_MATRIX * vec4(middle, 1.0)).xyz + vec3(VERTEX.xy * size, 0.0);
}

// The length of the fringe that way: spikes of uneven length, each changing by itself.
float fringe(float turn, float count, float step_s) {
	float at = turn * count;
	float n = floor(at);
	float long_now = mix(hash(mod(n, count) + step_s), hash(mod(n, count) + step_s + 1.0), fract(seconds * 9.0));
	float across = abs(fract(at) - 0.5) * 2.0;
	return long_now * pow(1.0 - across, 1.6);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float d = length(p);
	float turn = atan(p.y, p.x) / TAU + 0.5;
	float step_s = floor(seconds * 9.0);
	float spike = max(fringe(turn, spikes, step_s), 0.7 * fringe(fract(turn + 0.013), spikes * 1.7, step_s + 31.0));
	float rim = core_at * 0.86 + spike_reach * spike;
	float core = 1.0 - smoothstep(core_at * 0.7, core_at * 1.05, d);
	float spiky = (1.0 - smoothstep(rim * 0.72, rim, d)) * (1.0 - core);
	float glow = 0.3 * exp(-d * d * 9.0) * (1.0 - smoothstep(0.6, 1.0, d));
	vec3 light = (core_color * (core * brightness + spiky * brightness * 0.45) + glow_color * (glow * brightness * 0.45 + spiky * 0.8)) * level;
	float cover = clamp(core + spiky + glow, 0.004, 1.0) * clamp(level, 0.004, 1.0);
	ALBEDO = light / cover;
	ALPHA = cover;
}

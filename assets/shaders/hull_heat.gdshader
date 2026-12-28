shader_type spatial;
// A hull that overheats (src/capital/capital_overheat.gd), laid over its own paint: the heat exchangers it lost are charred, with a few embers
// while the reactor runs hot, and the rest of the body glows, dull red at first and then orange, from the reactor outward.
render_mode blend_mix, depth_draw_never, cull_back;

const int MOST = 8;

/// Per exchanger: the way out from the ship's axis to it, and 1 once it is lost. They begin `from_m` off the axis.
uniform vec4 ways[MOST];
uniform int count = 0;
uniform float from_m = 40.0;
/// How hot the reactor is, 0 to 1, where it lies along the ship, and how far the glow goes at last, m.
uniform float heat = 0.0;
uniform float reactor_z = 0.0;
uniform float reach_m = 100.0;

instance uniform vec3 piece_offset = vec3(0.0);

varying vec3 at;

void vertex() {
	at = VERTEX + piece_offset;
}

float hash(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

float noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x), mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
			mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x), mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

void fragment() {
	float charred = 0.0;
	float outward = 0.0;
	for (int i = 0; i < min(count, MOST); i++) {
		float along = dot(at.xy, ways[i].xy);
		float aside = length(at.xy - along * ways[i].xy);
		float on = step(from_m, along) * step(aside, 6.0);
		outward = max(outward, on);
		charred = max(charred, on * ways[i].w);
	}
	float grain = 0.6 * noise(at * 0.05) + 0.4 * noise(at * 0.13);
	// The glow: how near the reactor, against how far the heat has come. It stays on the body: the booms and what stands on them run cool.
	float aside_m = length(at.xy);
	float off = abs(at.z - reactor_z) / reach_m;
	float body = (1.0 - smoothstep(0.9 * from_m, 1.25 * from_m, aside_m)) * (1.0 - outward);
	float front = smoothstep(0.0, 0.8, heat * 1.9 - off - 0.35 * grain) * body;
	float beat = 1.0 - 0.14 * heat * (0.5 + 0.5 * sin(TIME * mix(2.0, 8.0, heat)));
	float glow = front * pow(heat, 0.6) * beat;
	vec3 hot = mix(vec3(0.8, 0.03, 0.003), vec3(1.0, 0.17, 0.025), smoothstep(0.3, 1.0, glow));
	float cracks = smoothstep(0.70, 0.86, 0.5 * noise(at * 0.9) + 0.5 * noise(at * 0.33));
	float embers = charred * cracks * heat;
	ALBEDO = vec3(0.008, 0.007, 0.007);
	ROUGHNESS = 0.95;
	METALLIC = 0.0;
	EMISSION = hot * glow * (0.5 + 1.6 * grain) + vec3(1.0, 0.16, 0.02) * embers;
	ALPHA = clamp(max(charred * (0.84 + 0.14 * grain), 0.5 * glow), 0.0, 1.0);
}

shader_type spatial;
render_mode unshaded, blend_premul_alpha, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled, ambient_light_disabled;
// A torn scrap of hull thrown out by an explosion: a ragged strip facing the camera and tumbling slowly, its inside red hot
// in patches, its torn edge glowing pink-white along one side only. It cools with its own age and is gone at its end.

uniform vec3 edge_hot = vec3(5.0, 3.6, 4.2);
uniform vec3 edge_cold = vec3(0.9, 0.22, 0.28);
uniform vec3 inside_hot = vec3(1.2, 0.14, 0.26);
uniform float tumble = 3.0;
uniform float min_px = 3.0;

varying flat vec4 shape;  // turn, squeeze, length, seed
varying flat vec2 state;  // life, dimming

float rand(float n) {
	return fract(sin(n * 91.3458) * 47453.5453);
}

float cell(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(cell(i), cell(i + vec2(1.0, 0.0)), f.x), mix(cell(i + vec2(0.0, 1.0)), cell(i + vec2(1.0, 1.0)), f.x), f.y);
}

void vertex() {
	float seed = float(INSTANCE_ID) + 17.0 * floor(INSTANCE_CUSTOM.z * 64.0);
	float life = clamp(INSTANCE_CUSTOM.y / max(INSTANCE_CUSTOM.w, 0.05), 0.0, 1.0);
	float size = length(MODEL_MATRIX[0].xyz);
	vec4 eye = VIEW_MATRIX * vec4(MODEL_MATRIX[3].xyz, 1.0);
	float px = size * abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y * 0.5 / max(-eye.z, 0.01);
	float grow = max(1.0, min_px / max(px, 0.0001));
	eye.xy += VERTEX.xy * size * grow;
	POSITION = PROJECTION_MATRIX * eye;
	float over = 6.2832 * rand(seed + 1.0) + tumble * life * (0.4 + rand(seed + 5.0));
	shape = vec4(6.2832 * rand(seed) + tumble * life * (rand(seed + 3.0) - 0.5), mix(0.35, 1.0, abs(cos(over))),
			mix(2.0, 4.2, rand(seed + 2.0)), rand(seed + 8.0) * 50.0);
	state = vec2(life, 1.0 / pow(grow, 1.5));
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float s = sin(shape.x);
	float c = cos(shape.x);
	p = mat2(vec2(c, s), vec2(-s, c)) * p;
	p.x /= shape.y;
	vec2 q = p + 0.55 * (vec2(noise(p * 2.3 + shape.w), noise(p * 2.3 + shape.w + 9.0)) - 0.5);
	float ragged = 0.34 * (noise(p * 7.0 + shape.w * 2.0) - 0.5);
	float d = length(q * vec2(1.0, shape.z)) - 0.72 + ragged; // under 0: on the scrap
	float px = max(fwidth(d), 0.0001);
	float on = 1.0 - smoothstep(-px, px, d);
	float lit = smoothstep(-0.1, 0.5, p.y * 1.4 + 0.9 * (noise(p * 3.0 + shape.w + 4.0) - 0.5));
	float rim = on * (1.0 - smoothstep(0.02, 0.3, -d)) * lit;
	float gone = 1.0 - smoothstep(0.75, 1.0, state.x);
	float heat = 1.0 - smoothstep(0.0, 0.9, state.x);
	vec3 body = inside_hot * heat * pow(noise(p * 4.0 + shape.w), 1.5);
	vec3 edge = mix(edge_cold, edge_hot, heat);
	ALBEDO = (body * on + edge * rim) * gone * state.y;
	ALPHA = on * 0.92 * gone * state.y;
}

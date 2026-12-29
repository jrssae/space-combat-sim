shader_type spatial;
// Hot gas out of a stump (src/capital/heat_vents.gd): light added along a cone, torn by noise that runs outward. Its instance's custom data
// is how strongly it blows and which stump it is.
render_mode blend_add, unshaded, depth_draw_never, cull_disabled, shadows_disabled;

uniform float long_m = 60.0;
uniform vec3 near_color : source_color = vec3(1.0, 0.62, 0.32);
uniform vec3 far_color : source_color = vec3(0.55, 0.42, 0.40);

varying float along;
varying float strength;
varying float which;

void vertex() {
	along = VERTEX.y / long_m + 0.5;
	strength = INSTANCE_CUSTOM.x;
	which = INSTANCE_CUSTOM.y;
}

float hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

void fragment() {
	float up = clamp(along, 0.0, 1.0);  // under MSAA a pixel at the edge may be worked out past either end, where the light has no value
	float turn = abs(UV.x * 2.0 - 1.0) * 6.0;  // the same at both sides of the seam
	float puff = 0.6 * noise(vec2(turn + which * 7.0, up * 5.0 - TIME * 2.6)) + 0.4 * noise(vec2(turn * 2.3, up * 13.0 - TIME * 5.1));
	float edge = pow(abs(dot(normalize(NORMAL), normalize(VIEW))), 1.5);
	float fade = pow(1.0 - up, 1.6) * smoothstep(0.0, 0.04, up);
	float light = strength * fade * edge * smoothstep(0.25, 0.8, puff + 0.25 * (1.0 - up));
	ALBEDO = mix(near_color, far_color, smoothstep(0.0, 0.5, up)) * light * 1.8;
	ALPHA = 1.0;
}

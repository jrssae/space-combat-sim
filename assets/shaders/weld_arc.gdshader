// The welder's arc (`WeldArc`): a strip turned to the eye from the tool to the hull, two thin threads in it that jump about many times
// a second. The quad's own x runs along the strip, its y across. Added light only.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled, skip_vertex_transform;

uniform vec3 from;
uniform vec3 to;
uniform float wide_m = 0.5;
// s it has burned: the arc stands still with the game.
uniform float burned_s = 0.0;
uniform vec3 color = vec3(0.55, 1.1, 3.6);

float dice(float a, float b) {
	return fract(sin(a * 127.1 + b * 311.7) * 43758.5453) * 2.0 - 1.0;
}

float thread(float along, float seed) {
	float at = along * 9.0;
	float corner = mix(dice(floor(at), seed), dice(floor(at) + 1.0, seed), fract(at));
	return corner * 0.55 * smoothstep(0.0, 0.12, along) * smoothstep(1.0, 0.88, along);
}

void vertex() {
	vec3 a = (MODELVIEW_MATRIX * vec4(from, 1.0)).xyz;
	vec3 b = (MODELVIEW_MATRIX * vec4(to, 1.0)).xyz;
	vec3 at = mix(a, b, UV.x);
	vec3 across = cross(b - a, at);
	VERTEX = at + across / max(length(across), 1e-5) * (UV.y - 0.5) * wide_m;
	NORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	float y = (UV.y - 0.5) * 2.0;
	float beat = floor(burned_s * 40.0);
	float light = 0.0;
	for (int k = 0; k < 2; k++) {
		float off = abs(y - thread(UV.x, beat + float(k) * 71.0));
		light += smoothstep(0.10, 0.0, off) * 3.0 + exp(-off * 7.0) * 0.5;
	}
	light *= 0.7 + 0.3 * dice(beat, 3.0);
	ALBEDO = (color + vec3(max(light - 1.4, 0.0))) * light * smoothstep(1.0, 0.7, abs(y));
}

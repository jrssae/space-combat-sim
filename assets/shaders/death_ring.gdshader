// The flat, bright ring one blast of the station's death drives out from the hull: a thin white hot rim, yellow and coral toward the inside,
// with streaks that point away from its middle. Drawn on a flat square whose scale is its size; `strength` fades it.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled, ambient_light_disabled;

uniform float strength = 0.0;
uniform sampler3D noise_map : filter_linear, repeat_enable;

void fragment() {
	vec2 at = UV * 2.0 - 1.0;
	float r = length(at);
	vec2 way = at / max(r, 1e-4);
	float streaks = textureLod(noise_map, vec3(way * 4.0, r * 0.4), 0.0).r;
	float rim = exp(-pow((r - 0.9) / 0.05, 2.0));
	float skirt = smoothstep(0.25, 0.9, r) * (1.0 - smoothstep(0.9, 0.96, r)) * smoothstep(0.35, 0.75, streaks);
	ALBEDO = strength * (vec3(1.0, 0.72, 0.3) * rim * 4.0 + vec3(1.0, 0.26, 0.1) * skirt * 1.1);
}

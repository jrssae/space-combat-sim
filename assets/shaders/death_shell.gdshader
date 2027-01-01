// The thin ring of dust the station's last fireball drives out: a sphere of which only the band near its outline is seen, soft to both sides
// and broken into streaks that point away from its middle. Nothing is drawn inside it. Its scale is its size; `strength` fades it.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_back, shadows_disabled, fog_disabled, ambient_light_disabled;

uniform float strength = 0.0;
uniform vec3 tint : source_color = vec3(0.86, 0.74, 0.72);
uniform sampler3D noise_map : filter_linear, repeat_enable;

void fragment() {
	float facing = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float r = sqrt(1.0 - facing * facing);  // how far out from its middle on the picture, 1 at the outline
	vec2 way = normalize(NORMAL.xy + 1e-5);
	float wander = 0.07 * (textureLod(noise_map, vec3(way * 0.9, 0.7), 0.0).r - 0.5);
	float band = smoothstep(0.5, 0.84, r + wander) * (1.0 - smoothstep(0.84, 0.985, r + wander));
	float patches = textureLod(noise_map, vec3(way * 0.35, 0.2), 0.0).r;
	float streaks = textureLod(noise_map, vec3(way * 5.0, r * 0.6), 0.0).r;
	float grains = smoothstep(0.62, 0.8, textureLod(noise_map, vec3(way * r * 11.0, r * 2.0), 0.0).r);
	ALBEDO = tint * strength * band * (0.2 + 1.0 * smoothstep(0.25, 0.75, patches)) * (0.55 + 0.35 * smoothstep(0.3, 0.8, streaks) + 0.9 * grains);
}

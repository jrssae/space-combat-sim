// The thin round shell of dust and gas the station's last fireball blows out: a sphere seen only where the eye looks along its skin, torn
// into wisps by noise. Its scale is its size; `strength` fades it.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled, ambient_light_disabled;

uniform float strength = 0.0;
uniform float thin = 2.2;
uniform vec3 tint : source_color = vec3(1.0, 0.7, 0.62);
uniform sampler3D noise_map : filter_linear, repeat_enable;

varying vec3 v_at;

void vertex() {
	v_at = VERTEX;
}

void fragment() {
	float facing = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float rim = pow(1.0 - facing, thin) * smoothstep(0.0, 0.7, facing);
	float wisp = textureLod(noise_map, v_at * 0.7, 0.0).r * 0.45 + textureLod(noise_map, v_at * 2.9 + 0.4, 0.0).r * 0.3 + textureLod(noise_map, v_at * 9.0, 0.0).r * 0.25;
	ALBEDO = tint * strength * (rim + 0.008) * smoothstep(0.25, 0.75, wisp);
}

// The station's frame, seen once its plating has burnt off: hoops and long beams, white hot when the fire bares them, then breaking up.
// A corner's CUSTOM0 holds when the fire reaches it (r, s) and how long its stretch lasts (g, s).
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_opaque, cull_disabled, shadows_disabled, fog_disabled, ambient_light_disabled;

uniform float now = -1000.0;
uniform sampler3D noise_map : filter_linear, repeat_enable;

varying vec3 v_at;
varying vec2 v_time;

void vertex() {
	v_at = VERTEX;
	v_time = CUSTOM0.xy;
	float loose = max(now - CUSTOM0.x - 0.6 * CUSTOM0.y, 0.0);
	VERTEX += normalize(vec3(VERTEX.xy, 0.0) + 0.001) * loose * 70.0;
}

void fragment() {
	float t = (now - v_time.x) / v_time.y;
	float n = textureLod(noise_map, v_at / 900.0, 0.0).r * 0.6 + textureLod(noise_map, v_at / 260.0, 0.0).r * 0.4;
	if (t < 0.12 || t > 0.35 + 1.1 * n) {
		discard;
	}
	float heat = clamp(1.25 - t + 0.6 * (n - 0.5), 0.0, 1.0);
	ALBEDO = mix(vec3(0.5, 0.05, 0.02), vec3(1.0, 0.6, 0.25), heat) * (0.3 + 3.0 * heat * heat);
}

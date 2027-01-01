// The coral light a blast of the station's death throws into the picture round it: a soft additive quad that faces the camera, bright next
// to the fire and gone soon. Its instances are laid out as the fire's (`death_fire.gdshader`): place; velocity and birth; size (km),
// life (s), strength, how pale it is. Over hull that stands in front of its middle it only leaves a haze, so the hull never looks thin.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, depth_test_disabled, cull_disabled, shadows_disabled, fog_disabled, ambient_light_disabled;

uniform float now = -1000.0;
uniform sampler2D depth_map : hint_depth_texture, filter_nearest;

const float HAZE = 0.22;

varying flat vec2 v_state;  // strength now, pale
varying vec2 v_at;

void vertex() {
	float age = now - INSTANCE_CUSTOM.w;
	float t = age / COLOR.g;
	if (t <= 0.0 || t >= 1.0) {
		POSITION = vec4(0.0, 0.0, -10.0, 1.0);
	} else {
		vec4 eye = VIEW_MATRIX * vec4(MODEL_MATRIX[3].xyz, 1.0);
		v_at = VERTEX.xy * 2.0;
		eye.xy += v_at * COLOR.r * 1000.0 * length(MODEL_MATRIX[0].xyz) * (0.6 + 0.4 * smoothstep(0.0, 0.3, t));
		POSITION = PROJECTION_MATRIX * eye;
		v_state = vec2(COLOR.b * smoothstep(0.0, 0.08, t) * pow(1.0 - t, 1.5), COLOR.a);
	}
}

void fragment() {
	float r = length(v_at);
	float left = max(1.0 - r, 0.0);
	float soft = left * left * (0.1 + 0.9 * exp(-5.5 * r));
	float empty = texture(depth_map, SCREEN_UV).r <= 0.0 ? 1.0 : HAZE;
	ALBEDO = mix(vec3(1.0, 0.3, 0.22), vec3(1.0, 0.52, 0.38), v_state.y * exp(-3.0 * r)) * soft * v_state.x * empty;
	// A little grain, so the wide faint glow shows no rings.
	ALBEDO *= 0.93 + 0.14 * fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
}

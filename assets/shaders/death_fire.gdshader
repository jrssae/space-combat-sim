// The fire of the station's death: hundreds of soft fireballs, each a quad that faces the camera, whose whole life is worked out here from
// `now`. An instance holds where it starts (its place), its velocity and birth (custom data: xyz m/s, w s), and in its color its size
// (r, km), its life (g, s), its seed (b) and how hot it burns (a). Premultiplied: the thin coral rim only adds its light, so rims that
// overlap run together into one fire; the yellow body covers what is behind it, so it never adds up to plain white.
shader_type spatial;
render_mode unshaded, blend_premul_alpha, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled, ambient_light_disabled;

uniform float now = -1000.0;
uniform sampler3D noise_map : filter_linear, repeat_enable;
uniform float energy = 1.0;

varying flat vec3 v_state;  // age share, seed, hot
varying vec2 v_at;
varying vec2 v_whole;  // where on the whole fire, km: its hot patches run on from one fireball to the next

void vertex() {
	float age = now - INSTANCE_CUSTOM.w;
	float life = COLOR.g;
	if (age <= 0.0 || age >= life) {
		POSITION = vec4(0.0, 0.0, -10.0, 1.0);
	} else {
		float t = age / life;
		float scale = length(MODEL_MATRIX[0].xyz);
		float size = 1.25 * COLOR.r * 1000.0 * scale * (0.25 + 0.75 * (1.0 - exp(-4.5 * t))) * (1.0 + 0.25 * t);
		vec3 place = MODEL_MATRIX[3].xyz + mat3(MODEL_MATRIX) * (INSTANCE_CUSTOM.xyz * age);
		vec4 eye = VIEW_MATRIX * vec4(place, 1.0);
		float turn = COLOR.b * 40.0 + t * (COLOR.b - 0.5) * 1.4;
		vec2 corner = VERTEX.xy * 2.0;
		v_at = corner;
		corner = mat2(vec2(cos(turn), sin(turn)), vec2(-sin(turn), cos(turn))) * corner;
		v_whole = (eye.xy + corner * size) / (1000.0 * scale);
		// Stood in front of the hull it wraps by most of its radius, so the hull never cuts it in a straight line.
		float reach = min(size * 0.6, max(-eye.z - 60.0, 0.0));
		float closer = (-eye.z - reach) / max(-eye.z, 1.0);
		eye.xyz *= closer;
		eye.xy += corner * size * closer;
		POSITION = PROJECTION_MATRIX * eye;
		v_state = vec3(t, COLOR.b, COLOR.a);
	}
}

void fragment() {
	float t = v_state.x;
	float r = length(v_at);
	if (r >= 1.0) {
		discard;
	}
	float soft = (1.0 - r * r) * (1.0 - r * r);
	vec3 own = vec3(v_at * 0.5, 0.0) + vec3(v_state.y * 7.0, v_state.y * 3.0 - t * 0.25, v_state.y * 11.0 + t * 0.12);
	float patches = textureLod(noise_map, vec3(v_whole * 0.33, now * 0.03), 0.0).r;
	float mid = textureLod(noise_map, own, 0.0).r;
	float fine = textureLod(noise_map, own * 3.1 + mid * 0.3, 0.0).r;
	float n = 0.45 * patches + 0.35 * mid + 0.2 * fine;
	float age = smoothstep(0.0, 0.05, t) * (1.0 - smoothstep(0.3, 1.0, t));
	float d = clamp(soft * (0.2 + 1.55 * smoothstep(0.22, 0.78, n)) * (0.75 + 0.35 * v_state.z) * age, 0.0, 1.0);
	vec3 fire = mix(vec3(1.0, 0.2, 0.13), vec3(1.0, 0.36, 0.1), smoothstep(0.12, 0.34, d));
	fire = mix(fire, vec3(1.0, 0.72, 0.13), smoothstep(0.3, 0.55, d));
	// The hottest patches are pale, a little to the blue.
	fire = mix(fire, vec3(0.78, 0.9, 0.95), smoothstep(0.7, 0.95, d));
	float cover = smoothstep(0.16, 0.55, d);
	ALBEDO = fire * energy * mix(0.55 * d, 1.0, cover);
	ALPHA = 0.95 * cover;
}

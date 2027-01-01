// The fire of the station's death: hundreds of rolling fireballs, each a quad that faces the camera, whose whole life is worked out here from
// `now`. An instance holds where it starts (its place), its velocity and birth (custom data: xyz m/s, w s), and in its color its size
// (r, km), its life (g, s), its seed (b) and how white it burns (a). Premultiplied, and nearly opaque where it is hot, so that fireballs behind one another do not add up to plain white.
shader_type spatial;
render_mode unshaded, blend_premul_alpha, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled, ambient_light_disabled;

uniform float now = -1000.0;
uniform sampler3D noise_map : filter_linear, repeat_enable;
uniform float energy = 1.4;

varying flat vec4 v_state;  // age share, seed, white, size (m)
varying vec2 v_at;

void vertex() {
	float age = now - INSTANCE_CUSTOM.w;
	float life = COLOR.g;
	if (age <= 0.0 || age >= life) {
		POSITION = vec4(0.0, 0.0, -10.0, 1.0);
	} else {
		float t = age / life;
		float size = COLOR.r * 1000.0 * length(MODEL_MATRIX[0].xyz) * (0.22 + 0.78 * (1.0 - exp(-4.5 * t))) * (1.0 + 0.25 * t);
		vec3 place = MODEL_MATRIX[3].xyz + mat3(MODEL_MATRIX) * (INSTANCE_CUSTOM.xyz * age);
		vec4 eye = VIEW_MATRIX * vec4(place, 1.0);
		float turn = COLOR.b * 40.0 + t * (COLOR.b - 0.5) * 1.4;
		vec2 corner = VERTEX.xy * 2.0;
		v_at = corner;
		corner = mat2(vec2(cos(turn), sin(turn)), vec2(-sin(turn), cos(turn))) * corner;
		// Stood in front of the hull it wraps by most of its radius, so the hull never cuts it in a straight line.
		float reach = min(size * 0.75, max(-eye.z - 60.0, 0.0));
		float closer = (-eye.z - reach) / max(-eye.z, 1.0);
		eye.xyz *= closer;
		eye.xy += corner * size * closer;
		POSITION = PROJECTION_MATRIX * eye;
		v_state = vec4(t, COLOR.b, COLOR.a, size);
	}
}

void fragment() {
	float t = v_state.x;
	float r = length(v_at);
	if (r >= 1.0) {
		discard;
	}
	float dome = sqrt(1.0 - r * r);
	vec3 ball = vec3(v_at, dome);
	vec3 q = ball * 0.42 + vec3(v_state.y * 7.0, v_state.y * 3.0 - t * 0.22, v_state.y * 11.0 + t * 0.1);
	float big = textureLod(noise_map, q, 0.0).r;
	float mid = textureLod(noise_map, q * 2.3 + big * 0.35, 0.0).r;
	float fine = textureLod(noise_map, q * 5.6 + mid * 0.3, 0.0).r;
	float n = 0.58 * big + 0.3 * mid + 0.12 * fine;
	// The billows: a ball whose rim is eaten in by the noise, more and more as it ages.
	float body = (1.0 - r) * 1.25 + (n - 0.5) * (1.1 + 0.9 * t) - 0.1 - 0.35 * t * t;
	float cover = smoothstep(0.0, 0.42, body);
	float heat = clamp((1.0 - t * 1.1) * (0.6 + 0.6 * dome) + (n - 0.5) * 1.25 + 0.3 * v_state.z - 0.1, 0.0, 1.0);
	vec3 fire = mix(vec3(0.02, 0.004, 0.003), vec3(0.62, 0.07, 0.03), smoothstep(0.05, 0.3, heat));
	fire = mix(fire, vec3(1.0, 0.34, 0.1), smoothstep(0.25, 0.48, heat));
	fire = mix(fire, vec3(1.0, 0.82, 0.3), smoothstep(0.42, 0.68, heat));
	// The hottest patches are pale, a little to the blue.
	fire = mix(fire, vec3(0.8, 0.9, 1.0), smoothstep(0.78, 0.98, heat) * 0.85);
	float light = energy * (0.35 + 0.65 * heat);
	float gone = 1.0 - smoothstep(0.55, 1.0, t);
	float seen = cover * gone * smoothstep(0.0, 0.03, t);
	ALBEDO = fire * light * seen;
	ALPHA = seen * mix(0.7, 0.96, smoothstep(0.25, 0.6, heat));
}

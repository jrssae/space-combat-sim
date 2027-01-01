shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_back;
// The fireball of an explosion (architecture §15.7): unshaded and additive, animated 3D value noise, a blackbody
// ramp from white-blue (about 6 000 K) through yellow and orange (3 000 to 1 500 K) to smoke dark, and a soft fresnel
// edge so the sphere does not read as a sphere. One instance of `ExplosionPool`'s multimesh (M10-T11): its custom data holds
// its age in seconds (r), which drives everything, and a noise seed (g), so neighbours do not boil alike; the scale is the pool's.
// A capital's fireball is hundreds of metres wide and seen from close by: past `detail_from_m` it gains smaller flames and a ragged
// rim, so it shows no clean edge and no bare patches. A smaller one is drawn without them, unless its noise seed is below zero.
// A fire of another color says how far its green (b) and blue (a) fall short of its red: it burns from that color to white, not down the
// blackbody ramp.

uniform float duration = 1.5;
uniform float intensity = 3.0;
uniform float colored_intensity = 1.5;
uniform float noise_scale = 2.6;
uniform float detail_from_m = 250.0;
uniform float detail_full_m = 500.0;

varying vec3 v_obj;
varying float age;
varying flat float detail;
varying flat vec3 flame;

float hash(vec3 p) {
	p = fract(p * 0.3183099 + vec3(0.1, 0.2, 0.3));
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float vnoise(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	float n000 = hash(i + vec3(0.0, 0.0, 0.0));
	float n100 = hash(i + vec3(1.0, 0.0, 0.0));
	float n010 = hash(i + vec3(0.0, 1.0, 0.0));
	float n110 = hash(i + vec3(1.0, 1.0, 0.0));
	float n001 = hash(i + vec3(0.0, 0.0, 1.0));
	float n101 = hash(i + vec3(1.0, 0.0, 1.0));
	float n011 = hash(i + vec3(0.0, 1.0, 1.0));
	float n111 = hash(i + vec3(1.0, 1.0, 1.0));
	return mix(mix(mix(n000, n100, f.x), mix(n010, n110, f.x), f.y), mix(mix(n001, n101, f.x), mix(n011, n111, f.x), f.y), f.z);
}

// heat 1 = about 6 000 K (white with a blue tint), 0.55 = 3 000 K (yellow-orange), 0.25 = 1 500 K (deep red), 0 = smoke.
vec3 blackbody_ramp(float heat) {
	vec3 smoke = vec3(0.02, 0.018, 0.016);
	vec3 red = vec3(0.9, 0.16, 0.03);
	vec3 orange = vec3(1.0, 0.55, 0.12);
	vec3 white = vec3(1.0, 0.95, 0.85);
	vec3 blue_white = vec3(0.85, 0.92, 1.0);
	vec3 c = mix(smoke, red, smoothstep(0.0, 0.25, heat));
	c = mix(c, orange, smoothstep(0.25, 0.55, heat));
	c = mix(c, white, smoothstep(0.55, 0.85, heat));
	return mix(c, blue_white, smoothstep(0.85, 1.0, heat));
}

vec3 colored_ramp(float heat, vec3 color) {
	vec3 c = color * color * smoothstep(0.05, 0.6, heat);
	return mix(c, mix(color, vec3(1.0), 0.75), smoothstep(0.55, 0.95, heat));
}

void vertex() {
	v_obj = VERTEX + vec3(INSTANCE_CUSTOM.g * 17.0);
	age = INSTANCE_CUSTOM.r;
	detail = INSTANCE_CUSTOM.g < 0.0 ? 1.0 : smoothstep(detail_from_m, detail_full_m, length(MODEL_MATRIX[0].xyz));
	flame = vec3(1.0, 1.0 - INSTANCE_CUSTOM.b, 1.0 - INSTANCE_CUSTOM.a);
}

void fragment() {
	float life = clamp(age / duration, 0.0, 1.0);
	vec3 p = v_obj * noise_scale;
	float n = 0.6 * vnoise(p + vec3(0.0, -age * 1.4, 0.0)) + 0.4 * vnoise(p * 2.3 - vec3(age * 0.6, age * 1.1, age * 0.5));
	float lick = 0.0;
	if (detail > 0.0) {
		// Smaller flames, each octave drifting its own way and bent by the last, so none lines up with another.
		float a = vnoise(p.zxy * 3.1 + vec3(7.3, -age * 2.1, 2.9) + n * 1.7);
		float b = vnoise(p.yzx * 7.9 + vec3(-age * 2.6, 11.7, age * 1.9) + a * 1.9);
		float c = vnoise(p * 19.0 + vec3(3.1, -age * 3.4, 5.3) + b * 2.3);
		lick = 0.55 * a + 0.33 * b + 0.12 * c;
		n = clamp(n + detail * 0.7 * (lick - 0.5), 0.0, 1.0);
	}
	// Hot core early, cooling with age; the noise makes it patchy and the patches cool at different rates.
	float heat = clamp((1.0 - life) * (0.55 + 0.9 * n) - 0.12 * life, 0.0, 1.0);
	float facing = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float edge = pow(facing, 2.4); // soft fresnel edge: bright where we look through the middle of the ball, gone at the rim
	// Tongues of flame in place of the rim: some reach the edge, others end short of it.
	edge = mix(edge, pow(clamp((facing - 0.5 * lick * lick - 0.02) / 0.85, 0.0, 1.0), 2.1), detail);
	float fade = 1.0 - smoothstep(0.55, 1.0, life);
	float cloud = smoothstep(0.18, 0.7, n + 0.35 * (1.0 - life)); // patchy: gaps where the noise is low
	float alpha = clamp(edge * fade * cloud * 1.3, 0.0, 1.0);
	if (flame.g + flame.b < 1.999) {  // torn wisps rather than a ball: they lie thick on one another
		float wisp = 0.5 * vnoise(p * 1.7 - vec3(0.0, age * 1.9, 0.0)) + 0.32 * vnoise(p * 4.1 + age) + 0.18 * vnoise(p * 9.3 - age * 2.0);
		ALBEDO = colored_ramp(heat, flame) * colored_intensity * (0.3 + heat);
		ALPHA = smoothstep(0.32, 0.85, wisp + 0.8 * facing - 0.5 - 0.3 * life) * fade;
	} else {
		ALBEDO = blackbody_ramp(heat) * intensity * (0.4 + heat);
		ALPHA = alpha;
	}
}

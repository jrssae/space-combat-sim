// Scraps of plating thrown out by the station's death, thousands in one draw: each a small bent sheet that flies straight on from its birth
// and tumbles, red hot at first, then cooling to dark metal the sun catches. Laid out as the fire's (`death_fire.gdshader`): place;
// velocity and birth; size (km), life (s), seed, how hot it starts. It never gets smaller on the picture than `min_px`, but dimmer.
shader_type spatial;
render_mode unshaded, blend_premul_alpha, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled, ambient_light_disabled;

uniform float now = -1000.0;
uniform float min_px = 2.2;
uniform vec3 to_sun = vec3(0.0, 1.0, 0.0);
uniform vec3 sun_light = vec3(1.0);
uniform sampler3D noise_map : filter_linear, repeat_enable;

varying flat vec3 v_state;  // heat, shown, seed
varying vec3 v_normal;
varying vec2 v_at;

float rand(float n) {
	return fract(sin(n * 91.3458) * 47453.5453);
}

mat3 turned(vec3 axis, float angle) {
	float s = sin(angle);
	float c = cos(angle);
	float k = 1.0 - c;
	return mat3(vec3(k * axis.x * axis.x + c, k * axis.x * axis.y + s * axis.z, k * axis.x * axis.z - s * axis.y),
			vec3(k * axis.x * axis.y - s * axis.z, k * axis.y * axis.y + c, k * axis.y * axis.z + s * axis.x),
			vec3(k * axis.x * axis.z + s * axis.y, k * axis.y * axis.z - s * axis.x, k * axis.z * axis.z + c));
}

void vertex() {
	float age = now - INSTANCE_CUSTOM.w;
	float t = age / COLOR.g;
	if (t <= 0.0 || t >= 1.0) {
		POSITION = vec4(0.0, 0.0, -10.0, 1.0);
	} else {
		float seed = COLOR.b * 1000.0;
		vec3 place = MODEL_MATRIX[3].xyz + mat3(MODEL_MATRIX) * (INSTANCE_CUSTOM.xyz * age);
		vec4 eye = VIEW_MATRIX * vec4(place, 1.0);
		float size = COLOR.r * 1000.0 * length(MODEL_MATRIX[0].xyz);
		float px = size * abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y * 0.5 / max(-eye.z, 0.01);
		float grow = max(1.0, min_px / max(px, 0.0001));
		vec3 axis = normalize(vec3(rand(seed) - 0.5, rand(seed + 1.0) - 0.5, rand(seed + 2.0) - 0.5) + 0.001);
		mat3 spin = turned(axis, 6.28 * rand(seed + 3.0) + age * mix(0.5, 3.5, rand(seed + 4.0)));
		vec3 at = VERTEX * vec3(1.0, mix(0.25, 0.8, rand(seed + 5.0)), mix(0.3, 1.0, rand(seed + 6.0)));
		vec3 local = spin * at * size * grow;
		v_normal = mat3(VIEW_MATRIX) * (spin * NORMAL);
		eye.xyz += mat3(VIEW_MATRIX) * local;
		POSITION = PROJECTION_MATRIX * eye;
		v_at = UV;
		float heat = COLOR.a * exp(-1.3 * t);
		v_state = vec3(heat, (1.0 - smoothstep(0.7, 1.0, t)) / pow(grow, 0.75), seed);
	}
}

void fragment() {
	// Crumpled and torn: eaten in from its edges, hotter in some places than in others.
	vec2 from_edge = min(v_at, 1.0 - v_at);
	float torn = textureLod(noise_map, vec3(v_at * 0.45, v_state.z * 0.37), 0.0).r;
	float bits = textureLod(noise_map, vec3(v_at * 1.5, v_state.z * 0.61), 0.0).r;
	if (min(from_edge.x, from_edge.y) < 0.42 * smoothstep(0.3, 0.75, torn) * (0.4 + 1.2 * bits)) {
		discard;
	}
	float heat = v_state.x * mix(0.35, 1.35, smoothstep(0.3, 0.7, bits));
	float shade = 0.3 + 0.7 * abs(normalize(v_normal).z);
	vec3 glow = mix(vec3(0.4, 0.01, 0.015), vec3(1.0, 0.07, 0.07), smoothstep(0.08, 0.5, heat));
	glow = mix(glow, vec3(1.0, 0.24, 0.17), smoothstep(0.65, 1.3, heat));
	float lit = abs(dot(normalize(v_normal), mat3(VIEW_MATRIX) * to_sun));
	vec3 metal = vec3(0.13, 0.12, 0.13) * (0.05 + lit) * sun_light;
	ALBEDO = (metal + glow * heat * 1.25 * shade) * v_state.y;
	ALPHA = v_state.y;
}

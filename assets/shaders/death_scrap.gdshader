// Scraps of plating thrown out by the station's death, thousands in one draw: each a small bent sheet that flies straight on from its birth
// and tumbles, white and pink hot at first, then cooling to dark metal the sun catches. Laid out as the fire's (`death_fire.gdshader`): place;
// velocity and birth; size (km), life (s), seed, how hot it starts. It never gets smaller on the picture than `min_px`, but dimmer.
shader_type spatial;
render_mode unshaded, blend_premul_alpha, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled, ambient_light_disabled;

uniform float now = -1000.0;
uniform float min_px = 1.6;
uniform vec3 to_sun = vec3(0.0, 1.0, 0.0);
uniform vec3 sun_light = vec3(1.0);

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
		v_normal = spin * NORMAL;
		eye.xyz += mat3(VIEW_MATRIX) * local;
		POSITION = PROJECTION_MATRIX * eye;
		v_at = UV;
		float heat = COLOR.a * exp(-1.7 * t);
		v_state = vec3(heat, (1.0 - smoothstep(0.7, 1.0, t)) / pow(grow, 1.2), seed);
	}
}

void fragment() {
	float torn = fract(sin(dot(floor(v_at * vec2(7.0, 5.0)) + v_state.z, vec2(12.9898, 78.233))) * 43758.5453);
	if (min(min(v_at.x, 1.0 - v_at.x), min(v_at.y, 1.0 - v_at.y)) < 0.13 * torn) {
		discard;
	}
	float heat = v_state.x;
	vec3 glow = mix(vec3(0.7, 0.03, 0.05), vec3(1.0, 0.24, 0.22), smoothstep(0.1, 0.6, heat));
	glow = mix(glow, vec3(1.0, 0.6, 0.52), smoothstep(0.85, 1.3, heat));
	float lit = abs(dot(normalize(v_normal), to_sun));
	vec3 metal = vec3(0.16, 0.16, 0.18) * (0.06 + lit) * sun_light;
	ALBEDO = (metal + glow * heat * mix(0.5, 1.5, torn)) * v_state.y;
	ALPHA = v_state.y;
}

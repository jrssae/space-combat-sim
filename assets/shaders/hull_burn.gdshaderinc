// Fire eating through a dying hull: holes that open where a noise laid in the ship's own space falls below `burn`, each with a hot rim.
// 0 is a whole hull, 1 one with nothing left. A shader of a hull's skin includes it and calls `hull_burnt` last (`HullBurn` swaps the
// burning twin of a material in, so a hull that does not burn pays nothing).
instance uniform float burn = 0.0;
// The ship's lights, 0 to 1: they fail while it burns.
instance uniform float burn_lights = 1.0;
// Where the fire starts (the ship's space, m) and, in w, how far it spreads as `burn` grows; 0: everywhere at once.
instance uniform vec4 burn_from = vec4(0.0);
instance uniform vec3 piece_offset = vec3(0.0);
uniform vec3 burn_rim : source_color = vec3(1.0, 0.62, 0.22);
uniform float burn_energy = 5.0;
uniform float burn_cell_m = 17.0;

// How much of the noise's range the hot rim is wide, and the scorched paint round it.
const float BURN_RIM = 0.03;
const float BURN_SCORCH = 0.16;
// The noise hardly ever leaves this range: `burn` runs over it, so holes open at once and none of the hull is left at 1.
const vec2 BURN_RANGE = vec2(0.16, 0.86);
// How much later than its start the fire opens holes at its farthest reach, in the noise's range.
const float BURN_LAG = 0.45;

float burn_hash(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

float burn_noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(burn_hash(i), burn_hash(i + vec3(1.0, 0.0, 0.0)), f.x), mix(burn_hash(i + vec3(0.0, 1.0, 0.0)), burn_hash(i + vec3(1.0, 1.0, 0.0)), f.x), f.y),
			mix(mix(burn_hash(i + vec3(0.0, 0.0, 1.0)), burn_hash(i + vec3(1.0, 0.0, 1.0)), f.x), mix(burn_hash(i + vec3(0.0, 1.0, 1.0)), burn_hash(i + vec3(1.0)), f.x), f.y), f.z);
}

// How far above the fire the hull is at `at` (the ship's space, m): below 0 it is gone.
float burn_left(vec3 at) {
	float n = 0.66 * burn_noise(at / burn_cell_m + 40.0) + 0.30 * burn_noise(at / (0.31 * burn_cell_m) + 90.0) + 0.04 * burn_noise(at / (0.09 * burn_cell_m) + 130.0);
	float lag = burn_from.w > 0.0 ? BURN_LAG : 0.0;
	return n + lag * min(length(at - burn_from.xyz) / max(burn_from.w, 1.0), 1.0) - mix(BURN_RANGE.x, BURN_RANGE.y + lag, burn);
}

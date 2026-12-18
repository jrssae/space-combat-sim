// The opening starburst's rays (Q149), shared by the starburst itself and by the funnel walls they shoot forward to form, so the
// two line up: soft wedges of uneven length and strength, a set of thinner ones between them. `p` is in the funnel's own frame,
// 1 at the star's (or the unfolded rim's) radius.

uniform vec3 ray_tint = vec3(0.36, 0.46, 1.0);
uniform float ray_count = 14.0;
uniform float thin_count = 23.0;
// The wedges' width at the centre as a share of the gap between two (they taper toward their tips), and the thin ones' strength.
uniform float ray_width = 0.32;
uniform float thin_level = 0.5;
// The wedges' strength, kept to about 60% of the centre's.
uniform float ray_gain = 0.35;

float burst_hash(float k) {
	return fract(sin(k * 12.9898 + 78.233) * 43758.5453);
}

// One set of `count` wedges turned by `turn_rad`, each of its own length and strength, narrowing and fading toward its tip and
// dimmer where they all meet. As `fill` goes to 1 every wedge reaches the rim and stays bright along it.
float burst_ray_set(vec2 p, float count, float width, float seed, float turn_rad, float fill) {
	float d = length(p);
	float turns = (atan(p.y, p.x) + turn_rad) / TAU * count;
	float k = floor(turns + 0.5);
	float off = turns - k;
	float reach = mix(mix(0.5, 1.0, burst_hash(k + seed)), 1.0, fill);
	float strength = mix(0.5, 1.0, burst_hash(k + seed + 19.0));
	float w = width * (1.0 - 0.65 * clamp(d / reach, 0.0, 1.0));
	float across = exp(-off * off / (w * w));
	float along = pow(clamp(1.0 - d / reach, 0.0, 1.0), mix(1.6, 0.4, fill)) * (0.25 + 0.75 * smoothstep(0.0, 0.3, d));
	return across * along * strength;
}

// Both sets of wedges, for a starburst seeded `seed` and turned `turn_rad`.
float burst_rays(vec2 p, float turn_rad, float seed, float fill) {
	return burst_ray_set(p, ray_count, ray_width, seed, turn_rad, fill)
			+ thin_level * burst_ray_set(p, thin_count, ray_width * 0.5, seed + 101.0, turn_rad, fill);
}

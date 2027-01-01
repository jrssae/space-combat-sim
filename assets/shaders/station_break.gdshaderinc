// A section of the station torn into scraps: every scrap draws the section's whole mesh and keeps the part nearest to its own seed
// (`break_cell` of `break_seeds`), so no scrap needs a mesh of its own. The tears are ragged and glow, fire eats holes into the plating
// (`hull_burn.gdshaderinc`), and the inside is scorched and lit by the fire behind it.
#include "res://assets/shaders/hull_burn.gdshaderinc"

const int BREAK_SEEDS = 8;
uniform int break_count = 0;
uniform vec4 break_seeds[BREAK_SEEDS];
// Which scrap this one is; below 0 the whole section.
instance uniform float break_cell = -1.0;
// How hot it is, 0 to 1: its tears, its inside, and the glow in its plating.
instance uniform float break_heat = 0.0;

// How far a tear wanders off the straight line between two scraps, and how wide its glowing edge is, m.
const float BREAK_RAGGED_M = 170.0;
const float BREAK_EDGE_M = 26.0;

// How far inside the scrap `at` (the piece's space, m) lies: 0 on a hot edge, 1 well inside, below 0 where nothing is left.
float break_rim(vec3 at) {
	float inside = 1.0;
	if (break_cell > -0.5) {
		vec3 bent = at + BREAK_RAGGED_M * (vec3(burn_noise(at / 210.0), burn_noise(at / 210.0 + 31.0), burn_noise(at / 210.0 + 67.0)) - 0.5)
				+ 0.35 * BREAK_RAGGED_M * (vec3(burn_noise(at / 47.0 + 11.0), burn_noise(at / 47.0 + 43.0), burn_noise(at / 47.0 + 79.0)) - 0.5);
		float own = distance(bent, break_seeds[int(break_cell + 0.5)].xyz);
		float other = 1e9;
		for (int i = 0; i < break_count; i++) {
			if (i != int(break_cell + 0.5)) {
				other = min(other, distance(bent, break_seeds[i].xyz));
			}
		}
		if (own > other) {
			return -1.0;
		}
		inside = clamp((other - own) / BREAK_EDGE_M, 0.0, 1.0);
	}
	if (burn > 0.0) {
		float left = burn_left(at);
		if (left < 0.0) {
			return -1.0;
		}
		inside = min(inside, smoothstep(0.0, BURN_RIM * 1.6, left));
	}
	return inside;
}

void break_dress(vec3 at, float rim, bool outside, inout vec3 albedo, inout float roughness, inout float metallic, inout float coat,
		inout float specular, inout vec3 emission) {
	float soot = clamp(break_heat * 0.7 + burn * 1.4, 0.0, 1.0) * smoothstep(0.25, 0.75, burn_noise(at / 130.0 + 5.0));
	emission *= burn_lights;
	vec3 hot = mix(vec3(1.0, 0.16, 0.05), vec3(1.0, 0.62, 0.3), break_heat);
	if (outside) {
		albedo *= mix(1.0, 0.3, soot);
		coat *= 1.0 - soot;
		// Plates glow through in patches where the fire is behind them.
		float patchy = smoothstep(0.52, 0.8, burn_noise(at / 95.0 + 21.0) * 0.6 + burn_noise(at / 23.0 + 3.0) * 0.4);
		emission += hot * patchy * break_heat * break_heat * 1.6;
	} else {
		albedo *= 0.16;
		roughness = 0.95;
		metallic = 0.0;
		coat = 0.0;
		specular = 0.2;
		float ribs = smoothstep(0.35, 0.6, burn_noise(at / 60.0 + 9.0));
		emission = hot * break_heat * (0.25 + 1.2 * ribs);
	}
	float edge = 1.0 - smoothstep(0.0, 1.0, rim);
	emission += mix(vec3(0.5, 0.05, 0.02), burn_rim * burn_energy, clamp(break_heat, 0.0, 1.0)) * edge * edge * (0.08 + break_heat);
}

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

// How far its plating has dropped out of the frame that holds it, 0 to 1, before and after it tears.
instance uniform float break_open = 0.0;
// The hull's radius for a section that goes round the axis (its frame runs along and round), 0 for any other.
uniform float break_round_m = 0.0;
// The frame: how far its beams stand apart and how wide they are, m.
const float FRAME_STEP_M = 62.0;
const float FRAME_BEAM_M = 3.4;

// How far a tear wanders off the straight line between two scraps, and how wide its glowing edge is, m.
const float BREAK_RAGGED_M = 170.0;
const float BREAK_EDGE_M = 26.0;
// How far its wide and its fine bends can move a place at most, m: half a cube's diagonal.
const float BREAK_BEND_M = 0.87 * BREAK_RAGGED_M;
const float BREAK_FINE_M = 0.35 * BREAK_BEND_M;

// Whether `at` is a beam of the frame (1), plating still on it (0), or where plating has dropped out (-1). `out_way`: the hull's outside.
float break_frame(vec3 at, vec3 out_way) {
	if (break_open <= 0.0) {
		return 0.0;
	}
	vec3 a = abs(out_way);
	vec2 on = break_round_m > 0.0 ? vec2(atan(at.y, at.x) * break_round_m, a.z < 0.8 ? at.z : length(at.xy))
			: a.x > a.y && a.x > a.z ? at.yz : a.y > a.z ? at.xz : at.xy;
	float beam = max(FRAME_BEAM_M, 0.6 * max(length(dFdx(at)), length(dFdy(at))));
	vec2 cell = on / FRAME_STEP_M;
	vec2 to_beam = (0.5 - abs(fract(cell) - 0.5)) * FRAME_STEP_M;
	bool on_beam = min(to_beam.x, to_beam.y) < beam;
	// A panel goes whole or in quarters, sooner where the fire's noise is low.
	float when = 0.55 * burn_hash(vec3(floor(cell * 2.0), 7.0)) + 0.45 * smoothstep(0.25, 0.75, burn_noise(at / 420.0 + 17.0));
	if (on_beam) {
		// The beams go last, a piece here and there.
		return when + 0.5 < break_open ? -1.0 : 1.0;
	}
	return when < break_open ? -1.0 : 0.0;
}

// How much nearer `at` is to the seed of the scrap `mine` than to any other, m; below 0 it is another scrap's.
float break_depth(vec3 at, int mine) {
	float other = 1e9;
	for (int i = 0; i < break_count; i++) {
		if (i != mine) {
			other = min(other, distance(at, break_seeds[i].xyz));
		}
	}
	return other - distance(at, break_seeds[mine].xyz);
}

// How far inside the scrap `at` (the piece's space, m) lies: 0 on a hot edge, 1 well inside, below 0 where nothing is left.
float break_rim(vec3 at) {
	float inside = 1.0;
	if (break_cell > -0.5) {
		int mine = int(break_cell + 0.5);
		// The tear's noise costs the most, so it is read only as near to the tear as it can matter: first its wide bends, then its fine ones.
		float depth = break_depth(at, mine);
		if (abs(depth) < 2.0 * (BREAK_BEND_M + BREAK_FINE_M) + BREAK_EDGE_M) {
			vec3 bent = at + BREAK_RAGGED_M * (vec3(burn_noise(at / 210.0), burn_noise(at / 210.0 + 31.0), burn_noise(at / 210.0 + 67.0)) - 0.5);
			depth = break_depth(bent, mine);
			if (abs(depth) < 2.0 * BREAK_FINE_M + BREAK_EDGE_M) {
				bent += 0.35 * BREAK_RAGGED_M * (vec3(burn_noise(at / 47.0 + 11.0), burn_noise(at / 47.0 + 43.0), burn_noise(at / 47.0 + 79.0)) - 0.5);
				depth = break_depth(bent, mine);
			}
		}
		if (depth < 0.0) {
			return -1.0;
		}
		inside = clamp(depth / BREAK_EDGE_M, 0.0, 1.0);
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

void break_dress(vec3 at, float rim, float frame, bool outside, inout vec3 albedo, inout float roughness, inout float metallic, inout float coat,
		inout float specular, inout vec3 emission) {
	float soot = clamp(break_heat * 0.7 + burn * 1.4, 0.0, 1.0) * smoothstep(0.25, 0.75, burn_noise(at / 130.0 + 5.0));
	emission *= burn_lights;
	vec3 hot = mix(vec3(1.0, 0.1, 0.06), vec3(1.0, 0.36, 0.24), break_heat);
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
	// The bared frame glows, unevenly.
	emission += hot * max(frame, 0.0) * smoothstep(0.0, 0.5, break_open) * break_heat * (0.25 + 1.3 * smoothstep(0.35, 0.7, burn_noise(at / 75.0 + 51.0)));
	float edge = 1.0 - smoothstep(0.0, 1.0, rim);
	emission += mix(vec3(0.5, 0.05, 0.02), burn_rim * burn_energy, clamp(break_heat, 0.0, 1.0)) * edge * edge * (0.08 + break_heat);
}

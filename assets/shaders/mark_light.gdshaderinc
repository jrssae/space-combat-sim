// The light of a flood lamp on a mark painted on a hull, as the hull's own maps have the lamp's pool baked in
// (`tools/procgen/core/hull_decals.py`, `flood_pool`; a test there evaluates this very text). Everything is in the mark's frame, m:
// x the way it reads, y up, z out of the hull, from the mark's middle.

uniform vec3 lamp;
uniform vec3 direction = vec3(0.0, 0.0, -1.0);
uniform float cos_outer = 0.0;
uniform float cos_inner = 1.0;
uniform float range_m = 1.0;
uniform vec3 light_color = vec3(1.0);
uniform float emission_energy = 0.0;

const float FLOOD_GREY = 0.35; // paint as light as this shows the lamp's light at its full color

// The pool's strength at `at` on the mark, 0 to 1.
float flood_pool(vec2 at) {
	vec3 away = vec3(at, 0.0) - lamp;
	float dist = length(away);
	vec3 to_point = away / max(dist, 0.000001);
	float cone = clamp((dot(to_point, direction) - cos_outer) / max(cos_inner - cos_outer, 0.000001), 0.0, 1.0);
	float reach = clamp(1.0 - dist / range_m, 0.0, 1.0);
	float facing = clamp(-to_point.z, 0.0, 1.0);
	return cone * cone * (3.0 - 2.0 * cone) * reach * reach * sqrt(facing);
}

// What `paint` (linear) gives back of it.
vec3 lit(vec3 paint, vec2 at) {
	return min(flood_pool(at) * light_color * clamp(paint / FLOOD_GREY, 0.0, 1.0), 1.0) * emission_energy;
}

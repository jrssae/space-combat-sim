shader_type spatial;
// The rocket plume of a guided round (src/weapons/missile_shape.gd): a glow round its nozzle that always faces the eye, so it shows from
// right behind too, and a flame with a short fading trail along the way it came. Both keep a least size on the screen, so the round can be
// followed as far as it flies. Drawn with the round's own instances: the round's middle is their origin, its tail runs up +Y, and an instance is
// squeezed along +Y until the round has flown the plume's whole reach.
render_mode unshaded, blend_premul_alpha, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled, skip_vertex_transform;

/// The plume's color, HDR; its heart is hotter, toward white.
uniform vec3 tint = vec3(2.2, 1.05, 0.2);
/// How far the nozzle lies behind the round's middle, and how far the trail reaches behind that, m.
uniform float nozzle_m = 1.25;
uniform float trail_m = 40.0;
/// The glow's radius, m.
uniform float glow_m = 0.9;
/// The least the glow's radius is on a screen 1080 lines high, px; more on a finer one.
uniform float least_px = 5.0;

/// The flame against the glow's radius: half its width, and its length.
const float FLAME_HALF = 0.3;
const float FLAME_LONG = 3.0;
/// Half the trail's least width against the glow's least radius.
const float TRAIL_LEAST = 0.2;
/// How bright the glow is close by, and once only its least size keeps it to be seen; what it then covers of a bright planet behind it.
const float NEAR_ENERGY = 0.8;
const float FAR_ENERGY = 1.7;
const float FAR_COVER = 0.85;

varying vec2 at;  // the glow: from its middle, 1 at its rim. The trail: x across, -1 to 1; y behind the nozzle, m
varying flat float trail;
varying flat float grown;
varying flat float long_m;

void vertex() {
	float size = length(MODELVIEW_MATRIX[0].xyz);
	float squeezed = length(MODELVIEW_MATRIX[1].xyz);
	vec3 back = MODELVIEW_MATRIX[1].xyz / max(squeezed, 1e-9);
	vec3 nozzle = MODELVIEW_MATRIX[3].xyz + back * nozzle_m;
	float pixel = 2.0 * length(nozzle) / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y);
	float least = least_px * max(VIEWPORT_SIZE.y / 1080.0, 1.0) * pixel;
	grown = smoothstep(0.5, 2.0, least / glow_m);
	trail = UV2.x;
	// Only as long as it has flown: nothing burns in front of the tube it left.
	long_m = min(trail_m, squeezed / max(size, 1e-9) * (nozzle_m + trail_m));
	if (trail > 0.5) {
		float behind = UV.y * long_m;
		vec3 on_axis = nozzle + back * behind;
		vec3 across = cross(back, normalize(on_axis));
		across = length(across) > 1e-5 ? normalize(across) : vec3(1.0, 0.0, 0.0);
		VERTEX = on_axis + across * UV.x * max(FLAME_HALF * glow_m * (1.0 + 0.6 * UV.y), TRAIL_LEAST * least);
		at = vec2(UV.x, behind);
	} else {
		VERTEX = nozzle + back * 0.2 * glow_m + vec3(UV, 0.0) * length(vec2(glow_m, least));  // clear of the tail's face; it keeps shrinking a little as it flies away
		at = UV;
	}
	VERTEX = size > 1e-6 ? VERTEX : vec3(0.0);  // an empty instance draws nothing
}

void fragment() {
	vec3 white = vec3(max(tint.r, max(tint.g, tint.b)));
	if (trail > 0.5) {
		float side = pow(max(1.0 - abs(at.x), 0.0), 1.5);
		float flame = exp(-at.y / (FLAME_LONG * glow_m));
		float left = 1.0 - clamp(at.y / max(long_m, 1e-3), 0.0, 1.0);
		ALBEDO = (mix(tint, white, 0.4 * flame) * flame * 1.2 + tint * 0.35 * left * left) * side;
		ALPHA = 0.0;
	} else {
		float inside = max(1.0 - length(at), 0.0);
		float heart = smoothstep(0.45, 1.0, inside);
		float halo = pow(inside, 1.7);
		ALBEDO = (tint * halo + mix(tint, white, 0.4) * heart) * mix(NEAR_ENERGY, FAR_ENERGY, grown);
		ALPHA = FAR_COVER * grown * min(1.0, 2.5 * halo);
	}
	PREMUL_ALPHA_FACTOR = 1.0;
}

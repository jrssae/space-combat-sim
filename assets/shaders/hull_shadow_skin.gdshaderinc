// The Shadows' skin: black, wet hide with a net between its plates, drawn in the hull's own space so it has
// no seam and no texel (`tools/procgen/styles/shadow_battlecrab.py` names the numbers, the manifest's `shadow_skin` entry
// carries them).
//   rest: black, wet hide of glossy plates (the cells) in a matte net. A broad shine and a tighter, wet one over it (two
//     lobes, `shadow_shine`) follow the body's shape, broken up by thin patches of the film, slow swells of the flesh and the
//     plates' own slight lean and rounded rims. Inside a highlight the plates are pale and the net is dark between them;
//     outside it the plates are black and the net's faint, cool paint is what shows. Nothing glows. The skin takes only
//     `ambient_share` of the scene's fill light;
//     The cells are largest on the body's middle and finer outward along the limbs, one size passing softly into the next.
//     Smaller than a pixel, their slopes become roughness, so the far hull neither crawls nor sparkles;
//   `vein_glow` (0 at rest, 1 firing): a coarser net of thick, smoky, broken veins lights up pale violet over the body,
//     strongest round `glow_origin` (where the jump point weapon's ball forms) and gone a short way up the limbs, which
//     keep only a thin rim of the ball's light. Nothing here times it;
//   `phase` (1 here, 0 gone): the hull wavers and thins out to nothing as it leaves without a jump point: its outline
//     draws in and smooth wisps of it go first. Nothing here times it.
//   small craft (`tools/procgen/styles/shadow_craft.py`; off on every other hull): the light deep in the fighter's snout, dim
//     at rest and bright for a moment before each shot (`shot`). With `cell_relief` below zero the cells are dished and the
//     net stands proud, and `pearl` turns the shine from its own violet to a warm pearl where it is brightest. The drive gives
//     no light on any hull.
// A shader includes this file, calls `shadow_ripple` in its vertex function and `shadow_skin` in its fragment function, and
// lights the skin with `shadow_shine` in its light function.

uniform float cell_m = 5.0;
uniform float cell_step = 0.68;
uniform int cell_steps = 4;
uniform vec3 body_centre = vec3(0.0, 52.0, 335.0);
uniform vec3 body_radii = vec3(178.0, 78.0, 118.0);
uniform float fine_from = 0.5;
uniform float fine_to = 1.9;
uniform float cell_relief = 0.26;
uniform float cell_lean = 0.22;
uniform float cell_round = 9.0;
uniform float web_width = 0.5;
uniform vec3 web_colour = vec3(0.0083, 0.0086, 0.0125);
uniform float web_shine = 0.2;
// The share of the net's paint that is left where the net is too small to draw.
uniform float web_far = 0.1;
uniform float swell_m = 15.0;
uniform float swell_relief = 0.2;
uniform vec3 hide_colour = vec3(0.001, 0.0011, 0.0012);
uniform vec3 shine_colour = vec3(0.037, 0.043, 0.051);
uniform float ambient_share = 0.2;
uniform float hide_share = 0.6;
uniform float hide_roughness = 0.45;
uniform float wet_share = 1.4;
uniform float wet_roughness = 0.2;
uniform float wet_patch_m = 11.0;
uniform float wet_break = 0.6;
uniform float shine_limit = 0.55;
// How far the shine turns from its own color to `pearl_colour` as it nears `shine_limit`; 0 leaves it as it is.
uniform float pearl = 0.0;
uniform vec3 pearl_colour = vec3(1.0, 0.92, 0.96);
uniform vec3 glow_colour = vec3(0.5, 0.45, 1.0);
uniform float glow_energy = 0.7;
uniform vec3 glow_origin = vec3(0.0);
uniform float glow_reach_m = 170.0;
uniform vec3 glow_radii = vec3(150.0, 58.0, 112.0);
uniform float glow_limb_from = 0.75;
uniform float glow_limb_to = 1.05;
uniform float glow_cell_m = 22.0;
uniform float glow_width = 0.1;
uniform float glow_break = 0.3;
uniform float glow_haze = 0.05;
uniform float glow_rim = 0.25;
uniform float ripple_m = 9.0;
uniform float ripple_length_m = 120.0;
uniform float ripple_speed_mps = 260.0;
uniform float fade_wisp_m = 45.0;
uniform float fade_drift_mps = 30.0;
uniform vec3 bore_mouth = vec3(0.0);
uniform float bore_radius_m = 1.2;
uniform float bore_depth_m = 4.9;
uniform vec3 bore_colour = vec3(0.32, 0.07, 0.62);
uniform float bore_energy = 0.0;
uniform vec3 shot_colour = vec3(0.55, 0.75, 1.0);
uniform float shot_energy = 1.7;
// The piece's origin in the hull's authored frame: the pattern and the places above are in that frame.
uniform vec3 skin_origin = vec3(0.0);

// The states, per drawn node.
instance uniform float vein_glow = 0.0;
instance uniform float phase = 1.0;
instance uniform float shot = 0.0;
// A break-up chunk's origin in the hull's drawn frame.
instance uniform vec3 piece_offset = vec3(0.0);

struct ShadowCell {
	float edge; // how far inside its cell the point is, in cells: 0 on the border
	vec3 centre; // the cell's middle, in cells
	vec3 next; // the nearest neighbor's middle
};

struct ShadowSurface {
	float roughness; // the hide's own, under the film
	vec3 paint;
	float shine; // how much of all its shine is left: little on the net
	float film; // how much of the wet film lies here
	float film_roughness;
	vec3 tilt; // how the skin leans the normal, in the hull's frame
	vec3 emission;
	float alpha;
};

// The cells: their relief (`lean` points down the slope), the plate's own lean and number, and how near a border the place
// is: 0 inside a plate, 0.5 between two of them, more where three meet.
struct ShadowRelief {
	vec3 lean;
	vec3 tip;
	float border;
	float own;
};

vec3 shadow_hash(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.xxy + p.yxx) * p.zyx);
}

// Smooth noise, 0 to 1, one lump a unit.
float shadow_noise(vec3 p) {
	vec3 base = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float x00 = mix(shadow_hash(base).x, shadow_hash(base + vec3(1.0, 0.0, 0.0)).x, f.x);
	float x10 = mix(shadow_hash(base + vec3(0.0, 1.0, 0.0)).x, shadow_hash(base + vec3(1.0, 1.0, 0.0)).x, f.x);
	float x01 = mix(shadow_hash(base + vec3(0.0, 0.0, 1.0)).x, shadow_hash(base + vec3(1.0, 0.0, 1.0)).x, f.x);
	float x11 = mix(shadow_hash(base + vec3(0.0, 1.0, 1.0)).x, shadow_hash(base + vec3(1.0, 1.0, 1.0)).x, f.x);
	return mix(mix(x00, x10, f.y), mix(x01, x11, f.y), f.z);
}

// The slope of a smooth noise, one lump a unit, about -1.5 to 1.5 an axis.
vec3 shadow_noise_slope(vec3 p) {
	vec3 base = floor(p);
	vec3 f = fract(p);
	vec3 u = f * f * (3.0 - 2.0 * f);
	vec3 du = 6.0 * f * (1.0 - f);
	float a = shadow_hash(base).y;
	float b = shadow_hash(base + vec3(1.0, 0.0, 0.0)).y;
	float c = shadow_hash(base + vec3(0.0, 1.0, 0.0)).y;
	float d = shadow_hash(base + vec3(1.0, 1.0, 0.0)).y;
	float e = shadow_hash(base + vec3(0.0, 0.0, 1.0)).y;
	float g = shadow_hash(base + vec3(1.0, 0.0, 1.0)).y;
	float h = shadow_hash(base + vec3(0.0, 1.0, 1.0)).y;
	float i = shadow_hash(base + vec3(1.0, 1.0, 1.0)).y;
	return du * vec3(mix(mix(b - a, d - c, u.y), mix(g - e, i - h, u.y), u.z),
			mix(mix(c - a, d - b, u.x), mix(h - e, i - g, u.x), u.z),
			mix(mix(e - a, g - b, u.x), mix(h - c, i - d, u.x), u.y));
}

ShadowCell shadow_cell(vec3 q) {
	vec3 base = floor(q);
	float d1 = 1e9;
	float d2 = 1e9;
	vec3 c1 = vec3(0.0);
	vec3 c2 = vec3(0.0);
	for (int k = -1; k <= 1; k++) {
		for (int j = -1; j <= 1; j++) {
			for (int i = -1; i <= 1; i++) {
				vec3 lattice = base + vec3(float(i), float(j), float(k));
				vec3 c = lattice + shadow_hash(lattice);
				vec3 r = c - q;
				float d = dot(r, r);
				if (d < d1) {
					d2 = d1;
					c2 = c1;
					d1 = d;
					c1 = c;
				} else if (d < d2) {
					d2 = d;
					c2 = c;
				}
			}
		}
	}
	// The distance to the plane half way between the two nearest middles.
	return ShadowCell(0.5 * (d2 - d1) / max(distance(c1, c2), 1e-4), c1, c2);
}

// The cells round `q` (in cells) as low pebbles: every middle near by pulls by its distance, so the slopes turn over smoothly
// on the borders and nothing jumps where the nearest cell changes. Depth under the skin (`n` its normal) counts for less, so that
// the walls between cells meet the skin squarely and the net keeps its width.
ShadowRelief shadow_pebbles(vec3 q, vec3 n) {
	vec3 base = floor(q);
	vec3 pull = vec3(0.0);
	float total = 0.0;
	float most = 0.0;
	float own = 0.0;
	vec3 tip = vec3(0.0);
	for (int k = -1; k <= 1; k++) {
		for (int j = -1; j <= 1; j++) {
			for (int i = -1; i <= 1; i++) {
				vec3 lattice = base + vec3(float(i), float(j), float(k));
				vec3 key = shadow_hash(lattice);
				vec3 r = q - lattice - key;
				float deep = dot(r, n);
				float w = exp(-cell_round * (dot(r, r) - 0.45 * deep * deep));
				pull += w * r;
				tip += w * key.zxy;
				total += w;
				most = max(most, w);
				own += w * fract(7.31 * (key.x + key.y + key.z));
			}
		}
	}
	total = max(total, 1e-9);
	return ShadowRelief(pull / total, tip / total - 0.5, 1.0 - most / total, own / total);
}

// How far out from the body's middle a place is: 1 on the body's ellipsoid.
float shadow_out(vec3 at) {
	return length((at - body_centre) / body_radii);
}

// How far the hull's skin is thrown at `p` (the hull's frame) as it leaves: sideways waves running along it.
vec3 shadow_ripple(vec3 p, float time) {
	float throw_m = ripple_m * 2.0 * (1.0 - clamp(phase, 0.0, 1.0));
	if (throw_m <= 0.0) {
		return vec3(0.0);
	}
	float turn = 6.2831853 / max(ripple_length_m, 1e-3);
	float run = time * ripple_speed_mps;
	return throw_m * vec3(sin(turn * (p.z - run)), 0.7 * sin(turn * (1.3 * p.x + 0.6 * p.z - 1.2 * run) + 1.3), 0.4 * sin(turn * (0.8 * p.y + run) + 2.1));
}

// The veins' light at `p` while the jump point weapon fires, before `vein_glow` scales it.
vec3 shadow_veins(vec3 p, vec3 n, float facing, float footprint_m) {
	vec3 to_ball = glow_origin - p;
	float near = 1.0 - smoothstep(0.1, 1.0, length(to_ball) / max(glow_reach_m, 1e-3));
	float on_body = 1.0 - smoothstep(glow_limb_from, glow_limb_to, length((p - body_centre) / glow_radii));
	// The net, bent so its strands wander.
	vec3 bent = p + 0.3 * glow_cell_m * (vec3(shadow_noise(p / (1.7 * glow_cell_m)), shadow_noise(p / (1.7 * glow_cell_m) + 19.0),
			shadow_noise(p / (1.7 * glow_cell_m) + 41.0)) - 0.5);
	ShadowCell cell = shadow_cell(bent / glow_cell_m);
	// The strands are smoke, not lines: their distance is taken through the hull, so they swell where a wall lies along
	// the skin, and smooth noise (never a strand's own number, which would end at a hard edge) breaks them and
	// changes their width.
	float edge = cell.edge;
	float strength = smoothstep(glow_break - 0.15, glow_break + 0.3, shadow_noise(p / (0.8 * glow_cell_m) + 31.0));
	float width = max(glow_width * (0.6 + 0.8 * shadow_noise(p / (0.6 * glow_cell_m) + 5.0)), 0.6 * footprint_m / glow_cell_m);
	float core = exp(-(edge * edge) / (width * width));
	float smoke = 0.25 * exp(-(edge * edge) / (9.0 * width * width));
	float uneven = 0.35 + 1.3 * shadow_noise(p / (0.9 * glow_cell_m) + 11.0);
	float net = (core + smoke) * strength * uneven + glow_haze * shadow_noise(p / (0.5 * glow_cell_m) + 23.0);
	float lit = net * on_body * (0.4 + 0.6 * near * near);
	// The limbs beyond keep a thin rim of the ball's light on the side turned to it.
	float span = max(glow_reach_m, 1e-3);
	float reach = 1.0 / (1.0 + dot(to_ball, to_ball) / (span * span));
	float rim = glow_rim * pow(1.0 - clamp(facing, 0.0, 1.0), 6.0) * reach * reach * smoothstep(-0.3, 0.3, dot(n, normalize(to_ball)));
	return mix(glow_colour, vec3(1.0), 0.5 * near * near * clamp(core, 0.0, 1.0)) * glow_energy * (lit + rim);
}

// The light in the snout's tube at `p`: on the wall that faces the tube's middle line, stronger the deeper it lies.
vec3 shadow_bore(vec3 p, vec3 n) {
	if (bore_energy <= 0.0) {
		return vec3(0.0);
	}
	vec3 from = p - bore_mouth;
	float deep = clamp(from.z / bore_depth_m, 0.0, 1.0);
	float wall = step(dot(n.xy, from.xy), 0.3) * step(length(from.xy), bore_radius_m) * step(from.z, 1.25 * bore_depth_m);
	float charge = clamp(shot, 0.0, 1.0);
	return wall * (bore_colour * bore_energy * deep * deep * (1.0 - charge) + shot_colour * shot_energy * charge * (0.04 + 0.96 * deep * deep));
}

// How much of a place is net: `border` its nearness to one, `rim` where the net's edge lies, `soft` how soft that edge is.
float shadow_net(float border, float rim, float soft) {
	return smoothstep(rim - soft, rim + soft, border);
}

// A roughness with the spread of slopes too small to draw (their variance) added to it.
float shadow_widened(float roughness, float variance) {
	float alpha = roughness * roughness;
	return clamp(sqrt(sqrt(alpha * alpha + 2.0 * variance)), 0.05, 1.0);
}

// The skin at `p` with the normal `n` (both in the hull's frame), a pixel covering `footprint_m` of it; `facing` is how
// squarely the skin faces the eye (1) or lies edge on (0).
ShadowSurface shadow_skin(vec3 p, vec3 n, float facing, float footprint_m, float time) {
	// The cells' size here, between two of the steps: both patterns are drawn and one passes into the other.
	float level = float(cell_steps - 1) * smoothstep(fine_from, fine_to, shadow_out(p));
	float whole = floor(level);
	float size = cell_m * pow(cell_step, whole);
	float finer = smoothstep(0.2, 0.8, fract(level));
	ShadowRelief cells = shadow_pebbles(p / size + 17.0 * whole, n);
	if (finer > 0.0) {
		ShadowRelief next = shadow_pebbles(p / (size * cell_step) + 17.0 * (whole + 1.0), n);
		cells = ShadowRelief(mix(cells.lean, next.lean, finer), mix(cells.tip, next.tip, finer), mix(cells.border, next.border, finer), mix(cells.own, next.own, finer));
	}
	// Where a pixel covers a good part of a cell or a swell, its slopes turn into roughness.
	float seen = 1.0 - smoothstep(0.12, 0.5, footprint_m / size);
	float seen_swell = 1.0 - smoothstep(0.12, 0.5, footprint_m / swell_m);
	vec3 lean = (cells.lean * cell_relief + cells.tip * cell_lean) * seen + shadow_noise_slope(p / swell_m + 7.0) * swell_relief * seen_swell;
	lean -= n * dot(lean, n);
	float lost = (0.15 * cell_relief * cell_relief + 0.08 * cell_lean * cell_lean) * (1.0 - seen * seen) + 0.25 * swell_relief * swell_relief * (1.0 - seen_swell * seen_swell);
	// The net between the plates: widest where three meet, its edge as soft as a pixel. Far off it is its average, and its
	// paint goes first, so that the distant hull is black and not gray.
	float rim = 0.5 * (1.0 - web_width);
	float soft = max(0.07, 6.0 * footprint_m / size * rim);
	float web = mix(0.8, shadow_net(cells.border, rim, soft), seen);
	// The film lies in patches, a little less on some plates than on others.
	float patches = 0.65 * shadow_noise(p / wet_patch_m + 3.0) + 0.35 * shadow_noise(p / (0.31 * wet_patch_m) + 29.0);
	float film = 1.0 - wet_break * (1.0 - smoothstep(0.32, 0.68, mix(0.5, patches, seen_swell)));
	film *= 1.0 - seen * 0.5 * (cells.own - 0.5);

	ShadowSurface s;
	s.roughness = shadow_widened(hide_roughness, lost);
	s.paint = mix(hide_colour, web_colour * (0.35 + 1.3 * patches), web * mix(web_far, 1.0, 1.0 - smoothstep(0.06, 0.2, footprint_m / size)));
	s.shine = mix(1.0, web_shine, web);
	s.film = wet_share * film;
	s.film_roughness = shadow_widened(wet_roughness * mix(1.25, 0.95, film), lost);
	s.tilt = lean;
	float fire = clamp(vein_glow, 0.0, 1.0);
	s.emission = fire > 0.0 ? fire * shadow_veins(p, n, facing, footprint_m) : vec3(0.0);
	s.emission += shadow_bore(p, n);
	// Leaving: the outline draws in and smooth, drifting wisps of the hull go first.
	float gone = 1.0 - clamp(phase, 0.0, 1.0);
	vec3 drift = vec3(0.3, 0.2, 1.0) * (time * fade_drift_mps);
	float wisp = 0.65 * shadow_noise((p + drift) / fade_wisp_m) + 0.35 * shadow_noise((p - 0.7 * drift.zxy) / (0.45 * fade_wisp_m) + 13.0);
	wisp = clamp((wisp - 0.2) / 0.6, 0.0, 1.0);  // the noise keeps to its middle: spread it over the whole fade
	// The limbs go from their tips inward.
	gone = clamp(gone * (1.0 + 0.5 * smoothstep(0.8, 3.0, shadow_out(p))), 0.0, 1.0);
	float thin = smoothstep(0.85 * gone - 0.3, 0.85 * gone + 0.05, clamp(facing, 0.0, 1.0));
	s.alpha = thin * smoothstep(1.6 * gone - 0.6, 1.6 * gone, wisp);
	return s;
}

// One lobe of shine (GGX) for a light, before the shine's color.
float shadow_lobe(float roughness, float n_h, float n_l, float n_v) {
	float a = roughness * roughness;
	float a2 = a * a;
	float d = n_h * n_h * (a2 - 1.0) + 1.0;
	float k = 0.5 * a;
	return a2 / (PI * d * d) * 0.25 / ((n_l * (1.0 - k) + k) * (n_v * (1.0 - k) + k));
}

// What the skin throws back of a light: the hide's soft lobe and the film's tighter one, bent under `shine_limit` so that no
// place on it goes white.
vec3 shadow_shine(vec3 n, vec3 view, vec3 light, vec3 light_colour, float roughness, float film, float film_roughness) {
	float n_l = dot(n, light);
	if (n_l <= 0.0) {
		return vec3(0.0);
	}
	vec3 h = normalize(light + view);
	float n_h = clamp(dot(n, h), 0.0, 1.0);
	float n_v = clamp(dot(n, view), 1e-3, 1.0);
	float graze = 0.6 * pow(1.0 - clamp(dot(view, h), 0.0, 1.0), 5.0);
	float lobes = hide_share * shadow_lobe(roughness, n_h, n_l, n_v) + film * shadow_lobe(film_roughness, n_h, n_l, n_v);
	vec3 shine = (shine_colour + (1.0 - shine_colour) * graze) * lobes * n_l * light_colour;
	float most = max(max(shine.r, shine.g), max(shine.b, 1e-6));
	float share = 1.0 - exp(-most / shine_limit);
	if (pearl > 0.0) {
		shine = mix(shine, pearl_colour * most, pearl * share * share);
	}
	return shine * (shine_limit * share / most);
}

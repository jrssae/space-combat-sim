shader_type spatial;
// The wide soft light round a bolt: the bolt's own teardrop drawn again several times as wide, full where the eye's line passes
// through its axis and gone at its rim, so neither an edge nor the drop's few sides show. A bolt material's next pass; the drop's
// head is round its origin and its tail runs up +Y (src/weapons/bolt_shape.gd).
render_mode unshaded, blend_premul_alpha, depth_draw_never, cull_back, shadows_disabled, fog_disabled;

/// The light's color along the axis.
uniform vec3 halo : source_color = vec3(1.0, 0.12, 0.04);
uniform float energy = 1.0;
/// The light's color in its middle, and how far out that color reaches, as a share of the way to the rim. 0: one color throughout.
uniform vec3 heart : source_color = vec3(1.0);
uniform float heart_reach = 0.0;
/// A ball of light instead of a drop along the whole bolt, this many times as long as wide, its front round the head. 0: the drop.
uniform float ball = 0.0;
/// The share of the way to a ball's rim that is evenly bright, falling off softly from there; 0: `falloff` from its middle on.
uniform float even = 0.0;
/// How much of what lies behind a ball it hides where it is brightest, so that its colors hold before a bright hull.
uniform float cover = 0.0;
/// How many times as wide as the bolt it is, and as long behind the head.
uniform float wide = 8.0;
uniform float longer = 1.2;
/// How fast the light falls off towards the rim.
uniform float falloff = 3.0;
/// How far from its middle it reaches on the screen at the least, px: far off only the light grows, never the bolt. 0: no least.
uniform float least_px = 0.0;

/// The light of one grown to its least size, and how much of what lies behind it that one covers, so that its color shows before a bright
/// planet too.
const float LEAST_ENERGY = 1.6;
const float LEAST_COVER = 0.85;

varying float glow;
varying float grown;
varying vec3 at;
varying vec3 eye;
varying float rim;

void vertex() {
	// UV: the drop's own head radius and tail length, m.
	float away = length(MODELVIEW_MATRIX[3].xyz);
	float pixel = 2.0 * away / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y);
	float across = max(wide, least_px * pixel / max(UV.x * length(MODEL_MATRIX[0].xyz), 1e-5));
	float along = across > wide ? max(longer, across * UV.x / max(UV.y, 1e-5)) : longer;
	grown = smoothstep(1.0, 2.0, across / wide);
	VERTEX *= vec3(across, VERTEX.y < 0.0 ? across : along, across);
	rim = across * UV.x;
	if (ball > 0.0) {
		// The outer drop alone, blown up to a ball; the inner one, whose alpha is less, would draw a second edge.
		VERTEX = normalize(VERTEX) * rim * step(0.999, COLOR.a);
	}
	VERTEX *= step(1e-4, energy + grown);  // one with no light of its own close by is not drawn there
	glow = COLOR.r;
	at = VERTEX;
	eye = (inverse(MODELVIEW_MATRIX) * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	if (ball > 0.0) {
		// `at` and `eye` stay in the round ball's own space, where the fragment measures. A fresh bolt is drawn squeezed along its flight
		// until it is clear of its muzzle; its ball is not.
		float squeeze = max(length(MODEL_MATRIX[1].xyz) / max(length(MODEL_MATRIX[0].xyz), 1e-5), 0.02);
		float back = 0.5 * (ball - 1.0) * rim;
		VERTEX.y = (VERTEX.y * ball + back * step(1e-4, energy + grown)) / squeeze;
		eye.y = (eye.y * squeeze - back) / ball;
	}
}

void fragment() {
	// How near the line of sight passes to the axis behind the head, against the drop's radius here.
	vec3 way = normalize(at - eye);
	float along = max((at.y - way.y * dot(way, at)) / max(1.0 - way.y * way.y, 1e-4), 0.0);
	float off = length(cross(vec3(0.0, along, 0.0) - at, way));
	float radius = length(at - vec3(0.0, max(at.y, 0.0), 0.0));
	float inside = clamp(1.0 - off / max(0.86 * radius, 1e-5), 0.0, 1.0);
	float light = glow * pow(inside, falloff);
	if (ball > 0.0) {
		inside = clamp(1.0 - length(cross(at, way)) / max(0.86 * rim, 1e-5), 0.0, 1.0);
		light = even > 0.0 ? smoothstep(0.0, 1.0 - even, inside) : pow(inside, falloff);
	}
	vec3 tint = heart_reach > 0.0 ? mix(heart, halo, smoothstep(0.0, heart_reach, 1.0 - inside)) : halo;
	ALBEDO = tint * mix(energy, max(energy, LEAST_ENERGY), grown) * light;
	ALPHA = max(LEAST_COVER * grown * min(1.0, 3.0 * light), cover * light);
	PREMUL_ALPHA_FACTOR = 1.0;
}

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
/// The drops' shape (src/weapons/bolt_shape.gd): how the tail tapers, and the inner drop against the outer one.
const float TAPER = 1.6;
const float CORE_RADIUS = 0.5;
const float CORE_LENGTH = 0.45;
/// The drops' glow: how fast it fades toward the tail's tip, and the outer drop's share of the head's.
const float FADE = 1.5;
const float ENVELOPE = 0.4 / 1.4;
/// How much dimmer the light is seen from behind, where the tail hides the head.
const float BEHIND = 0.5;

varying float glow;
varying float grown;
varying vec3 at;
varying vec3 eye;
varying float rim;
/// The drop this one light follows, the outer or the inner one: its head's radius and its tail's length.
varying flat vec2 drop;
varying flat float core;

void vertex() {
	// UV: the drop's own head radius and tail length, m.
	float away = length(MODELVIEW_MATRIX[3].xyz);
	float pixel = 2.0 * away / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y);
	float inner = 1.0 - step(0.999, COLOR.a);  // the inner drop's alpha is less than the outer's (src/weapons/bolt_shape.gd)
	float across = max(wide, least_px * pixel / max(UV.x * length(MODEL_MATRIX[0].xyz), 1e-5));
	float along = across > wide ? max(longer, across * UV.x / max(UV.y, 1e-5)) : longer;
	grown = smoothstep(1.0, 2.0, across / wide);
	float taper = 1.0 - clamp(VERTEX.y / max(UV.y * mix(1.0, CORE_LENGTH, inner), 1e-5), 0.0, 1.0);
	VERTEX *= vec3(across, VERTEX.y < 0.0 ? across : along, across);
	rim = across * UV.x;
	drop = vec2(rim * mix(1.0, CORE_RADIUS, inner), along * UV.y * mix(1.0, CORE_LENGTH, inner));
	// The mesh is a plain cone, which has one near side wherever it is seen from and holds all of the light; the light tapers as the bolt does.
	VERTEX.xz *= pow(max(taper, 0.01), 1.0 - TAPER);
	if (ball > 0.0) {
		// The outer drop alone, blown up to a ball; the inner one, whose alpha is less, would draw a second edge.
		VERTEX = normalize(VERTEX) * rim * (1.0 - inner);
	}
	VERTEX *= step(1e-4, energy + grown);  // one with no light of its own close by is not drawn there
	glow = COLOR.r;
	core = inner;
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

// How deep the line of sight through `at` along `way` goes into the drop `along` its axis: 1 through the axis, 0 past it.
float depth_at(float along, vec3 way) {
	float radius = 0.86 * drop.x * pow(max(1.0 - along / max(drop.y, 1e-5), 0.0), TAPER);
	return 1.0 - length(cross(at - vec3(0.0, along, 0.0), way)) / max(radius, 1e-5);
}

// How much of the head's glow is left `along` the drop's axis.
float glow_at(float along) {
	float left = max(1.0 - along / max(drop.y, 1e-5), 0.0);
	float outer = max(1.0 - along * mix(1.0, CORE_LENGTH, core) / max(drop.y, 1e-5), 0.0);
	return ENVELOPE * pow(outer, FADE) + core * (1.0 - ENVELOPE) * pow(left, FADE);
}

float light_at(float along, float depth) {
	return glow_at(along) * pow(clamp(depth, 0.0, 1.0), falloff);
}

void fragment() {
	// The deepest the line of sight goes into the drop anywhere along it, so that the light has run out wherever the line only grazes it.
	// Near head on the tail's outline is seen far behind the place where the line passes the axis: measured there alone it ended in an edge.
	vec3 way = normalize(at - eye);
	float a = 1.0 - way.y * way.y;
	float b = at.y - way.y * dot(way, at);
	float c = dot(at, at) - dot(way, at) * dot(way, at);
	float last = 0.98 * drop.y;
	float nearest = clamp(b / max(a, 1e-4), 0.0, last);
	float deepest = clamp((b * drop.y - c) / max(a * drop.y - b, 1e-4), 0.0, last);  // exact for a straight cone
	vec3 depth = vec3(depth_at(0.0, way), depth_at(nearest, way), depth_at(deepest, way));
	float inside = clamp(max(depth.x, max(depth.y, depth.z)), 0.0, 1.0);
	float light = max(light_at(0.0, depth.x), max(light_at(nearest, depth.y), light_at(deepest, depth.z)));
	light *= 1.0 - BEHIND * smoothstep(0.0, 0.9, -way.y);
	if (ball > 0.0) {
		inside = clamp(1.0 - length(cross(at, way)) / max(0.86 * rim, 1e-5), 0.0, 1.0);
		light = even > 0.0 ? smoothstep(0.0, 1.0 - even, inside) : pow(inside, falloff);
	}
	vec3 tint = heart_reach > 0.0 ? mix(heart, halo, smoothstep(0.0, heart_reach, 1.0 - inside)) : halo;
	ALBEDO = tint * mix(energy, max(energy, LEAST_ENERGY), grown) * light;
	ALPHA = max(LEAST_COVER * grown * min(1.0, 3.0 * light), cover * light);
	PREMUL_ALPHA_FACTOR = 1.0;
}

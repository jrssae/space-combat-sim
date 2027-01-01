shader_type spatial;
// A big ship's engines: per engine the light that fills its nozzle and the tail of thrust behind it (src/capital/capital_plumes.gd).
// The nozzle is a disc across its mouth, painted with what an eye looking through it would see of the lit bell behind it, so no hull
// needs a glowing face of its own. The tail is a tube whose light is brightest where the line of sight crosses its middle, so it has
// no edge. It never writes the alpha: Godot hands the fade by distance in there, and an additive light needs no other. Drawn space: the exhaust runs up +Y, the mouth is the unit circle at Y 0, the tail at full thrust ends at Y 1.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled, ambient_light_disabled;

/// The engines' color, HDR.
uniform vec3 glow : source_color = vec3(0.7, 0.9, 1.8);
/// How white the light is at its heart: 1 white, less keeps some of the color.
uniform float heart_white = 1.0;
/// How bright the nozzle and the tail burn at full thrust.
uniform float nozzle_energy = 0.7;
uniform float tail_energy = 0.55;

const float DARK = 0.01;  // under this level an engine draws nothing
const float RAMP = 0.2;  // the thrust by which the tail has its full light: it grows from nothing
// How far toward the eye the light is drawn, as a share of the distance: the same picture near, and at a few kilometers clear of the
// corners a far mesh leaves behind its mouths.
const float NEARER = 0.0005;

varying flat vec4 engine;  // the floor's radius and the bell's depth (drawn space), the level it idles at, its level
varying flat float square;  // 1: the mouth is a rectangle (its floor came with 2 added), else an oval or a slot
varying flat float slot_run;  // half the straight sides of a slot, an upright mouth with round ends (its floor came with 4 added), in half widths; 0 for any other
varying vec2 rim_at;  // the tail's outline before it tapers
varying flat vec3 eye;
varying flat float slender;  // the tail's length in mouth radii
varying vec3 at;
varying vec2 part;  // x: 0 the nozzle, 1 the tail; y: how far along the tail

// How much of the thrust above its idle glow an engine gives.
float thrust_of(vec4 e) {
	return clamp((e.a - e.b) / max(1.0 - e.b, 0.001), 0.0, 1.0);
}

// How far out `p` (drawn space) lies in a slot: 1 on its outline.
float in_slot(vec2 p) {
	return length(vec2(p.x, max(abs(p.y) * (1.0 + slot_run) - slot_run, 0.0)));
}

void vertex() {
	engine = COLOR;
	slot_run = 0.0;
	if (engine.r > 3.5) {
		engine.r -= 4.0;
		slot_run = max(length(MODEL_MATRIX[2].xyz) / max(length(MODEL_MATRIX[0].xyz), 0.001) - 1.0, 0.0);
		VERTEX.z = (VERTEX.z + sign(VERTEX.z) * slot_run * step(0.001, abs(VERTEX.z))) / (1.0 + slot_run);
	}
	square = step(1.5, engine.r);
	engine.r -= 2.0 * square;
	part = UV;
	rim_at = VERTEX.xz;
	// A rectangular mouth's light has its outline: the circle's corners go out onto the square's sides.
	VERTEX.xz /= mix(1.0, max(max(abs(VERTEX.x), abs(VERTEX.z)) / max(length(VERTEX.xz), 1e-6), 0.5), square);
	float thrust = thrust_of(engine);
	if (part.x > 0.5) {
		float taper = 0.95 + 0.25 * part.y - 0.75 * part.y * part.y;  // a round end, not a point
		VERTEX.xz *= taper * mix(0.75, 1.0, thrust);
		VERTEX.y *= mix(0.3, 1.0, thrust);
		VERTEX *= step(DARK, thrust);
	} else {
		VERTEX *= step(DARK, engine.a);
	}
	at = VERTEX;
	eye = (inverse(MODELVIEW_MATRIX) * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	VERTEX = mix(VERTEX, eye, NEARER);
	slender = length(MODEL_MATRIX[1].xyz) / max(length(MODEL_MATRIX[0].xyz), 0.001);
}

// The light where the line of sight meets the bell: x its strength, y how white it is.
vec2 bell(vec3 from, vec3 way) {
	float floor_r = engine.r;
	float depth = engine.g;
	float to_floor = -depth / way.y;
	vec2 on_floor = from.xz + way.xz * to_floor;
	if (slot_run > 0.0) {
		float off_slot = in_slot(on_floor / floor_r);
		if (off_slot <= 1.0) {
			return vec2(mix(1.0, 0.72, smoothstep(0.2, 1.0, off_slot)), mix(1.0, 0.45, smoothstep(0.1, 1.0, off_slot)));
		}
		// Where the line leaves the narrowing wall, between the mouth and the floor: found by halving.
		float inside = 0.0;
		float outside = 1.0;
		for (int i = 0; i < 6; i++) {
			float half_way = 0.5 * (inside + outside);
			bool is_in = in_slot((from.xz + way.xz * to_floor * half_way) / mix(1.0, floor_r, half_way)) <= 1.0;
			inside = is_in ? half_way : inside;
			outside = is_in ? outside : half_way;
		}
		return vec2(mix(0.19, 0.62, inside), mix(0.0, 0.45, inside));
	}
	float off = mix(length(on_floor), max(abs(on_floor.x), abs(on_floor.y)), square) / floor_r;
	if (off <= 1.0) {
		return vec2(mix(1.0, 0.72, smoothstep(0.2, 1.0, off)), mix(1.0, 0.45, smoothstep(0.1, 1.0, off)));
	}
	// The wall: where the line leaves the cone from the mouth's circle to the floor's.
	float lean = (1.0 - floor_r) / depth;
	if (square > 0.5) {
		vec2 toward = sign(way.xz);
		vec2 run = (1.0 - toward * from.xz) / max(abs(way.xz) - lean * way.y, vec2(1e-6));
		float up_wall = clamp(1.0 + way.y * min(min(run.x, run.y), to_floor) / depth, 0.0, 1.0);
		return vec2(mix(0.62, 0.19, up_wall), mix(0.45, 0.0, up_wall));
	}
	float a = dot(way.xz, way.xz) - lean * lean * way.y * way.y;
	float b = dot(from.xz, way.xz) - lean * way.y;
	float c = dot(from.xz, from.xz) - 1.0;
	float root = sqrt(max(b * b - a * c, 0.0));
	float s = abs(a) > 1e-6 ? (-b + root) / a : -0.5 * c / b;
	vec3 hit = from + way * clamp(s, 0.0, to_floor);
	float up = clamp(1.0 + hit.y / depth, 0.0, 1.0);
	return vec2(mix(0.62, 0.19, up), mix(0.45, 0.0, up));
}

void fragment() {
	float peak = max(glow.r, max(glow.g, glow.b));
	vec3 way = at - eye;
	if (part.x > 0.5) {
		// Under MSAA a pixel at the tail's edge is worked out at its middle, which may lie outside the tube: seen edge-on, that is a place far
		// beyond either end, and the light would grow without limit there (a white flash with a black middle).
		float along = clamp(part.y, 0.0, 1.0);
		vec2 across = normalize(way.xz + vec2(1e-6));
		vec2 rim = normalize(at.xz + vec2(1e-6));
		float middle = abs(dot(rim, across));  // 1 where the line of sight crosses the tail's axis
		if (square > 0.5) {  // how far it passes from the axis, of how far the rectangle reaches that way
			float off = abs(rim.x * across.y - rim.y * across.x) / max(abs(rim.x), abs(rim.y)) / (abs(across.x) + abs(across.y));
			middle = sqrt(max(1.0 - off * off, 0.0));
		}
		if (slot_run > 0.0) {  // the same for a slot, in its true proportions
			vec2 past = normalize(vec2(way.x, way.z * (1.0 + slot_run)) + vec2(1e-6));
			vec2 edge = vec2(rim_at.x, rim_at.y * (1.0 + slot_run));
			float off = abs(edge.x * past.y - edge.y * past.x) / (1.0 + slot_run * abs(past.x));
			middle = sqrt(max(1.0 - off * off, 0.0));
		}
		float side = length(way.xz) / max(length(vec3(way.x, way.y * slender, way.z)), 1e-6);  // 0 looking straight along it
		float left = 1.0 - along;
		float light = pow(middle, 5.0) * exp(-3.2 * along) * left * smoothstep(0.0, 0.45, side);
		float white = 0.75 * pow(middle, 6.0) * left * left * left;
		float thrust = thrust_of(engine);
		ALBEDO = mix(glow, vec3(peak), white * heart_white) * light * tail_energy * mix(0.35, 1.0, thrust) * smoothstep(0.0, RAMP, thrust);
	} else if (way.y >= 0.0) {
		discard;  // from ahead there is only the hull
	} else {
		vec2 lit = bell(at, way);
		ALBEDO = mix(glow, vec3(peak), lit.y * heart_white) * lit.x * nozzle_energy * pow(engine.a, 1.5);
	}
}

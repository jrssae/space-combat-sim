// An unknown contact's outline (Q176, Q181): a quad over the whole view that draws one line where the hull's solid meets the
// empty space around it, and nothing inside it. The hull is drawn as its big parts only (`outline_mesh.py`); a gap narrower
// than about twice `close_px` (a slot between plates, a crack in a far mesh) counts as hull, and a hole the hull closes round
// (a ring's middle, the space between a freighter's pods) is no outside: only space open to the view's edge along one of
// sixteen directions is, so no line shows inside the outline. Such a hole is filled in the hull's ground colour, so the shape
// shows no hole either.
shader_type spatial;
render_mode unshaded, blend_mix, depth_test_disabled, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled, ambient_light_disabled;

uniform sampler2D depth_map : hint_depth_texture, filter_nearest, repeat_disable;
uniform vec4 line_color : source_color = vec4(0.55, 1.0, 0.6, 1.0);
// The hull's fill (`wire_solid`'s ground), for the holes it closes round.
uniform vec4 ground : source_color = vec4(0.012, 0.06, 0.035, 1.0);
// Gaps up to about twice this many pixels wide are closed.
uniform int close_px = 3;

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

// Whether the hull covers the pixel at `uv` (reversed depth: the clear value, far away, is 0).
bool hit(vec2 uv) {
	if (uv.x < 0.0 || uv.y < 0.0 || uv.x > 1.0 || uv.y > 1.0) {
		return false;
	}
	return texture(depth_map, uv).r > 0.0;
}

// Covered, or with hull on both sides along a row or a column within `close_px`.
bool closed(vec2 uv, vec2 px) {
	if (hit(uv)) {
		return true;
	}
	bool left = false;
	bool right = false;
	bool up = false;
	bool down = false;
	for (int i = 1; i <= close_px; i++) {
		float k = float(i);
		left = left || hit(uv - vec2(px.x * k, 0.0));
		right = right || hit(uv + vec2(px.x * k, 0.0));
		up = up || hit(uv - vec2(0.0, px.y * k));
		down = down || hit(uv + vec2(0.0, px.y * k));
	}
	return (left && right) || (up && down);
}

// Whether empty space at `uv` is open to the view's edge along a row, a column or one of the slants between (looked at every
// pixel: a thin rim stops it).
const int STRIDE = 1;
const int MAX_STEPS = 4096;
bool open_to_edge(vec2 uv, vec2 px) {
	for (int d = 0; d < 16; d++) {
		float angle = float(d) * 0.392699;
		// A slant steps half a pixel, so it cannot slip between the pixels of a thin slanted rim.
		vec2 step_uv = vec2(cos(angle), sin(angle)) * px * float(STRIDE) * (d % 4 != 0 ? 0.5 : 1.0);
		vec2 at = uv;
		bool blocked = false;
		for (int i = 0; i < MAX_STEPS; i++) {
			at += step_uv;
			if (at.x < 0.0 || at.y < 0.0 || at.x > 1.0 || at.y > 1.0) {
				break;
			}
			if (hit(at)) {
				blocked = true;
				break;
			}
		}
		if (!blocked) {
			return true;
		}
	}
	return false;
}

// Whether the neighbor at `uv` is the empty space round the hull.
bool outside(vec2 uv, vec2 px) {
	return !closed(uv, px) && open_to_edge(uv, px);
}

void fragment() {
	vec2 px = 1.0 / VIEWPORT_SIZE;
	bool inside = closed(SCREEN_UV, px);
	if (inside) {
		bool edge = outside(SCREEN_UV + vec2(px.x, 0.0), px) || outside(SCREEN_UV - vec2(px.x, 0.0), px)
				|| outside(SCREEN_UV + vec2(0.0, px.y), px) || outside(SCREEN_UV - vec2(0.0, px.y), px);
		ALBEDO = line_color.rgb;
		ALPHA = edge ? 1.0 : 0.0;
	} else if (!open_to_edge(SCREEN_UV, px)) {
		ALBEDO = ground.rgb;  // a hole the hull closes round
		ALPHA = 1.0;
	} else {
		ALBEDO = line_color.rgb;
		ALPHA = 0.0;
	}
}

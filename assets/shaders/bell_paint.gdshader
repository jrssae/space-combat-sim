shader_type spatial;
// One faction's paint on the outside of a big ship's engine bells (src/capital/bell_paint.gd): an overlay on the stern's own mesh,
// so the plates under it still show through. Only what looks away from an engine's axis, near its mouth, is painted.
render_mode blend_mix, depth_draw_never, cull_back;

const int MAX_BELLS = 8;

/// The paint, and how much of the hull it hides.
uniform vec3 paint : source_color = vec3(0.5, 0.08, 0.065);
uniform float cover = 0.78;
/// Per bell: the middle of its mouth and its widest radius, m, in the piece's frame; and how far ahead of the mouth it reaches.
uniform vec4 bells[MAX_BELLS];
uniform vec3 exhausts[MAX_BELLS];
uniform float lengths[MAX_BELLS];
uniform int bell_count = 0;

// A sliced hull's section sits at its own origin: this puts it back in the piece's frame.
instance uniform vec3 piece_offset = vec3(0.0);

varying vec3 at;
varying vec3 facing;

void vertex() {
	at = VERTEX + piece_offset;
	facing = NORMAL;
}

void fragment() {
	float on = 0.0;
	vec3 n = normalize(facing);
	for (int i = 0; i < min(bell_count, MAX_BELLS); i++) {
		vec3 from = at - bells[i].xyz;
		float ahead = -dot(from, exhausts[i]);
		vec3 out_way = from + exhausts[i] * ahead;
		float radius = length(out_way);
		bool outside = dot(n, out_way) > 0.25 * radius;
		on = max(on, float(outside && radius < bells[i].w && ahead > -1.0 && ahead < lengths[i]));
	}
	if (on < 0.5) {
		discard;
	}
	ALBEDO = paint;
	ALPHA = cover;
	ROUGHNESS = 0.75;
	METALLIC = 0.0;
}

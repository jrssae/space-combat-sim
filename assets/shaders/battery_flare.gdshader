// The ball of light under a battery while it fires (`BatteryFlare`): a quad that faces the eye, a near-white ball with a soft edge in a
// wide halo of the shot's color. Added light only. It is drawn a part of its size nearer to the eye, so its halo washes over the hull
// just behind it, while a hull well in front still hides it.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

/// The halo's color, and how many balls across the quad is.
uniform vec3 halo : source_color = vec3(0.4, 1.0, 0.5);
uniform float wide = 7.0;
/// How far up the flare is, 0 to 1.
uniform float level : hint_range(0.0, 1.0) = 1.0;

/// The share of its size it comes nearer, and never more than this share of the way to the eye.
const float NEARER = 0.12;
const float NEAREST = 0.4;
const vec3 HEART = vec3(0.86, 1.0, 0.92);

void vertex() {
	float size = length(MODEL_MATRIX[0].xyz);
	vec3 center = (VIEW_MATRIX * vec4(MODEL_MATRIX[3].xyz, 1.0)).xyz;
	float reach = 2.0 * abs(VERTEX.x) * size;
	center -= normalize(center) * min(reach * NEARER, length(center) * NEAREST);
	MODELVIEW_MATRIX = mat4(vec4(size, 0.0, 0.0, 0.0), vec4(0.0, size, 0.0, 0.0), vec4(0.0, 0.0, size, 0.0), vec4(center, 1.0));
}

void fragment() {
	// The distance from the middle, 1 at the ball's edge.
	float r = length(UV * 2.0 - 1.0) * wide;
	float grown = mix(0.6, 1.0, level);
	float ball = exp(-pow(r / (0.8 * grown), 2.6));
	float soft = exp(-pow(r / (1.35 * grown), 2.0));
	float mist = pow(max(1.0 - r / wide, 0.0), 2.5) / (1.0 + 1.2 * r * r / (1.0 + 0.4 * r));
	// Fine uneven rays through the mist.
	float turn = atan(UV.y - 0.5, UV.x - 0.5);
	mist *= 0.85 + 0.3 * smoothstep(0.2, 1.6, r) * (0.6 + sin(turn * 11.0 + 1.3) * sin(turn * 17.0) + 0.5 * sin(turn * 29.0 + 0.7));
	ALBEDO = (HEART * ball * 2.4 + mix(halo, HEART, 0.35) * soft * 1.2 + halo * mist * 1.7) * level;
}

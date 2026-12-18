shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, skip_vertex_transform;
// A jump point's opening starburst (Q149), facing the camera: soft tapered blue-violet wedges of uneven length and thinner ones
// between them in a faint violet haze, round a small white centre with a pink fringe, feathered to nothing past the ray tips.
// As the funnel unfolds its wedges carry on as the funnel's walls (jump_vortex.gdshaderinc).

#include "res://src/props/jump_burst_rays.gdshaderinc"

uniform vec3 haze_tint = vec3(0.36, 0.3, 0.85);
uniform vec3 core_tint = vec3(1.0, 0.4, 0.65);
uniform float haze = 0.12;
// The centre: its pink fringe's radius as a share of the burst's, its white heart a third of that; the heart's and the
// fringe's strengths (a few pixels of the heart may clip).
uniform float core_size = 0.15;
uniform float core_white = 1.4;
uniform float core_gain = 0.8;
// Per instance: x the wedges' and haze's level (they hand over to the funnel's walls as it unfolds), y the centre's (it fades into
// the throat), z the turn (a seed plus a slow spin), w a seed that varies the wedges from point to point.
instance uniform vec4 burst_state = vec4(1.0, 1.0, 0.0, 0.0);
// The funnel's frame on screen: x the turn of its own x axis, y 1 or -1 its handedness, so the wedges lie where the funnel's
// walls will carry them on.
varying flat vec2 v_frame;

void vertex() {
	vec3 centre = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float size = length(MODEL_MATRIX[0].xyz);
	vec4 view = VIEW_MATRIX * vec4(centre, 1.0);
	vec2 vx = (VIEW_MATRIX * vec4(MODEL_MATRIX[0].xyz, 0.0)).xy;
	vec2 vy = (VIEW_MATRIX * vec4(MODEL_MATRIX[1].xyz, 0.0)).xy;
	v_frame = vec2(atan(vx.y, vx.x), vx.x * vy.y - vx.y * vy.x < 0.0 ? -1.0 : 1.0);
	// Drawn one radius nearer the camera, shrunk to look the same: its core sits on the funnel's base, so it would sink into it.
	float dist = max(length(view.xyz), 1e-3);
	VERTEX = (view.xyz + vec3(VERTEX.xy * size, 0.0)) * (max(dist - size, 0.5 * dist) / dist);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float d = length(p);
	float on_screen = atan(-p.y, p.x);
	float a = v_frame.y * (on_screen - v_frame.x);
	float ray = burst_rays(vec2(cos(a), sin(a)) * d, burst_state.z, burst_state.w * 37.0, 0.0);
	float mist = haze * exp(-d * d * 5.0) * (1.0 - smoothstep(0.6, 1.0, d));
	float heart = exp(-d * d / (0.09 * core_size * core_size));
	float fringe = exp(-d * d / (core_size * core_size));
	vec3 core = vec3(core_white) * heart + core_tint * core_gain * fringe;
	vec3 c = (ray_tint * ray * ray_gain + haze_tint * mist) * burst_state.x + core * burst_state.y;
	ALBEDO = c * (1.0 - smoothstep(0.8, 1.0, d));
}

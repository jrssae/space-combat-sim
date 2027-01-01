// The welder's glare (`WeldArc`), in a quad that faces the eye: a white core with a blue halo that flickers with the arc, and short rays.
// Added light only.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

const float NEARER = 0.3;  // of its size: so the hull under it does not cut it

uniform float burned_s = 0.0;
uniform float far_share = 0.0;  // no smaller than this share of the way to the eye
uniform vec3 halo = vec3(0.45, 0.8, 2.6);

float dice(float a) {
	return fract(sin(a * 127.1) * 43758.5453);
}

void vertex() {
	float size = length(MODEL_MATRIX[0].xyz);
	vec3 centre = (VIEW_MATRIX * vec4(MODEL_MATRIX[3].xyz, 1.0)).xyz;
	size = max(size, far_share * length(centre));
	centre -= normalize(centre) * min(size * NEARER, length(centre) * 0.5);
	MODELVIEW_MATRIX = mat4(vec4(size, 0.0, 0.0, 0.0), vec4(0.0, size, 0.0, 0.0), vec4(0.0, 0.0, size, 0.0), vec4(centre, 1.0));
}

void fragment() {
	vec2 at = UV * 2.0 - 1.0;
	float r = length(at);
	float beat = floor(burned_s * 30.0);
	float level = 0.55 + 0.45 * dice(beat);
	float angle = atan(at.y, at.x) + dice(beat + 7.0) * 6.28;
	float rays = pow(abs(cos(angle * 2.0) * cos(angle * 3.5 + 1.0)), 10.0) * exp(-r * 6.0) * 2.0;
	vec3 light = vec3(6.0) * exp(-pow(r / 0.07, 2.0)) + (halo * exp(-r * 6.5) * 1.6 + vec3(rays)) * level;
	ALBEDO = light * smoothstep(1.0, 0.4, r);
}

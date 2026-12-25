// The flash where a beam leaves its lens (`BeamDraw`): a quad that faces the eye, a white-hot core in a soft halo with a thin
// upright ray through it. The instance's scale is its size, its alpha fades it with the beam. Added light only. It is drawn a
// part of its size nearer to the eye, so the hull round the lens does not cut it in half, while a hull in front still hides it.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

const float NEARER = 0.2;

void vertex() {
	float size = length(MODEL_MATRIX[0].xyz);
	vec3 centre = (VIEW_MATRIX * vec4(MODEL_MATRIX[3].xyz, 1.0)).xyz;
	centre -= normalize(centre) * min(size * NEARER, length(centre) * 0.5);
	MODELVIEW_MATRIX = mat4(vec4(size, 0.0, 0.0, 0.0), vec4(0.0, size, 0.0, 0.0), vec4(0.0, 0.0, size, 0.0), vec4(centre, 1.0));
}

void fragment() {
	vec2 at = UV * 2.0 - 1.0;
	float r = length(at);
	float edge = smoothstep(1.0, 0.55, r);
	float core = exp(-pow(r / 0.2, 2.0));
	float halo = exp(-r * 5.0);
	float ray = exp(-abs(at.x) * 34.0) * pow(max(1.0 - abs(at.y), 0.0), 2.0);
	vec3 white = vec3(1.0) * core * 6.0;
	ALBEDO = (white + COLOR.rgb * (halo * 1.1 + ray * 1.3)) * edge * COLOR.a;
}

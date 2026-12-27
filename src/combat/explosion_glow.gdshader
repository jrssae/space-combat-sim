// The glow round an explosion, one instance of `ExplosionPool`'s glow multimesh: a quad facing the camera, additive. Its custom
// data holds its strength (r) and its white core's (g: 0 leaves the core out, the fireball is there).
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled, ambient_light_disabled;

uniform vec3 halo = vec3(0.95, 0.07, 0.22); // the pink round a fireball
uniform vec3 red = vec3(2.4, 0.05, 0.08); // the red round a white core
uniform vec3 white = vec3(4.2, 4.0, 4.0);
uniform float core = 0.15; // the core's radius over the glow's

varying flat vec2 state;

void vertex() {
	state = INSTANCE_CUSTOM.rg;
	float size = length(MODEL_MATRIX[0].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0] * size, INV_VIEW_MATRIX[1] * size, INV_VIEW_MATRIX[2] * size, MODEL_MATRIX[3]);
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
}

void fragment() {
	float r = length(UV * 2.0 - vec2(1.0));
	float rim = max(1.0 - r, 0.0);
	float soft = rim * rim * rim * (0.45 + 0.55 * exp(-3.0 * r));
	float inside = 1.0 - smoothstep(core * 0.75, core * 1.25, r);
	vec3 round_core = red * rim * rim * rim + white * (inside + 0.12 * exp(-pow(r / (core * 1.4), 2.0)));
	ALBEDO = mix(halo * soft, round_core, state.g) * state.r;
}

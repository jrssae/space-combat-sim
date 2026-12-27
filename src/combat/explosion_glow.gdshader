// The glow round an explosion, one instance of `ExplosionPool`'s glow multimesh: a quad facing the camera, additive. Its custom
// data holds its strength (r).
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled, ambient_light_disabled;

uniform vec3 halo = vec3(0.95, 0.07, 0.22); // the pink round a fireball

varying flat float strength;

void vertex() {
	strength = INSTANCE_CUSTOM.r;
	float size = length(MODEL_MATRIX[0].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0] * size, INV_VIEW_MATRIX[1] * size, INV_VIEW_MATRIX[2] * size, MODEL_MATRIX[3]);
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
}

void fragment() {
	float r = length(UV * 2.0 - vec2(1.0));
	float rim = max(1.0 - r, 0.0);
	float soft = rim * rim * rim * (0.45 + 0.55 * exp(-3.0 * r));
	ALBEDO = halo * soft * strength;
}

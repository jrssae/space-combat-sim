// The first flash of an explosion (architecture §15.7, M10-T11): one instance of `ExplosionPool`'s flash multimesh, a quad
// facing the camera, additive, its brightness fading from 1 (custom data r). The soft round glow is the old glow
// texture's ramp (white at the centre, 0.55 at three tenths out, nothing at the rim), made in the shader. A colored fire's flash takes its
// color: custom data b and a say how far its green and blue fall short of its red.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled, ambient_light_disabled;

uniform vec3 tint = vec3(2.4, 1.7, 1.0);

varying float strength;
varying flat vec3 glow;

void vertex() {
	strength = INSTANCE_CUSTOM.r;
	vec3 flame = vec3(1.0, 1.0 - INSTANCE_CUSTOM.b, 1.0 - INSTANCE_CUSTOM.a);
	glow = flame.g + flame.b < 1.999 ? flame * tint.r : tint;
	float size = length(MODEL_MATRIX[0].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0] * size, INV_VIEW_MATRIX[1] * size, INV_VIEW_MATRIX[2] * size, MODEL_MATRIX[3]);
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
}

void fragment() {
	float r = length(UV * 2.0 - vec2(1.0));
	float g = r < 0.3 ? mix(1.0, 0.55, r / 0.3) : mix(0.55, 0.0, clamp((r - 0.3) / 0.7, 0.0, 1.0));
	ALBEDO = glow * g * g * strength;
}

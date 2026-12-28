// `hull_organic.gdshader` for what a living hull's pilot sees of it from within: the prongs ahead of the body, solid as from outside, over the
// clear skin of `hull_organic_inside.gdshader` (`HullSheenMaterial.set_inside`).
shader_type spatial;
render_mode blend_mix, depth_prepass_alpha, cull_back, diffuse_burley, specular_schlick_ggx, shadows_disabled;

#define PRONGS
#include "res://assets/shaders/hull_organic.gdshaderinc"

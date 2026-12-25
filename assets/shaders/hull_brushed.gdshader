// `hull_organic.gdshader` for a hull whose sheen is brushed metal (`brush`): the same, with highlights drawn out across the brushing.
// A build of its own, so the other hulls do not pay for lights that are stretched.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

#define BRUSHED
#include "res://assets/shaders/hull_organic.gdshaderinc"

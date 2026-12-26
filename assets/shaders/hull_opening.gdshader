// `hull_organic.gdshader` for a hull whose skin can open (`skin_opening.gdshaderinc`). A build of its own, so that the other living hulls do not
// pay for a skin that leaves pixels out.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

#define OPENS
#include "res://assets/shaders/hull_organic.gdshaderinc"

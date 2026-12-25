// A hull's plain paint (`hull_paint.gdshaderinc`) that marks its pixels in the stencil, so a jump vortex's walls draw solid in front of
// it: the jumpgate's own hull. 64 is `Jumpgate.HULL_STENCIL`.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;
stencil_mode write, compare_always, 64;

#include "res://assets/shaders/hull_paint.gdshaderinc"

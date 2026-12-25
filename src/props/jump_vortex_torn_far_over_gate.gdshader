shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_front, shadows_disabled;
// The torn funnel's far side over a gate's hull (jump_vortex_torn_far.gdshader).
stencil_mode read, compare_equal, 64;
#define OVER_GATE
#include "res://src/props/jump_vortex.gdshaderinc"

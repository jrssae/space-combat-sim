shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_back, shadows_disabled;
// The torn funnel's near side, over its far one (jump_vortex_torn_far.gdshader).
stencil_mode read, compare_not_equal, 64;
#include "res://src/props/jump_vortex.gdshaderinc"

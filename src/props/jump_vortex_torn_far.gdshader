shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_front, shadows_disabled;
// The torn funnel (`VortexParts.torn_material`), first of four passes: its far side. A wall with holes writes no depth, or its near side
// would cut the far one off in jagged steps.
stencil_mode read, compare_not_equal, 64;
#include "res://src/props/jump_vortex.gdshaderinc"

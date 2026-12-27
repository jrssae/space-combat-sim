// Torn metal (`hull_torn.gdshaderinc`) that fire is eating through (`hull_burn.gdshaderinc`), drawn from both sides for what shows in a hole.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled;

#define HULL_BURNS
#include "res://assets/shaders/hull_torn.gdshaderinc"

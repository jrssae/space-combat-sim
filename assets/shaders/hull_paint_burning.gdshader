// A hull's plain paint (`hull_paint.gdshaderinc`) that fire is eating through (`hull_burn.gdshaderinc`), drawn from both sides for what
// shows in a hole.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

#define HULL_BURNS
#include "res://assets/shaders/hull_paint.gdshaderinc"

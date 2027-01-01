// The station's hull as it comes apart (`station_break.gdshaderinc`), drawn from both sides for what shows through a hole.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

#define SKIN_OPENINGS
#define STATION_BREAKS
#include "res://assets/shaders/station_hull.gdshaderinc"

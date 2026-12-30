// The station's hull with openings in its skin: as `station_hull.gdshader`, but nothing is drawn inside the boxes `StationSkinOpenings`
// gives it (a turret's housing wider than the bay cut for another). Only the sections with such a turret wear it.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

#define SKIN_OPENINGS
#include "res://assets/shaders/station_hull.gdshaderinc"

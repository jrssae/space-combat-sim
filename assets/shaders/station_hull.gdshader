// The station's hull (M7-T24, D72): each tier's atlas (paint, drawn seams, windows, about a metre a texel or finer near) and, laid
// over it in the piece's own space, two detail tiles: the fine Earth Alliance mosaic (16 m) and the panel tile (128 m), so the hull
// reads sharp from a few metres and is never one plain tone from a kilometre. Each tile cell takes one of four variants and one of
// eight orientations from a hash of the cell, so no repeat shows; every variant's border is a seam, so neighbours always meet on one.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://assets/shaders/station_hull.gdshaderinc"

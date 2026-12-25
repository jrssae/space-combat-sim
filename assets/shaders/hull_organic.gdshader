// A hull with a sheen layer (M10-T06, D12.2): the Vorlons' and the Shadows' organic skins and the semi-organic hulls'. The four
// maps as the standard hull material draws them, the hull's shared detail tile where it has one (the hexagonal plating of the
// Minbari and the Interstellar Alliance, laid in the piece's own space), and over them the sheen layer
// (`hull_sheen_layer.gdshaderinc`). `HullSheenMaterial` makes it for every surface whose manifest entry has a `sheen`.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://assets/shaders/hull_organic.gdshaderinc"

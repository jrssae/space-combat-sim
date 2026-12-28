// A hull whose crease band is cut sharp by the shader at any range (M10-T68, Q109's v5: the EA Omega). The atlas, at about a
// metre a texel, cannot hold a sharp line, so a map of its own (`band_map`, the atlas's size, one channel) holds the distance
// to the nearest crease instead: 0 on the crease, 1 at twice the band's width. Where that field is under `band_threshold` the
// paint darkens to `band_shade` and roughens by `band_rough`; the cut is one screen pixel wide whatever the texel. The four maps,
// the hull's shared detail tile (each 16 m cell of it turned its own way, `detail_turns`) and the sheen are drawn as the
// standard hull material draws them.
// `HullEdgeBandMaterial` makes the material for every surface whose manifest entry has an `edge_band`.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://assets/shaders/hull_edge_on.gdshaderinc"

uniform sampler2D albedo_map : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D normal_map : hint_normal, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D orm_map : hint_default_white, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D emissive_map : source_color, hint_default_black, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D band_map : hint_default_white, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float emission_energy = 1.0;
// `settings.hull_sheen`: a clear coat over the paint (MeshAssets sets both).
uniform float sheen = 0.0;
uniform float sheen_roughness = 0.35;

// The shared detail tile (D72), repeated every `detail_tile_m` on all three axes of the piece; 0: the hull has none.
uniform sampler2D detail_albedo_map : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail_normal_map : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float detail_tile_m = 0.0;
uniform float detail_sharpness = 4.0;
// Each cell of the tile turned and mirrored one of eight ways, so its period does not weave at range (the maintainer, 2026-12-02);
// the tile is made to meet itself across any border so (`tools/procgen/styles/patch_skin.PatchTile`).
uniform bool detail_turns = false;

// The band: where its field cuts, the paint's shade inside it and how much rougher it is.
uniform float band_threshold = 0.5;
uniform float band_shade = 0.3;
uniform float band_rough = 0.1;

// How strongly the paint mirrors a light, and how rough the skin gets where it is seen edge-on (0: no rougher): without it a low sun
// ahead turns whole plates into a white flare.
uniform float specular = 0.5;
uniform float grazing_rough = 0.0;

// Fine lines (faces whose vertex color has alpha 0 and the way out of the line in its rgb): how wide they look, m, and the paint and roughness and metal round them. A line
// thinner than a pixel breaks into dots, so it fades into that paint as a pixel grows to its width, and then its faces
// sink `fine_line_proud_m` into the hull, out of sight. 0: the hull has none.
uniform float fine_line_m = 0.0;
uniform vec3 fine_line_paint : source_color = vec3(0.0);
uniform vec2 fine_line_finish = vec2(1.0, 0.0);
uniform float fine_line_proud_m = 0.0;

// A sliced hull's section sits at its own origin: this puts it back in the piece's frame, so the detail tile runs unbroken across
// the joints (as the station's hull does, M7-T24).
instance uniform vec3 piece_offset = vec3(0.0);

varying vec3 v_pos;
varying vec3 v_nrm;
varying float v_fine;

void vertex() {
	v_pos = VERTEX + piece_offset;
	v_nrm = NORMAL;
	v_fine = 1.0 - COLOR.a;
	if (fine_line_m > 0.0 && v_fine > 0.5) {
		float pixel_m = -(MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).z * 2.0 / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y);
		VERTEX -= (COLOR.rgb * 2.0 - 1.0) * fine_line_proud_m * smoothstep(1.0 * fine_line_m, 1.6 * fine_line_m, pixel_m);
	}
}

// How much of this pixel lies in the band: a step on the field, softened over one pixel so it neither stairs nor shimmers.
float band_cover(float field) {
	float soft = max(fwidth(field), 1e-4);
	return 1.0 - smoothstep(band_threshold - soft, band_threshold + soft, field);
}

// Which of the eight turns and mirrors a cell of the tile wears, seen from one side of the piece: a hash of the cell.
mat2 detail_orient(vec2 cell, int side) {
	uvec2 c = uvec2(ivec2(cell) + ivec2(side * 7919, side * 104729));
	uint h = c.x * 73856093u ^ c.y * 19349663u;
	h ^= h >> 15u;
	h *= 0x2c1b3c6du;
	h ^= h >> 12u;
	uint k = (h >> 8u) & 7u;
	mat2 turn = mat2(1.0);
	if ((k & 3u) == 1u) {
		turn = mat2(vec2(0.0, 1.0), vec2(-1.0, 0.0));
	} else if ((k & 3u) == 2u) {
		turn = mat2(-1.0);
	} else if ((k & 3u) == 3u) {
		turn = mat2(vec2(0.0, -1.0), vec2(1.0, 0.0));
	}
	return (k & 4u) != 0u ? turn * mat2(vec2(-1.0, 0.0), vec2(0.0, 1.0)) : turn;
}

// The tile seen from one side at `uv` (in tiles): its albedo, and its slope in that side's plane.
vec4 detail_side(vec2 uv, int side, out vec2 slope) {
	vec2 cell = floor(uv);
	mat2 a = detail_turns ? detail_orient(cell, side) : mat2(1.0);
	vec2 t = a * (uv - cell - 0.5) + 0.5;
	vec2 dx = a * dFdx(uv);
	vec2 dy = a * dFdy(uv);
	vec2 s = textureGrad(detail_normal_map, t, dx, dy).rg * 2.0 - 1.0;
	slope = transpose(a) * vec2(s.x, -s.y);
	return textureGrad(detail_albedo_map, t, dx, dy);
}

void fragment() {
	vec3 n_obj = normalize(v_nrm);
	vec3 orm = texture(orm_map, UV).rgb;
	float band = band_cover(texture(band_map, UV).r);
	vec3 paint = texture(albedo_map, UV).rgb * mix(1.0, band_shade, band);
	if (fine_line_m > 0.0) {
		float pixel_m = min(length(dFdx(v_pos)), length(dFdy(v_pos)));
		float gone = v_fine * smoothstep(0.5 * fine_line_m, 1.2 * fine_line_m, pixel_m);
		paint = mix(paint, fine_line_paint, gone);
		orm = mix(orm, vec3(1.0, fine_line_finish), gone);
	}
	vec2 nm = texture(normal_map, UV).rg * 2.0 - 1.0;
	vec3 n = normalize(TANGENT * nm.x + BINORMAL * nm.y + NORMAL * sqrt(max(0.0, 1.0 - dot(nm, nm))));
	if (detail_tile_m > 0.0) {
		// The tile from the piece's three sides, weighted by which the surface faces, as the standard material's detail layer does.
		vec3 w = pow(abs(n_obj), vec3(detail_sharpness));
		w /= max(w.x + w.y + w.z, 1e-5);
		vec3 q = v_pos / detail_tile_m;
		vec2 sx;
		vec2 sy;
		vec2 sz;
		vec4 tile = detail_side(q.zy, 0, sx) * w.x + detail_side(q.xz, 1, sy) * w.y + detail_side(q.xy, 2, sz) * w.z;
		vec3 tilt = w.x * vec3(0.0, sx.y, sx.x) + w.y * vec3(sy.x, 0.0, sy.y) + w.z * vec3(sz.x, sz.y, 0.0);
		paint = mix(paint, paint * tile.rgb, tile.a);
		vec3 tilt_view = mat3(VIEW_MATRIX) * (MODEL_NORMAL_MATRIX * (tilt * tile.a));
		n = normalize(n + tilt_view - n * dot(tilt_view, n));
	}
	float rough = clamp(orm.g + band_rough * band, 0.02, 1.0);
	rough = max(rough, mix(rough, grazing_rough, 1.0 - smoothstep(0.15, 0.6, dot(n, VIEW))));
	float edge_on = hull_edge_on(NORMAL, VIEW);
	float afar = hull_afar(VERTEX, PROJECTION_MATRIX);
	NORMAL = n;
	ALBEDO = paint;
	AO = orm.r;
	ROUGHNESS = hull_far_roughness(hull_edge_roughness(rough, edge_on), afar);
	METALLIC = orm.b;
	SPECULAR = specular;
	EMISSION = texture(emissive_map, UV).rgb * emission_energy;
	// The clear coat over the whole skin, as the standard hull material has it, so the far mesh and this one shine alike.
	CLEARCOAT = sheen * (1.0 - edge_on) * (1.0 - afar);
	CLEARCOAT_ROUGHNESS = sheen_roughness;
}

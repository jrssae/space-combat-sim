// The plain hull paint: the four maps and the hull's shared detail tile, drawn as the engine's standard material draws them, but calm
// where it is seen edge-on (`hull_edge_on.gdshaderinc`), which that material cannot be. `HullPaintMaterial` makes it.
#include "res://assets/shaders/hull_edge_on.gdshaderinc"
#ifdef HULL_BURNS
#include "res://assets/shaders/hull_burn.gdshaderinc"
varying vec3 v_burn;
#endif

uniform sampler2D albedo_map : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_map : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_map : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D emissive_map : source_color, hint_default_black, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float emission_energy = 1.0;
uniform float specular = 0.5;
// `settings.hull_sheen`: a clear coat over the paint (MeshAssets sets both).
uniform float sheen = 0.0;
uniform float sheen_roughness = 0.35;

// The shared detail tile, repeated every `detail_tile_m` on all three axes of the piece; 0: the hull has none.
uniform sampler2D detail_albedo_map : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail_normal_map : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float detail_tile_m = 0.0;
uniform float detail_sharpness = 4.0;

varying vec3 v_tile;
varying vec3 v_side;

void vertex() {
#ifdef HULL_BURNS
	v_burn = VERTEX + piece_offset;
#endif
	if (detail_tile_m > 0.0) {
		v_tile = VERTEX / detail_tile_m * vec3(1.0, -1.0, 1.0);
		v_side = pow(abs(NORMAL), vec3(detail_sharpness));
		v_side /= dot(v_side, vec3(1.0));
	}
}

// The tile from the piece's three sides, weighted by which the surface faces.
vec4 detail_from(sampler2D tile) {
	return texture(tile, v_tile.xy) * v_side.z + texture(tile, v_tile.xz) * v_side.y + texture(tile, v_tile.zy * vec2(-1.0, 1.0)) * v_side.x;
}

void fragment() {
	vec3 orm = texture(orm_map, UV).rgb;
	ALBEDO = texture(albedo_map, UV).rgb;
	NORMAL_MAP = texture(normal_map, UV).rgb;
	if (detail_tile_m > 0.0) {
		vec4 tile = detail_from(detail_albedo_map);
		ALBEDO = mix(ALBEDO, ALBEDO * tile.rgb, tile.a);
		NORMAL_MAP = mix(NORMAL_MAP, detail_from(detail_normal_map).rgb, tile.a);
	}
	float edge_on = hull_edge_on(NORMAL, VIEW);
	float afar = hull_afar(VERTEX, PROJECTION_MATRIX);
	AO = orm.r;
	ROUGHNESS = hull_far_roughness(hull_edge_roughness(orm.g, edge_on), afar);
	METALLIC = orm.b;
	SPECULAR = specular;
	CLEARCOAT = sheen * (1.0 - edge_on) * (1.0 - afar);
	CLEARCOAT_ROUGHNESS = sheen_roughness;
	EMISSION = texture(emissive_map, UV).rgb * emission_energy;
#ifdef HULL_BURNS
	EMISSION *= burn_lights;
	if (burn > 0.0) {
		float left = burn_left(v_burn);
		if (left < 0.0) {
			discard;
		}
		float scorched = 1.0 - smoothstep(BURN_RIM, BURN_SCORCH, left);
		float rim = 1.0 - smoothstep(0.0, BURN_RIM, left);
		ALBEDO *= 1.0 - 0.9 * scorched;
		CLEARCOAT *= 1.0 - scorched;
		EMISSION = EMISSION * (1.0 - scorched) + burn_rim * burn_energy * rim * rim;
		if (!FRONT_FACING) {  // the far wall, seen through a hole: soot, lit by its own rims alone
			ALBEDO = vec3(0.02);
			METALLIC = 0.0;
			EMISSION = burn_rim * burn_energy * rim * rim;
		}
	}
#endif
}

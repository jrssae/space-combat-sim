// The body of the hull shaders with a sheen layer: `hull_organic.gdshader`, with BRUSHED defined `hull_brushed.gdshader`, with OPENS
// defined `hull_opening.gdshader`, and with PRONGS defined `hull_prongs.gdshader`.
#include "res://assets/shaders/hull_edge_on.gdshaderinc"

uniform sampler2D albedo_map : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D normal_map : hint_normal, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D orm_map : hint_default_white, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D emissive_map : source_color, hint_default_black, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float emission_energy = 1.0;
// `settings.hull_sheen`: a clear coat over the paint (MeshAssets sets both).
uniform float sheen = 0.0;
uniform float sheen_roughness = 0.35;
// How far the highlights spread where the hull turns too sharply for a pixel to hold them (a small ship's rims and tendrils), which
// would break up into white dots; 0: not at all, the hull is large.
uniform float glint_fade = 0.0;
// How dull the skin is at least, 0 to 1: a far mesh's large flat faces would flash white under a wet gloss.
uniform float matte = 0.0;
// How far the pattern's ink covers the maps' own glow: painted light under dark blotches.
uniform float pattern_dims_glow = 0.0;
// Paint with less metal than this in the maps is no skin (a painted mark, teeth): the sheen layer leaves it as it is. 0: all of it is skin.
uniform float skin_metal = 0.0;

// The shared detail tile (D72), repeated every `detail_tile_m` on all three axes of the piece; 0: the hull has none.
uniform sampler2D detail_albedo_map : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail_normal_map : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float detail_tile_m = 0.0;
uniform float detail_sharpness = 4.0;

#include "res://assets/shaders/hull_sheen_layer.gdshaderinc"

// 1 on a ship of its style's second colouring (the red-based Vorlons): `HullSheenMaterial.variant_for` picks it per ship.
instance uniform float skin_variant = 0.0;
// Where a piece drawn by itself stands in the whole hull (`HullSheenMaterial.set_piece`), so that the pattern runs on over it.
instance uniform vec3 piece_offset = vec3(0.0);
// The same as this instance has it: its own where many ships are drawn at once (custom data, zero for a mesh of its own).
varying flat float v_variant;

varying vec3 v_pos;
varying vec3 v_nrm;

#ifdef OPENS
#include "res://assets/shaders/skin_opening.gdshaderinc"
#endif

#ifdef PRONGS
// Where the prongs are (the surface's `prongs`, in the hull's frame): no farther than `half_m` from one of the two planes through the ship's
// axis, and farther from the axis than `out_m`, which narrows by `narrows` per meter ahead of `from_z`. They come in from there to `whole_z`,
// the upper one from `over_from_z` to `over_whole_z`: its pilot looks up along it, and past the crest of its bow it would end in an edge.
uniform float prong_from_z = 0.0;
uniform float prong_whole_z = -1.0;
uniform float prong_over_from_z = 0.0;
uniform float prong_over_whole_z = -1.0;
uniform float prong_out_m = 0.0;
uniform float prong_narrows = 0.0;
uniform float prong_half_m = 0.0;
#endif

void vertex() {
	v_pos = VERTEX + piece_offset;
#ifdef OPENS
	vec3 opened = v_pos;
	vec3 leaning = NORMAL;
	float from_opening;
	skin_open(opened, leaning, from_opening);
	VERTEX = opened - piece_offset;
	NORMAL = leaning;
	v_from_opening = from_opening;
#endif
	v_nrm = NORMAL;
	v_variant = skin_variant + INSTANCE_CUSTOM.x;
}

void fragment() {
	vec3 n_obj = normalize(v_nrm);
	vec3 orm = texture(orm_map, UV).rgb;
	vec3 paint = texture(albedo_map, UV).rgb;
	vec2 nm = texture(normal_map, UV).rg * 2.0 - 1.0;
	vec3 n = normalize(TANGENT * nm.x + BINORMAL * nm.y + NORMAL * sqrt(max(0.0, 1.0 - dot(nm, nm))));
	if (detail_tile_m > 0.0) {
		// The tile from the piece's three sides, weighted by which the surface faces: it multiplies the paint where its alpha
		// says so and tilts the normal, as the standard material's detail layer does.
		vec3 w = pow(abs(n_obj), vec3(detail_sharpness));
		w /= max(w.x + w.y + w.z, 1e-5);
		vec3 q = v_pos / detail_tile_m;
		vec4 tile = texture(detail_albedo_map, q.zy) * w.x + texture(detail_albedo_map, q.xz) * w.y + texture(detail_albedo_map, q.xy) * w.z;
		vec2 sx = texture(detail_normal_map, q.zy).rg * 2.0 - 1.0;
		vec2 sy = texture(detail_normal_map, q.xz).rg * 2.0 - 1.0;
		vec2 sz = texture(detail_normal_map, q.xy).rg * 2.0 - 1.0;
		vec3 tilt = w.x * vec3(0.0, -sx.y, sx.x) + w.y * vec3(sy.x, 0.0, -sy.y) + w.z * vec3(sz.x, -sz.y, 0.0);
		paint = mix(paint, paint * tile.rgb, tile.a);
		vec3 tilt_view = mat3(VIEW_MATRIX) * (MODEL_NORMAL_MATRIX * (tilt * tile.a));
		n = normalize(n + tilt_view - n * dot(tilt_view, n));
	}
	// The clear coat on painted skin only, as the hulls' other shaders have it.
	float on_paint = (1.0 - smoothstep(0.62, 0.78, orm.b)) * clamp((0.85 - orm.g) / 0.35, 0.0, 1.0);
	float edge_on = hull_edge_on(NORMAL, VIEW);
	float afar = hull_afar(VERTEX, PROJECTION_MATRIX);
	vec3 lit = texture(emissive_map, UV).rgb * emission_energy;
	SheenSurface skin = SheenSurface(paint, orm.b, hull_edge_roughness(orm.g, edge_on), 0.5, lit, vec3(0.0),
			sheen * coat * on_paint * (1.0 - edge_on), clamp(sheen_roughness + (orm.g - 0.5), 0.1, 1.0), 0.0);
	// The view from the fragment, in the hull's own frame, so the layer rides with the hull whichever way it is turned.
	vec3 view_obj = normalize((inverse(MODEL_MATRIX) * (INV_VIEW_MATRIX * vec4(VIEW, 0.0))).xyz);
	float footprint_m = max(length(dFdx(v_pos)), length(dFdy(v_pos)));
	SheenSurface plain = skin;
	sheen_layer(v_pos, n_obj, view_obj, footprint_m, TIME, v_variant, skin);
	if (skin_metal > 0.0) {
		float living = smoothstep(0.0, 1.6 * skin_metal, orm.b);  // slowly, or the edge shows the map's compressed blocks
		// On a ship of the second coloring the yellow in a mark's soft edge turns with the skin, or a thin line of it is left round the mark.
		float yellow = smoothstep(0.05, 0.15, min(plain.albedo.r, plain.albedo.g) - plain.albedo.b) * max(v_variant, variant_all);
		plain.albedo = mix(plain.albedo, variant_tint * dot(plain.albedo, vec3(0.2126, 0.7152, 0.0722)), yellow);
		skin.albedo = mix(plain.albedo, skin.albedo, living);
		skin.metallic = mix(plain.metallic, skin.metallic, living);
		skin.roughness = mix(plain.roughness, skin.roughness, living);
		skin.emission = mix(plain.emission, skin.emission, living);
		skin.ink *= living;
	}

	// The layer's lean on the normal (a scale's rim, the liquid's ripples), from the hull's frame into the view's.
	vec3 lean = mat3(VIEW_MATRIX) * (MODEL_NORMAL_MATRIX * skin.tilt);
	NORMAL = normalize(n + lean - n * dot(lean, n));
	ALBEDO = skin.albedo;
	AO = orm.r;
	ROUGHNESS = hull_far_roughness(max(skin.roughness, matte), afar);
	METALLIC = skin.metallic;
	SPECULAR = skin.specular;
	EMISSION = skin.emission - lit * (pattern_dims_glow * skin.ink);
	CLEARCOAT = skin.coat * (1.0 - matte) * (1.0 - afar);
	CLEARCOAT_ROUGHNESS = skin.coat_roughness;
	if (glint_fade > 0.0) {
		// Both highlights as wide as the hull turns within one pixel, the coat dimmer by as much once it is at the widest the engine has
		// (0.1), and no gloss edge-on, where a light behind the ship would flare white along every rim.
		vec3 turn_x = dFdx(n_obj);
		vec3 turn_y = dFdy(n_obj);
		float turn = min(0.5 * glint_fade * (dot(turn_x, turn_x) + dot(turn_y, turn_y)), 0.5);
		float facing = smoothstep(0.0, 0.35, dot(n_obj, view_obj));
		float wide = pow(mix(0.001, 0.1, skin.coat_roughness), 2.0) + turn;
		CLEARCOAT *= min(1.0, 0.01 / wide) * facing;
		CLEARCOAT_ROUGHNESS = clamp((sqrt(wide) - 0.001) / 0.099, 0.0, 1.0);
		ROUGHNESS = min(pow(pow(ROUGHNESS, 4.0) + turn, 0.25), 1.0);
		SPECULAR *= facing;
		METALLIC *= facing;
	}
#ifdef BRUSHED
	// Brushed metal: across its lines, which run round the hull's length, a highlight is drawn out wide.
	vec3 lines = cross(n_obj, vec3(0.0, 0.0, 1.0));
	float turned = length(lines);
	vec3 along = mat3(VIEW_MATRIX) * (MODEL_NORMAL_MATRIX * lines);
	along -= NORMAL * dot(along, NORMAL);
	if (turned > 0.02 && dot(along, along) > 1e-8) {
		BINORMAL = normalize(along);
		TANGENT = cross(BINORMAL, NORMAL);
		ANISOTROPY = brush_stretch * smoothstep(0.02, 0.25, turned);
	}
#endif
#ifdef OPENS
	// Last: the maps' mipmaps next to the edge are read from the pixels cut away here.
	if (v_from_opening < 0.0) {
		discard;
	}
#endif
#ifdef PRONGS
	vec2 off_axis = abs(v_pos.xy);
	float ahead_m = prong_from_z - v_pos.z;
	if (ahead_m <= 0.0 || min(off_axis.x, off_axis.y) > prong_half_m || max(off_axis.x, off_axis.y) < prong_out_m - prong_narrows * ahead_m) {
		discard;
	}
	bool over = v_pos.y > off_axis.x;
	ALPHA = over ? 1.0 - smoothstep(prong_over_whole_z, prong_over_from_z, v_pos.z) : smoothstep(0.0, prong_from_z - prong_whole_z, ahead_m);
#endif
}

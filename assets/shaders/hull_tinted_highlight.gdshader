// A hull whose highlight has a color of its own at every angle (the Minbari Sharlin's blue sheen). The engine's own highlight turns
// white where the light grazes a surface, metal's too, which washes a deep paint out against a low sun; so this shader lights the
// hull itself. The four maps and the hull's shared detail tile are drawn, and the paint is lit, as the standard hull material does
// without a highlight; over that lies one soft highlight from the sun alone, `highlight_color` times `highlight_strength`, wide by
// `highlight_roughness`. It levels off below `highlight_ceiling`, so a flat blade under a low sun stays blue instead of
// burning out. Paint as dark as `highlight_dark` (hollows, open ends) has none, and it is whole from twice that.
// `TintedHighlightMaterial` makes the material for every surface whose manifest entry has a `highlight`.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back;

const vec3 LUMA = vec3(0.2126, 0.7152, 0.0722);

uniform sampler2D albedo_map : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D normal_map : hint_normal, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D orm_map : hint_default_white, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D emissive_map : source_color, hint_default_black, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float emission_energy = 1.0;

// The shared detail tile (D72), repeated every `detail_tile_m` on all three axes of the piece; 0: the hull has none.
uniform sampler2D detail_albedo_map : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail_normal_map : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float detail_tile_m = 0.0;
uniform float detail_sharpness = 4.0;

// The highlight: its color (linear), the share of the light it gives back, how wide it is and the paint too dark to have one.
uniform vec3 highlight_color = vec3(1.0);
uniform float highlight_strength = 0.0;
uniform float highlight_roughness = 0.5;
uniform float highlight_dark = 0.0;
// The most of the light the highlight ever gives back, however low the sun stands.
uniform float highlight_ceiling = 1.0;

// A piece cut into its own frame (a break-up chunk) sits at its own origin: this puts it back in the hull's, for the detail tile.
instance uniform vec3 piece_offset = vec3(0.0);

varying vec3 v_tile;
varying vec3 v_side;
varying float v_shine;

void vertex() {
	// The tile's place and its three sides' weights, as the standard material's detail layer lays them.
	v_tile = (VERTEX + piece_offset) * vec3(1.0, -1.0, 1.0) / max(detail_tile_m, 1e-3);
	v_side = pow(abs(NORMAL), vec3(detail_sharpness));
	v_side /= max(v_side.x + v_side.y + v_side.z, 1e-5);
	if (detail_tile_m > 0.0) {
		// Its slopes lie along the tile, not along the atlas.
		vec3 n = abs(NORMAL);
		TANGENT = normalize(vec3(n.y + n.z, 0.0, -n.x));
		BINORMAL = normalize(vec3(0.0, n.x + n.z, -n.y));
	}
}

void fragment() {
	vec3 orm = texture(orm_map, UV).rgb;
	vec3 paint = texture(albedo_map, UV).rgb;
	v_shine = highlight_strength * smoothstep(highlight_dark, 2.0 * highlight_dark + 1e-5, dot(paint, LUMA));
	NORMAL_MAP = texture(normal_map, UV).rgb;
	if (detail_tile_m > 0.0) {
		// Sampled in place: a map handed to a function loses its anisotropic filter.
		vec4 tile = texture(detail_albedo_map, v_tile.xy) * v_side.z + texture(detail_albedo_map, v_tile.xz) * v_side.y
				+ texture(detail_albedo_map, v_tile.zy * vec2(-1.0, 1.0)) * v_side.x;
		vec4 slope = texture(detail_normal_map, v_tile.xy) * v_side.z + texture(detail_normal_map, v_tile.xz) * v_side.y
				+ texture(detail_normal_map, v_tile.zy * vec2(-1.0, 1.0)) * v_side.x;
		paint = mix(paint, paint * tile.rgb, tile.a);
		NORMAL_MAP = mix(NORMAL_MAP, slope.rgb, tile.a);
	}
	ALBEDO = paint;
	AO = orm.r;
	ROUGHNESS = orm.g;
	METALLIC = 0.0;
	SPECULAR = 0.0;
	EMISSION = texture(emissive_map, UV).rgb * emission_energy;
}

void light() {
	float nl = max(dot(NORMAL, LIGHT), 0.0);
	float nv = max(dot(NORMAL, VIEW), 1e-3);
	vec3 h = normalize(LIGHT + VIEW);
	float lh = max(dot(LIGHT, h), 0.0);
	// The paint: Burley's diffuse, as the engine lights its own materials.
	float bend = 2.0 * lh * lh * ROUGHNESS - 0.5;
	float soft = (1.0 + bend * pow(1.0 - nv, 5.0)) * (1.0 + bend * pow(1.0 - nl, 5.0));
	DIFFUSE_LIGHT += soft * nl / PI * ATTENUATION * LIGHT_COLOR;
	if (LIGHT_IS_DIRECTIONAL) {
		// The highlight: GGX with the same share of the light given back at every angle, so its color never turns white.
		float a = highlight_roughness * highlight_roughness;
		float nh = max(dot(NORMAL, h), 0.0);
		float d = nh * nh * (a * a - 1.0) + 1.0;
		float spread = a * a / (PI * d * d);
		float hidden = 0.5 / max(mix(2.0 * nl * nv, nl + nv, a), 1e-3);
		float shine = v_shine * spread * hidden * nl;
		shine /= 1.0 + shine / highlight_ceiling;
		SPECULAR_LIGHT += highlight_color * (shine * SPECULAR_AMOUNT) * ATTENUATION * LIGHT_COLOR;
	}
}

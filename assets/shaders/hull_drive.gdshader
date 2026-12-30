// The light of a drive painted on its own faces of the hull (a gravity drive, or the burning throats of a small craft): the hull's four maps as the standard
// hull material draws them, with the glow at the level its engine runs at. The paint is the light at full thrust. A face follows the
// engine nearest to it. A picture of the hull with no engines running it (the hangar, the low-attention tier) rests at `rest`.
// `DriveLight` makes the material and sets the levels.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back;

#include "res://assets/shaders/hull_edge_on.gdshaderinc"

uniform sampler2D albedo_map : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D normal_map : hint_normal, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D orm_map : hint_default_white, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D emissive_map : source_color, hint_default_black, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float emission_energy = 1.0;
// `settings.hull_sheen`, as the rest of the hull wears it.
uniform float sheen = 0.0;
uniform float sheen_roughness = 0.35;
// The light on a ship of its style's second coloring, as bright as the painted one's red; black: as painted. 1 in `variant_all` puts every
// ship in it (look sheets).
uniform vec3 variant_light = vec3(0.0);
uniform float variant_all = 0.0;

// The engines' places in the hull's frame, how many there are, and the share of its full light the drive keeps while it coasts.
uniform vec3 engine_at[8];
uniform int engine_count = 0;
uniform float rest = 0.2;

// Each engine's level, 0 to 1; below 0 nobody runs them, and the light rests.
// The hull's other surfaces are drawn with other shaders on the same instance, whose own values take the first places: these stand
// past all of them (a clash shows one value for both).
instance uniform vec4 drive_levels : instance_index(8) = vec4(-1.0);
instance uniform vec4 drive_levels_more : instance_index(12) = vec4(-1.0);  // the fifth engine's to the eighth's
// A section of a hull cut into pieces sits at its own origin: this puts it back in the hull's (its `piece_offset`).
instance uniform vec3 drive_offset : instance_index(9) = vec3(0.0);

// 1 on a ship of the second coloring, as its skin's `skin_variant`; a name of its own, for that one stands in another place in every hull shader.
instance uniform float drive_variant : instance_index(11) = 0.0;

varying flat float v_level;
varying flat float v_variant;

void vertex() {
	int nearest = 0;
	float best = 1e30;
	vec3 at = VERTEX + drive_offset;
	for (int i = 0; i < engine_count; i++) {
		vec3 off = at - engine_at[i];
		float d = dot(off, off);
		if (d < best) {
			best = d;
			nearest = i;
		}
	}
	v_variant = clamp(max(drive_variant + INSTANCE_CUSTOM.x, variant_all), 0.0, 1.0);
	float level = nearest < 4 ? drive_levels[nearest] : drive_levels_more[nearest - 4];
	v_level = level < 0.0 ? rest : level;
}

void fragment() {
	vec3 orm = texture(orm_map, UV).rgb;
	ALBEDO = texture(albedo_map, UV).rgb;
	NORMAL_MAP = texture(normal_map, UV).rgb;
	AO = orm.r;
	float edge_on = hull_edge_on(NORMAL, VIEW);
	float afar = hull_afar(VERTEX, PROJECTION_MATRIX);
	ROUGHNESS = hull_far_roughness(hull_edge_roughness(orm.g, edge_on), afar);
	METALLIC = orm.b;
	CLEARCOAT = sheen * (1.0 - edge_on) * (1.0 - afar);
	CLEARCOAT_ROUGHNESS = sheen_roughness;
	vec3 light = texture(emissive_map, UV).rgb;
	if (variant_light.r > 0.0) {
		light = mix(light, variant_light * light.r, v_variant);
	}
	EMISSION = light * emission_energy * v_level;
}

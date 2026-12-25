// The Shadows' hull, here (`phase` 1): the four maps for the bake's shading, the skin over them (`hull_shadow_skin.gdshaderinc`).
// A ship that is leaving or arriving wears `hull_shadow_skin_phase.gdshader` for as long as its `phase` is below 1.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D normal_map : hint_normal, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D orm_map : hint_default_white, filter_linear_mipmap_anisotropic, repeat_disable;

#include "res://assets/shaders/hull_shadow_skin.gdshaderinc"

varying vec3 v_pos;
varying vec3 v_nrm;
// The hull's frame into the world's: taken in the vertex shader, where it is also right for the far hulls drawn in one batch.
varying mat3 v_turn;
// The film, for the light function.
varying float v_shine;
varying float v_film;
varying float v_film_roughness;

void vertex() {
	v_pos = VERTEX + piece_offset + skin_origin;
	v_nrm = NORMAL;
	v_turn = MODEL_NORMAL_MATRIX;
	VERTEX += shadow_ripple(v_pos, TIME);
}

void fragment() {
	vec3 n_obj = normalize(v_nrm);
	vec2 nm = texture(normal_map, UV).rg * 2.0 - 1.0;
	vec3 n = normalize(TANGENT * nm.x + BINORMAL * nm.y + NORMAL * sqrt(max(0.0, 1.0 - dot(nm, nm))));
	float footprint_m = max(length(dFdx(v_pos)), length(dFdy(v_pos)));
	ShadowSurface skin = shadow_skin(v_pos, n_obj, dot(normalize(NORMAL), VIEW), footprint_m, TIME);
	// The skin's lean on the normal, from the hull's frame into the view's.
	vec3 lean = mat3(VIEW_MATRIX) * (v_turn * skin.tilt);
	NORMAL = normalize(n + lean - n * dot(lean, n));
	// Slopes that turn within the pixel (a thin limb far off) widen the shine instead of sparkling.
	vec3 turn_x = dFdx(NORMAL);
	vec3 turn_y = dFdy(NORMAL);
	float turned = min(0.25 * (dot(turn_x, turn_x) + dot(turn_y, turn_y)), 0.1);
	ALBEDO = skin.paint;
	AO = texture(orm_map, UV).r * ambient_share;
	ROUGHNESS = shadow_widened(skin.roughness, turned);
	v_shine = skin.shine;
	v_film = skin.film;
	v_film_roughness = shadow_widened(skin.film_roughness, turned);
	EMISSION = skin.emission;
}

void light() {
	DIFFUSE_LIGHT += clamp(dot(NORMAL, LIGHT), 0.0, 1.0) * ATTENUATION * LIGHT_COLOR / PI;
	SPECULAR_LIGHT += ATTENUATION * SPECULAR_AMOUNT * v_shine * shadow_shine(NORMAL, VIEW, LIGHT, LIGHT_COLOR, ROUGHNESS, v_film, v_film_roughness);
}

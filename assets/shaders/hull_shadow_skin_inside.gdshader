// The Shadow fighter's skin from within, the pilot's view (`ShadowSkinMaterial.set_inside`): the far side of every face is drawn,
// the cells clear and the strands of the net a thin, dark veil. Round the aim point, straight ahead of the ship, only
// `inside_clear` of it is left (nothing); it fades in from `inside_clear_deg` to `inside_full_deg` off it. The light in the snout shows through its tube, below the aim point.
shader_type spatial;
render_mode blend_premul_alpha, unshaded, cull_front, depth_draw_never, shadows_disabled, fog_disabled;

#include "res://assets/shaders/hull_shadow_skin.gdshaderinc"

uniform vec3 inside_colour = vec3(0.045, 0.028, 0.12);
uniform float inside_opacity = 0.1;
uniform float inside_clear = 0.0;
uniform float inside_clear_deg = 25.0;
uniform float inside_full_deg = 40.0;
uniform float inside_light = 0.06;

varying vec3 v_pos;
varying vec3 v_nrm;
// From the eye to the place, in the hull's frame.
varying vec3 v_way;

void vertex() {
	v_pos = VERTEX + piece_offset + skin_origin;
	v_nrm = NORMAL;
	v_way = transpose(mat3(MODELVIEW_MATRIX)) * (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 n = normalize(v_nrm);
	vec3 way = normalize(v_way);
	float footprint_m = max(length(dFdx(v_pos)), length(dFdy(v_pos)));
	ShadowRelief cells = shadow_pebbles(v_pos / cell_m, n);
	float rim = 0.5 * (1.0 - web_width);
	// Where the eye's line grazes the skin the strands crowd: there the veil is its average.
	float seen = 1.0 - smoothstep(0.12, 0.5, footprint_m / cell_m);
	float web = mix(0.5, shadow_net(cells.border, rim, max(0.1, 6.0 * footprint_m / cell_m * rim)), seen);
	float off_deg = degrees(acos(clamp(-way.z, -1.0, 1.0)));
	float veil = web * inside_opacity * mix(inside_clear, 1.0, smoothstep(inside_clear_deg, inside_full_deg, off_deg));
	// The tube's own light, through its wall: added, so that it does not matter which wall is drawn first.
	vec3 light = inside_light * shadow_bore(v_pos, n);
	float patches = shadow_noise(v_pos / wet_patch_m + 3.0);
	vec3 strand = inside_colour * (0.6 + 0.8 * patches);
	// Round the tube nothing dims what lies behind it, for the same reason.
	ALPHA = clamp(veil * smoothstep(0.8, 1.4, (v_pos.z - bore_mouth.z) / bore_depth_m), 0.0, 1.0);
	ALBEDO = strand * veil + light;
}

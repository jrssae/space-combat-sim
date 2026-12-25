// A living skin from within, the pilot's view of it (`HullSheenMaterial.set_inside`): the far side of every face is drawn, its blotches a
// thin dark veil and the skin between them clear. Round the aim point, straight ahead of the ship, nothing is drawn at all; the veil
// comes in from `inside_clear_deg` and is whole at `inside_full_deg`.
shader_type spatial;
render_mode blend_premul_alpha, unshaded, cull_front, depth_draw_never, shadows_disabled, fog_disabled;

#include "res://assets/shaders/hull_sheen_layer.gdshaderinc"

uniform vec3 inside_color = vec3(0.035, 0.04, 0.008);
uniform float inside_opacity = 0.1;
uniform float inside_clear_deg = 25.0;
uniform float inside_full_deg = 40.0;

varying vec3 v_pos;
varying vec3 v_nrm;
// From the eye to the place, in the hull's frame.
varying vec3 v_way;

void vertex() {
	v_pos = VERTEX;
	v_nrm = NORMAL;
	v_way = transpose(mat3(MODELVIEW_MATRIX)) * (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 way = normalize(v_way);
	float footprint_m = max(length(dFdx(v_pos)), length(dFdy(v_pos)));
	// The layer's own blotches: laid on a white surface, the paint that is left tells how much of the pattern lies there.
	SheenSurface skin = SheenSurface(vec3(1.0), 0.0, 0.5, 0.5, vec3(0.0), vec3(0.0), 0.0, 0.5, 0.0);
	sheen_layer(v_pos, normalize(v_nrm), normalize(v_nrm), footprint_m, TIME, 0.0, skin);
	float blot = clamp((1.0 - skin.albedo.b) / max(pattern_dark, 0.01), 0.0, 1.0);
	float off_deg = degrees(acos(clamp(-way.z, -1.0, 1.0)));
	float veil = blot * inside_opacity * smoothstep(inside_clear_deg, inside_full_deg, off_deg);
	ALPHA = veil;
	ALBEDO = inside_color * veil;
}

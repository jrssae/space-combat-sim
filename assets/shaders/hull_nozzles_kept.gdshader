// The engine light painted on a small craft whose outside lights are off: the hull's glow map drawn again over the dark hull, round its
// nozzles alone. `LightsOut` makes the material.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled, cull_back;

uniform sampler2D emissive_map : source_color, hint_default_black, filter_linear_mipmap_anisotropic;
uniform float emission_energy = 1.0;
// Each nozzle: the middle of its mouth and how far round its axis its light reaches, and which way it blows, in the ship's frame.
uniform vec4 mouths[48];
uniform vec3 exhausts[48];
uniform int mouth_count = 0;
// How far into the nozzle and out of it the light reaches, in shares of its reach round the axis.
const float INWARD = 2.5;
const float OUTWARD = 1.0;

varying vec3 at;

void vertex() {
	at = VERTEX;
}

void fragment() {
	vec3 glow = texture(emissive_map, UV).rgb;
	if (max(glow.r, max(glow.g, glow.b)) < 0.002) {
		discard;
	}
	bool kept = false;
	for (int i = 0; i < mouth_count && !kept; i++) {
		vec3 off = at - mouths[i].xyz;
		float along = dot(off, exhausts[i]);
		float reach = mouths[i].w;
		kept = along > -INWARD * reach && along < OUTWARD * reach && length(off - along * exhausts[i]) < reach;
	}
	if (!kept) {
		discard;
	}
	ALBEDO = glow * emission_energy;
}

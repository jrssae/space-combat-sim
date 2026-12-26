// The target's hull in the dome of light on a dash: a small glowing model, brighter where its surface turns away from the eye and a
// little brighter from above, so that its shape reads at a few dozen pixels. `flat_share` draws it in one tone (an unknown contact).
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled, ambient_light_disabled;

uniform vec4 glow : source_color = vec4(0.95, 0.97, 1.0, 1.0);
uniform float body_share = 0.10;
uniform float rim_share = 0.65;
uniform float top_share = 0.20;
uniform float flat_share = 0.0;

void fragment() {
	vec3 n = normalize(NORMAL);
	float rim = pow(1.0 - clamp(abs(dot(n, normalize(VIEW))), 0.0, 1.0), 2.0);
	float top = clamp(n.y, 0.0, 1.0);  // up on the screen
	float share = flat_share > 0.0 ? flat_share : body_share + rim_share * rim + top_share * top;
	ALBEDO = glow.rgb * min(share, 1.0);
}

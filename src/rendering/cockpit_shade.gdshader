shader_type spatial;
render_mode cull_disabled, specular_disabled;

// A cockpit surface with its light baked in: the vertex colors hold the square root of the share of light each corner gets, over
// both the paint and the surface's own glow.
uniform vec3 paint = vec3(0.5);
uniform vec3 glow = vec3(0.0);

void fragment() {
	vec3 share = COLOR.rgb * COLOR.rgb;
	ALBEDO = paint * share;
	EMISSION = glow * share;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}

// The letters painted on far capitals' hulls (`FarHulls`), all of one atlas and color in one draw call: `HullMarkNode`'s material with
// each letter's cell of the atlas in its instance's custom data (offset in xy, size in zw).
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D atlas : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 paint : source_color = vec4(1.0);

void vertex() {
	UV = UV * INSTANCE_CUSTOM.zw + INSTANCE_CUSTOM.xy;
}

void fragment() {
	vec4 texel = texture(atlas, UV) * paint;
	ALBEDO = texel.rgb;
	ALPHA = texel.a;
	METALLIC = 0.2;
	ROUGHNESS = 0.6;
	SPECULAR = 0.5;
}

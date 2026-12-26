// A painted letter in a flood lamp's light (`HullMarkNode`): its paint, and the lamp's pool on it at the letter's place in the name.
// Near, each letter is a node with its own `cell`; far away (`FarHulls`) the letters of one mark share a draw call and `cell` comes with
// each instance. `cell`: the letter's offset in the atlas in xy, its size there in z, and in w how far it stands along the name, m.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://assets/shaders/mark_light.gdshaderinc"

uniform sampler2D atlas : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 paint : source_color = vec4(1.0);
uniform vec4 cell = vec4(0.0);

varying vec2 at;

void vertex() {
	vec4 own = cell + INSTANCE_CUSTOM;
	at = VERTEX.xy * vec2(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz)) + vec2(own.w, 0.0);
	UV = UV * own.z + own.xy;
}

void fragment() {
	vec4 texel = texture(atlas, UV) * paint;
	ALBEDO = texel.rgb;
	ALPHA = texel.a;
	EMISSION = lit(texel.rgb, at);
	METALLIC = 0.2;
	ROUGHNESS = 0.6;
	SPECULAR = 0.5;
}

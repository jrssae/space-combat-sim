// The board behind a painted name in a flood lamp's light (`HullMarkNode`). Opaque, so the letters in front always draw over it.
shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://assets/shaders/mark_light.gdshaderinc"

uniform vec4 paint : source_color = vec4(1.0);

varying vec2 at;

void vertex() {
	at = VERTEX.xy * vec2(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz));
}

void fragment() {
	ALBEDO = paint.rgb;
	EMISSION = lit(paint.rgb, at);
	METALLIC = 0.2;
	ROUGHNESS = 0.6;
	SPECULAR = 0.5;
}

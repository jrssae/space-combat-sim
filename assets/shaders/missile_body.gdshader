shader_type spatial;
// The body of a guided round (src/weapons/missile_shape.gd), lit by the star. Its instance is squeezed along the flight (+Y) while the plume
// behind it still grows; the body is not.
render_mode shadows_disabled;

void vertex() {
	float share = clamp(length(MODEL_MATRIX[1].xyz) / max(length(MODEL_MATRIX[0].xyz), 1e-9), 1e-4, 1.0);
	VERTEX.y /= share;
	NORMAL.y /= share;
}

void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.55;
	METALLIC = 0.1;
}

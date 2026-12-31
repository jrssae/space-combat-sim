// A beam's tube (M10-T12, `BeamDraw`): bright where the tube faces the eye and soft at its edges, in the instance's HDR colour;
// the colour's alpha fades a pulse out. Added light only: it hides nothing behind it and casts no shadow.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

void vertex() {
	// Its least width at this place along it: INSTANCE_CUSTOM.x is that width a meter away.
	float away = length((MODELVIEW_MATRIX * vec4(0.0, VERTEX.y, 0.0, 1.0)).xyz);
	VERTEX.xz *= max(1.0, INSTANCE_CUSTOM.x * away / max(length(MODEL_MATRIX[0].xyz), 1e-5));
}

void fragment() {
	float facing = abs(dot(normalize(NORMAL), normalize(VIEW)));
	ALBEDO = COLOR.rgb * pow(facing, 1.5) * COLOR.a;
}

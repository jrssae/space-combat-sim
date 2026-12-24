// Draws nothing, for a surface of a mesh that is left out for a while (`RenderPiece.show_shut_door`): every corner lands on one point,
// so no face has any area, in the picture or in a shadow.
shader_type spatial;
render_mode unshaded, skip_vertex_transform;

void vertex() {
	POSITION = vec4(0.0, 0.0, 0.0, 1.0);
}

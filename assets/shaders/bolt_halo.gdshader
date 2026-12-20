shader_type spatial;
// The wide soft light round a bolt: the bolt's own teardrop drawn again several times as wide, full where the eye's line passes
// through its axis and gone at its rim, so neither an edge nor the drop's few sides show. A bolt material's next pass; the drop's
// head is round its origin and its tail runs up +Y (src/weapons/bolt_shape.gd).
render_mode unshaded, blend_add, depth_draw_never, cull_back, shadows_disabled, fog_disabled;

/// The light's color along the axis.
uniform vec3 halo : source_color = vec3(1.0, 0.12, 0.04);
uniform float energy = 1.0;
/// How many times as wide as the bolt it is, and as long behind the head.
uniform float wide = 8.0;
uniform float longer = 1.2;
/// How fast the light falls off towards the rim.
uniform float falloff = 3.0;

varying float glow;
varying vec3 at;
varying vec3 eye;

void vertex() {
	VERTEX *= vec3(wide, VERTEX.y < 0.0 ? wide : longer, wide);
	glow = COLOR.r;
	at = VERTEX;
	eye = (inverse(MODELVIEW_MATRIX) * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
}

void fragment() {
	// How near the line of sight passes to the axis behind the head, against the drop's radius here.
	vec3 way = normalize(at - eye);
	float along = max((at.y - way.y * dot(way, at)) / max(1.0 - way.y * way.y, 1e-4), 0.0);
	float off = length(cross(vec3(0.0, along, 0.0) - at, way));
	float radius = length(at - vec3(0.0, max(at.y, 0.0), 0.0));
	float inside = clamp(1.0 - off / max(0.86 * radius, 1e-5), 0.0, 1.0);
	ALBEDO = halo * energy * glow * pow(inside, falloff);
}

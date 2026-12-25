// A beam's tube with pulses that travel along it (`BeamDraw`, `BeamPulses`): a thin bright line with fine beads, swelling into a long
// bright spindle at each pulse, in the instance's HDR color. INSTANCE_CUSTOM: the line's length, m; from one pulse to the next, m; a
// pulse's length, m; how many pulses have set out. Added light only, as `beam.gdshader`.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

// The plain line's share of the tube's width, its light, and what a pulse adds to both at its middle.
const float LINE = 0.34;
const float LINE_LIGHT = 0.42;
const float PULSE_LIGHT = 2.2;
const float BEADS = 60.0;  // beads from one pulse to the next

varying float along;
varying vec3 axis;
varying flat vec4 line;

void vertex() {
	line = INSTANCE_CUSTOM;
	along = (VERTEX.y + 0.5) * line.x;
	axis = normalize((MODELVIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
}

void fragment() {
	// How far beside the line's middle the eye looks through the tube, 0 to 1, whatever angle it looks along it at.
	vec3 across = VIEW - axis * dot(VIEW, axis);
	float facing = abs(dot(normalize(NORMAL), normalize(across + vec3(1e-6))));
	float beside = sqrt(max(1.0 - facing * facing, 0.0));

	float since = line.w - along / line.y;  // pulses that have passed this place
	float off = abs(fract(since + 0.5) - 0.5) * line.y / (0.5 * line.z);
	float pulse = since > -0.5 * line.z / line.y ? pow(max(1.0 - off * off, 0.0), 1.5) : 0.0;

	float bead = along / line.y * BEADS;
	float seen = 1.0 - smoothstep(0.25, 0.6, fwidth(bead));
	float beads = mix(1.0, 0.3 + 1.9 * pow(0.5 + 0.5 * cos(6.28318 * bead), 2.0), seen);

	float width = mix(LINE, 0.8, pulse);
	float body = exp(-pow(beside / width, 2.0) * 4.0) * smoothstep(1.0, 0.6, beside);
	ALBEDO = COLOR.rgb * body * (LINE_LIGHT * mix(beads, 1.0, pulse) + PULSE_LIGHT * pulse) * COLOR.a;
}

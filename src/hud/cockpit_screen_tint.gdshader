shader_type spatial;
render_mode unshaded, cull_back;

// A cockpit screen in one color: the picture's brightness carries the tint, and what is bright and plainly red, a warning, keeps
// its own color.
uniform sampler2D picture : source_color, filter_linear, repeat_disable;
uniform vec3 tint = vec3(1.0);

void fragment() {
	vec3 shown = texture(picture, UV).rgb;
	float bright = max(shown.r, max(shown.g, shown.b));
	float red = smoothstep(0.55, 0.85, (shown.r - max(shown.g, shown.b)) / max(bright, 0.001)) * smoothstep(0.15, 0.3, bright);
	ALBEDO = mix(bright * tint, shown, red);
}

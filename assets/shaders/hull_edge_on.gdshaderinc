// Keeps a hull from flaring white against a low sun. Seen edge-on, any smooth skin mirrors a light behind it almost whole, and the thin
// clear coat over the paint does so in one hard spot. The show's hulls stay dull there, so the hull shaders fade the coat out and
// roughen the skin as a face turns edge-on. A face seen squarely keeps its own finish.
const float EDGE_FROM = 0.15;  // how squarely a face is seen (1: straight on) when it is wholly calm, and when it starts to be
const float EDGE_TO = 0.5;
const float EDGE_ROUGHNESS = 0.9;

// How far a face is turned edge-on, 0 to 1, from its normal and the way to the eye.
float hull_edge_on(vec3 normal, vec3 view) {
	return 1.0 - smoothstep(EDGE_FROM, EDGE_TO, dot(normal, view));
}

// The skin's roughness there; never smoother than it was.
float hull_edge_roughness(float rough, float edge_on) {
	return max(rough, mix(rough, EDGE_ROUGHNESS, edge_on));
}

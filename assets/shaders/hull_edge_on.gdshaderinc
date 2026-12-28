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

// Close up a plate's highlight is a spot that moves over it. Once the whole ship is in view, every plate is seen at one angle and the maps'
// small slopes average out, so a whole deck would flash white as the ship or the sun turns through one place. So there the coat's hard
// highlight fades and the skin's own spreads, soon enough that the stern before the chase camera is calm too. Nearer, nothing changes.
uniform float hull_size_m = 0.0;  // the ship's longest side
const float FAR_FROM = 2.0;  // how many times as long as the picture is high the ship is where that starts, and where it is done
const float FAR_FULL = 1.0;
const float FAR_FROM_LEAST_M = 130.0;  // how high the picture is at the ship at least, so that a small craft keeps its shine close by
const float FAR_FULL_LEAST_M = 260.0;
const float FAR_ROUGHNESS = 0.75;

// How far away the hull is in that sense, 0 to 1, from the pixel's place in view and the projection.
float hull_afar(vec3 place, mat4 projection) {
	float picture_m = -place.z * 2.0 / abs(projection[1][1]);
	return smoothstep(max(hull_size_m / FAR_FROM, FAR_FROM_LEAST_M), max(hull_size_m / FAR_FULL, FAR_FULL_LEAST_M), picture_m);
}

// The skin's roughness there; never smoother than it was.
float hull_far_roughness(float rough, float afar) {
	return max(rough, mix(rough, FAR_ROUGHNESS, afar));
}

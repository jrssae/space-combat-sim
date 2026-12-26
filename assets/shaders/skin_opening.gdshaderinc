// A living skin that gives way (the Vorlon heavy cruiser's side lobes): a round opening forms in it to starboard and to port of the hull, each
// as far as the ship says. The skin draws back all round and its lip rolls inward; at 0 nothing is moved and the hull is as it is built.
// `HullSheenMaterial` sets the uniforms from the surface's `opening`, `SkinDoorNode` the shares.

// The middle of the starboard opening in the hull's frame (the port one is its mirror image), its radius when it is open, and how far from the
// middle the skin gives way at all.
uniform vec3 opening_at = vec3(0.0);
uniform float opening_radius_m = 0.0;
uniform float opening_reach_m = 1.0;
// How far each side is open, 0 to 1: starboard, port. Past the places the other shaders' values take (`hull_drive.gdshader`).
instance uniform vec2 opening_share : instance_index(10) = vec2(0.0);

// How far a place lies outside the part of the skin that parts, m at rest: nothing is drawn below 0.
varying float v_from_opening;

const float OPENING_CORE = 0.28;  // of its radius: the skin nearer the middle than this is what parts
const float OPENING_LIP = 0.65;  // of its radius: how wide the lip is that rolls inward
const float OPENING_SINK = 0.45;  // and how deep it rolls
const float OPENING_SKIN_M = 12.0;  // only what lies this near the skin gives way, not the hall behind it

void skin_open(inout vec3 pos, inout vec3 normal, out float from_opening) {
	from_opening = opening_reach_m;  // no less than next to the skin that moves: a steep step there would cut its edge pixels out
	float side = pos.x < 0.0 ? -1.0 : 1.0;
	float share = side > 0.0 ? opening_share.x : opening_share.y;
	if (share <= 0.0 || abs(pos.x) < opening_at.x - OPENING_SKIN_M) {
		return;
	}
	vec2 off = pos.yz - opening_at.yz;
	float at_rest = length(off);
	if (at_rest >= opening_reach_m) {
		return;
	}
	vec2 out_way = at_rest > 1e-4 ? off / at_rest : vec2(1.0, 0.0);
	float wide = smoothstep(0.0, 1.0, share);
	// A small pore first, then it draws open; never quite round while it moves.
	float core = OPENING_CORE * opening_radius_m;
	float parted = core * smoothstep(0.0, 0.2, share);
	float turn = atan(out_way.y, out_way.x);
	float uneven = 1.0 + (0.05 * sin(3.0 * turn + 0.7) + 0.035 * sin(5.0 * turn - 1.9)) * (1.0 - 0.6 * wide);
	float radius = (parted + (opening_radius_m - core) * wide) * uneven;
	from_opening = at_rest - parted;
	// Pushed outward by less and less, and by nothing where the skin stays still, so that no fold shows there.
	float left = 1.0 - clamp((at_rest - parted) / (opening_reach_m - parted), 0.0, 1.0);
	float now = at_rest < parted ? at_rest / max(parted, 1e-4) * radius : at_rest + (radius - parted) * left * left;
	float lip = OPENING_LIP * opening_radius_m;
	float up_lip = 1.0 - clamp((now - radius) / lip, 0.0, 1.0);
	float sink = OPENING_SINK * opening_radius_m * wide;
	pos.x -= side * sink * up_lip * up_lip;
	pos.yz = opening_at.yz + out_way * now;
	normal = normalize(normal - vec3(0.0, out_way * (2.0 * sink * up_lip / lip * normal.x * side)));
}

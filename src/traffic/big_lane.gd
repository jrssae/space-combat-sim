class_name BigLane
extends RefCounted
## The big ships' way to and from a gate, in the gate's frame (the mouth at the origin, the small ships' lanes along -Z at the gate's
## own height): well above those lanes, a liner below them, and down a shallow slope onto the gate's axis `JOIN_Z` before the
## plane, so that it comes to the mouth already in line. The small ships are held clear only of that last stretch (`GateLine`). Pure.

## How far above (or below) the small ships' lanes it lies, m.
const WARSHIP_M: float = 2400.0
const LINER_M: float = -1500.0
## Where the slope meets the axis, and how steep it is.
const JOIN_Z: float = -3500.0
const SLOPE: float = 1.0 / 3.0
## A ship steers for the point of the lane this far on, m.
const LOOK_AHEAD_M: float = 2500.0
## One already this far on the other side of the small ships' lanes stays on that side, m.
const OTHER_SIDE_M: float = 600.0
## The last stretch, which a big ship has to itself: from this far out, m.
const LAST_M: float = 10000.0
## Far out it flies up to this fast, m/s, and slows to the run-in's speed on this share of its retros.
const FAR_MPS: float = 100.0
const BRAKE_SHARE: float = 0.5


## The lane's height over the axis at `z`, for a lane that runs `height` off it.
static func level(z: float, height: float) -> float:
	return signf(height) * clampf((JOIN_Z - z) * SLOPE, 0.0, absf(height))


## The lane's height for a ship at `local`: `height`, or as much on the side of the small ships' lanes it is on already.
static func height_for(local: Vector3, height: float) -> float:
	return -height if local.y * signf(height) < -OTHER_SIDE_M else height


## Where a ship at `local`, farther out than the join, steers for on its way in.
static func way_in(local: Vector3, height: float) -> Vector3:
	var z: float = minf(local.z + LOOK_AHEAD_M, JOIN_Z)
	return Vector3(0.0, level(z, height_for(local, height)), z)


## Where a ship out of the gate goes first: up to the lane's own height, `out_m` from the gate.
static func way_out(height: float, out_m: float) -> Vector3:
	return Vector3(0.0, height, -out_m)


## The stretch of the way from the gate to `place` (the gate's frame) that has to be clear before a big ship comes out.
static func first_leg(place: Vector3) -> PackedVector3Array:
	return PackedVector3Array([Vector3.ZERO, place.limit_length(LAST_M)])


## The fastest a ship `left_m` short of the join flies, to run in at `cruise_mps`.
static func speed(cruise_mps: float, left_m: float, able: ShipCapability) -> float:
	var brake: float = BRAKE_SHARE * able.a_retro if able != null else 0.0
	return minf(maxf(cruise_mps, FAR_MPS), sqrt(cruise_mps * cruise_mps + 2.0 * brake * maxf(left_m, 0.0)))

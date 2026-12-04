class_name DockingBayLaunch
extends RefCounted
## Where the player's ship lies and goes when it leaves Babylon 5 by the main docking bay rather than a Cobra bay (M10-T100, Q122),
## and where a hull too big for the bay starts free flight. Pure: every point and direction is given in one frame (the station's
## or the World's) and the answer is in that frame.
##
## - **Out of the bay:** the ship lies square in the black void behind the inner doors, nose out, wholly behind the doors and
##   short of the back wall; the doors open, it flies the lane out turning with the drum until its stern is out of the mouth,
##   and the pilot takes it `RELEASE_OUT_M` beyond the mouth.
## - **Off the docking sphere:** a hull that does not fit starts `outside` the bow, to one side of the lane and above it, nose on
##   the mouth: clear of the docking lane, the fighters' waiting points below it, the cargo bay's lane along the spine and the
##   Cobra bays' arms.

## How far out of the mouth the pilot takes the ship over (the docking lane's hold point, `DockingDirector.ROLL_GATE_M`), metres.
const RELEASE_OUT_M: float = 300.0
## A docking hull stops this far past the doors' clear line, so a long one is wholly inside before the doors shut, metres.
const STOP_PAST_DOORS_M: float = 5.0

## The ship's start in the void: nose out along `-inward`, top along `up`, the deepest of the traffic's undocking point
## (`airlock`, the lane's end) and the place where the nose is clear of the doors by `DockingBayFit.WALL_GAP_M`, yet never
## nearer the back wall than the stern's own reach and that gap. `reach` is `StationAirlock.hull_reach` (x ahead, y behind).
static func start_pose(airlock: Vector3, doors: Vector3, inward: Vector3, void_depth_m: float, reach: Vector2, up: Vector3) -> Transform3D:
	var wall: Vector3 = doors + inward * void_depth_m
	var gap: float = DockingBayFit.WALL_GAP_M
	var from_wall: float = minf((wall - airlock).dot(inward), void_depth_m - reach.x - gap)
	from_wall = maxf(from_wall, reach.y + gap)
	var out: Vector3 = -inward.normalized()
	var square_up: Vector3 = (up - out * up.dot(out)).normalized()
	return Transform3D(Basis.looking_at(out, square_up), wall + out * from_wall)


## Depth past the doors' plane where a docking hull stops on its way in: the lane's own end (`lane_end_depth_m`), deeper for a hull
## whose stern would still lie in the doors there, never so deep that its nose comes within the gap of the back wall.
static func stop_depth(lane_end_depth_m: float, void_depth_m: float, reach: Vector2, doors_clear_m: float) -> float:
	var past: float = maxf(lane_end_depth_m, reach.y + doors_clear_m + STOP_PAST_DOORS_M)
	return minf(past, void_depth_m - reach.x - DockingBayFit.WALL_GAP_M)


## Whether the ship on its way out is past the hand-over point: `along` is its depth from the mouth into the bay (negative out).
static func released(along: float) -> bool:
	return along <= -RELEASE_OUT_M


## Whether the drum still holds part of the ship (its stern, `reach_aft` behind it, is short of the mouth): it turns with the
## drum until then.
static func in_mouth(along: float, reach_aft: float) -> bool:
	return along + reach_aft > 0.0


## Where an oversize hull starts free flight: `out_m` off the mouth along the lane, `side_m` to the lane's side and `up_m` toward
## the spine (`up`), nose on the mouth.
static func outside_pose(mouth: Vector3, inward: Vector3, up: Vector3, out_m: float, side_m: float, up_m: float) -> Transform3D:
	var axis: Vector3 = inward.normalized()
	var square_up: Vector3 = (up - axis * up.dot(axis)).normalized()
	var side: Vector3 = axis.cross(square_up).normalized()
	var at: Vector3 = mouth - axis * out_m + side * side_m + square_up * up_m
	return Transform3D(Basis.looking_at((mouth - at).normalized(), square_up), at)

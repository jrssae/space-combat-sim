class_name BayVoid
extends RefCounted
## No cinematic camera stands in the main docking bay's inner void, the hidden space behind the inner doors where ships are taken in
## and out (maintainer, 2026-12-03; architecture §21, "No camera in the inner void"). Pure: the void is the caller's
## `holds(point) -> bool` (`StationAirlock.holds`, in whatever frame the poses are), so the docking director and the data tests
## share one check.

## How often a take's camera is checked along its length, seconds.
const STEP_S: float = 0.25


## Whether `shot`'s camera enters the void within `length_s`: the ship (actor `player`) flying on from `ship` at `velocity`, the
## other actors where `poses(actor)` puts them.
static func take_enters(shot: CinematicShot, length_s: float, ship: Transform3D, velocity: Vector3, poses: Callable,
		holds: Callable, origin_to_local: Callable = Callable()) -> bool:
	var t: float = 0.0
	while t <= length_s + 1e-6:
		var at := Transform3D(ship.basis, ship.origin + velocity * t)
		var actor_at: Callable = func(actor: String) -> Variant: return at if actor == "player" else poses.call(actor)
		var pose: CinematicShot.Pose = shot.pose_at(t, actor_at, origin_to_local)
		if pose != null and bool(holds.call(pose.transform.origin)):
			return true
		t += STEP_S
	return false

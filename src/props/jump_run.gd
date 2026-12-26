class_name JumpRun
extends RefCounted
## A capital's run through a jump point it opened itself: its drive throws it forward along its bow, also from near rest, so that it is
## through before the drive can hold the point open no longer. `CarrierJumps` applies it, for every ship and whoever flies it. Pure.
##
## - **The limit** (`hold_most_s`): each hull's drive holds its own point this long once it is open, `capitals.json`'s `jump_hold_s`.
## - **The run** (`accel_mps2`): from rest, begun as the point starts to form, the ship is through `VortexTiming.POINT_AFTER_S` before
##   the limit, so the point has also closed behind it by then. A ship already under way is through sooner, and so is its point's end.
##   With engines lost it pushes that much less.
## - **Motion** stays Newtonian: a force on the body for as long as it runs, along the bow (or the stern of a hull that may go
##   in stern first, `GateFacing.reverse`), only toward its own point.

## The bow may lie this far off the point's axis while it runs.
const OFF_AXIS_DEG: float = 10.0
## A ship whose bow is in the mouth and whose middle is this near it, s, is still let in as its opener's drive gives out.
const NEARLY_IN_S: float = 3.0
## The funnel lets a ship in from here into its forming, s.
static var PASSABLE_S: float = VortexTiming.point_forming_s() - 0.5 * VortexTiming.GROW_S


## How long `body` can hold its own point once it is open, s.
static func hold_most_s(body: Node3D) -> float:
	var real := body as CapitalShip
	if real != null:
		return CapitalData.jump_hold_s(real.type_id, real.capital_class)
	return CapitalData.jump_hold_s(&"", (body as CapitalBody).carrier_class() if body is CapitalBody else &"")


## How long `point` may still be held for a ship that is not through, s (INF: nobody holds it, or its opener is through already);
## no longer than until its collapse once it was hit.
static func left_s(point: JumpVortex) -> float:
	if point.timing.is_doomed():
		return point.left_s()
	if not is_instance_valid(point.opener) or point.opener_through_at_s >= 0.0:
		return INF
	return hold_most_s(point.opener) - (point.age_s - point.timing.open_at_s)


## How far ahead of its middle `body` opens its own point, m (0: a body that names no place for it).
static func mouth_m(body: CapitalBody) -> float:
	return (body.jump_anchor["position"] as Vector3).length() if not body.jump_anchor.is_empty() else 0.0


## The push of the run, m/s2, with the engines it has left; 0 for a body that names no place for its point.
static func accel_mps2(body: CapitalBody) -> float:
	var t: float = hold_most_s(body) - VortexTiming.POINT_AFTER_S - CapitalWithdraw.PASSAGE_S + VortexTiming.point_forming_s()
	return 2.0 * mouth_m(body) / maxf(t * t, 1.0) * engine_share(body)


static func engine_share(body: CapitalBody) -> float:
	var ship := body as CapitalShip
	var total: int = (ship.hardpoints().get("engines", []) as Array).size() if ship != null and ship.damage != null else 0
	return float(ship.damage.live_engines().size()) / total if total > 0 else 1.0


## Seconds to `way_m` ahead from `mps` toward it at `accel` (INF: never).
static func cross_s(way_m: float, mps: float, accel: float) -> float:
	if way_m <= 0.0:
		return 0.0
	if accel <= 1e-3:
		return way_m / mps if mps > 0.1 else INF
	var root: float = mps * mps + 2.0 * accel * way_m
	return (sqrt(root) - mps) / accel


## The push on `body` toward `point` now, World m/s2 (`rest` the frame's): none while it is off the axis, or while pushing would put its
## bow at the mouth before the funnel lets it in.
static func push(body: CapitalBody, point: JumpVortex, rest: Vector3) -> Vector3:
	var frame: Transform3D = point.true_frame()
	var bow: Vector3 = -body.global_basis.z
	var axis: Vector3 = frame.basis.z.normalized()
	var into: Vector3 = -bow if bow.dot(axis) < 0.0 and GateFacing.reverse(body) else bow
	var a: float = accel_mps2(body)
	var way_m: float = (frame.origin - body.global_position).dot(axis)
	if a <= 0.0 or way_m <= 0.0 or rad_to_deg(into.angle_to(axis)) > OFF_AXIS_DEG:
		return Vector3.ZERO
	var wait_s: float = maxf(PASSABLE_S - point.age_s, 0.0)
	if wait_s > 0.0 and cross_s(way_m - body.half_extents().z, (body.linear_velocity - rest).dot(axis), a) < wait_s:
		return Vector3.ZERO
	return into * a


## Whether `body`'s bow is in `point`'s mouth and its middle will be within moments: it is not shut out then.
static func nearly_in(body: RigidBody3D, point: JumpVortex, rest: Vector3) -> bool:
	var frame: Transform3D = point.true_frame()
	var z: float = (frame.affine_inverse() * body.global_position).z
	var half_m: float = (body as CapitalBody).half_extents().z if body is CapitalBody else 0.0
	return z < 0.0 and z > -half_m and -z <= NEARLY_IN_S * (body.linear_velocity - rest).dot(frame.basis.z.normalized())

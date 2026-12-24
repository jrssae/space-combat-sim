class_name PointRoute
extends RefCounted
## The way a small ship flies into an open departure point (`CarrierJumps.send_through_point` watches it go). Pure.

## A ship at least this far in front of a mouth flies straight in; one nearer goes round, m.
const RUN_IN_M: float = 100.0
## One beside the way in gets into line this share of its way across in front of the mouth.
const LINE_UP_SHARE: float = 0.6


## The way into `point` for a departing AI ship, in universe positions, on `lane` across the mouth: in front of it, its plane,
## then down the funnel. One at `from` (the point's frame) that is in front of the mouth already flies straight in.
static func into(point: JumpVortex, world: WorldFrame, cruise_mps: float, lane: Vector2 = Vector2.ZERO,
		from: Vector3 = Vector3.ZERO) -> Route:
	var frame: Transform3D = point.true_frame()
	var route := Route.new()
	route.name = "JUMP POINT DEPARTURE"
	route.pace = Route.PACE_NONE
	route.loop = false
	route.cruise_mps = cruise_mps
	var in_front: bool = from.z < -RUN_IN_M
	var line_up_m: float = 2.0 * point.fit.mouth_radius_m
	if in_front:  # from beside the mouth it gets into line nearer to it, only as far out as it has to come across
		line_up_m = minf(line_up_m, maxf(LINE_UP_SHARE * lane.distance_to(Vector2(from.x, from.y)), RUN_IN_M))
	var straight: bool = in_front and point.fit.contains(Vector2(from.x, from.y), 1.0)
	for z: float in [0.0, point.fit.depth_m] if straight else [-line_up_m, 0.0, point.fit.depth_m]:
		route.add(world.to_universe(frame * Vector3(lane.x, lane.y, z)))
	return route


## Where a ship at `at` (World) starts from along `point`'s axis, m, the mouth at 0. One in the funnel already (it came in behind its
## carrier faster than that went down) counts as just before the mouth: it is taken on down, not sent out and round again.
static func start_z(point: JumpVortex, at: Vector3) -> float:
	var from: Vector3 = point.true_frame().affine_inverse() * at
	return minf(from.z, -0.01) if from.z >= 0.0 and VortexHazard.inside(point.fit, from, 0.0) else from.z

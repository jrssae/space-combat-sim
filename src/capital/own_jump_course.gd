class_name OwnJumpCourse
extends RefCounted
## The way of a capital the player flies into the point it has just opened (`OwnJumpPoint`). A heavy hull needs minutes to stop a sideways
## drift, longer than its point stays open, so the point opens where the drift will have carried the ship, and the ship runs in as
## soon as its course leads through the mouth, without coming to rest on the axis first as it does before a jumpgate.

## The bow no farther than this off the axis, once it has stopped turning, the ship may run in.
const OFF_AXIS_DEG: float = 10.0
## Its middle crosses the mouth this near the center, a share of the radius: the hull stands clear of the rim all round.
const NEAR_CENTER: float = 0.3
## The point opens no farther to the side than this share of its way ahead.
const LEAD_MOST: float = 0.5


## Seconds `own` takes to run in over `way_m`, already making `mps` that way: thrown forward by its drive (`JumpRun`), its engines helping.
static func run_s(own: CapitalShip, way_m: float, mps: float) -> float:
	var able: ShipCapability = GateDepartureOrder.capability_of(own)
	return JumpRun.cross_s(way_m, mps, JumpRun.accel_mps2(own) + (able.a_retro if GateFacing.reverse(own) else able.a_main))


## How far to the side its drift carries `own`, moving at `velocity` against the frame's rest, on its run to a mouth `way_m` ahead, m.
static func lead(own: CapitalShip, velocity: Vector3, way_m: float) -> Vector3:
	var ahead: Vector3 = -own.global_basis.z
	var along: float = velocity.dot(ahead)
	return ((velocity - ahead * along) * run_s(own, way_m, along)).limit_length(LEAD_MOST * way_m)


## Whether `own`, at `local` moving at `velocity` (the point's frame, +Z in), its axes `basis`, comes through the mouth of `fit` near its center
## if it runs in now, and not before `opens_s`.
static func leads_in(own: CapitalShip, local: Vector3, velocity: Vector3, basis: Basis, fit: VortexFit, opens_s: float) -> bool:
	var able: ShipCapability = GateDepartureOrder.capability_of(own)
	var turning: float = own.angular_velocity.length()
	var slows: float = maxf(minf(able.alpha_max_rad.x, able.alpha_max_rad.y), 1e-4)
	var off: float = (-basis.z).angle_to(GateFacing.nose_for(Vector3.BACK, GateFacing.reverse(own))) + turning * turning / (2.0 * slows)
	var in_s: float = run_s(own, -local.z, velocity.z)
	if local.z >= 0.0 or off > deg_to_rad(OFF_AXIS_DEG) or in_s < opens_s or in_s == INF:
		return false
	return fit.contains(Vector2(local.x, local.y) + Vector2(velocity.x, velocity.y) * in_s, NEAR_CENTER)

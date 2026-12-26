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


## Why `ship`'s point may not open yet, "" when it may: an asteroid in its way, or craft at its collars, which this sends off.
static func make_ready(ship: CapitalShip, rest: Vector3) -> String:
	var why: String = JumpFields.refusal(ship, mouth_of(ship, rest))
	return ship.dock.collars.why_closed() if why.is_empty() and not DockCollars.clear_to_jump(ship) else why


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


## Seconds until a ship at `at` flying at `velocity` (the point's frame) crosses the mouth of `fit`; INF when it does not.
static func crossing_s(at: Vector3, velocity: Vector3, fit: VortexFit) -> float:
	if at.z >= 0.0 or velocity.z <= 1.0:
		return INF
	var t: float = -at.z / velocity.z
	return t if fit.contains(Vector2(at.x + velocity.x * t, at.y + velocity.y * t)) else INF


## The hold range of the player's own point: the hull's, and always room to drift.
static func hold_range_m(ship_range_m: float, half_length_m: float, mouth_m: float) -> float:
	return maxf(ship_range_m, mouth_m + maxf(2.0 * half_length_m, OwnJumpPoint.ROOM_M))


## Where the point of `own` forms, its bow ahead of its anchor by what it drifts meanwhile, -Z the way out: toward the ship.
static func mouth_of(own: CapitalShip, rest: Vector3) -> Transform3D:
	var at: Vector3 = own.global_transform * (own.jump_anchor["position"] as Vector3) + lead(own, own.linear_velocity - rest, JumpRun.mouth_m(own))
	return Transform3D(Basis.looking_at(own.global_basis.z, own.global_basis.y), at)


static func fit_of(own: CapitalShip) -> VortexFit:
	return VortexFit.for_ship(own.widest_m(), own.length_m())


## The run-in's command without its brakes, for the jump drive takes the ship past the autopilot's own speed: the retros, or the mains of a
## hull that goes in stern first (`reverse`), whose retros push it on.
static func let_run(cmd: FlightCommand, reverse: bool) -> void:
	if reverse:
		cmd.main_left = 0.0
		cmd.main_right = 0.0
	else:
		cmd.retro_left = 0.0
		cmd.retro_right = 0.0

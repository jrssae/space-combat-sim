class_name GateLineUp
extends RefCounted
## The gate's line-up of a departing AI ship it flies (`Jumpgate._fly_in`): onto its lane at a join point ahead of it, then
## latched onto the run-in. Pure: gate-local poses in (departures fly +Z), a `FlightCommand` or a verdict out.
##
## The latch is deliberately loose: at the last join point beside its lane a ship latches at any sideways drift and the run-in
## brakes the drift. That was chosen over a sideways-speed cap, which left fast unpaced ships circling the point. What guards
## the mouth instead is `brakes_inside_mouth` (a latch only holds a ship that can still stop inside it), and the line-up
## arrives across the lane no faster than `mouth_brake_mps` (`arrival_mps`), so a ship the guard turns away is not one the
## line-up itself flew in too fast.

## The line-up aims at the lane this far ahead of the ship, m.
const JOIN_AHEAD_M: float = 1200.0
## ... and no nearer the mouth than this, so it is on the lane before it.
const JOIN_LAST_M: float = 300.0
## A ship this near that last join point along the axis and beside its lane counts as lined up, whatever its sideways drift,
## as long as braking that drift leaves it inside the mouth: a slow, angled or drifting one would otherwise only circle the
## point. The run-in's axis follower brakes the drift and pulls it onto the axis.
const JOIN_REACHED_M: float = 50.0
## A departing ship turns its mains onto its sideways drift in a quarter turn at its slowest pitch or yaw rate, and never
## in less than this, s (the braking estimates' reaction).
const BRAKE_REACTION_MIN_S: float = 1.0


## Seconds a ship of `capability` takes to turn its mains onto its sideways drift, in the braking estimates.
static func reaction_s(capability: ShipCapability) -> float:
	var rate: float = minf(capability.rate_max_rad.x, capability.rate_max_rad.y)
	return maxf(BRAKE_REACTION_MIN_S, (PI / 2.0) / maxf(rate, 0.01))


## How far a ship of `capability` drifting at `speed_mps` runs on while it brakes: its thrusters' weakest push (RCS or
## retros, whichever way the drift lies) while it turns (`reaction_s`), then its mains. A slow turner leans on the first.
static func stop_m(speed_mps: float, capability: ShipCapability) -> float:
	var a_turning: float = _a_turning(capability)
	var a_after: float = maxf(capability.a_main, a_turning)
	var r: float = reaction_s(capability)
	if speed_mps <= a_turning * r:
		return speed_mps * speed_mps / (2.0 * a_turning)
	var left: float = speed_mps - a_turning * r
	return speed_mps * r - 0.5 * a_turning * r * r + left * left / (2.0 * a_after)


## The fastest drift a ship of `capability` stops within `distance_m` from (`stop_m` the other way round).
static func stop_speed_mps(distance_m: float, capability: ShipCapability) -> float:
	var d: float = maxf(distance_m, 0.0)
	var a_turning: float = _a_turning(capability)
	var a_after: float = maxf(capability.a_main, a_turning)
	var r: float = reaction_s(capability)
	var while_turning_m: float = 0.5 * a_turning * r * r
	if d <= while_turning_m:
		return sqrt(2.0 * a_turning * d)
	return a_turning * r + a_after * (sqrt(r * r + 2.0 * (d - while_turning_m) / a_after) - r)


static func _a_turning(capability: ShipCapability) -> float:
	return maxf(minf(minf(capability.a_rcs.x, capability.a_rcs.y), capability.a_retro), 0.01)


## Whether a ship the gate flies latches onto the run-in now: lined up on its `lane` (or `was_latched`), and able to brake its
## sideways drift inside `mouth` (the gate's fit). Gate-local, the velocity against the gate's rest.
static func latched(was_latched: bool, local: Vector3, local_velocity: Vector3, lane: Vector2, mouth: VortexFit,
		capability: ShipCapability) -> bool:
	return (was_latched or lined_up_on_lane(local, local_velocity, lane)) \
			and brakes_inside_mouth(mouth, local, local_velocity, capability)


## Whether a departing ship is lined up on its lane: as the run-in wants it (`GateAutopilot.lined_up`), or at the last join
## point beside the lane at any sideways drift. A paced follower slower than the line-up speed, or coming in at an angle, never
## passes the first test and circled that point until the hold ran out; a fast unpaced one crossing the lane circled it too.
static func lined_up_on_lane(local: Vector3, local_velocity: Vector3, lane: Vector2) -> bool:
	if GateAutopilot.lined_up(local, local_velocity, Vector3(lane.x, lane.y, local.z + 1.0), Vector3.BACK):
		return true
	return absf(local.z + JOIN_LAST_M) <= JOIN_REACHED_M \
			and Vector2(local.x - lane.x, local.y - lane.y).length() <= GateAutopilot.LINED_UP_RADIUS_M


## Whether a ship of `capability` at `local` drifting at `local_velocity` would still be inside `mouth` if it braked its
## sideways drift now: the run-in only takes in a ship it can stop inside the mouth, so none crosses the plane beside it.
static func brakes_inside_mouth(mouth: VortexFit, local: Vector3, local_velocity: Vector3, capability: ShipCapability) -> bool:
	var drift := Vector2(local_velocity.x, local_velocity.y)
	return mouth.contains(Vector2(local.x, local.y) + drift.normalized() * stop_m(drift.length(), capability))


## The fastest a ship of `capability` may drift across its `lane` at the join point and still brake inside `mouth` from the
## lined-up radius, so the join clause can take it: `brakes_inside_mouth` the other way round (0 with no room left).
static func mouth_brake_mps(mouth: VortexFit, lane: Vector2, capability: ShipCapability) -> float:
	var room: float = minf(mouth.semi_axes().x, mouth.semi_axes().y) - lane.length() - GateAutopilot.LINED_UP_RADIUS_M
	if room <= 0.0:
		return 0.0
	return stop_speed_mps(room, capability)


## The speed the line-up arrives at `target` with, from `local` (gate-local): `run_in_mps`, but no faster than its share across
## the lane, the course's sideways part, keeps under `across_cap_mps`. No floor: a ship with no room to cross arrives at rest.
static func arrival_mps(local: Vector3, target: Vector3, run_in_mps: float, across_cap_mps: float) -> float:
	var course: Vector3 = (target - local).normalized()
	var across: float = Vector2(course.x, course.y).length()
	if across * run_in_mps <= across_cap_mps:
		return run_in_mps
	return maxf(across_cap_mps, 0.0) / across


## The line-up's command for a ship not yet latched, at `local` in the gate's frame `gate` (`position`, `velocity` and `basis`
## World, the velocity against the gate's rest): onto its `lane` a little ahead of the ship, so it joins the lane heading in
## rather than crossing it, round the arms first from beside or behind the gate. It arrives there at `arrival_mps`, so it stops
## there instead of running past the point and circling it. `GateAutopilot.line_up` slows down to that arrival on its way in.
static func command(gate: Transform3D, local: Vector3, position: Vector3, velocity: Vector3, basis: Basis, lane: Vector2,
		run_in_mps: float, mouth: VortexFit, capability: ShipCapability) -> FlightCommand:
	var join := Vector3(lane.x, lane.y, minf(local.z + JOIN_AHEAD_M, -JOIN_LAST_M))
	var target: Vector3 = GateAutopilot.line_up_target(local, join)
	var arrive: float = arrival_mps(local, target, run_in_mps, mouth_brake_mps(mouth, lane, capability))
	return GateAutopilot.line_up(position, velocity, basis, gate * target, capability, arrive)

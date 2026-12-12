class_name GateLineUp
extends RefCounted
## The gate's line-up of a departing AI ship it flies (`Jumpgate._fly_in`): onto its lane at a join point ahead of it, then
## latched onto the run-in. Pure: gate-local poses in (departures fly +Z), a `FlightCommand` or a verdict out.
##
## The latch is deliberately loose: at the last join point beside its lane a ship latches at any sideways drift and the run-in
## brakes the drift. That was chosen over a sideways-speed cap, which left fast unpaced ships circling the point. What guards
## the mouth instead is `brakes_inside_mouth` (a latch only holds a ship that can still stop inside it), and the line-up
## crosses the lane no faster than `mouth_brake_mps`.

## The line-up aims at the lane this far ahead of the ship, m.
const JOIN_AHEAD_M: float = 1200.0
## ... and no nearer the mouth than this, so it is on the lane before it.
const JOIN_LAST_M: float = 300.0
## A ship this near that last join point along the axis and beside its lane counts as lined up, whatever its sideways drift,
## as long as braking that drift leaves it inside the mouth: a slow, angled or drifting one would otherwise only circle the
## point. The run-in's axis follower brakes the drift and pulls it onto the axis.
const JOIN_REACHED_M: float = 50.0
## Seconds a departing ship takes to turn its mains onto its sideways drift, in the braking estimates.
const BRAKE_REACTION_S: float = 1.0


## Whether a ship the gate flies latches onto the run-in now: lined up on its `lane` (or `was_latched`), and able to brake its
## sideways drift inside `mouth` (the gate's fit) with mains of `a_main`. Gate-local, the velocity against the gate's rest.
static func latched(was_latched: bool, local: Vector3, local_velocity: Vector3, lane: Vector2, mouth: VortexFit,
		a_main: float) -> bool:
	return (was_latched or lined_up_on_lane(local, local_velocity, lane)) and brakes_inside_mouth(mouth, local, local_velocity, a_main)


## Whether a departing ship is lined up on its lane: as the run-in wants it (`GateAutopilot.lined_up`), or at the last join
## point beside the lane at any sideways drift. A paced follower slower than the line-up speed, or coming in at an angle, never
## passes the first test and circled that point until the hold ran out; a fast unpaced one crossing the lane circled it too.
static func lined_up_on_lane(local: Vector3, local_velocity: Vector3, lane: Vector2) -> bool:
	if GateAutopilot.lined_up(local, local_velocity, Vector3(lane.x, lane.y, local.z + 1.0), Vector3.BACK):
		return true
	return absf(local.z + JOIN_LAST_M) <= JOIN_REACHED_M \
			and Vector2(local.x - lane.x, local.y - lane.y).length() <= GateAutopilot.LINED_UP_RADIUS_M


## Whether a ship at `local` drifting at `local_velocity` would still be inside `mouth` if it braked its sideways drift now with
## mains of `a_main`: the run-in only takes in a ship it can stop inside the mouth, so none crosses the plane beside it.
static func brakes_inside_mouth(mouth: VortexFit, local: Vector3, local_velocity: Vector3, a_main: float) -> bool:
	var drift := Vector2(local_velocity.x, local_velocity.y)
	var stop_m: float = StoppingDistance.distance_m(drift.length(), a_main, BRAKE_REACTION_S)
	return mouth.contains(Vector2(local.x, local.y) + drift.normalized() * stop_m)


## The fastest a ship with mains of `a_main` may drift across its `lane` at the join point and still brake inside `mouth` from
## the lined-up radius, so the join clause can take it: `brakes_inside_mouth` the other way round.
static func mouth_brake_mps(mouth: VortexFit, lane: Vector2, a_main: float) -> float:
	var room: float = minf(mouth.semi_axes().x, mouth.semi_axes().y) - lane.length() - GateAutopilot.LINED_UP_RADIUS_M
	if room <= 0.0:
		return 0.0
	var a: float = maxf(a_main, 0.01)
	return a * (sqrt(BRAKE_REACTION_S * BRAKE_REACTION_S + 2.0 * room / a) - BRAKE_REACTION_S)


## The line-up's command for a ship not yet latched, at `local` in the gate's frame `gate` (`position`, `velocity` and `basis`
## World, the velocity against the gate's rest): onto its `lane` a little ahead of the ship, so it joins the lane heading in
## rather than crossing it. It arrives there at `run_in_mps` only as far as its course runs along the axis; across the lane no
## faster than the join clause can still take it in, so it stops there instead of running past the point and circling it.
static func command(gate: Transform3D, local: Vector3, position: Vector3, velocity: Vector3, basis: Basis, lane: Vector2,
		run_in_mps: float, mouth: VortexFit, capability: ShipCapability) -> FlightCommand:
	var join := Vector3(lane.x, lane.y, minf(local.z + JOIN_AHEAD_M, -JOIN_LAST_M))
	var target: Vector3 = GateAutopilot.line_up_target(local, join)
	var along: float = (target - local).normalized().dot(Vector3.BACK)
	var across_mps: float = maxf(GateAutopilot.LINE_UP_MPS, mouth_brake_mps(mouth, lane, capability.a_main))
	var arrive: float = maxf(run_in_mps * along, minf(run_in_mps, across_mps))
	return GateAutopilot.line_up(position, velocity, basis, gate * target, capability, arrive)

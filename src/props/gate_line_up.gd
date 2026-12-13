class_name GateLineUp
extends RefCounted
## The gate's line-up of a departing AI ship it flies (`Jumpgate._fly_in`): onto its lane at a join point ahead of it, then
## latched onto the run-in. Pure: gate-local poses in (departures fly +Z), a `FlightCommand` or a verdict out.
##
## The latch is deliberately loose: at the last join point beside its lane a ship latches at any sideways drift and the run-in
## brakes the drift on its RCS, its jump axis held on the gate's (Q14). That was chosen over a sideways-speed cap, which left
## fast unpaced ships circling the point. What guards the mouth instead is `brakes_inside_mouth` (a latch only holds a ship
## that can still stop inside it), and the line-up arrives across the lane no faster than `mouth_brake_mps` (`arrival_mps`), so
## a ship the guard turns away is not one the line-up itself flew in too fast.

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
## A ship behind the plane goes out to this share of `GateAutopilot.DETOUR_RADIUS_M` before it turns for the front.
const DETOUR_OUT: float = 0.9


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


## Whether a ship the gate flies latches onto the run-in now: lined up on its `lane` (or `was_latched`), or already heading
## into the mouth (`heads_into_mouth`), and able to brake its sideways drift inside `mouth` (the gate's fit). Gate-local, the
## velocity against the gate's rest.
static func latched(was_latched: bool, local: Vector3, local_velocity: Vector3, lane: Vector2, mouth: VortexFit,
		capability: ShipCapability) -> bool:
	return (was_latched or lined_up_on_lane(local, local_velocity, lane) or heads_into_mouth(local, local_velocity, lane, mouth)) \
			and brakes_inside_mouth(mouth, local, local_velocity, capability)


## Whether a ship at `local` moving at `local_velocity` (gate-local) in front of the gate is already heading into the mouth on
## its `lane`: its course within `GateAutopilot.LINED_UP_DEG` of the axis and meeting the plane inside `mouth`, within the
## lined-up radius of the lane. The run-in takes it from there, its nose on the axis: a heavy hull coming down the departure
## route this way cannot stop or turn round in the zone, and the line-up, flying its nose onto the velocity error, would only
## turn it away from the axis.
static func heads_into_mouth(local: Vector3, local_velocity: Vector3, lane: Vector2, mouth: VortexFit) -> bool:
	var speed: float = local_velocity.length()
	if local.z >= 0.0 or speed <= 1.0 or local_velocity.z < speed * cos(deg_to_rad(GateAutopilot.LINED_UP_DEG)):
		return false
	var at_plane := Vector2(local.x, local.y) + Vector2(local_velocity.x, local_velocity.y) * (-local.z / local_velocity.z)
	return mouth.contains(at_plane) and at_plane.distance_to(lane) <= GateAutopilot.LINED_UP_RADIUS_M


## Whether a departing ship is lined up on its lane: as the run-in wants it (`GateAutopilot.lined_up`), or at the last join
## point beside the lane at any sideways drift. A paced follower slower than the line-up speed, or coming in at an angle, never
## passes the first test and circled that point until the hold ran out; a fast unpaced one crossing the lane circled it too.
static func lined_up_on_lane(local: Vector3, local_velocity: Vector3, lane: Vector2) -> bool:
	if GateAutopilot.lined_up(local, local_velocity, Vector3(lane.x, lane.y, local.z + 1.0), Vector3.BACK):
		return true
	return absf(local.z + JOIN_LAST_M) <= JOIN_REACHED_M \
			and Vector2(local.x - lane.x, local.y - lane.y).length() <= GateAutopilot.LINED_UP_RADIUS_M


## Whether a ship of `capability` at `local` drifting at `local_velocity` would still be inside `mouth` if it braked its
## sideways drift now on its RCS alone (`side_stop_m`): the run-in holds its jump axis on the gate's (Q14), so it never turns
## its mains onto the drift, and it only takes in a ship it can stop inside the mouth, so none crosses the plane beside it.
static func brakes_inside_mouth(mouth: VortexFit, local: Vector3, local_velocity: Vector3, capability: ShipCapability) -> bool:
	var drift := Vector2(local_velocity.x, local_velocity.y)
	return mouth.contains(Vector2(local.x, local.y) + drift.normalized() * side_stop_m(drift.length(), capability))


## How far a ship of `capability` drifting sideways at `speed_mps` runs on while its RCS alone brakes the drift, m.
static func side_stop_m(speed_mps: float, capability: ShipCapability) -> float:
	return speed_mps * speed_mps / (2.0 * _a_side(capability))


static func _a_side(capability: ShipCapability) -> float:
	return maxf(minf(capability.a_rcs.x, capability.a_rcs.y), 0.01)


## The fastest a ship of `capability` may drift across its `lane` at the join point and still brake inside `mouth` from the
## lined-up radius, so the join clause can take it: `brakes_inside_mouth` the other way round (0 with no room left).
static func mouth_brake_mps(mouth: VortexFit, lane: Vector2, capability: ShipCapability) -> float:
	var room: float = minf(mouth.semi_axes().x, mouth.semi_axes().y) - lane.length() - GateAutopilot.LINED_UP_RADIUS_M
	if room <= 0.0:
		return 0.0
	return sqrt(2.0 * _a_side(capability) * room)


## The speed the line-up arrives at `target` with, from `local` (gate-local): `run_in_mps`, but no faster than its share across
## the lane, the course's sideways part, keeps under `across_cap_mps`, with no floor of its own: a ship with no room to cross
## arrives at rest.
static func arrival_mps(local: Vector3, target: Vector3, run_in_mps: float, across_cap_mps: float) -> float:
	var course: Vector3 = (target - local).normalized()
	var across: float = Vector2(course.x, course.y).length()
	if across * run_in_mps <= across_cap_mps:
		return run_in_mps
	return maxf(across_cap_mps, 0.0) / across


## The velocity the line-up asks of a ship not yet latched, gate-local (against the gate's rest), at `local` moving at
## `local_velocity`: toward its `lane` a little ahead of it (`line_up_target_of`), so it joins the lane heading in rather than
## crossing it. It goes no faster than `arrival_mps` and no faster than it could still stop (`stop_speed_mps`, its turn
## counted, at the planning margin) at the last join point (behind the plane: at the point it aims for), so it comes to the
## lane instead of running past it and circling it; only a ship already heading in along its lane (`flows_in`) keeps the
## run-in's speed on through the point.
static func line_up_velocity(local: Vector3, local_velocity: Vector3, lane: Vector2, run_in_mps: float, mouth: VortexFit,
		capability: ShipCapability) -> Vector3:
	var target: Vector3 = line_up_target_of(local, lane)
	var to: Vector3 = target - local
	var dist: float = to.length()
	if dist < 1e-3:
		return Vector3.ZERO
	var arrive: float = arrival_mps(local, target, run_in_mps, mouth_brake_mps(mouth, lane, capability))
	var stop_at: Vector3 = Vector3(lane.x, lane.y, -JOIN_LAST_M) if local.z < 0.0 else target
	var brake: float = stop_speed_mps(local.distance_to(stop_at), capability) * StoppingDistance.PLAN_MARGIN
	var speed: float = arrive if flows_in(local, local_velocity, lane, mouth) else minf(arrive, brake)
	return to / dist * minf(GateAutopilot.APPROACH_MPS, speed)


## Whether a ship at `local` moving at `local_velocity` (gate-local) is heading in along its `lane` in front of the gate: its
## course within `GateAutopilot.LINED_UP_DEG` of the axis and, held, passing the last join point within the lined-up radius
## of its lane (and inside `mouth`), so it latches there. It runs on through the join point at the run-in's speed; a course
## that would pass the point too wide to latch stops at it instead.
static func flows_in(local: Vector3, local_velocity: Vector3, lane: Vector2, mouth: VortexFit) -> bool:
	var speed: float = local_velocity.length()
	if local.z >= 0.0 or speed <= 1.0 or local_velocity.z < speed * cos(deg_to_rad(GateAutopilot.LINED_UP_DEG)):
		return false
	var to_join_s: float = maxf(-JOIN_LAST_M - local.z, 0.0) / local_velocity.z
	var at_join := Vector2(local.x, local.y) + Vector2(local_velocity.x, local_velocity.y) * to_join_s
	var rim_m: float = minf(mouth.semi_axes().x, mouth.semi_axes().y) - lane.length()
	return at_join.distance_to(lane) <= clampf(rim_m, 0.0, GateAutopilot.LINED_UP_RADIUS_M)


## The run-in's command for a latched ship `body` at `local` (gate-local), flown along `axis` (World) through `centre` (its lane
## at the plane) at `speed`: at the plane no sooner than the vortex opens (`open_in_s`), and while it cannot take the ship
## (`hold_short`, with nothing opening) creeping in to hold short; never faster than it can finish turning its jump axis onto
## the gate's before the plane (`GateFacing.run_in_cap_mps`) or come onto its lane (`GateFacing.onto_lane_cap_mps`). One sent
## ahead of a shut vortex (a paced follower) runs in as paced.
static func run_in_command(centre: Vector3, axis: Vector3, local: Vector3, body: Node3D, velocity: Vector3, speed: float,
		open_in_s: float, hold_short: bool, capability: ShipCapability, paced: bool = false) -> FlightCommand:
	var unit: Vector3 = axis.normalized()
	if open_in_s == INF and hold_short:
		speed = minf(speed, maxf(-local.z - GateAutopilot.WAIT_SHORT_M, 0.0) * 0.25)
	elif open_in_s > 0.0 and open_in_s < INF:
		speed = minf(speed, maxf(-local.z, 0.0) / open_in_s)
	speed = minf(speed, GateFacing.run_in_cap_mps(-local.z, GateFacing.jump_axis(body).angle_to(unit), capability))
	if not paced:  # a paced follower keeps its time: the gate's hold waits for it, and the mouth guard keeps it inside
		var rel: Vector3 = body.global_position - centre
		speed = minf(speed, GateFacing.onto_lane_cap_mps(-local.z, (rel - unit * rel.dot(unit)).length(), capability))
	return GateAutopilot.follow_axis(body.global_position, velocity, body.global_basis, centre, unit, Vector3.ZERO, speed,
			capability, GateFacing.reverse(body))


## Where the line-up aims a ship at `local` (gate-local) on `lane`: the join point, `JOIN_AHEAD_M` ahead of it on the lane and no
## nearer the mouth than `JOIN_LAST_M`. Behind the plane (it missed the mouth) it goes out past the arms first, on the diagonal
## nearest it, then forward to the front out there, so it never comes back through the mouth against the departing lanes.
static func line_up_target_of(local: Vector3, lane: Vector2) -> Vector3:
	if local.z < 0.0:
		return Vector3(lane.x, lane.y, minf(local.z + JOIN_AHEAD_M, -JOIN_LAST_M))
	var radial := Vector2(local.x, local.y)
	var angle: float = radial.angle() if radial.length() > 1.0 else PI / 4.0
	var diagonal: float = PI / 4.0 + roundf((angle - PI / 4.0) / (PI / 2.0)) * (PI / 2.0)
	var side: Vector2 = Vector2.from_angle(diagonal) * maxf(GateAutopilot.DETOUR_RADIUS_M, radial.length())
	if radial.length() < GateAutopilot.DETOUR_RADIUS_M * DETOUR_OUT:
		return Vector3(side.x, side.y, local.z)
	return Vector3(side.x, side.y, -JOIN_LAST_M)


## The line-up's command for a ship not yet latched (`line_up_velocity`), at `local` in the gate's frame `gate` (`velocity`
## and `basis` World, the velocity against the gate's rest). Every thruster brakes while the nose comes round, so a ship near
## the plane stops short of it instead of drifting across while it turns. In front of the gate, once the change it needs is
## small, it holds its jump axis on the gate's (`reverse`: tail first) rather than on its course, so it reaches the lane
## already facing through (Q14) instead of turning away from the axis on the way.
static func command(gate: Transform3D, local: Vector3, velocity: Vector3, basis: Basis, lane: Vector2, run_in_mps: float,
		mouth: VortexFit, capability: ShipCapability, reverse: bool = false) -> FlightCommand:
	var facing: Vector3 = Vector3.ZERO
	if local.z < 0.0:
		facing = GateFacing.nose_for((gate.basis.orthonormalized() * Vector3.BACK).normalized(), reverse)
	return GateAutopilot.fly_at(velocity, command_velocity(gate, local, velocity, lane, run_in_mps, mouth, capability), basis,
			capability, true, facing)


## The velocity `command` flies toward, World: `line_up_velocity` turned out of the gate's frame `gate`.
static func command_velocity(gate: Transform3D, local: Vector3, velocity: Vector3, lane: Vector2, run_in_mps: float,
		mouth: VortexFit, capability: ShipCapability) -> Vector3:
	var frame: Basis = gate.basis.orthonormalized()
	return frame * line_up_velocity(local, frame.inverse() * velocity, lane, run_in_mps, mouth, capability)

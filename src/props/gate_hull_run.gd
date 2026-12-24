class_name GateHullRun
extends RefCounted
## The gate autopilot of a capital the player flies: a hull that takes minutes to come about, slides at a tenth of a meter per
## second squared and brakes far more weakly than it speeds up. `GateAutopilot` counts on a fighter's thrust, so a capital comes
## to rest on the gate's axis first, its jump axis on the gate's, and then runs in on its mains without stopping again. Pure:
## the ship's pose in the gate's own frame in (departures fly +Z through the plane at z = 0), one `FlightCommand` out.

## The share of its braking and turning thrust the plan counts on.
const MARGIN: float = 0.7
## The line-up flies no faster than this, m/s.
const TOP_MPS: float = 250.0
## The run-in starts this near the axis, m, sliding off it no faster than this, m/s, and turning no faster than this, rad/s.
const SETTLED_M: float = 80.0
const SETTLED_MPS: float = 3.0
const SETTLED_RAD_S: float = 0.01
## It starts with the bow at least this far short of the plane, m, and from no farther out than this past the departure point.
const BOW_SHORT_M: float = 400.0
const FAR_OUT_M: float = 2500.0
## The mains turn onto a velocity error larger than this, m/s, when that is quicker than sliding.
const BURN_MPS: float = 4.0
## Inside this distance from the axis a hull behind the gate goes straight out to the front, between the arms.
const INSIDE_ARMS_M: float = 250.0
## The run-in spares the vortex this long to open beyond its own lead, s.
const OPEN_SPARE_S: float = 1.0
## From asking a gate at rest to its vortex open, that spare included, s.
static var GATE_OPENS_S: float = GateActivation.DURATION_S + VortexTiming.FLASH_S + VortexTiming.GROW_S + OPEN_SPARE_S


## Where the line-up brings the hull's middle: onto the axis square to where it is, in front of the gate; for one beside or
## behind the gate first out on the nearest diagonal between two arms, then forward past them. `reach_m`: middle to bow.
static func join_point(local: Vector3, departure: Vector3, reach_m: float) -> Vector3:
	var near_z: float = -(reach_m + BOW_SHORT_M)
	var on_axis := Vector3(0.0, 0.0, clampf(local.z, departure.z - FAR_OUT_M, near_z))
	var radial := Vector2(local.x, local.y)
	if local.z <= -reach_m or radial.length() < INSIDE_ARMS_M:
		return on_axis
	var angle: float = radial.angle()
	var diagonal: float = PI / 4.0 + roundf((angle - PI / 4.0) / (PI / 2.0)) * (PI / 2.0)
	var out: float = maxf(GateAutopilot.DETOUR_RADIUS_M + reach_m, radial.length())
	var side: Vector2 = Vector2.from_angle(diagonal) * out
	return Vector3(side.x, side.y, local.z if radial.length() < 0.9 * out else near_z)


## The line-up's command toward `target`: at a speed the hull can shed on the way, on its thrusters or by turning its mains
## round, whichever is faster.
static func line_up(local: Vector3, velocity: Vector3, basis: Basis, target: Vector3, capability: ShipCapability,
		reverse: bool) -> FlightCommand:
	var to: Vector3 = target - local
	var facing: Vector3 = GateFacing.nose_for(Vector3.BACK, reverse)
	var wanted: Vector3 = to.normalized() * minf(TOP_MPS, stop_mps(to, facing, capability)) if to.length() > 1.0 else Vector3.ZERO
	var dv: Vector3 = wanted - velocity
	var nose: Vector3 = dv.normalized() if _burn_is_quicker(dv, -basis.z, facing, capability) else facing
	return _fly(velocity, wanted, basis, nose, capability)


## The run-in's command: the mains (a reverse hull's retros) open along the axis, slid onto it, the jump axis on the gate's.
## `up` as in `GateAutopilot.follow_axis`.
static func run_in(local: Vector3, velocity: Vector3, basis: Basis, up: Vector3, capability: ShipCapability,
		reverse: bool) -> FlightCommand:
	var lateral := Vector3(local.x, local.y, 0.0)
	var wanted: Vector3 = Vector3.BACK * GateAutopilot.RUN_IN_MPS + GateFacing.lateral_pull(lateral, capability)
	var cmd: FlightCommand = _fly(velocity, wanted, basis, GateFacing.nose_for(Vector3.BACK, reverse), capability)
	if not up.is_zero_approx():
		cmd.rot.z = PilotSteering.align_roll(basis, up, capability.rate_max_rad)
	return cmd


## Whether the run-in may start: on the axis or sliding to rest there, the jump axis on the gate's and still, and far enough out
## for the vortex to open before the hull is there, `opens_s` from now. `turning`: rad/s.
static func settled(local: Vector3, velocity: Vector3, basis: Basis, turning: float, capability: ShipCapability,
		reach_m: float, reverse: bool, opens_s: float = GATE_OPENS_S) -> bool:
	var slide := Vector2(velocity.x, velocity.y)
	if Vector2(local.x, local.y).length() > SETTLED_M or slide.length() > SETTLED_MPS or turning > SETTLED_RAD_S:
		return false
	if (-basis.z).angle_to(GateFacing.nose_for(Vector3.BACK, reverse)) > deg_to_rad(GateFacing.ALIGNED_DEG):
		return false
	var accel: float = capability.a_retro if reverse else capability.a_main
	return local.z <= -(reach_m + 0.5 * BOW_SHORT_M) and GateFacing.eta_s(-local.z, velocity.z, GateAutopilot.RUN_IN_MPS, accel) >= opens_s


## The fastest the hull, its nose on `facing`, can still stop from within `to`: on the thrusters that brake it that way round, or
## drifting while it turns end for end and then braking on its mains.
static func stop_mps(to: Vector3, facing: Vector3, capability: ShipCapability) -> float:
	var distance_m: float = to.length()
	var way: Vector3 = to / maxf(distance_m, 0.001)
	var along: float = way.dot(facing)
	var brake: float = minf(minf(capability.a_rcs.x, capability.a_rcs.y) / maxf((way - facing * along).length(), 0.001),
			(capability.a_retro if along >= 0.0 else capability.a_main) / maxf(absf(along), 0.001))
	var slide: float = sqrt(2.0 * brake * distance_m)
	var t: float = turn_s(PI, capability)
	var burn: float = capability.a_main * (sqrt(t * t + 2.0 * distance_m / capability.a_main) - t)
	return MARGIN * maxf(slide, burn)


## Seconds to turn through `angle_rad` from rest to rest at the slower of pitch and yaw.
static func turn_s(angle_rad: float, capability: ShipCapability) -> float:
	var rate: float = maxf(minf(capability.rate_max_rad.x, capability.rate_max_rad.y), 0.001)
	var alpha: float = MARGIN * maxf(minf(capability.alpha_max_rad.x, capability.alpha_max_rad.y), 0.0001)
	if angle_rad < rate * rate / alpha:
		return 2.0 * sqrt(angle_rad / alpha)
	return angle_rad / rate + rate / alpha


# Whether turning the nose onto `dv`, burning it off and turning back to `facing` beats every thruster pushing its share of it
# with the nose on `facing`.
static func _burn_is_quicker(dv: Vector3, nose: Vector3, facing: Vector3, capability: ShipCapability) -> bool:
	if dv.length() <= BURN_MPS:
		return false
	var along: float = dv.dot(facing)
	var across: float = (dv - facing * along).length()
	var thrusters: float = maxf(across / minf(capability.a_rcs.x, capability.a_rcs.y),
			along / capability.a_main if along >= 0.0 else -along / capability.a_retro)
	var turns: float = turn_s(nose.angle_to(dv), capability) + turn_s(dv.angle_to(facing), capability)
	return turns + dv.length() / capability.a_main < thrusters


static func _fly(velocity: Vector3, wanted: Vector3, basis: Basis, nose: Vector3, capability: ShipCapability) -> FlightCommand:
	var cmd := FlightCommand.new()
	PilotSteering.apply_seek(cmd, PilotSteering.seek(velocity, wanted, basis, capability, PilotSteering.HORIZON_S, true))
	cmd.rot = PilotSteering.face(basis, nose, capability.rate_max_rad)
	# No faster than it can stop turning by the time the nose is there: a hull's thrusters take many seconds to stop a turn.
	var left: float = (-basis.z).angle_to(nose)
	var alpha: float = minf(capability.alpha_max_rad.x, capability.alpha_max_rad.y)
	var rate: float = minf(capability.rate_max_rad.x, capability.rate_max_rad.y)
	cmd.rot = cmd.rot.limit_length(minf(1.0, MARGIN * sqrt(2.0 * alpha * left) / maxf(rate, 0.001)))
	return cmd

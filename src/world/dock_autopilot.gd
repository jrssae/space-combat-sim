class_name DockAutopilot
extends RefCounted
## The autopilot that brings the player's ship into the main docking bay (M8-T06, D82): to the lane from whatever speed the ship
## has, then along the lane's axis through the mouth and the inner doors to a stop in the void. Pure: World poses and the ship's
## velocity against the station in, one `FlightCommand` out, through `PilotSteering` as the gate's autopilot flies.
## A ship's docking collars are flown with it too (M10-T53, `ShipDock`): poses in the World, the velocity against the hull.
## The speeds come from `StoppingDistance`, which the approach cue shares (D84).

## The nose turns onto the velocity error while it is larger than this (a flip and burn); else onto the course.
const FACE_DV_MPS: float = 30.0
## A ship stopping on a point closes no faster than its distance times this, 1/s.
const SETTLE_PER_S: float = 0.5
## How hard the lane pulls back onto its axis, 1/s, and the most it asks sideways, m/s.
const K_LATERAL: float = 0.5
const MAX_LATERAL_MPS: float = 25.0
## A roll matched to the drum: its rate within this of the drum's, rad/s, and the ship square within this, rad.
const ROLL_RATE_TOL: float = 0.02
const ROLL_ANGLE_TOL: float = 0.05
## The roll onto the bay's square goes no faster than this, rad/s: a ship 45 degrees out takes about two seconds, seen in its shot.
const ROLL_ALIGN_MAX_RAD_S: float = 0.4
## How far ahead a way down the lane is forecast (`lane_time_s`), and in what steps, s.
const FORECAST_S: float = 300.0
const FORECAST_STEP_S: float = 0.05


## The speed to close on a point `distance` away: what the ship can still shed with a flip and its mains, no more than `cruise_mps`
## and no less than `arrive_mps` (the speed it may pass the point with; 0 stops on it). A ship that stops on the point eases
## onto it over its last metres, so it stands still there instead of circling it (the play-test's "jockeying", 2026-11-19).
static func approach_speed(distance: float, cruise_mps: float, arrive_mps: float, capability: ShipCapability) -> float:
	var speed: float = minf(cruise_mps, maxf(arrive_mps, StoppingDistance.speed_for_mps(distance, capability.a_main)))
	return minf(speed, distance * SETTLE_PER_S) if arrive_mps <= 0.0 else speed


## The command toward `target` at `approach_speed`. `velocity` is against the station.
static func approach(position: Vector3, velocity: Vector3, basis: Basis, target: Vector3, cruise_mps: float, arrive_mps: float,
		capability: ShipCapability) -> FlightCommand:
	var to: Vector3 = target - position
	var dist: float = to.length()
	var v_des: Vector3 = to / dist * approach_speed(dist, cruise_mps, arrive_mps, capability) if dist > 1e-3 else Vector3.ZERO
	return _fly(velocity, v_des, basis, capability, v_des if dist > 1.0 else -basis.z)


## The speed along the lane with `to_stop_m` left to where the ship must stand still: what its retros can shed, at most `cap_mps`.
static func lane_speed(to_stop_m: float, cap_mps: float, capability: ShipCapability) -> float:
	return minf(cap_mps, StoppingDistance.speed_for_mps(to_stop_m, capability.a_retro))


## The command along the lane: `axis` (World, unit, into the bay) through `on_axis`, at `speed`, pulled onto the axis, nose in,
## rolling at `roll` (`roll_with`). `nose` (World) points the ship another way than in: a craft that mates by its stern backs
## down the lane with its nose out (M10-T53), and with `fine` it corrects the last decimetres too (`fine_seek`).
static func lane(position: Vector3, velocity: Vector3, basis: Basis, on_axis: Vector3, axis: Vector3, speed: float,
		capability: ShipCapability, roll: float = 0.0, nose: Vector3 = Vector3.ZERO, fine: bool = false) -> FlightCommand:
	var rel: Vector3 = position - on_axis
	var lateral: Vector3 = rel - axis * rel.dot(axis)
	var v_des: Vector3 = axis * speed + (-lateral * K_LATERAL).limit_length(MAX_LATERAL_MPS)
	var cmd := FlightCommand.new()
	cmd.rot = PilotSteering.face(basis, axis if nose.is_zero_approx() else nose, capability.rate_max_rad)
	cmd.rot.z = roll  # turning with the drum (`roll_with`)
	# Every thruster, the nose held on the axis: the retros slow it, the side thrusters keep it in the tunnel.
	PilotSteering.apply_seek(cmd, fine_seek(velocity, v_des, basis, capability) if fine
			else PilotSteering.seek(velocity, v_des, basis, capability, PilotSteering.HORIZON_S, true))
	return cmd


## Thrust levels as `PilotSteering.seek` on every axis, without its dead band of 1 m/s: a craft meeting a lock at a walk
## must still shed its last decimetres a second (M10-T53).
static func fine_seek(velocity: Vector3, v_des: Vector3, basis: Basis, capability: ShipCapability) -> Dictionary:
	var dv_b: Vector3 = basis.transposed() * (v_des - velocity)
	return {"main": clampf(-dv_b.z / (capability.a_main * PilotSteering.HORIZON_S), 0.0, 1.0),
			"retro": clampf(dv_b.z / (capability.a_retro * PilotSteering.HORIZON_S), 0.0, 1.0),
			"strafe": Vector2(clampf(dv_b.x / (capability.a_rcs.x * PilotSteering.HORIZON_S), -1.0, 1.0),
					clampf(dv_b.y / (capability.a_rcs.y * PilotSteering.HORIZON_S), -1.0, 1.0))}


## Seconds the ship takes to fly `legs` (each a length, m, and the speed asked of `lane` on it, m/s) from `speed_mps`, as `lane` flies
## them: its mains and retros push by what the speed is off, and coast within a metre a second of it. INF when it never gets there.
static func lane_time_s(legs: Array[Vector2], speed_mps: float, capability: ShipCapability) -> float:
	var time_s: float = 0.0
	var speed: float = speed_mps
	for leg: Vector2 in legs:
		var left_m: float = leg.x
		while left_m > 0.0:
			var off: float = leg.y - speed
			if absf(off) >= PilotSteering.COAST_BELOW_MPS:
				var most: float = capability.a_main if off > 0.0 else capability.a_retro
				speed += clampf(off / PilotSteering.HORIZON_S, -most, most) * FORECAST_STEP_S
			if time_s > FORECAST_S or (speed <= 0.0 and off <= 0.0):
				return INF
			if left_m <= speed * FORECAST_STEP_S:
				time_s += left_m / speed
				break
			left_m -= speed * FORECAST_STEP_S
			time_s += FORECAST_STEP_S
	return time_s


## The roll that turns the ship with the drum (M8-T31, maintainer 2026-11-19: it visibly matches the drum's rotation before it
## enters): the drum's turn `spin_world` (World, rad/s) fed forward about the nose, plus a pull onto the nearest of the bay's square
## ups `square_ups` (World), so it lies square in the mouth. Pilot roll, -1..1.
static func roll_with(basis: Basis, spin_world: Vector3, square_ups: Array[Vector3], rate_max_rad: Vector3,
		align_max_rad_s: float = ROLL_ALIGN_MAX_RAD_S) -> float:
	var w_b: Vector3 = basis.transposed() * spin_world
	var feed: float = w_b.z * FlightModel.AXIS_SIGN.z / rate_max_rad.z
	var align: float = PilotSteering.align_roll(basis, nearest_up(basis, square_ups), rate_max_rad)
	var cap: float = align_max_rad_s / rate_max_rad.z  # rolled square at a pace the camera can follow
	return clampf(feed + clampf(align, -cap, cap), -1.0, 1.0)


## Of the bay's square ups, the one nearest the ship's own top.
static func nearest_up(basis: Basis, square_ups: Array[Vector3]) -> Vector3:
	var best: Vector3 = basis.y
	var best_dot: float = -INF
	for up: Vector3 in square_ups:
		var d: float = up.dot(basis.y)
		if d > best_dot:
			best_dot = d
			best = up
	return best


## Whether the ship turns with the drum: its roll rate about the drum's axis within `rate_tol` (rad/s) of the drum's, and its top
## within `angle_tol` (rad) of the nearest square up.
static func rolls_with(angular_velocity: Vector3, basis: Basis, spin_world: Vector3, square_ups: Array[Vector3],
		rate_tol: float = ROLL_RATE_TOL, angle_tol: float = ROLL_ANGLE_TOL) -> bool:
	var axis: Vector3 = spin_world.normalized() if not spin_world.is_zero_approx() else -basis.z
	if absf(angular_velocity.dot(axis) - spin_world.length()) > rate_tol:
		return false
	var up: Vector3 = nearest_up(basis, square_ups)
	var top: Vector3 = (basis.y - axis * basis.y.dot(axis)).normalized()
	return top.angle_to(up - axis * up.dot(axis)) <= angle_tol


## How far `point` lies from the lane's axis, metres.
static func off_axis_m(point: Vector3, on_axis: Vector3, axis: Vector3) -> float:
	var rel: Vector3 = point - on_axis
	return (rel - axis * rel.dot(axis)).length()


static func _fly(velocity: Vector3, v_des: Vector3, basis: Basis, capability: ShipCapability, course: Vector3) -> FlightCommand:
	var cmd := FlightCommand.new()
	var dv: Vector3 = v_des - velocity
	var nose: Vector3 = dv if dv.length() > FACE_DV_MPS else course
	if nose.length() > 1e-6:
		cmd.rot = PilotSteering.face(basis, nose, capability.rate_max_rad)
	PilotSteering.apply_seek(cmd, PilotSteering.seek(velocity, v_des, basis, capability))
	return cmd

extends GutTest
## The gate autopilot of a flown capital (`GateHullRun`), flown on a simple body with each hull's thrust and rates.

const STEP: float = 0.1
const DEPARTURE := Vector3(0.0, 0.0, -1508.0)

class Body:
	var at: Vector3
	var velocity: Vector3 = Vector3.ZERO
	var basis: Basis
	var spin_b: Vector3 = Vector3.ZERO
	var cap: ShipCapability

	func _init(p_cap: ShipCapability, p_at: Vector3, nose: Vector3, p_velocity: Vector3) -> void:
		cap = p_cap
		at = p_at
		basis = Basis.looking_at(nose, Vector3.UP)
		velocity = p_velocity

	func fly(cmd: FlightCommand) -> void:
		var push := Vector3(cmd.strafe.x * cap.a_rcs.x, cmd.strafe.y * cap.a_rcs.y,
				cmd.retro_left * cap.a_retro - cmd.main_left * cap.a_main)
		velocity += basis * push * STEP
		at += velocity * STEP
		var wanted: Vector3 = cmd.rot * cap.rate_max_rad * FlightModel.AXIS_SIGN
		for k: int in 3:
			spin_b[k] = move_toward(spin_b[k], wanted[k], cap.alpha_max_rad[k] * STEP)
		if spin_b.length() > 1e-9:
			basis = (basis * Basis(spin_b.normalized(), spin_b.length() * STEP)).orthonormalized()


# main, retro, rcs, rate deg/s, alpha: like the slowest, the weakest braked and the nimblest of the hulls the player can fly.
func _hull(main: float, retro: float, rcs: float, rate_deg: float, alpha: float) -> ShipCapability:
	var c := ShipCapability.new()
	c.a_main = main
	c.a_retro = retro
	c.a_rcs = Vector2(rcs, rcs)
	c.rate_max_rad = Vector3.ONE * deg_to_rad(rate_deg)
	c.alpha_max_rad = Vector3.ONE * alpha
	return c


func _hulls() -> Dictionary:
	return {
		"omega": _hull(1.2, 0.6, 0.1, 1.0, 0.0018),
		"avioki": _hull(0.75, 0.07, 0.1, 2.5, 0.004),
		"nova": _hull(2.0, 0.5, 0.1, 20.0, 0.052),
		"vorchan": _hull(4.0, 0.4, 2.0, 36.0, 0.5),
	}


# Flies `b` until it is settled; the seconds it took, or -1 past `limit_s`.
func _line_up(b: Body, reach_m: float, limit_s: float) -> float:
	var t: float = 0.0
	while t < limit_s:
		if GateHullRun.settled(b.at, b.velocity, b.basis, b.spin_b.length(), b.cap, reach_m, false):
			return t
		b.fly(GateHullRun.line_up(b.at, b.velocity, b.basis, GateHullRun.join_point(b.at, DEPARTURE, reach_m), b.cap, false))
		t += STEP
	return -1.0


func test_every_hull_settles_on_the_axis_and_crosses_the_mouth_near_its_middle() -> void:
	var starts: Array = [
		[Vector3(0, 0, -1900), Vector3.BACK, Vector3.ZERO],
		[Vector3(500, 200, -1700), Vector3.RIGHT, Vector3.ZERO],
		[Vector3(1400, 200, -1200), Vector3.FORWARD, Vector3.ZERO],
		[Vector3(-900, 1200, 900), Vector3.LEFT, Vector3.ZERO],
		[Vector3(200, 0, -3500), Vector3.BACK, Vector3(0, 0, 60)],
	]
	var hulls: Dictionary = _hulls()
	for hull: String in hulls:
		for start: Array in starts:
			var b := Body.new(hulls[hull], start[0], start[1], start[2])
			var t: float = _line_up(b, 600.0, 2400.0)
			var run: float = 0.0
			while b.at.z < 0.0 and run < 200.0 and t >= 0.0:
				b.fly(GateHullRun.run_in(b.at, b.velocity, b.basis, Vector3.ZERO, b.cap, false))
				run += STEP
			assert_gt(t, -1.0, "%s settles from %s" % [hull, start[0]])
			assert_lt(Vector2(b.at.x, b.at.y).length(), 60.0, "%s crosses near the axis from %s" % [hull, start[0]])
			assert_lt((-b.basis.z).angle_to(Vector3.BACK), deg_to_rad(GateFacing.JUMP_FACING_DEG), "%s crosses facing in" % hull)

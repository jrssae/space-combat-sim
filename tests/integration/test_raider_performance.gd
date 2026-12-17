extends GutTest
## The raider's flight numbers, pinned (M10-T152): the hull was rebuilt at its model's scale, 16 m long, with its mass by its
## volume and its engines and thrusters grown to match, so it flies as it did at 7.4 m. The numbers below are the 7.4 m
## raider's, measured in Jolt before the change: its accelerations along and about each axis, the rates the assist holds, its
## speed limits and how long its tank feeds both mains. Each holds within 1 %.

const SPEC_PATH: String = "res://assets/ships/raider_delta_v.tres"
const TOLERANCE: float = 0.01

## m/s^2: both mains, both retros, sway and heave on the thrusters.
const MAIN_MPS2: float = 25.0
const RETRO_MPS2: float = 7.5
const SWAY_MPS2: float = 8.0
const HEAVE_MPS2: float = 8.0
## rad/s^2 about the pitch, yaw and roll axes, the stick alone with the assist off.
const TURN_RADPS2: Vector3 = Vector3(1.57, 1.2, 2.5)
## deg/s the assist holds at full stick: pitch, yaw, roll.
const RATE_DPS: Vector3 = Vector3(60.0, 45.0, 90.0)
const SPEED_LIMIT_MPS: float = 9999.0
const ASSIST_SPEED_MPS: float = 5000.0
## s of both mains at full on a full tank.
const BURN_S: float = 600.0

var world: WorldFrame
var spec: ShipSpec
var ship: Ship


func before_each() -> void:
	world = WorldFrame.new()
	world.name = "World"
	add_child_autofree(world)
	spec = load(SPEC_PATH) as ShipSpec
	ship = Ship.create(spec, world)
	world.spawn(ship, world.to_universe(Vector3.ZERO))


func _ticks(seconds: float) -> int:
	return roundi(seconds * float(Engine.physics_ticks_per_second))


func _fly(cmd: FlightCommand, seconds: float, assist: bool) -> void:
	ship.assist_on = assist
	await get_tree().physics_frame
	ship.set_flight_command(cmd)
	for i: int in _ticks(seconds):
		await get_tree().physics_frame


# The speed gained along the body axis `along` in a second of `cmd`, assist off.
func _acceleration(cmd: FlightCommand, along: Vector3) -> float:
	await _fly(cmd, 1.0, false)
	return (ship.global_basis.inverse() * ship.linear_velocity).dot(along)


func _pinned(measured: float, pinned: float, what: String) -> void:
	gut.p("raider %s: %.4f (pinned %.4f, %+.3f %%)" % [what, measured, pinned, 100.0 * (measured - pinned) / pinned])
	assert_almost_eq(measured, pinned, TOLERANCE * pinned, "%s within 1 %% of the 7.4 m raider's" % what)


func test_both_mains_accelerate_it_as_before() -> void:
	var cmd := FlightCommand.new()
	cmd.main_left = 1.0
	cmd.main_right = 1.0
	_pinned(await _acceleration(cmd, Vector3.FORWARD), MAIN_MPS2, "main acceleration, m/s^2")


func test_both_retros_slow_it_as_before() -> void:
	var cmd := FlightCommand.new()
	cmd.retro_left = 1.0
	cmd.retro_right = 1.0
	_pinned(await _acceleration(cmd, Vector3.BACK), RETRO_MPS2, "retro acceleration, m/s^2")


func test_the_thrusters_sway_and_heave_it_as_before() -> void:
	var sway := FlightCommand.new()
	sway.strafe = Vector2(1.0, 0.0)
	_pinned(await _acceleration(sway, Vector3.RIGHT), SWAY_MPS2, "sway acceleration, m/s^2")
	ship.linear_velocity = Vector3.ZERO
	var heave := FlightCommand.new()
	heave.strafe = Vector2(0.0, 1.0)
	_pinned(await _acceleration(heave, Vector3.UP), HEAVE_MPS2, "heave acceleration, m/s^2")


func test_the_stick_turns_it_as_hard_as_before() -> void:
	var names: PackedStringArray = ["pitch", "yaw", "roll"]
	for axis: int in 3:
		ship.angular_velocity = Vector3.ZERO
		var cmd := FlightCommand.new()
		cmd.rot[axis] = 1.0
		await _fly(cmd, 0.25, false)
		_pinned(absf(ship.body_angular_velocity()[axis]) / 0.25, TURN_RADPS2[axis], "%s acceleration, rad/s^2" % names[axis])


func test_the_assist_holds_the_same_turn_rates() -> void:
	var names: PackedStringArray = ["pitch", "yaw", "roll"]
	for axis: int in 3:
		ship.angular_velocity = Vector3.ZERO
		var cmd := FlightCommand.new()
		cmd.rot[axis] = 1.0
		await _fly(cmd, 3.0, true)
		_pinned(rad_to_deg(absf(ship.body_angular_velocity()[axis])), RATE_DPS[axis], "%s rate, deg/s" % names[axis])


func test_its_speed_limits_and_its_burn_time_are_the_same() -> void:
	_pinned(spec.speed_limit_mps, SPEED_LIMIT_MPS, "speed limit, m/s")
	_pinned(spec.assist_speed_max_mps, ASSIST_SPEED_MPS, "assist speed limit, m/s")
	var flow: float = 2.0 * spec.pod_main_thrust / spec.exhaust_velocity
	_pinned(spec.fuel_capacity_kg / flow, BURN_S, "burn time on both mains, s")

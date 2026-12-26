extends GutTest
## What a carrier's own flying means for the craft that come home to it (`HangarMotion`): the lead its thrust asks for, a frame
## change that is no thrust, and when it swings too fast for its bays to work.

const DT: float = 1.0 / 60.0

var motion: HangarMotion = null
var body: RigidBody3D = null
var rows: ScsDockRows = null


func before_each() -> void:
	body = autofree(RigidBody3D.new())
	rows = ScsDockRows.new()
	motion = HangarMotion.new()
	var cradles := CarrierCradles.new()
	cradles.names.append("bay_0")
	cradles.positions.append(Vector3(0.0, 0.0, -100.0))
	cradles.bases.append(Basis.IDENTITY)
	cradles.approach_m.append(0.0)
	cradles.states.append(CarrierCradles.State.FREE)
	motion.setup(cradles)


# One physics tick after another, `gain` added to the carrier's velocity each second.
func _fly(ticks: int, gain: Vector3 = Vector3.ZERO) -> void:
	for t: int in ticks:
		await get_tree().physics_frame
		body.linear_velocity += gain * DT
		motion.step(body, DT, rows)


func test_a_craft_is_given_what_the_carrier_gains_in_a_second() -> void:
	await _fly(5)
	assert_eq(motion.lead(), Vector3.ZERO, "a carrier that coasts")
	await _fly(90, Vector3(0.0, 0.0, -30.0))
	assert_almost_eq(motion.lead(), Vector3(0.0, 0.0, -30.0) * PilotSteering.HORIZON_S, Vector3.ONE * 0.5)
	body.linear_velocity += Vector3(1800.0, 0.0, 0.0)  # the World takes another frame
	await _fly(1, Vector3(0.0, 0.0, -30.0))
	assert_almost_eq(motion.lead().x, 0.0, 0.01, "a frame change is no thrust")
	await _fly(120)
	assert_lt(motion.lead().length(), 0.5, "the mains are out")


func test_a_carrier_swings_until_it_has_been_steady_for_a_moment() -> void:
	const REACH_M: float = 100.0
	body.angular_velocity = Vector3.UP * sqrt(HangarMotion.SWING_MPS2 / REACH_M) * 0.95
	await _fly(5)
	assert_false(motion.swinging, "a turn its craft can follow")
	body.angular_velocity = Vector3.UP * sqrt(HangarMotion.SWING_MPS2 / REACH_M) * 1.1
	await _fly(1)
	assert_true(motion.swinging)
	body.angular_velocity = Vector3.ZERO
	await _fly(20)
	assert_true(motion.swinging, "not at once")
	await _fly(15)
	assert_false(motion.swinging)


func test_a_swing_is_foreseen_and_its_end_told_once() -> void:
	const REACH_M: float = 100.0
	await _fly(5)
	assert_false(motion.sweeping or motion.spare_now or motion.steadied, "a carrier at rest")
	body.angular_velocity = Vector3.UP * 0.01  # a hundredth of a turn's rate a tick: 0.6 rad/s2
	await _fly(1)
	assert_eq([motion.swinging, motion.sweeping, motion.spare_now], [false, true, true], "about to swing")
	var told: int = 0
	for t: int in 60:
		body.angular_velocity = Vector3.UP * sqrt(HangarMotion.SWING_MPS2 / REACH_M) * 1.1
		await _fly(1)
		told += 1 if motion.spare_now else 0
	assert_between(told, 7, 11, "again and again, not every tick")
	body.angular_velocity = Vector3.ZERO
	told = 0
	for t: int in 60:
		await _fly(1)
		told += 1 if motion.steadied else 0
	assert_eq([told, motion.sweeping], [1, false], "steady again")


func test_a_long_hulls_slow_start_of_a_turn_is_foreseen_too() -> void:
	var cradles := CarrierCradles.new()
	cradles.names.append("bay_0")
	cradles.positions.append(Vector3(0.0, 0.0, -3000.0))
	cradles.bases.append(Basis.IDENTITY)
	cradles.approach_m.append(0.0)
	cradles.states.append(CarrierCradles.State.FREE)
	motion.setup(cradles)
	await _fly(5)
	body.angular_velocity = Vector3.UP * 0.004 * DT  # its mouth is pushed aside at 12 m/s2: a fighter there keeps up
	await _fly(1)
	assert_false(motion.sweeping, "a gentle correction")
	body.angular_velocity += Vector3.UP * deg_to_rad(1.0) * DT  # 52 m/s2 aside, though it turns at next to nothing yet
	await _fly(1)
	assert_eq([motion.swinging, motion.sweeping], [false, true])

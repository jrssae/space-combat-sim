extends GutTest
## The main menu's flight along Babylon 5: from astern of the reactor over the spine and round the bow to the docking bay, without a
## jerk, at a pace that suits a menu, and still under way when the picture goes.

const STEP_S: float = 0.1
const MAX_SPEED_MPS: float = 400.0
const MAX_TURN_DEG_S: float = 12.0


func test_it_runs_from_the_reactor_round_the_bow_to_the_docking_bay() -> void:
	var start: Transform3D = StationFlybyPath.pose(0.0)
	var end: Transform3D = StationFlybyPath.pose(StationFlybyPath.period() - 1e-3)
	assert_gt(start.origin.z, 10300.0, "aft of the reactor")
	assert_lt(start.basis.z.z * -1.0, -0.9, "looking fore along the station")
	assert_lt(end.origin.z, -9100.0, "ahead of the docking bay")
	assert_gt(end.basis.z.z * -1.0, 0.9, "looking aft into it")
	var legs: Array[String] = []
	var t: float = 0.0
	while t < StationFlybyPath.period():
		var leg: String = StationFlybyPath.leg(t)
		if legs.is_empty() or legs[-1] != leg:
			legs.append(leg)
		t += STEP_S
	assert_eq(legs, ["reactor", "spine", "flank", "bow"] as Array[String])


func test_it_flies_smoothly() -> void:
	var fastest: float = 0.0
	var turn: float = 0.0
	var jerk: float = 0.0
	var before: Transform3D = StationFlybyPath.pose(0.0)
	var velocity := Vector3.ZERO
	var t: float = STEP_S
	while t < StationFlybyPath.period():
		var now: Transform3D = StationFlybyPath.pose(t)
		var moved: Vector3 = (now.origin - before.origin) / STEP_S
		fastest = maxf(fastest, moved.length())
		jerk = maxf(jerk, (moved - velocity).length() / STEP_S)
		turn = maxf(turn, rad_to_deg((before.basis.get_rotation_quaternion()).angle_to(now.basis.get_rotation_quaternion())) / STEP_S)
		assert_true(now.basis.is_equal_approx(now.basis.orthonormalized()), "an upright picture at %.1f s" % t)
		before = now
		velocity = moved
		t += STEP_S
	gut.p("fastest %.0f m/s, turn %.1f deg/s, acceleration %.0f m/s2" % [fastest, turn, jerk])
	assert_lt(fastest, MAX_SPEED_MPS)
	assert_lt(turn, MAX_TURN_DEG_S)
	assert_lt(jerk, 120.0, "the speed never jumps")


func test_it_is_still_moving_when_the_picture_goes() -> void:
	var period: float = StationFlybyPath.period()
	var end: Transform3D = StationFlybyPath.pose(period)
	assert_gt(end.origin.distance_to(StationFlybyPath.pose(period - STEP_S).origin) / STEP_S, 30.0, "no stop before the fade is over")
	assert_true(StationFlybyPath.pose(period + 5.0).is_equal_approx(end), "past its end it has nowhere to go")

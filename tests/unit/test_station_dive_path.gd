extends GutTest
## The main menu's flight along Babylon 5 after the fourth season's titles: a dive from ahead of the bow, a skim along the spine
## that weaves from side to side, and out past the reactor, a little faster than the third season's flight, without a jerk, and
## with a cut back to the start that lands on a clearly different angle.

const STEP_S: float = 0.1
const MAX_SPEED_MPS: float = 400.0
const MAX_TURN_DEG_S: float = 12.0


func test_it_dives_at_the_bow_and_leaves_past_the_reactor() -> void:
	var start: Transform3D = StationDivePath.pose(0.0)
	assert_lt(start.origin.z, -10300.0, "ahead of the bow")
	assert_gt(start.origin.y, 4000.0, "high above it")
	assert_lt(-start.basis.z.y, -0.5, "looking down")
	var end: Transform3D = StationDivePath.pose(StationDivePath.period() - 1e-3)
	assert_gt(end.origin.z, 10300.0, "past the reactor's end")
	assert_gt(-end.basis.z.z, 0.9, "and on into the open")
	var legs: Array[String] = []
	var t: float = 0.0
	while t < StationDivePath.period():
		var leg: String = StationDivePath.leg(t)
		if legs.is_empty() or legs[-1] != leg:
			legs.append(leg)
		t += STEP_S
	assert_eq(legs, ["dive", "bow", "spine", "fins", "truss", "reactor"] as Array[String])


func test_it_weaves_over_the_spine_and_banks() -> void:
	var sides: Array[int] = []
	var bank: float = 0.0
	var t: float = 0.0
	while t < StationDivePath.period():
		var now: Transform3D = StationDivePath.pose(t)
		if StationDivePath.leg(t) in ["bow", "spine", "fins", "truss"]:
			var side: int = signi(roundi(now.origin.x / 100.0))
			if side != 0 and (sides.is_empty() or sides[-1] != side):
				sides.append(side)
			if absf(now.basis.z.y) < 0.5:  # level enough for a bank to mean something
				bank = maxf(bank, absf(rad_to_deg(asin(now.basis.x.y))))
		t += STEP_S
	assert_eq(sides, [-1, 1, -1, 1] as Array[int], "from side to side")
	assert_between(bank, 15.0, 35.0, "degrees of bank")


func test_its_pace_against_the_third_seasons_flight() -> void:
	var ratio: float = StationDivePath.mean_speed() / StationFlybyPath.mean_speed()
	gut.p("mean %.0f m/s against %.0f m/s: %.2f times" % [StationDivePath.mean_speed(), StationFlybyPath.mean_speed(), ratio])
	assert_between(ratio, 1.2, 1.5, "twenty to fifty percent faster")
	assert_almost_eq(ratio, StationDivePath.PACE, 0.01)


func test_it_flies_smoothly() -> void:
	var fastest: float = 0.0
	var slowest: float = INF
	var turn: float = 0.0
	var jolt: float = 0.0
	var before: Transform3D = StationDivePath.pose(0.0)
	var velocity := Vector3.ZERO
	var t: float = STEP_S
	while t < StationDivePath.period():
		var now: Transform3D = StationDivePath.pose(t)
		var moved: Vector3 = (now.origin - before.origin) / STEP_S
		fastest = maxf(fastest, moved.length())
		slowest = minf(slowest, moved.length())
		if t > STEP_S:  # it is already flying when the picture comes up
			jolt = maxf(jolt, (moved - velocity).length() / STEP_S)
		turn = maxf(turn, rad_to_deg((before.basis.get_rotation_quaternion()).angle_to(now.basis.get_rotation_quaternion())) / STEP_S)
		before = now
		velocity = moved
		t += STEP_S
	gut.p("%.0f to %.0f m/s, turn %.1f deg/s, acceleration %.0f m/s2" % [slowest, fastest, turn, jolt])
	assert_lt(fastest, MAX_SPEED_MPS)
	assert_gt(slowest, 250.0, "it never stops")
	assert_lt(turn, MAX_TURN_DEG_S)
	assert_lt(jolt, 120.0, "the speed never jumps")


func test_the_cut_back_lands_on_a_new_angle() -> void:
	var end: Transform3D = StationDivePath.pose(StationDivePath.period() - 1e-3)
	var start: Transform3D = StationDivePath.pose(StationDivePath.period())
	assert_true(start.is_equal_approx(StationDivePath.pose(0.0)), "the flight repeats")
	assert_true(CutAngle.is_new(end, start, Vector3.ZERO), CutAngle.describe(end, start, Vector3.ZERO))
	assert_eq(StationDivePath.flight(StationDivePath.period() - 1e-3), 0)
	assert_eq(StationDivePath.flight(StationDivePath.period()), 1, "one cut a flight")

extends GutTest
## When the gate counts a departing ship it flies as lined up on its lane (`GateLineUp.lined_up_on_lane`). The states are a
## wingman's, traced on Godot 4.8 in the three gate jumps back to back: paced to cross the mouth late, so slower than the
## line-up speed, and coming in 16 degrees off the lane, it never passed `GateAutopilot.lined_up` and circled the last join
## point, 300 m out, until the hold ran out and it was left behind.
##
## The join clause is deliberately loose: at the join point beside its lane a ship latches at any sideways drift, and the
## run-in brakes the drift. That was chosen over a sideways-speed cap, which left fast unpaced ships circling the point; what
## guards the mouth instead is `GateLineUp.brakes_inside_mouth` (a latch only holds a ship that can still stop inside it),
## and the line-up crosses the lane no faster than `GateLineUp.mouth_brake_mps`.

const FORWARD: Vector3 = Vector3.BACK
const LANE := Vector2(-350.0, -46.8)
const A_MAIN: float = 23.0  # a Starfury's mains, m/s^2


func test_a_slow_angled_follower_at_the_last_join_point_counts_as_lined_up() -> void:
	var local := Vector3(-343.0, -47.0, -323.0)
	var velocity := Vector3(-14.2, 1.2, 49.0)
	assert_false(GateAutopilot.lined_up(local, velocity, Vector3(LANE.x, LANE.y, local.z + 1.0), FORWARD),
			"the run-in's own test never passes: 51 m/s, under the line-up speed")
	assert_true(GateLineUp.lined_up_on_lane(local, velocity, LANE), "at the join point beside its lane: lined up")


func test_hovering_at_the_join_point_still_counts() -> void:
	var local := Vector3(-368.0, -48.0, -262.0)
	assert_true(GateLineUp.lined_up_on_lane(local, Vector3(-11.1, -3.6, 8.4), LANE), "past the join point, nearly at rest")
	assert_true(GateLineUp.lined_up_on_lane(Vector3(-345.0, -44.0, -310.0), Vector3(15.2, 9.8, -41.9), LANE),
			"backing away from the mouth, still beside the lane")


func test_far_out_an_angled_follower_is_still_lined_up_first() -> void:
	# The same follower 770 m out, fast but 16 degrees off the lane: the line-up keeps flying it.
	assert_false(GateLineUp.lined_up_on_lane(Vector3(-214.0, -58.0, -771.0), Vector3(-36.2, 2.9, 127.8), LANE))


func test_at_the_join_point_but_off_its_lane_is_not_lined_up() -> void:
	var off: float = GateAutopilot.LINED_UP_RADIUS_M + 20.0
	assert_false(GateLineUp.lined_up_on_lane(Vector3(LANE.x + off, LANE.y, -320.0), Vector3(0.0, 0.0, 50.0), LANE))
	var short: float = -GateLineUp.JOIN_LAST_M - GateLineUp.JOIN_REACHED_M - 20.0
	assert_false(GateLineUp.lined_up_on_lane(Vector3(LANE.x, LANE.y, short), Vector3(0.0, 0.0, 50.0), LANE),
			"short of the join point: still the line-up's to fly")


func test_crossing_the_lane_sideways_at_the_join_point_is_lined_up() -> void:
	var local := Vector3(LANE.x + 140.0, LANE.y, -340.0)
	assert_true(GateLineUp.lined_up_on_lane(local, Vector3(-240.0, 0.0, 10.0), LANE), "a civilian at line-up speed, all of it sideways")
	assert_true(GateLineUp.lined_up_on_lane(local, Vector3(-50.0, 0.0, 10.0), LANE), "slow, drifting sideways at 50 m/s")


func test_near_the_mouth_off_its_lane_is_not_lined_up() -> void:
	# The line-up backs such a ship out to the join point; counting it lined up would run it in off the mouth.
	assert_false(GateLineUp.lined_up_on_lane(Vector3(LANE.x + 140.0, LANE.y, -5.0), Vector3(0.0, 0.0, 30.0), LANE))
	assert_false(GateLineUp.lined_up_on_lane(Vector3(LANE.x + 140.0, LANE.y, -120.0), Vector3(0.0, 0.0, 30.0), LANE))


func test_a_late_follower_reaching_the_join_point_fast_and_angled_counts() -> void:
	# 90 m/s, 17 degrees off the axis (26 m/s sideways): past the line-up's angle. It would circle the point.
	var angle: float = deg_to_rad(17.0)
	var local := Vector3(LANE.x + 60.0, LANE.y, -310.0)
	var velocity := Vector3(-sin(angle), 0.0, cos(angle)) * 90.0
	assert_false(GateAutopilot.lined_up(local, velocity, Vector3(LANE.x, LANE.y, local.z + 1.0), FORWARD), "17 degrees: past 15")
	assert_true(GateLineUp.lined_up_on_lane(local, velocity, LANE))


func test_fast_and_angled_at_the_join_point_is_lined_up() -> void:
	var angle: float = deg_to_rad(17.0)
	var velocity := Vector3(-sin(angle), 0.0, cos(angle)) * 200.0  # 58 m/s sideways
	assert_true(GateLineUp.lined_up_on_lane(Vector3(LANE.x + 60.0, LANE.y, -310.0), velocity, LANE))


func test_a_fast_ship_on_its_lane_is_lined_up_anywhere() -> void:
	assert_true(GateLineUp.lined_up_on_lane(Vector3(LANE.x, LANE.y, -1500.0), Vector3(0.0, 0.0, 120.0), LANE))


# The gate's mouth as the shipped hardpoints give it: 1198 m half width, 754 m half height.
func _mouth() -> VortexFit:
	return VortexFit.for_gate({"vortex": {"semi_axes_m": [1198.0, 754.0]}})


# A hull with mains of `a_main` that turns at `rate` rad/s about pitch and yaw, its RCS and retros pushing `a_side` m/s^2.
func _cap(a_main: float = A_MAIN, rate: float = 3.0, a_side: float = 5.0) -> ShipCapability:
	var cap := ShipCapability.new()
	cap.a_main = a_main
	cap.rate_max_rad = Vector3(rate, rate, rate)
	cap.a_rcs = Vector2(a_side, a_side)
	cap.a_retro = a_side
	return cap


func test_a_drift_that_brakes_inside_the_mouth_may_latch() -> void:
	var mouth: VortexFit = _mouth()
	assert_true(GateLineUp.brakes_inside_mouth(mouth, Vector3(140.0, 0.0, -300.0), Vector3.ZERO, _cap()), "at rest")
	# 180 m/s outward along the wide axis: about 180 m turning, 670 m braking, stops near x = 980.
	assert_true(GateLineUp.brakes_inside_mouth(mouth, Vector3(140.0, 0.0, -300.0), Vector3(180.0, 0.0, 60.0), _cap()))


func test_a_drift_that_carries_past_the_mouth_does_not() -> void:
	var mouth: VortexFit = _mouth()
	assert_false(GateLineUp.brakes_inside_mouth(mouth, Vector3(140.0, 0.0, -340.0), Vector3(-240.0, 0.0, 10.0), _cap()),
			"240 m/s across: about 1500 m to stop, past the far side")
	assert_false(GateLineUp.brakes_inside_mouth(mouth, Vector3(0.0, 140.0, -300.0), Vector3(0.0, 160.0, 0.0), _cap()),
			"160 m/s up the short axis")
	assert_false(GateLineUp.brakes_inside_mouth(mouth, Vector3(0.0, 800.0, -300.0), Vector3.ZERO, _cap()), "already outside")


func test_a_slow_turner_needs_longer_to_start_braking() -> void:
	assert_eq(GateLineUp.reaction_s(_cap()), GateLineUp.BRAKE_REACTION_MIN_S, "a fighter: the floor")
	assert_almost_eq(GateLineUp.reaction_s(_cap(A_MAIN, 0.2)), PI / 2.0 / 0.2, 1e-4, "a quarter turn at 0.2 rad/s")
	var drift := Vector3(0.0, 60.0, 0.0)
	var at := Vector3(0.0, 140.0, -300.0)
	assert_true(GateLineUp.brakes_inside_mouth(_mouth(), at, drift, _cap(4.0, 3.0, 0.5)),
			"60 m/s up, mains 4 m/s^2, turning briskly")
	assert_false(GateLineUp.brakes_inside_mouth(_mouth(), at, drift, _cap(4.0, 0.2, 0.5)), "the same, turning slowly")


func test_a_slow_turner_brakes_on_its_thrusters_while_it_turns() -> void:
	var saturn := _cap(1.6, 0.02, 1.0)  # a quarter turn takes over a minute
	assert_almost_eq(GateLineUp.stop_m(10.0, saturn), 50.0, 1e-3, "slow enough to stop before the turn is done")
	assert_gt(GateLineUp.stop_m(100.0, saturn), 100.0 * 100.0 / (2.0 * 1.6), "faster: farther than its mains alone, it turns first")
	for v: float in [5.0, 50.0, 78.0, 120.0]:
		for cap: ShipCapability in [saturn, _cap(), _cap(4.0, 0.2, 0.5)]:
			assert_almost_eq(GateLineUp.stop_speed_mps(GateLineUp.stop_m(v, cap), cap), v, 1e-2, "the inverse at %.0f m/s" % v)
	assert_true(GateLineUp.brakes_inside_mouth(_mouth(), Vector3(140.0, 0.0, -300.0), Vector3(10.0, 0.0, 5.0), saturn),
			"a Saturn drifting 10 m/s across at the join point stops well inside")


func test_the_line_up_crosses_the_lane_no_faster_than_the_mouth_can_take() -> void:
	var mouth: VortexFit = _mouth()
	var cap: float = GateLineUp.mouth_brake_mps(mouth, Vector2.ZERO, _cap())
	assert_almost_eq(cap, 150.0, 2.0, "a Starfury on the axis lane")
	# At the edge of the lined-up radius, drifting outward across the short axis at the cap, it stops at the rim.
	var edge := Vector3(0.0, GateAutopilot.LINED_UP_RADIUS_M, -300.0)
	assert_true(GateLineUp.brakes_inside_mouth(mouth, edge, Vector3(0.0, cap * 0.99, 0.0), _cap()))
	assert_false(GateLineUp.brakes_inside_mouth(mouth, edge, Vector3(0.0, cap * 1.01, 0.0), _cap()))
	assert_lt(GateLineUp.mouth_brake_mps(mouth, Vector2(-350.0, -46.8), _cap()), cap, "an outer lane has less room")
	assert_gt(GateLineUp.mouth_brake_mps(mouth, Vector2.ZERO, _cap(A_MAIN * 2.0)), cap, "stronger mains cross faster")
	assert_lt(GateLineUp.mouth_brake_mps(mouth, Vector2.ZERO, _cap(2.0, 0.14, 0.3)), 50.0, "a slow freighter crosses slowly")
	assert_eq(GateLineUp.mouth_brake_mps(mouth, Vector2(0.0, 700.0), _cap()), 0.0, "no room left")


func test_the_arrival_bounds_the_speed_across_the_lane() -> void:
	var run_in: float = 250.0
	var across_cap: float = 76.0  # a Starfury on a formation lane at (350, 200)
	var at := Vector3(0.0, 0.0, -1500.0)
	assert_eq(GateLineUp.arrival_mps(at, Vector3(0.0, 0.0, -300.0), run_in, across_cap), run_in, "straight down the axis")
	assert_eq(GateLineUp.arrival_mps(at, Vector3(100.0, 0.0, -300.0), run_in, across_cap), run_in, "nearly along it")
	var side_on: float = GateLineUp.arrival_mps(Vector3(600.0, 0.0, -300.0), Vector3(0.0, 0.0, -300.0), run_in, across_cap)
	assert_almost_eq(side_on, across_cap, 1e-3, "side-on: the cap")
	var diagonal: float = GateLineUp.arrival_mps(Vector3(600.0, 0.0, -900.0), Vector3(0.0, 0.0, -300.0), run_in, across_cap)
	assert_almost_eq(diagonal * sin(PI / 4.0), across_cap, 1e-3, "45 degrees: the sideways share at the cap")
	var paced: float = GateLineUp.arrival_mps(Vector3(600.0, 0.0, -900.0), Vector3(0.0, 0.0, -300.0), 400.0, across_cap)
	assert_almost_eq(paced, diagonal, 1e-3, "a paced 400 m/s no faster across")
	assert_eq(GateLineUp.arrival_mps(Vector3(600.0, 0.0, -300.0), Vector3(0.0, 0.0, -300.0), run_in, 0.0), 0.0,
			"no room: it arrives at rest, no floor")


func test_a_latch_holds_only_while_the_drift_brakes_inside_the_mouth() -> void:
	var mouth: VortexFit = _mouth()
	var at := Vector3(140.0, 0.0, -310.0)
	assert_true(GateLineUp.latched(false, at, Vector3(180.0, 0.0, 60.0), Vector2.ZERO, mouth, _cap()), "at the window")
	assert_false(GateLineUp.latched(false, at, Vector3(-240.0, 0.0, 10.0), Vector2.ZERO, mouth, _cap()),
			"at the window, but too fast for the mouth")
	assert_false(GateLineUp.latched(true, Vector3(900.0, 0.0, -100.0), Vector3(200.0, 0.0, 100.0), Vector2.ZERO, mouth, _cap()),
			"a latched ship drifting out past the rim is let go to the line-up")
	assert_true(GateLineUp.latched(true, Vector3(300.0, 0.0, -100.0), Vector3(-20.0, 0.0, 100.0), Vector2.ZERO, mouth, _cap()),
			"latched, off the window: held")

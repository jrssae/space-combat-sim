extends GutTest
## The numbers of the way out of a jump vortex (`JumpPassageRules`): the speed out, how it is lost, and the hull too long for the
## time its drive has.


func test_a_ship_comes_out_at_the_exit_speed_and_a_hull_too_long_for_it_faster() -> void:
	assert_eq(JumpPassageRules.exit_mps(2000.0, INF), JumpPassageRules.EXIT_MPS, "a gate, no limit")
	assert_eq(JumpPassageRules.exit_mps(3000.0, 25.0), JumpPassageRules.EXIT_MPS, "a warship has time enough")
	var fast: float = JumpPassageRules.exit_mps(12500.0, 28.0)
	assert_gt(fast, JumpPassageRules.EXIT_MPS, "kilometers of hull")
	assert_almost_eq(12500.0 / fast, 28.0 - JumpPassageRules.SPARE_S, 0.01, "clear just before the drive gives out")


func test_normal_space_takes_the_speed_most_at_the_mouth_and_then_ever_less() -> void:
	var out := Vector3(0.0, 0.0, -1.0)
	var settle: Vector3 = out * JumpPassageRules.SETTLE_MPS
	var was: float = JumpPassageRules.EXIT_MPS
	assert_almost_eq(JumpPassageRules.leaving_velocity(out, settle, 0.0).length(), was, 0.01)
	var way: float = 0.0
	var lost: float = INF
	var tick: float = JumpPassageRules.SLOW_S / 180.0
	for k: int in 180:
		var now: float = JumpPassageRules.leaving_velocity(out, settle, (k + 1) * tick).length()
		assert_lte(now, was + 0.01, "it only slows")
		assert_lte(was - now, lost + 0.001, "never more than a moment before")
		lost = was - now
		way += 0.5 * (was + now) * tick
		if k % 30 == 0:
			assert_almost_eq(JumpPassageRules.slow_m(JumpPassageRules.SETTLE_MPS, (k + 1) * tick), way, 1.0, "as far as the rule says")
		was = now
	assert_lt(lost, 0.01, "it eases into its cruise")
	assert_almost_eq(was, JumpPassageRules.SETTLE_MPS, 0.01)
	assert_almost_eq(way, JumpPassageRules.slow_m(), 1.0)
	var half: float = JumpPassageRules.leaving_velocity(out, settle, 0.25 * JumpPassageRules.SLOW_S).length()
	assert_lt(half, 0.5 * (JumpPassageRules.EXIT_MPS + JumpPassageRules.SETTLE_MPS), "more than half of it in the first quarter of the time")
	assert_almost_eq(JumpPassageRules.leaving_velocity(out, settle, 0.0, 480.0).length(), 480.0, 0.01, "from the faster exit too")


func test_the_way_out_runs_on_from_the_funnel_into_the_slowing() -> void:
	assert_almost_eq(JumpPassageRules.way_m(2.0, 1200.0), 600.0, 0.01, "in the funnel at full speed")
	assert_almost_eq(JumpPassageRules.way_m(4.0, 1200.0), 1200.0, 0.01)
	assert_almost_eq(JumpPassageRules.way_m(JumpPassageRules.way_out_s(1190.0, 10.0), 1200.0), 1200.0 + JumpPassageRules.slow_m(), 0.01)

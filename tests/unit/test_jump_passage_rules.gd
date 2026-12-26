extends GutTest
## The numbers of the way out of a jump vortex (`JumpPassageRules`): the speed out, the braking after it, and the hull too long for the
## time its drive has.


func test_a_ship_comes_out_at_the_exit_speed_and_a_hull_too_long_for_it_faster() -> void:
	assert_eq(JumpPassageRules.exit_mps(2000.0, INF), JumpPassageRules.EXIT_MPS, "a gate, no limit")
	assert_eq(JumpPassageRules.exit_mps(3000.0, 25.0), JumpPassageRules.EXIT_MPS, "a warship has time enough")
	var fast: float = JumpPassageRules.exit_mps(12500.0, 28.0)
	assert_gt(fast, JumpPassageRules.EXIT_MPS, "kilometers of hull")
	assert_almost_eq(12500.0 / fast, 28.0 - JumpPassageRules.SPARE_S, 0.01, "clear just before the drive gives out")


func test_it_brakes_smoothly_to_its_settled_speed() -> void:
	var out := Vector3(0.0, 0.0, -1.0)
	var settle: Vector3 = out * JumpPassageRules.SETTLE_MPS
	var was: float = JumpPassageRules.EXIT_MPS
	assert_almost_eq(JumpPassageRules.leaving_velocity(out, settle, 0.0).length(), was, 0.01)
	var way: float = 0.0
	for k: int in 180:
		var now: float = JumpPassageRules.leaving_velocity(out, settle, (k + 1) * JumpPassageRules.BRAKE_S / 180.0).length()
		assert_lte(now, was + 0.01, "it only slows")
		assert_lt(was - now, 3.0, "with no jerk")
		way += 0.5 * (was + now) * JumpPassageRules.BRAKE_S / 180.0
		was = now
	assert_almost_eq(was, JumpPassageRules.SETTLE_MPS, 0.01)
	assert_almost_eq(way, JumpPassageRules.brake_m(), 1.0, "as far as the rule says")
	assert_almost_eq(JumpPassageRules.leaving_velocity(out, settle, 0.0, 480.0).length(), 480.0, 0.01, "from the faster exit too")

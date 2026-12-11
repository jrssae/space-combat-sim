extends GutTest
## When the gate counts a departing ship it flies as lined up on its lane (`Jumpgate.lined_up_on_lane`). The states are a
## wingman's, traced on Godot 4.8 in the three gate jumps back to back: paced to cross the mouth late, so slower than the
## line-up speed, and coming in 16 degrees off the lane, it never passed `GateAutopilot.lined_up` and circled the last join
## point, 300 m out, until the hold ran out and it was left behind.

const FORWARD: Vector3 = Vector3.BACK
const LANE := Vector2(-350.0, -46.8)


func test_a_slow_angled_follower_at_the_last_join_point_counts_as_lined_up() -> void:
	var local := Vector3(-343.0, -47.0, -323.0)
	var velocity := Vector3(-14.2, 1.2, 49.0)
	assert_false(GateAutopilot.lined_up(local, velocity, Vector3(LANE.x, LANE.y, local.z + 1.0), FORWARD),
			"the run-in's own test never passes: 51 m/s, under the line-up speed")
	assert_true(Jumpgate.lined_up_on_lane(local, velocity, LANE), "at the join point beside its lane: lined up")


func test_hovering_at_the_join_point_still_counts() -> void:
	var local := Vector3(-368.0, -48.0, -262.0)
	assert_true(Jumpgate.lined_up_on_lane(local, Vector3(-11.1, -3.6, 8.4), LANE), "past the join point, nearly at rest")
	assert_true(Jumpgate.lined_up_on_lane(Vector3(-345.0, -44.0, -310.0), Vector3(15.2, 9.8, -41.9), LANE),
			"backing away from the mouth, still beside the lane")


func test_far_out_an_angled_follower_is_still_lined_up_first() -> void:
	# The same follower 770 m out, fast but 16 degrees off the lane: the line-up keeps flying it.
	assert_false(Jumpgate.lined_up_on_lane(Vector3(-214.0, -58.0, -771.0), Vector3(-36.2, 2.9, 127.8), LANE))


func test_at_the_join_point_but_off_its_lane_is_not_lined_up() -> void:
	var off: float = GateAutopilot.LINED_UP_RADIUS_M + 20.0
	assert_false(Jumpgate.lined_up_on_lane(Vector3(LANE.x + off, LANE.y, -320.0), Vector3(0.0, 0.0, 50.0), LANE))
	var short: float = -Jumpgate.AI_JOIN_LAST_M - Jumpgate.AI_JOIN_REACHED_M - 20.0
	assert_false(Jumpgate.lined_up_on_lane(Vector3(LANE.x, LANE.y, short), Vector3(0.0, 0.0, 50.0), LANE),
			"short of the join point: still the line-up's to fly")


func test_crossing_the_lane_sideways_at_the_join_point_is_not_lined_up() -> void:
	var local := Vector3(LANE.x + 140.0, LANE.y, -340.0)
	assert_false(Jumpgate.lined_up_on_lane(local, Vector3(-240.0, 0.0, 10.0), LANE), "a civilian at line-up speed, all of it sideways")
	assert_false(Jumpgate.lined_up_on_lane(local, Vector3(-50.0, 0.0, 10.0), LANE), "slow, but drifting sideways too fast")


func test_near_the_mouth_off_its_lane_is_not_lined_up() -> void:
	# The line-up backs such a ship out to the join point; counting it lined up would run it in off the mouth.
	assert_false(Jumpgate.lined_up_on_lane(Vector3(LANE.x + 140.0, LANE.y, -5.0), Vector3(0.0, 0.0, 30.0), LANE))
	assert_false(Jumpgate.lined_up_on_lane(Vector3(LANE.x + 140.0, LANE.y, -120.0), Vector3(0.0, 0.0, 30.0), LANE))


func test_a_late_follower_reaching_the_join_point_fast_and_angled_counts() -> void:
	# 90 m/s, 17 degrees off the axis: past the line-up's angle, under its sideways cap (26 m/s). It would circle the point.
	var angle: float = deg_to_rad(17.0)
	var local := Vector3(LANE.x + 60.0, LANE.y, -310.0)
	var velocity := Vector3(-sin(angle), 0.0, cos(angle)) * 90.0
	assert_false(GateAutopilot.lined_up(local, velocity, Vector3(LANE.x, LANE.y, local.z + 1.0), FORWARD), "17 degrees: past 15")
	assert_true(Jumpgate.lined_up_on_lane(local, velocity, LANE))


func test_fast_at_the_join_point_but_sideways_past_the_cap_is_not_lined_up() -> void:
	var angle: float = deg_to_rad(17.0)
	var velocity := Vector3(-sin(angle), 0.0, cos(angle)) * 200.0  # 58 m/s sideways
	assert_false(Jumpgate.lined_up_on_lane(Vector3(LANE.x + 60.0, LANE.y, -310.0), velocity, LANE))


func test_a_fast_ship_on_its_lane_is_lined_up_anywhere() -> void:
	assert_true(Jumpgate.lined_up_on_lane(Vector3(LANE.x, LANE.y, -1500.0), Vector3(0.0, 0.0, 120.0), LANE))

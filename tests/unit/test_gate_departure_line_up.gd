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
	assert_true(Jumpgate.lined_up_on_lane(local, velocity, LANE, FORWARD), "at the join point beside its lane: lined up")


func test_hovering_at_the_join_point_still_counts() -> void:
	var local := Vector3(-368.0, -48.0, -262.0)
	assert_true(Jumpgate.lined_up_on_lane(local, Vector3(-11.1, -3.6, 8.4), LANE, FORWARD), "past the join point, nearly at rest")
	assert_true(Jumpgate.lined_up_on_lane(Vector3(-345.0, -44.0, -310.0), Vector3(15.2, 9.8, -41.9), LANE, FORWARD),
			"backing away from the mouth, still beside the lane")


func test_far_out_an_angled_follower_is_still_lined_up_first() -> void:
	# The same follower 770 m out, fast but 16 degrees off the lane: the line-up keeps flying it.
	assert_false(Jumpgate.lined_up_on_lane(Vector3(-214.0, -58.0, -771.0), Vector3(-36.2, 2.9, 127.8), LANE, FORWARD))


func test_at_the_join_point_but_off_its_lane_is_not_lined_up() -> void:
	var off: float = GateAutopilot.LINED_UP_RADIUS_M + 20.0
	assert_false(Jumpgate.lined_up_on_lane(Vector3(LANE.x + off, LANE.y, -320.0), Vector3(0.0, 0.0, 50.0), LANE, FORWARD))
	var short: float = -Jumpgate.AI_JOIN_LAST_M - Jumpgate.AI_JOIN_REACHED_M - 20.0
	assert_false(Jumpgate.lined_up_on_lane(Vector3(LANE.x, LANE.y, short), Vector3(0.0, 0.0, 50.0), LANE, FORWARD),
			"short of the join point: still the line-up's to fly")


func test_a_fast_ship_on_its_lane_is_lined_up_anywhere() -> void:
	assert_true(Jumpgate.lined_up_on_lane(Vector3(LANE.x, LANE.y, -1500.0), Vector3(0.0, 0.0, 120.0), LANE, FORWARD))

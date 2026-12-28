extends GutTest
## When the gate counts a departing ship it flies as lined up on its lane (`GateLineUp.lined_up_on_lane`). The states are a
## wingman's, traced on Godot 4.8 in the three gate jumps back to back: paced to cross the mouth late, so slower than the
## line-up speed, and coming in 16 degrees off the lane, it never passed `GateAutopilot.lined_up` and circled the last join
## point, 300 m out, until the hold ran out and it was left behind.
##
## The join clause is deliberately loose: at the join point beside its lane a ship latches at any sideways drift, and the
## run-in brakes the drift. That was chosen over a sideways-speed cap, which left fast unpaced ships circling the point; what
## guards the mouth instead is `GateLineUp.brakes_inside_mouth` (a latch only holds a ship that can still stop inside it),
## and the line-up arrives across the lane no faster than `GateLineUp.mouth_brake_mps` (`arrival_mps`), so a ship the guard
## turns away is not one the line-up itself flew in too fast.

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
	# 60 m/s outward along the wide axis on 5 m/s^2 of RCS: 360 m braking, stops near x = 500.
	assert_true(GateLineUp.brakes_inside_mouth(mouth, Vector3(140.0, 0.0, -300.0), Vector3(60.0, 0.0, 60.0), _cap()))
	assert_false(GateLineUp.brakes_inside_mouth(mouth, Vector3(140.0, 0.0, -300.0), Vector3(180.0, 0.0, 60.0), _cap()),
			"180 m/s: 3 240 m on the RCS alone, past the rim")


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


func test_the_mouth_guard_brakes_the_drift_on_the_rcs_whatever_the_turn_rate() -> void:
	# The run-in holds the nose on the axis (Q14): the drift is braked on the RCS, never by turning the mains onto it.
	var drift := Vector3(0.0, 60.0, 0.0)
	var at := Vector3(0.0, 140.0, -300.0)
	assert_almost_eq(GateLineUp.side_stop_m(60.0, _cap(4.0, 3.0, 5.0)), 360.0, 1e-3)
	assert_true(GateLineUp.brakes_inside_mouth(_mouth(), at, drift, _cap(4.0, 3.0, 5.0)), "60 m/s up on 5 m/s^2 of RCS")
	assert_true(GateLineUp.brakes_inside_mouth(_mouth(), at, drift, _cap(4.0, 0.2, 5.0)), "the same, turning slowly")
	assert_false(GateLineUp.brakes_inside_mouth(_mouth(), at, drift, _cap(40.0, 3.0, 0.5)), "weak RCS: strong mains do not help")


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
	assert_almost_eq(cap, sqrt(2.0 * 5.0 * (754.0 - GateAutopilot.LINED_UP_RADIUS_M)), 0.1, "on the axis lane: its RCS over the room")
	# At the edge of the lined-up radius, drifting outward across the short axis at the cap, it stops at the rim.
	var edge := Vector3(0.0, GateAutopilot.LINED_UP_RADIUS_M, -300.0)
	assert_true(GateLineUp.brakes_inside_mouth(mouth, edge, Vector3(0.0, cap * 0.99, 0.0), _cap()))
	assert_false(GateLineUp.brakes_inside_mouth(mouth, edge, Vector3(0.0, cap * 1.01, 0.0), _cap()))
	assert_lt(GateLineUp.mouth_brake_mps(mouth, Vector2(-350.0, -46.8), _cap()), cap, "an outer lane has less room")
	assert_gt(GateLineUp.mouth_brake_mps(mouth, Vector2.ZERO, _cap(A_MAIN, 3.0, 10.0)), cap, "stronger RCS cross faster")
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
	assert_true(GateLineUp.latched(false, at, Vector3(60.0, 0.0, 60.0), Vector2.ZERO, mouth, _cap()), "at the window")
	assert_false(GateLineUp.latched(false, at, Vector3(-240.0, 0.0, 10.0), Vector2.ZERO, mouth, _cap()),
			"at the window, but too fast for the mouth")
	assert_false(GateLineUp.latched(true, Vector3(900.0, 0.0, -100.0), Vector3(200.0, 0.0, 100.0), Vector2.ZERO, mouth, _cap()),
			"a latched ship drifting out past the rim is let go to the line-up")
	assert_true(GateLineUp.latched(true, Vector3(300.0, 0.0, -100.0), Vector3(-20.0, 0.0, 100.0), Vector2.ZERO, mouth, _cap()),
			"latched, off the window: held")


func test_the_line_up_asks_no_more_across_than_the_lane_can_take() -> void:
	var mouth: VortexFit = _mouth()
	var cap: ShipCapability = _cap()
	var lane := Vector2(350.0, 200.0)
	var across_cap: float = GateLineUp.mouth_brake_mps(mouth, lane, cap)
	var join := Vector3(lane.x, lane.y, -GateLineUp.JOIN_LAST_M)
	for side: float in [2000.0, 600.0, 200.0, 20.0, 2.0]:
		var at := Vector3(lane.x + side, lane.y, -GateLineUp.JOIN_LAST_M)
		assert_eq(GateLineUp.line_up_target_of(at, lane), join, "side-on %.0f m: at its join point" % side)
		var v: Vector3 = GateLineUp.line_up_velocity(at, Vector3.ZERO, lane, Jumpgate.AI_RUN_IN_MPS, mouth, cap)
		assert_almost_eq(v.normalized().dot((join - at).normalized()), 1.0, 1e-4, "%.0f m: straight at it" % side)
		assert_lte(v.length(), across_cap + 1e-3, "%.0f m: no faster across than the mouth can take" % side)
		var braking: float = GateLineUp.stop_speed_mps(side, cap) * StoppingDistance.PLAN_MARGIN
		assert_lte(v.length(), braking + 1e-3, "%.0f m: no faster than it can still stop at the point" % side)
	assert_lt(GateLineUp.stop_speed_mps(20.0, cap) * StoppingDistance.PLAN_MARGIN, across_cap, "near it, stopping binds")
	assert_eq(GateLineUp.line_up_target_of(Vector3(lane.x, lane.y, -2000.0), lane), Vector3(lane.x, lane.y, -800.0),
			"far out: on the lane, its join distance ahead")


func test_a_slow_turner_approaches_no_faster_than_it_can_stop() -> void:
	var saturn := _cap(1.6, 0.02, 0.3)  # a Saturn 8 transport
	for at: Vector3 in [Vector3(1000.0, 0.0, -300.0), Vector3(160.0, 0.0, -1200.0)]:
		var to_join: float = at.distance_to(Vector3(0.0, 0.0, -GateLineUp.JOIN_LAST_M))
		var braking: float = GateLineUp.stop_speed_mps(to_join, saturn) * StoppingDistance.PLAN_MARGIN
		var target: Vector3 = GateLineUp.line_up_target_of(at, Vector2.ZERO)
		var arrive: float = GateLineUp.arrival_mps(at, target, Jumpgate.AI_RUN_IN_MPS,
				GateLineUp.mouth_brake_mps(_mouth(), Vector2.ZERO, saturn))
		assert_lt(braking, arrive, "%s: stopping binds" % at)
		var v: Vector3 = GateLineUp.line_up_velocity(at, Vector3.ZERO, Vector2.ZERO, Jumpgate.AI_RUN_IN_MPS, _mouth(), saturn)
		assert_lte(v.length(), braking + 1e-3, "%s: no faster than it can stop at the join" % at)
		assert_lte(GateLineUp.stop_m(v.length(), saturn), to_join, "%s: stops in the %.0f m left (%.1f m/s)" % [at, to_join,
				v.length()])
		assert_lt(v.length(), StoppingDistance.speed_for_mps(to_join, saturn.a_main), "%s: slower than mains only" % at)


func test_a_ship_already_heading_in_on_its_lane_keeps_the_run_in_speed() -> void:
	var at := Vector3(10.0, 0.0, -500.0)
	var heading_in: Vector3 = GateLineUp.line_up_velocity(at, Vector3(0.0, 0.0, 200.0), Vector2.ZERO,
			Jumpgate.AI_RUN_IN_MPS, _mouth(), _cap())
	assert_almost_eq(heading_in.length(), Jumpgate.AI_RUN_IN_MPS, 1e-3, "flows on through at the run-in's speed")
	var from_rest: Vector3 = GateLineUp.line_up_velocity(at, Vector3.ZERO, Vector2.ZERO, Jumpgate.AI_RUN_IN_MPS, _mouth(),
			_cap())
	assert_lt(from_rest.length(), Jumpgate.AI_RUN_IN_MPS, "from rest it comes to the point")


func test_the_command_on_a_turned_gate_flies_the_world_space_line_up() -> void:
	# The gate turned a quarter turn about +Y: its axis (+Z) points along world +X. A ship on its lane 2 km out, heading in at
	# 200 m/s (world +X), is asked for the run-in's 250 m/s along that axis: world (250, 0, 0).
	var gate := Transform3D(Basis(Vector3.UP, PI / 2.0), Vector3(5000.0, 0.0, -2000.0))
	var local := Vector3(0.0, 0.0, -2000.0)
	var world_velocity := Vector3(200.0, 0.0, 0.0)
	var cap: ShipCapability = _cap()
	var got: Vector3 = GateLineUp.command_velocity(gate, local, world_velocity, Vector2.ZERO, Jumpgate.AI_RUN_IN_MPS, _mouth(),
			cap)
	assert_almost_eq(got.distance_to(Vector3(Jumpgate.AI_RUN_IN_MPS, 0.0, 0.0)), 0.0, 1e-3, "world +X at the run-in (%s)" % got)
	var command: FlightCommand = GateLineUp.command(gate, local, world_velocity, Basis.IDENTITY, Vector2.ZERO,
			Jumpgate.AI_RUN_IN_MPS, _mouth(), cap)
	var by_hand: FlightCommand = GateAutopilot.fly_at(world_velocity, got, Basis.IDENTITY, cap, true)
	assert_eq([command.main_left, command.retro_left, command.strafe, command.rot],
			[by_hand.main_left, by_hand.retro_left, by_hand.strafe, by_hand.rot], "it flies at that velocity")


func test_a_course_that_passes_the_join_point_too_wide_is_not_flowing_in() -> void:
	# 900 m out, 155 m beside the lane, heading straight in at 250 m/s: it would pass the last join point 155 m off, too wide
	# to latch, so it stops at the point (it needs 1 552 m to stop and has 620 m).
	var at := Vector3(155.0, 0.0, -900.0)
	var heading_in := Vector3(0.0, 0.0, 250.0)
	assert_false(GateLineUp.flows_in(at, heading_in, Vector2.ZERO, _mouth()), "too wide at the join point")
	var to_join: float = at.distance_to(Vector3(0.0, 0.0, -GateLineUp.JOIN_LAST_M))
	var braking: float = GateLineUp.stop_speed_mps(to_join, _cap()) * StoppingDistance.PLAN_MARGIN
	var v: Vector3 = GateLineUp.line_up_velocity(at, heading_in, Vector2.ZERO, Jumpgate.AI_RUN_IN_MPS, _mouth(), _cap())
	assert_lte(v.length(), braking + 1e-3, "no faster than it can stop at the point (%.1f m/s)" % v.length())
	# Converging on the lane from far out (a Skylark down the route), it passes the point near the lane: it flows in.
	assert_true(GateLineUp.flows_in(Vector3(592.0, 0.0, -3000.0), Vector3(-22.0, 0.0, 117.0), Vector2.ZERO, _mouth()),
			"converging: flows in")


func test_behind_the_plane_it_goes_out_past_the_arms_before_turning_for_the_front() -> void:
	var on_axis: Vector3 = GateLineUp.line_up_target_of(Vector3(0.0, 0.0, 50.0), Vector2.ZERO)
	assert_almost_eq(Vector2(on_axis.x, on_axis.y).length(), GateAutopilot.DETOUR_RADIUS_M, 1e-3, "out to the detour radius")
	assert_almost_eq(on_axis.z, 50.0, 1e-3, "first sideways, still behind the plane")
	var out := Vector3(1500.0 * cos(PI / 4.0), 1500.0 * sin(PI / 4.0), 50.0)
	var round_m: Vector3 = GateLineUp.line_up_target_of(out, Vector2.ZERO)
	assert_almost_eq(round_m.z, -GateLineUp.JOIN_LAST_M, 1e-3, "past the arms: forward to the front")
	assert_almost_eq(Vector2(round_m.x, round_m.y).angle(), PI / 4.0, 1e-4, "out there, on its diagonal")


func test_a_ship_heading_into_the_mouth_on_its_lane_latches_as_it_is() -> void:
	# A Saturn 8 down the departure route: 664 m off its lane, 3.4 km out, closing on it at 18.5 m/s along a 118 m/s run in.
	var at := Vector3(664.0, 0.0, -3416.0)
	var v := Vector3(-18.5, 0.0, 118.5)
	assert_true(GateLineUp.heads_into_mouth(at, v, Vector2.ZERO, _mouth()), "meets the plane 131 m from its lane")
	assert_false(GateLineUp.heads_into_mouth(at, v, Vector2(-300.0, 0.0), _mouth()), "too wide of an outer lane")
	assert_false(GateLineUp.heads_into_mouth(at, Vector3(-60.0, 0.0, 118.5), Vector2.ZERO, _mouth()), "more than 15 degrees off")
	assert_false(GateLineUp.heads_into_mouth(Vector3(664.0, 0.0, 50.0), v, Vector2.ZERO, _mouth()), "behind the plane")
	assert_true(GateLineUp.latched(false, at, v, Vector2.ZERO, _mouth(), _cap(4.0, 3.0, 5.0)), "it latches far out")


func test_a_ship_that_cannot_stop_short_of_the_mouth_it_flies_into_latches_off_its_lane() -> void:
	# A Saturn 4 tanker 290 m aside and drifting on across: it meets the plane 880 m out, inside the mouth.
	var at := Vector3(-290.0, 0.0, -3728.0)
	var v := Vector3(-18.0, 0.0, 116.0)
	var tanker := _cap(2.0, 0.136, 0.33)
	assert_false(GateLineUp.heads_into_mouth(at, v, Vector2.ZERO, _mouth()), "far off its lane")
	assert_true(GateLineUp.latched(false, at, v, Vector2.ZERO, _mouth(), tanker), "it goes through whatever it does: nose on the axis")
	assert_false(GateLineUp.latched(false, at, v, Vector2.ZERO, _mouth(), _cap()), "a fighter there stops and lines up")
	assert_false(GateLineUp.latched(false, at, Vector3(-30.0, 0.0, 116.0), Vector2.ZERO, _mouth(), tanker), "its course passes the mouth")
	assert_false(GateLineUp.latched(false, at, v * 0.1, Vector2.ZERO, _mouth(), tanker), "slow enough to stop: it lines up")


func test_a_ship_straightens_out_on_its_way_in_when_its_thrusters_have_the_time() -> void:
	var tanker := _cap(1.04, 0.0157, 0.17)
	var at := Vector3(816.0, 0.0, -8786.0)
	assert_true(GateLineUp.straightens_out(at, Vector3(-17.0, 0.0, 66.0), tanker), "down the run at its own cruise")
	assert_false(GateLineUp.straightens_out(at, Vector3(-29.0, 0.0, 116.0), tanker), "at the others' cruise")
	assert_true(GateLineUp.straightens_out(at, Vector3(-29.0, 0.0, 116.0), _cap()), "a fighter at that one")


func test_a_hull_turns_in_onto_the_axis_no_faster_than_its_side_thrusters_take() -> void:
	# The run meets the gate's axis at 14 degrees: a quarter of the speed is across it.
	var tanker: float = TrafficPlaces.turn_in_mps(_cap(1.04, 0.0157, 0.17), 0.25, 6500.0)
	assert_almost_eq(tanker, 66.5, 0.1, "a Saturn 8 tanker")
	var across: float = 0.25 * tanker
	assert_almost_eq(across / 0.17 * tanker, 6500.0, 1.0, "its way across is off by the end of the room")
	assert_gt(TrafficPlaces.turn_in_mps(_cap(5.0, 0.72, 2.3), 0.25, 6500.0), TrafficPlaces.TRANSIT_CRUISE_MPS, "a Skylark is not held up")
	assert_gt(TrafficPlaces.turn_in_mps(_cap(1.04, 0.0157, 0.17), 0.0, 6500.0), TrafficPlaces.TRANSIT_CRUISE_MPS, "nor one with no turn to make")

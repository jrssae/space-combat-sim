extends GutTest
## The player's cargo visit as a state (M10-T101, Q127): its stages and work clock, where it counts as at the turning point and
## at the hold point, who backs straight in, and the back-in command (stern to the bay, turned before it moves, settling on the
## hold point, rolled upright). The clock is the pods' (M10-T101): it waits while a fight holds them up, never reads 0:00 before
## they are done, says when the fight that held them is over (Q131), and a visit they never finish is overdue in the end.

const HOLD := Vector3(0.0, 339.0, -4700.0)
const TOWARD := Vector3(0.0, 0.0, 1.0)  # into the bay


func _capability() -> ShipCapability:
	var c := ShipCapability.new()
	c.a_main = 0.5
	c.a_retro = 0.25
	c.a_rcs = Vector2(0.2, 0.2)
	c.rate_max_rad = Vector3(0.3, 0.3, 0.3)
	return c


func test_the_stages_and_the_work_clock() -> void:
	var v := CargoVisit.new(true, 300.0)
	assert_eq(v.state, CargoVisit.State.APPROACH)
	assert_true(v.is_active() and v.is_flying())
	v.advance(10.0)
	assert_eq([v.worked_s, v.progress(), v.seconds_left()], [0.0, 0.0, 300.0], "no work while flying")
	v.enter(CargoVisit.State.WORK)
	assert_false(v.is_flying())
	v.advance(150.0)
	assert_almost_eq(v.progress(), 0.5, 1e-6)
	assert_almost_eq(v.seconds_left(), 150.0, 1e-6)
	v.advance(200.0)
	assert_true(v.timed_out())
	assert_almost_eq(v.progress(), 0.99, 1e-6, "short of full until the pods are really done")
	assert_eq(v.seconds_left(), CargoVisit.LAST_S, "and never 0:00 before then")
	v.enter(CargoVisit.State.DONE)
	assert_eq([v.progress(), v.seconds_left(), v.is_active()], [1.0, 0.0, false])
	assert_eq(v.total_s, 360.0)


func test_the_clock_waits_while_a_fight_holds_the_pods_up_and_a_hung_visit_is_overdue() -> void:
	var v := CargoVisit.new(true, 300.0)
	v.enter(CargoVisit.State.WORK)
	v.advance(100.0)
	v.held = true
	v.raided = true
	v.advance(90.0)
	assert_almost_eq(v.seconds_left(), 200.0, 1e-6, "held up: the clock waits")
	assert_string_contains(v.describe(), "held up")
	assert_string_contains(CargoBayHost.status_text(v), "HELD UP, 3:20 LEFT")
	v.raided = false
	v.advance(CargoVisit.ALL_CLEAR_S + 1.0)
	assert_almost_eq(v.seconds_left(), 200.0, 1e-6, "raiders gone, the pods regaining ground: still waiting")
	assert_false(CargoBayHost.status_text(v).contains("HELD UP"), "but the HUD no longer says held up (Q134)")
	v.held = false
	v.advance(50.0)
	assert_almost_eq(v.seconds_left(), 150.0, 1e-6, "and runs on after it")
	assert_false(v.overdue())
	v.advance(v.work_s + CargoVisit.LATE_S - v.state_s - 1.0)
	assert_false(v.overdue(), "late, still waiting for the pods")
	v.advance(1.0)
	assert_true(v.overdue(), "%.0f s past its time: it ends without them" % CargoVisit.LATE_S)


func test_when_the_raid_is_over_the_hud_says_the_pods_resume() -> void:
	var v := CargoVisit.new(false, 300.0)
	v.enter(CargoVisit.State.WORK)
	v.advance(10.0)
	v.held = true
	v.advance(5.0)
	v.held = false
	assert_eq([v.all_clear_s, v.resumes], [0.0, 0], "never raided: no all clear")
	v.raided = true
	v.advance(30.0)
	assert_string_contains(CargoBayHost.status_text(v), "HELD UP")
	v.raided = false
	v.advance(0.1)
	assert_eq(v.resumes, 1, "the pods resume")
	assert_string_contains(CargoBayHost.status_text(v), "ALL CLEAR, PODS RESUMING", "and the HUD says so (Q131)")
	v.advance(CargoVisit.ALL_CLEAR_S)
	assert_eq(v.all_clear_s, 0.0)
	assert_string_contains(CargoBayHost.status_text(v), "UNLOADING", "then the work's line again")
	assert_almost_eq(v.seconds_left(), 300.0 - 10.0 - 30.0 - 0.1 - CargoVisit.ALL_CLEAR_S, 1e-6, "the clock ran on meanwhile")


func test_an_abort_ends_it_with_its_reason() -> void:
	var v := CargoVisit.new(false, 60.0)
	v.enter(CargoVisit.State.BACK_IN)
	v.abort("aborted by the pilot")
	assert_false(v.is_active())
	assert_eq(v.state_name(), "aborted")
	assert_string_contains(v.describe(), "unloading aborted (aborted by the pilot)")


func test_a_ship_on_the_lane_backs_straight_in() -> void:
	var short: float = DockingPlan.TURN_SHORT_M
	assert_true(CargoVisit.on_lane(HOLD, HOLD, TOWARD, short), "at the hold point")
	assert_true(CargoVisit.on_lane(HOLD - TOWARD * 300.0 + Vector3(40.0, 0.0, 0.0), HOLD, TOWARD, short), "near the line")
	assert_false(CargoVisit.on_lane(HOLD - TOWARD * 300.0 + Vector3(100.0, 0.0, 0.0), HOLD, TOWARD, short), "off it")
	assert_false(CargoVisit.on_lane(HOLD - TOWARD * (short + 100.0), HOLD, TOWARD, short), "beyond the turning point")
	assert_false(CargoVisit.on_lane(HOLD + TOWARD * 100.0, HOLD, TOWARD, short), "inside the bay's side of the hold point")


func test_the_turning_point_needs_the_ship_near_and_slow_the_hold_point_at_rest() -> void:
	var turn: Vector3 = HOLD - TOWARD * DockingPlan.TURN_SHORT_M
	assert_true(CargoVisit.at_turn(turn + Vector3(100.0, 0.0, 0.0), Vector3(0.0, 0.0, 5.0), turn))
	assert_false(CargoVisit.at_turn(turn, Vector3(0.0, 0.0, 15.0), turn), "too fast")
	assert_false(CargoVisit.at_turn(turn + Vector3(200.0, 0.0, 0.0), Vector3.ZERO, turn), "too far")
	var away: Vector3 = -TOWARD
	var up := Vector3.UP
	assert_true(CargoVisit.at_hold(HOLD + Vector3(0.0, 1.0, 0.0), Vector3(0.0, 0.0, 0.2), away, up, HOLD, away, up))
	assert_false(CargoVisit.at_hold(HOLD, Vector3.ZERO, TOWARD, up, HOLD, away, up), "nose to the bay")
	assert_false(CargoVisit.at_hold(HOLD, Vector3(0.0, 0.0, 1.0), away, up, HOLD, away, up), "still moving")
	# Rolled, its cargo slots are not where the pods' plan lays them (M10-T101: a block set beside its slot).
	assert_false(CargoVisit.at_hold(HOLD, Vector3.ZERO, away, Vector3.RIGHT, HOLD, away, up), "rolled on its side")


func test_back_in_turns_first_then_backs_toward_the_bay_and_settles() -> void:
	var cap: ShipCapability = _capability()
	var at: Vector3 = HOLD - TOWARD * 500.0
	# Nose toward the bay (as it arrives at the turning point): it turns, and asks for no speed along the lane yet.
	var nose_in := Basis.looking_at(TOWARD, Vector3.UP)
	var turning: FlightCommand = CargoVisit.back_in(at, Vector3.ZERO, nose_in, HOLD, TOWARD, Vector3.UP, 20.0, cap)
	assert_gt(turning.rot.length(), 0.1, "turning its stern to the bay")
	assert_eq([turning.main_left, turning.retro_left], [0.0, 0.0], "not moving yet")
	# Nose away from the bay: it backs toward the bay, so its retros push (stern first).
	var nose_out := Basis.looking_at(-TOWARD, Vector3.UP)
	var backing: FlightCommand = CargoVisit.back_in(at, Vector3.ZERO, nose_out, HOLD, TOWARD, Vector3.UP, 20.0, cap)
	assert_gt(backing.retro_left, 0.5, "backing in")
	# Off the lane's line it is pulled back onto it sideways, nose still away from the bay.
	var aside: FlightCommand = CargoVisit.back_in(at + Vector3(50.0, 0.0, 0.0), Vector3.ZERO, nose_out, HOLD, TOWARD, Vector3.UP,
			20.0, cap)
	assert_lt(aside.strafe.x, 0.0, "toward the lane")
	# Already sliding toward the line as fast as its side thrusters can stop it there, it brakes instead.
	var sliding: FlightCommand = CargoVisit.back_in(at + Vector3(10.0, 0.0, 0.0), Vector3(-8.0, 0.0, 0.0), nose_out, HOLD, TOWARD,
			Vector3.UP, 20.0, cap)
	assert_gt(sliding.strafe.x, 0.0, "braking the slide")
	# Past the hold point it comes back to it with its mains.
	var past: FlightCommand = CargoVisit.back_in(HOLD + TOWARD * 10.0, Vector3.ZERO, nose_out, HOLD, TOWARD, Vector3.UP, 20.0,
			cap)
	assert_gt(maxf(past.main_left, past.main_right), 0.0, "back onto the hold point")
	# On the point at rest it asks for nothing.
	var held: FlightCommand = CargoVisit.back_in(HOLD, Vector3.ZERO, nose_out, HOLD, TOWARD, Vector3.UP, 20.0, cap)
	assert_almost_eq(held.retro_left + held.main_left, 0.0, 1e-3, "held there")
	assert_almost_eq(held.rot.z, 0.0, 1e-6, "upright: no roll")
	# Rolled on its side, it rolls its top back up where the pods' plan expects the cargo.
	var rolled := Basis(-TOWARD, PI * 0.5) * nose_out
	var righting: FlightCommand = CargoVisit.back_in(HOLD, Vector3.ZERO, rolled, HOLD, TOWARD, Vector3.UP, 20.0, cap)
	assert_gt(absf(righting.rot.z), 0.5, "rolling upright")


func test_waiting_in_line_is_a_flying_stage_with_no_work() -> void:
	# Q138: next in line at the waiting spot, the autopilot holding the ship; the pods' clock has not started.
	var v := CargoVisit.new(false, 120.0)
	v.enter(CargoVisit.State.QUEUE)
	assert_eq(v.state_name(), "queue")
	assert_true(v.is_active() and v.is_flying())
	v.advance(60.0)
	assert_eq([v.worked_s, v.progress(), v.seconds_left()], [0.0, 0.0, 120.0], "no work while waiting")
	assert_false(v.timed_out() or v.overdue())
	v.abort("aborted by the pilot")
	assert_false(v.is_active())
	assert_string_contains(v.describe(), "aborted by the pilot")

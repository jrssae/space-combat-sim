extends GutTest
## How fast a fleet runs in on the enemy, and how its hulls slow down together: numbers only.

# `CapitalBrainSpec.helm_numbers`: gravitic, retros, main, retro, side x and y, rates (3), turn accelerations (3).
const HEAVY: Array[float] = [0, 1, 1.2, 0.6, 0.1, 0.1, 0.02, 0.02, 0.02, 0.002, 0.002, 0.002]
const QUICK: Array[float] = [0, 1, 1.5, 0.75, 0.1, 0.1, 0.35, 0.35, 0.35, 0.05, 0.05, 0.05]
const TURNER: Array[float] = [0, 2, 2.8, 0.28, 1.4, 1.4, 0.44, 0.44, 0.44, 0.36, 0.36, 0.36]


func _hulls(each: Array) -> Array[PackedFloat64Array]:
	var out: Array[PackedFloat64Array] = []
	for numbers: Array in each:
		out.append(PackedFloat64Array(numbers))
	return out


func test_the_speed_leaves_both_sides_room_to_slow_down() -> void:
	for each: Array in [[HEAVY], [QUICK, HEAVY], [TURNER, QUICK]]:
		var hulls: Array[PackedFloat64Array] = _hulls(each)
		var last: float = 0.0
		for room_m: float in [500.0, 4000.0, 11000.0, 21000.0]:
			var mps: float = FleetClosing.start_mps(hulls, room_m)
			assert_between(mps, FleetClosing.end_mps(), FleetClosing.MAX_MPS)
			assert_gte(mps, last, "the more room, the faster")
			assert_true(is_equal_approx(mps, FleetClosing.end_mps()) or 2.0 * FleetClosing.longest_brake_m(hulls, mps) < room_m,
					"%.0f m/s with %.0f m" % [mps, room_m])
			last = mps
	assert_eq(FleetClosing.start_mps(_hulls([HEAVY]), -3000.0), FleetClosing.end_mps(), "in range already")
	assert_lt(FleetClosing.start_mps(_hulls([QUICK, HEAVY]), 8000.0), FleetClosing.start_mps(_hulls([QUICK]), 8000.0), "the slowest sets it")


func test_a_hull_without_strong_retros_turns_about_and_needs_room_for_the_turn() -> void:
	var turner := PackedFloat64Array(TURNER)
	assert_true(FleetClosing.turns_about(turner))
	assert_false(FleetClosing.turns_about(PackedFloat64Array(HEAVY)))
	assert_between(FleetClosing.turn_s(turner), 5.0, 20.0)
	var no_turn: float = (6400.0 - pow(FleetClosing.end_mps(), 2.0)) / (2.0 * 2.8 * FleetClosing.THRUST_SHARE)
	assert_almost_eq(FleetClosing.brake_m(turner, 80.0) - no_turn, 80.0 * FleetClosing.turn_s(turner), 1.0)


# Both kinds of hull end the slowing down level with each other.
func test_the_hulls_of_a_fleet_slow_down_over_the_same_way() -> void:
	var closing := FleetClosing.new()
	closing.speed_mps = 80.0
	var hulls: Array[PackedFloat64Array] = _hulls([HEAVY, TURNER])
	var brake: float = FleetClosing.longest_brake_m(hulls, 80.0)
	var flown: Array[float] = [0.0, 0.0]
	var turner_mps: float = 80.0
	var turning_s: float = 0.0
	var t: float = 0.0
	while t < closing.brake_s(brake):
		flown[0] += 0.1 * closing.wanted_mps(hulls[0], brake, t)
		if closing.wanted_mps(hulls[1], brake, t) < 80.0:
			turning_s += 0.1
		if turning_s > FleetClosing.turn_s(hulls[1]):
			turner_mps = maxf(turner_mps - 0.1 * 2.8 * FleetClosing.THRUST_SHARE, FleetClosing.end_mps())
		flown[1] += 0.1 * turner_mps
		t += 0.1
	assert_almost_eq(flown[0], brake, 0.02 * brake)
	assert_gt(turning_s, 0.0)
	assert_eq(turner_mps, FleetClosing.end_mps())
	assert_lt(absf(flown[1] - flown[0]), 0.25 * brake, "about level: %s" % [flown])


func test_hulls_that_turn_about_wait_until_they_have_room_to_swing() -> void:
	assert_eq(FleetClosing.apart_s(Vector3(1200.0, 0.0, 0.0), Vector3(900.0, 0.0, 0.0), 1000.0, 100.0), 0.0)
	var t: float = FleetClosing.apart_s(Vector3(600.0, 0.0, 0.0), Vector3(1600.0, 0.0, 0.0), 1000.0, 120.0)
	assert_gte(600.0 + 1600.0 * (1.0 - pow(1.0 - t / 120.0, 2.0)), 1000.0)
	assert_between(t, 5.0, 40.0)
	assert_eq(FleetClosing.apart_s(Vector3(600.0, 0.0, 0.0), Vector3.ZERO, 1000.0, 120.0), 120.0, "never: once they are at their places")
	assert_lt(FleetClosing.start_mps(_hulls([TURNER]), 9000.0, 30.0), FleetClosing.start_mps(_hulls([TURNER]), 9000.0), "the wait costs speed")


func test_opening_out_waits_for_the_weakest_thrusters() -> void:
	var weak := PackedFloat64Array(QUICK)
	var strong := PackedFloat64Array(TURNER)
	var way := Vector3(1200.0, 0.0, 0.0)
	var over_s: float = FleetClosing.open_s(weak, way)
	assert_gt(over_s, FleetClosing.open_s(strong, way))
	assert_lte(2.0 * 1200.0 / over_s / over_s, 0.1, "it stops again with the side thrust it has")

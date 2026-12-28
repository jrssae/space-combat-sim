extends GutTest
## The mass driver's arithmetic (`MassDriverRules`, `MassDriverRock`): the run of its lamps, its flash, how long a rock flies, what counts as
## ahead of the bow, how a shot scatters, and where a rock is on its way.

const PLANET_M: float = 4.78e6
const TWO_FRAMES_S: float = 1.0 / 30.0


# `away_m` over the ground of a planet, straight above its middle, seen from there.
func _above(away_m: float) -> PackedFloat64Array:
	return PackedFloat64Array([0.0, 0.0, PLANET_M + away_m])


func test_the_run_turns_faster_and_faster_and_ends_with_all_lamps_lit() -> void:
	var turns: Array = CapitalData.table("mass_driver")["lamp_turns_s"]
	var sum: float = 0.0
	for i: int in turns.size():
		sum += float(turns[i])
		assert_almost_eq(MassDriverRules.turns_at(sum), float(i + 1), 1e-6)
		assert_true(i == 0 or float(turns[i]) < float(turns[i - 1]), "turn %d is faster than the one before" % i)
	assert_almost_eq(sum, MassDriverRules.rule("fires_s"), 1e-6, "the run ends as the rock leaves")
	for place: int in MassDriverRules.LAMPS:
		assert_eq(MassDriverRules.lamp_at(place, 0.0), 0.0, "dark at the trigger")
		for t: float in [3.7, 3.85, 4.0]:
			assert_almost_eq(MassDriverRules.lamp_at(place, t), 1.0, 1e-6, "all lit at %.2f s" % t)
	for t: float in [1.4, 2.0, 2.4, 3.0, 3.4]:
		var lit: int = 0
		for place: int in MassDriverRules.LAMPS:
			lit += int(MassDriverRules.lamp_at(place, t) > 0.5)
		assert_between(lit, 4, 5, "five of eight at most burn at %.1f s" % t)


func test_no_lamp_blinks_faster_than_the_eye_can_bear() -> void:
	for place: int in MassDriverRules.LAMPS:
		var rises := PackedFloat64Array()
		var was: float = 0.0
		for k: int in 400:
			var level: float = MassDriverRules.lamp_at(place, k * 0.01)
			if was <= 0.5 and level > 0.5:
				rises.append(k * 0.01)
			was = level
		for i: int in range(1, rises.size()):
			assert_gte(rises[i] - rises[i - 1], 0.4, "lamp %d comes on at most 2.5 times a second" % place)


func test_the_flash_is_full_in_a_twentieth_and_gone_within_a_second() -> void:
	assert_eq(MassDriverRules.flash_at(-0.01), 0.0)
	assert_almost_eq(MassDriverRules.flash_at(0.05), 1.0, 1e-6)
	assert_almost_eq(MassDriverRules.flash_at(0.2), 1.0, 1e-6)
	assert_almost_eq(MassDriverRules.flash_at(0.8), 0.0, 1e-6)
	assert_eq(MassDriverRules.flash_at(5.0), 0.0)


func test_a_rock_flies_as_long_as_the_plan_says() -> void:
	for each: Array in [[1.0e6, 26.0], [4.0e6, 51.0], [8.0e6, 73.0], [2.272e7, 123.0]]:
		assert_almost_eq(MassDriverRules.flight_s(each[0]), float(each[1]), 0.6, "%.0f km" % (float(each[0]) / 1000.0))
		assert_almost_eq(MassDriverRules.way_at(MassDriverRules.flight_s(each[0])) / float(each[0]), 1.0, 1e-9, "and it is there then")


func test_a_planet_is_ahead_a_degree_and_a_half_inside_its_rim() -> void:
	var from: PackedFloat64Array = _above(4.0e6)
	assert_almost_eq(MassDriverRules.meets(from, Vector3.FORWARD, PLANET_M), 4.0e6, 1.0)
	var half: float = rad_to_deg(asin(PLANET_M / (PLANET_M + 4.0e6)))
	assert_almost_eq(MassDriverRules.inside_deg(from, Vector3.FORWARD, PLANET_M), half, 1e-3)
	for off: float in [half - 2.0, half - 0.5, half + 0.5]:
		var bow: Vector3 = Vector3.FORWARD.rotated(Vector3.UP, deg_to_rad(off))
		assert_almost_eq(MassDriverRules.inside_deg(from, bow, PLANET_M), half - off, 0.01)
		assert_eq(MassDriverRules.meets(from, bow, PLANET_M) > 0.0, off < half, "%.1f deg off the middle" % off)
	assert_eq(MassDriverRules.meets(from, Vector3.BACK, PLANET_M), -1.0, "it lies behind")


func test_a_shot_goes_up_to_a_degree_off_and_two_ships_never_alike() -> void:
	var bow: Vector3 = Vector3(0.3, -0.2, -1.0).normalized()
	var inner: int = 0
	var sum := Vector3.ZERO
	for shot: int in 400:
		var way: Vector3 = MassDriverRules.scattered(bow, 7, "MARA", shot)
		var off: float = rad_to_deg(way.angle_to(bow))
		assert_between(off, 0.0, 1.001, "shot %d" % shot)
		inner += int(off < sqrt(0.5))
		sum += way
		assert_eq(way, MassDriverRules.scattered(bow, 7, "MARA", shot), "the same again")
	assert_between(inner, 160, 240, "evenly over the cone: half of them in its inner half")
	assert_lt(rad_to_deg(sum.normalized().angle_to(bow)), 0.1, "and to no side")
	var ours: Vector3 = MassDriverRules.scattered(bow, 7, "MARA", 0)
	for other: Vector3 in [MassDriverRules.scattered(bow, 7, "VALERIUS", 0), MassDriverRules.scattered(bow, 7, "MARA", 1), MassDriverRules.scattered(bow, 8, "MARA", 0)]:
		assert_gt(rad_to_deg(other.angle_to(ours)), 0.01, "another ship, shot or session lands elsewhere")


func test_a_friend_near_the_rocks_way_keeps_it_in_the_cradle() -> void:
	for each: Array in [[Vector3(0.0, 0.0, -5000.0), true], [Vector3(140.0, 0.0, -5000.0), true], [Vector3(160.0, 0.0, -5000.0), false],
			[Vector3(0.0, 0.0, -21000.0), false], [Vector3(0.0, 0.0, 900.0), false]]:
		assert_eq(MassDriverRules.in_the_way(Vector3.ZERO, Vector3.FORWARD, each[0], 50.0), each[1], str(each[0]))


func test_a_field_reaches_three_kilometers_past_its_box() -> void:
	var boxes: Array[Dictionary] = [{"place": Transform3D(Basis(Vector3.UP, 0.5 * PI), Vector3(1000.0, 0.0, 0.0)), "half": Vector3(4000.0, 500.0, 2000.0)}]
	for each: Array in [[Vector3(1000.0, 0.0, 0.0), true], [Vector3(5900.0, 0.0, 0.0), true], [Vector3(6100.0, 0.0, 0.0), false],
			[Vector3(1000.0, 0.0, 6900.0), true], [Vector3(1000.0, 0.0, 7100.0), false], [Vector3(1000.0, 3400.0, 0.0), true]]:
		assert_eq(MassDriverRules.in_field(each[0], boxes), each[1], str(each[0]))
	assert_false(MassDriverRules.in_field(Vector3.ZERO, []), "no field, no rock")


func test_a_rock_leaves_with_the_ship_and_lands_on_the_ground_it_was_thrown_at() -> void:
	var rock: MassDriverRock = autofree(MassDriverRock.new())
	var drift := PackedFloat64Array([90.0, -4000.0, 30.0])
	var way: Vector3 = Vector3.FORWARD.rotated(Vector3.UP, deg_to_rad(0.8))
	assert_true(rock.throw(_above(4.0e6), drift, Vector3.FORWARD, way, PLANET_M, 100.0))
	var start: PackedFloat64Array = rock.place_at(100.0)
	assert_almost_eq(start[2], PLANET_M + 4.0e6, 1e-6)
	var next: PackedFloat64Array = rock.place_at(100.0 + TWO_FRAMES_S)
	var speed := Vector3((next[0] - start[0]), (next[1] - start[1]), (next[2] - start[2])) / TWO_FRAMES_S
	assert_almost_eq(speed - Vector3(90.0, -4000.0, 30.0), way * 650.0, Vector3.ONE * 5.0, "the ship's own motion and the driver's push")
	var last: PackedFloat64Array = rock.place_at(100.0 + rock.flight_s)
	assert_almost_eq(sqrt(last[0] * last[0] + last[1] * last[1] + last[2] * last[2]), PLANET_M, 1.0, "on the ground")
	assert_true(rock.has_landed(100.0 + rock.flight_s))
	assert_false(rock.has_landed(99.9 + rock.flight_s))
	# From 4,000 km a degree is 70 km over the ground.
	assert_between(rock.off_m, 50000.0, 62000.0, "0.8 degrees off")
	assert_false(rock.throw(_above(4.0e6), drift, Vector3.BACK, Vector3.BACK, PLANET_M, 0.0), "a line into the void lands nowhere")


func test_hits_burn_twelve_seconds_and_the_oldest_gives_way() -> void:
	var hits := PlanetHits.new()
	for k: int in PlanetHits.MOST + 3:
		hits.strike(&"epsilon_iii", Vector3(1.0, 0.1 * k, 0.0), 10.0 + 0.1 * k)
	var burning: PackedVector4Array = hits.burning(&"epsilon_iii", 12.0)
	assert_eq(burning.size(), PlanetHits.MOST)
	assert_almost_eq(burning[0].w, 1.7, 1e-5, "the three oldest are gone")
	assert_almost_eq(Vector3(burning[0].x, burning[0].y, burning[0].z).length(), 1.0, 1e-5)
	assert_true(hits.burning(&"epsilon_iii", 24.0).is_empty(), "nothing is left after twelve seconds")
	assert_true(hits.burning(&"luna", 12.0).is_empty())
	assert_eq(hits.landed, PlanetHits.MOST + 3)

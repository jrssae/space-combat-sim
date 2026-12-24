extends GutTest
## BattleMix (M4-T07, Q19 and Q21): the load a `typical` mission and the grand multi-side battle put on the tick, per entity
## type, from the ship count and the hulls each side sends. The numbers are the milestone's table ("What the battle is"); every one is a profile parameter.


func _c(profile: StringName, n: int) -> Dictionary:
	return BattleMix.counts(BattleMix.profile(profile), n)


func test_typical_at_58_is_the_usual_mission() -> void:
	var c: Dictionary = _c(BattleMix.TYPICAL, 58)
	assert_eq(int(c["ships"]), 58)
	assert_eq(int(c["fighters"]), 50)
	assert_eq(int(c["capitals"]), 8, "under 10 capitals (Q21)")
	assert_eq([int(c["carriers"]), int(c["destroyers"]), int(c["cruisers"])], [2, 3, 3])
	assert_eq(c["by_hull"], {"ea_omega": 1, "raider_strike_carrier": 4, "ea_nova": 2, "ea_hyperion": 1}, "the sides in turn")
	assert_eq(int(c["turrets"]), 60, "the Omega 20, two Novas 14 each, the Hyperion 12; the strike carriers none")
	assert_eq(int(c["beams"]), 8, "the Omega 6, the Hyperion 2")
	assert_eq(int(c["interceptors"]), 16, "the Omega 6, two Novas 4 each, the Hyperion 2")
	assert_eq(int(c["mines"]), 100, "at least 100")
	assert_eq(int(c["asteroids"]), 1000)
	assert_eq(int(c["sides"]), 2)
	assert_eq(int(c["gravity_sources"]), 1)
	assert_eq(c["area_m"] as Vector3, Vector3(20000.0, 10000.0, 20000.0))


func test_the_grand_battle_at_100_500_and_1000() -> void:
	var expected: Dictionary = {
		100: {"capitals": 15, "fighters": 85, "classes": [3, 5, 7], "turrets": 114, "beams": 10, "interceptors": 14,
				"mines": 100},
		500: {"capitals": 75, "fighters": 425, "classes": [15, 25, 35], "turrets": 568, "beams": 42, "interceptors": 66,
				"mines": 500},
		1000: {"capitals": 150, "fighters": 850, "classes": [30, 50, 70], "turrets": 1136, "beams": 84, "interceptors": 132,
				"mines": 1000},
	}
	for n: int in expected:
		var want: Dictionary = expected[n]
		var c: Dictionary = _c(BattleMix.GRAND, n)
		assert_eq(int(c["ships"]), n)
		assert_eq(int(c["capitals"]), int(want["capitals"]), "%d: round(0.15 n) capitals" % n)
		assert_eq(int(c["fighters"]), int(want["fighters"]), "%d: the rest are fighters" % n)
		assert_eq([int(c["carriers"]), int(c["destroyers"]), int(c["cruisers"])], want["classes"], "%d: the classes" % n)
		for key: String in ["turrets", "beams", "interceptors", "mines"]:
			assert_eq(int(c[key]), int(want[key]), "%d: %s" % [n, key])
		assert_eq(int(c["sides"]), 4, "four sides, every pair hostile")
		assert_eq(int(c["asteroids"]), 1000)
	assert_eq(_c(BattleMix.GRAND, 500)["area_m"] as Vector3, Vector3(60000.0, 20000.0, 60000.0), "60 by 60 by 20 km at 500")
	var stretch: Vector3 = _c(BattleMix.GRAND, 1000)["area_m"]
	assert_almost_eq(stretch.x, 85000.0, 500.0, "about 85 km across at the 1 000 stretch")
	assert_eq(stretch.y, 20000.0, "the battle stays 20 km deep")


func test_counts_scale_with_n() -> void:
	var p: Dictionary = BattleMix.profile(BattleMix.GRAND)
	var last: Dictionary = BattleMix.counts(p, 10)
	for n: int in [25, 50, 100, 150, 200, 300, 400, 500, 1000]:
		var c: Dictionary = BattleMix.counts(p, n)
		assert_eq(int(c["fighters"]) + int(c["capitals"]), n, "%d: fighters and capitals make N" % n)
		assert_eq(int(c["carriers"]) + int(c["destroyers"]) + int(c["cruisers"]), int(c["capitals"]), "%d: every capital has a class" % n)
		for key: String in ["capitals", "fighters", "turrets", "interceptors", "beams", "mines"]:
			assert_gte(int(c[key]), int(last[key]), "%d: %s never falls as N grows" % [n, key])
		last = c


func test_every_number_is_a_parameter() -> void:
	var p: Dictionary = BattleMix.profile(BattleMix.GRAND)
	p["capital_share"] = 0.2  # the stretch's upper edge (Q21: 100 to 200 capitals at 1 000)
	var fleet: Dictionary = {"carrier": &"ea_omega", "destroyer": &"ea_nova", "cruiser": &"centauri_vorchan"}
	p["fleets"] = [fleet, fleet, fleet, fleet]
	p["mines_min"] = 0
	p["mines_per_ship"] = 0.5
	var c: Dictionary = BattleMix.counts(p, 1000)
	assert_eq(int(c["capitals"]), 200)
	assert_eq(int(c["fighters"]), 800)
	assert_eq(int(c["turrets"]), int(c["carriers"]) * 20 + int(c["destroyers"]) * 14 + int(c["cruisers"]) * 8,
			"each class its fleet's hull; the Vorchan's mine layer is no turret")
	assert_eq(int(c["mines"]), 500)
	assert_eq(int(BattleMix.counts(BattleMix.profile(BattleMix.GRAND), 1000)["capitals"]), 150, "a profile is a copy: the table is unchanged")


func test_no_ships_no_load_and_unknown_profiles_are_empty() -> void:
	var c: Dictionary = _c(BattleMix.GRAND, 0)
	assert_eq(int(c["ships"]), 0)
	assert_eq(int(c["turrets"]), 0)
	assert_eq(int(c["mines"]), 0, "no battle, no mines")
	assert_true(BattleMix.profile(&"parade").is_empty())
	assert_eq(BattleMix.counts({}, 50), {}, "an empty profile counts nothing")


func test_the_mix_prints_as_one_line() -> void:
	var line: String = BattleMix.describe(_c(BattleMix.TYPICAL, 58))
	for word: String in ["50 fighters", "8 capitals", "4 raider_strike_carrier", "60 turrets", "16 interceptors", "1000 asteroids", "2 sides"]:
		assert_true(line.contains(word), "'%s' in: %s" % [word, line])

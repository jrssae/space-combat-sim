extends GutTest
## The shot check's list of who fires what (`scripts/shot_roster.gd`): it comes from the game's data alone, so a new ship or weapon is
## photographed without anyone adding it anywhere.

const Roster := preload("res://scripts/shot_roster.gd")


func test_every_armed_hull_is_in_with_every_weapon_it_carries() -> void:
	var carriers: Dictionary = Roster.carriers()
	var missing: Dictionary = Roster.missing()
	for hull: StringName in ShipCatalog.data().ids():
		var loadout: Dictionary = CapitalData.hull_entry(String(hull))
		var named: Array = (loadout.get("weapons", {}) as Dictionary).keys() + (loadout.get("interceptors", {}) as Dictionary).keys()
		for weapon: String in named:
			var by: Array = carriers.get("%s@%s" % [weapon, hull], carriers.get(weapon, missing.get(weapon, [])))
			assert_has(by, String(hull), "%s's %s" % [hull, weapon])
	for weapon: String in StationGrid.TURRETS.values():
		assert_has(carriers.get(weapon, []), Roster.STATION, weapon)


func test_guns_missiles_beams_turrets_and_interceptors_are_all_found() -> void:
	assert_eq(Roster.weapons_of(&"raider_fighter"), PackedStringArray(["raider_plasma"]))
	for weapon: String in ["thunderbolt_guns", "ea_missile"]:
		assert_has(Roster.weapons_of(&"ea_thunderbolt"), weapon)
	for weapon: String in ["ea_sweep_beam", "ea_plasma_heavy", "ea_interceptor"]:
		assert_has(Roster.weapons_of(&"ea_omega"), weapon)
	assert_has(Roster.weapons_of(&"brakiri_bokmai"), "turret_light_brakiri", "a hauler's turrets")
	for weapon: String in ["saturn_bait_flank", "saturn_bait_pod_turret", "saturn_bait_interceptor"]:
		assert_has(Roster.weapons_of(&"saturn_4_bait"), weapon, "and each kind of a hull that has several")
	assert_true(Roster.weapons_of(&"ea_shuttle").is_empty(), "an unarmed craft fires nothing")


func test_the_two_ships_it_looks_from_can_be_flown_and_none_is_larger_or_smaller() -> void:
	var largest: StringName = Roster.largest_flown()
	var smallest: StringName = Roster.smallest_flown()
	for hull: StringName in FreeFlightShips.types():
		assert_gt(Roster.size_m(hull), 0.0, "%s has a size" % hull)
		assert_between(Roster.size_m(hull), Roster.size_m(smallest), Roster.size_m(largest), String(hull))
	assert_true(FreeFlightShips.has(largest) and FreeFlightShips.has(smallest))


func test_a_fighters_gun_is_fired_from_its_pilots_range_and_a_mounts_from_its_reach() -> void:
	var gun: WeaponSpec = WeaponSpec.of_weapon(&"raider_plasma")
	var tactics: RaiderTactics = load("res://assets/ai/raider_tactics.tres") as RaiderTactics
	assert_almost_eq(Roster.range_m(gun, &"raider_fighter"), tactics.fire_range_m, 0.1)
	var heavy: WeaponSpec = WeaponSpec.of_weapon(&"ea_plasma_heavy")
	assert_almost_eq(Roster.range_m(heavy, &"ea_omega"), heavy.turret_range_m, 0.1)

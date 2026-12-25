extends GutTest
## Fleets as data: every file of `data/fleets` is a fleet the scene can field, and a wrong one says what is wrong with it.


func _fleet(extra: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {"id": "x", "name": "X", "text": "A line.", "faction": "earth_alliance",
			"capitals": [{"type": "ea_omega", "offset": [0, 0, 0], "fighters": 4}],
			"wings": [{"type": "starfury_ally", "count": 4, "offset": [0, 600, 0]}]}
	out.merge(extra, true)
	return out


func _refused(extra: Dictionary, word: String) -> void:
	var got: Variant = FleetData.from_data(_fleet(extra))
	assert_true(got is String, "refused for %s" % word)
	assert_string_contains(str(got), word)


func test_every_fleet_file_loads_and_brings_a_warship() -> void:
	assert_gte(FleetData.ids().size(), 7)
	for id: StringName in FleetData.ids():
		var fleet: Variant = FleetData.load_fleet(id)
		assert_true(fleet is Dictionary, "%s: %s" % [id, fleet if fleet is String else "ok"])
		if fleet is Dictionary:
			assert_gt((fleet["capitals"] as Array).size(), 0, String(id))
			assert_lte(FleetData.craft_count(fleet), FleetData.MAX_CRAFT, String(id))
			assert_false(FleetData.roster(fleet).is_empty())


func test_the_factions_of_the_set_have_a_fleet_each() -> void:
	var seen: Dictionary = {}
	for id: StringName in FleetData.ids():
		seen[(FleetData.load_fleet(id) as Dictionary)["faction"]] = true
	for faction: StringName in [&"earth_alliance", &"renegades", &"centauri", &"raiders", &"brakiri", &"minbari"]:
		assert_true(seen.has(faction), String(faction))


func test_a_good_fleet_reads_as_written() -> void:
	var fleet: Dictionary = FleetData.from_data(_fleet())
	assert_eq(fleet["faction"], &"earth_alliance")
	assert_eq(fleet["capitals"][0], {"type": &"ea_omega", "offset": Vector3.ZERO, "fighters": 4})
	assert_eq(fleet["wings"][0], {"type": &"starfury_ally", "offset": Vector3(0, 600, 0), "count": 4})
	assert_eq(FleetData.craft_count(fleet), 8)
	assert_eq(FleetData.roster(fleet), "1 Omega, 8 Starfury")


func test_wrong_fleets_are_refused() -> void:
	_refused({"color": 1}, "color")
	_refused({"faction": "nobody"}, "nobody")
	_refused({"name": ""}, "name")
	_refused({"capitals": [{"type": "nothing"}]}, "nothing")
	_refused({"capitals": [{"type": "starfury_ally"}]}, "capital")
	_refused({"capitals": [{"type": "capital_test_cruiser"}]}, "not finished")
	_refused({"capitals": [{"type": "ea_omega", "fighters": 99}]}, "carries 32")
	_refused({"capitals": [{"type": "ea_omega", "fighters": 1.5}]}, "whole number")
	_refused({"capitals": [{"type": "ea_omega", "offset": "here"}]}, "offset")
	_refused({"wings": [{"type": "ea_omega", "count": 1}]}, "fighter or civilian")
	_refused({"wings": [{"type": "starfury_ally", "count": 0}]}, "count")
	_refused({"wings": [{"type": "starfury_ally", "count": 60, "offset": [0, 900, 0]}]}, "at most 48")
	_refused({"capitals": [], "wings": []}, "needs a ship")


func test_too_many_warships_are_refused() -> void:
	var many: Array = []
	for i: int in 9:
		many.append({"type": "ea_hyperion", "offset": [1000 * i, 0, 0], "fighters": 0})
	_refused({"capitals": many, "wings": []}, "at most 8")


func test_hulls_standing_in_each_other_are_refused() -> void:
	if FleetData.size_of(&"ea_omega") == Vector3.ZERO:
		pending("the Omega is not generated")
		return
	_refused({"capitals": [{"type": "ea_omega", "fighters": 0}, {"type": "ea_hyperion", "offset": [200, 0, 0], "fighters": 0}]}, "overlap")
	_refused({"wings": [{"type": "starfury_ally", "count": 4, "offset": [0, 0, 0]}]}, "overlap")


func test_a_strike_carriers_cradles_count_in_full() -> void:
	if FleetData.size_of(&"raider_strike_carrier") == Vector3.ZERO:
		pending("the strike carrier is not generated")
		return
	assert_eq(FleetData.carried(&"raider_strike_carrier"), 18)
	assert_eq(FleetData.carried(&"centauri_primus"), 0)
	_refused({"capitals": [{"type": "raider_strike_carrier", "fighters": 5}]}, "cradles")


func test_an_unknown_fleet_says_which_there_are() -> void:
	assert_string_contains(str(FleetData.load_fleet(&"armada")), "ea_line")


func test_a_menu_text_never_speaks_from_outside_the_setting() -> void:
	for id: StringName in FleetData.ids():
		var text: String = String((FleetData.load_fleet(id) as Dictionary)["text"]).to_lower()
		for word: String in ["season", "episode", "show", "series", "player", "game", "test", "tv"]:
			assert_false(text.split(" ").has(word), "%s says '%s'" % [id, word])

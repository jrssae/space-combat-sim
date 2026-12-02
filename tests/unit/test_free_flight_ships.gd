extends GutTest
## FreeFlightShips (M10-T98, Q116): the ships free flight offers, stepped through in order and round again, and the setting
## that keeps the choice, where a ship not in the list falls back to the Starfury.

var _saved: Variant = null


func before_each() -> void:
	_saved = Settings.get_value(FreeFlightShips.SETTING)


func after_each() -> void:
	Settings.set_value(FreeFlightShips.SETTING, _saved)


func test_the_starfury_comes_first_then_the_crew_shuttle() -> void:
	assert_eq(FreeFlightShips.types(), [&"starfury_aurora", &"ea_shuttle"] as Array[StringName])
	assert_eq(FreeFlightShips.types()[0], ShipCatalog.PLAYER_TYPE, "the default is the player's Starfury")
	for type: StringName in FreeFlightShips.types():
		assert_true(ShipCatalog.has_type(type), "%s is a catalogue type" % type)


func test_cycling_steps_through_the_list_and_wraps_round() -> void:
	assert_eq(FreeFlightShips.next(&"starfury_aurora"), &"ea_shuttle")
	assert_eq(FreeFlightShips.next(&"ea_shuttle"), &"starfury_aurora", "after the last, the first again")
	assert_eq(FreeFlightShips.next(&"no_such_ship"), &"ea_shuttle", "an unknown ship steps on from the first")


func test_an_unknown_value_falls_back_to_the_starfury() -> void:
	assert_eq(FreeFlightShips.resolve(&"ea_shuttle"), &"ea_shuttle")
	assert_eq(FreeFlightShips.resolve("ea_shuttle"), &"ea_shuttle", "a saved string reads the same")
	assert_eq(FreeFlightShips.resolve(&"raider"), &"starfury_aurora", "a catalogue ship not in the list")
	assert_eq(FreeFlightShips.resolve(""), &"starfury_aurora")
	assert_eq(FreeFlightShips.resolve(null), &"starfury_aurora")


func test_the_names_the_row_shows() -> void:
	assert_eq(FreeFlightShips.display_name(&"starfury_aurora"), "Starfury")
	assert_eq(FreeFlightShips.display_name(&"ea_shuttle"), "EA crew shuttle")


func test_the_setting_defaults_to_the_starfury_and_an_unknown_saved_value_flies_it() -> void:
	assert_eq(SettingsSchema.new().get_default(FreeFlightShips.SETTING), "starfury_aurora")
	assert_eq(Settings.set_value(FreeFlightShips.SETTING, "ea_shuttle"), OK)
	assert_eq(FreeFlightShips.chosen(), &"ea_shuttle")
	assert_eq(Settings.set_value(FreeFlightShips.SETTING, "retired_hull"), OK, "the setting takes any well-formed id")
	assert_eq(FreeFlightShips.chosen(), &"starfury_aurora", "one the list does not hold flies the Starfury")


func test_a_change_of_ship_is_offered_in_free_flight_only() -> void:
	assert_true(ShipSwapHost.offered_in(&"free_flight", false))
	assert_false(ShipSwapHost.offered_in(&"free_flight", true), "not in a mission")
	assert_false(ShipSwapHost.offered_in(&"combat_sandbox", false), "not in the sandbox")
	assert_false(ShipSwapHost.offered_in(&"tutorial", true))


## Every scene but free flight, with or without a mission, keeps the pause menu's change of ship away.
func test_no_other_scenario_offers_a_change_of_ship() -> void:
	var others: int = 0
	for file: String in DirAccess.get_files_at("res://data/scenarios"):
		if not file.ends_with(".json"):
			continue
		var scenario: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/scenarios/" + file))
		var id := StringName(str(scenario.get("scenario_id", "")))
		if id == &"free_flight":
			continue
		others += 1
		assert_false(ShipSwapHost.offered_in(id, false), "%s" % id)
		assert_false(ShipSwapHost.offered_in(id, true), "%s with a mission" % id)
	assert_gt(others, 5, "the scenario files were found")

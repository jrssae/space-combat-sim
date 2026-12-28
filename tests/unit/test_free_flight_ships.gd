extends GutTest
## FreeFlightShips (M10-T98, Q116): the ships free flight offers, in the ship list's order (Q122) and stepped through round
## again, and the setting that keeps the choice, where a ship not in the list falls back to the Starfury.

var _saved: Variant = null


func before_each() -> void:
	_saved = Settings.get_value(FreeFlightShips.SETTING)


func after_each() -> void:
	Settings.set_value(FreeFlightShips.SETTING, _saved)


const FIGHTERS: Array[StringName] = [&"ea_thunderbolt", &"raider_fighter", &"centauri_sentri", &"minbari_nial",
		&"narn_frazi", &"drazi_sky_serpent", &"brakiri_falkosi", &"vorlon_fighter", &"shadow_fighter"]
const CIVILIANS: Array[StringName] = [&"ea_shuttle", &"ea_atmo_shuttle", &"ea_survey_shuttle", &"ea_panama", &"ea_construction_tender",
		&"saturn_3_freighter", &"saturn_4_transport", &"saturn_4_tanker", &"saturn_8_transport", &"saturn_8_tanker",
		&"saturn_4_bait", &"skylark_transport", &"centauri_shuttle", &"centauri_brezebel", &"minbari_flyer", &"narn_transport", &"brakiri_bokmai"]
const CAPITALS: Array[StringName] = [&"ea_omega", &"ea_nova", &"ea_hyperion", &"ea_warlock", &"ea_asimov", &"ea_mining_transport", &"ea_earthforce_one", &"ea_explorer", &"raider_strike_carrier",
		&"centauri_vorchan", &"centauri_vorchan_ii", &"centauri_primus", &"centauri_primus_driver", &"brakiri_avioki", &"drakh_raider",
		&"drazi_sunhawk", &"drazi_stormfalcon", &"drazi_warbird",
		&"minbari_sharlin", &"isa_whitestar", &"isa_victory", &"narn_gquan", &"shadow_battlecrab", &"shadow_battlecrab_1500", &"shadow_battlecrab_2000", &"shadow_scout",
		&"drakh_carrier", &"vorlon_destroyer", &"vorlon_heavy_cruiser", &"vree_xill", &"varn_exile"]
## Capitals nobody picks: one for tests only, and the lower two ships the exiles' warship is made of.
const NOT_FINISHED: Array[StringName] = [&"capital_test_cruiser", &"varn_exile_corner", &"varn_exile_bridge"]


## The Starfury, every fighter, every civilian and every finished capital, in the order the ship list shows them; the Starfury
## stays the default.
func test_every_flyable_ship_in_the_list_order() -> void:
	var expected: Array[StringName] = [ShipCatalog.PLAYER_TYPE]
	expected.append_array(FIGHTERS)
	expected.append_array(CIVILIANS)
	expected.append_array(CAPITALS)
	var types: Array[StringName] = FreeFlightShips.types()
	assert_eq(types.size(), expected.size())
	for type: StringName in expected:
		assert_true(types.has(type), "%s is offered" % type)
	assert_eq(types, ShipListModel.from_free_flight().ships(), "SHIPS is written in the list's order")
	assert_eq(FreeFlightShips.DEFAULT, ShipCatalog.PLAYER_TYPE, "the default is the player's Starfury")
	for type: StringName in types:
		assert_true(ShipCatalog.has_type(type) or ShipCatalog.is_capital(type), "%s is a catalogue type" % type)


## Every capital in the catalogue is offered, but the test hull and those that stay where they are, stations and platforms.
func test_every_finished_capital_in_the_catalogue_is_offered() -> void:
	var capitals: Array[StringName] = []
	for type: StringName in ShipCatalog.data().ids():
		if ShipCatalog.stays_put(type):
			assert_false(FreeFlightShips.has(type), "%s goes nowhere" % type)
		elif ShipCatalog.is_capital(type) and not NOT_FINISHED.has(type):
			capitals.append(type)
			assert_true(FreeFlightShips.has(type), "%s is offered" % type)
	assert_eq(capitals.size(), CAPITALS.size(), "no capital left out")
	for type: StringName in NOT_FINISHED:
		assert_true(ShipCatalog.is_capital(type), "%s is still in the catalogue" % type)
		assert_false(FreeFlightShips.has(type), "%s is no ship of its own to pick" % type)


## Every civilian hull in the catalogue is offered.
func test_every_civilian_in_the_catalogue_is_offered() -> void:
	var catalogue: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/ships/catalogue.json"))
	var civilians: int = 0
	for entry: Dictionary in catalogue["ships"]:
		if String(entry.get("role", "")) == "civilian":
			civilians += 1
			assert_true(FreeFlightShips.has(StringName(entry["id"])), "%s is offered" % entry["id"])
	assert_eq(civilians, CIVILIANS.size(), "no civilian left out")


## Every ship offered says what it is and how it flies, and no text has a line break or a loose end.
func test_every_ship_has_its_description() -> void:
	for type: StringName in FreeFlightShips.types():
		assert_ne(ShipDescriptions.about(type), "", "%s says what it is" % type)
		assert_ne(ShipDescriptions.handling(type), "", "%s says how it flies" % type)
	assert_gt(ShipDescriptions.types().size(), 0)
	for type: StringName in ShipDescriptions.types():
		for line: String in [ShipDescriptions.about(type), ShipDescriptions.handling(type)]:
			assert_false(line.contains("\n"), "%s: one line" % type)
			assert_false(line.contains("*") or line.contains("  "), "%s: plain text" % type)
			assert_eq(line, line.strip_edges(), "%s: no space at an end" % type)
			assert_true(line.is_empty() or line.ends_with(".") or line.ends_with("!") or line.ends_with("?"), "%s: whole sentences" % type)
	assert_eq(ShipDescriptions.about(&"no_such_ship"), "", "an unknown ship says nothing")


func test_next_steps_through_the_list_and_wraps_round() -> void:
	var types: Array[StringName] = FreeFlightShips.types()
	for i: int in types.size() - 1:
		assert_eq(FreeFlightShips.next(types[i]), types[i + 1])
	assert_eq(FreeFlightShips.next(types[-1]), types[0], "after the last, the first again")
	assert_eq(FreeFlightShips.next(&"no_such_ship"), FreeFlightShips.next(&"starfury_aurora"), "an unknown ship steps on from the default")


func test_an_unknown_value_falls_back_to_the_starfury() -> void:
	assert_eq(FreeFlightShips.resolve(&"ea_shuttle"), &"ea_shuttle")
	assert_eq(FreeFlightShips.resolve("ea_shuttle"), &"ea_shuttle", "a saved string reads the same")
	assert_eq(FreeFlightShips.resolve(&"raider"), &"starfury_aurora", "a catalogue ship not in the list")
	assert_eq(FreeFlightShips.resolve(""), &"starfury_aurora")
	assert_eq(FreeFlightShips.resolve(null), &"starfury_aurora")


func test_the_names_the_row_shows() -> void:
	assert_eq(FreeFlightShips.display_name(&"starfury_aurora"), "Starfury")
	assert_eq(FreeFlightShips.display_name(&"ea_shuttle"), "EA crew shuttle")
	assert_eq(FreeFlightShips.display_name(&"saturn_8_tanker"), "Saturn 8 tanker")
	assert_eq(FreeFlightShips.display_name(&"drazi_sky_serpent"), "Sky Serpent")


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

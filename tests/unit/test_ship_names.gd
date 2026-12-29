extends GutTest
## Ship names by class (M10-T21, `ShipNames`): the Omegas' Greek list from `data/ships/names.json`, the faction prefix, the count
## once a list has gone round, and nothing for a type with no list.

const LISTS_JSON: String = '{"prefixes": {"earth_alliance": "EAS"}, "names": {"hull_a": ["One", "Two"], "hull_b": [], "hull_c": "x"}}'


func test_the_omegas_carry_twenty_greek_names_led_by_the_agamemnon() -> void:
	var names: PackedStringArray = ShipNames.names_for(&"ea_omega")
	assert_eq(names.size(), 20)
	assert_eq(names[0], "Agamemnon", "the show's Omega first")
	var unique: Dictionary = {}
	for n: String in names:
		unique[n] = true
	assert_eq(unique.size(), names.size(), "no name twice")
	assert_eq(ShipNames.pick(&"ea_omega", Factions.EARTH_ALLIANCE, 0), "EAS Agamemnon")
	assert_eq(ShipCatalog.data().faction(&"ea_omega"), Factions.EARTH_ALLIANCE, "every Omega is Earth Alliance")


func test_the_warlocks_carry_their_own_names_led_by_the_warlock() -> void:
	var names: PackedStringArray = ShipNames.names_for(&"ea_warlock")
	assert_eq(names.size(), 49)
	assert_eq(ShipNames.pick(&"ea_warlock", Factions.EARTH_ALLIANCE, 0), "EAS Warlock", "the class ship first")
	assert_eq(ShipNames.pick(&"ea_warlock", Factions.EARTH_ALLIANCE, 44), "EAS Black Comet", "two words stay two")
	var unique: Dictionary = {}
	for n: String in names:
		unique[n] = true
	assert_eq(unique.size(), names.size(), "no name twice")


## A liner is no warship: whoever it flies for and however it gets its name, no civilian hull carries a navy's prefix.
func test_no_civilian_hull_carries_the_eas_prefix() -> void:
	assert_eq(ShipNames.pick(&"ea_asimov", Factions.EARTH_ALLIANCE, 0), "Asimov")
	assert_eq(ShipNames.pick(&"ea_asimov", Factions.EARTH_ALLIANCE, ShipNames.names_for(&"ea_asimov").size()), "Asimov 2")
	var civilians: int = 0
	for type: StringName in ShipCatalog.data().ids():
		if not ShipNames.is_civilian(type):
			continue
		civilians += 1
		for shown: String in [ShipNames.pick(type, Factions.EARTH_ALLIANCE, 1), ShipNames.free_name(type, Factions.EARTH_ALLIANCE, 7, {})]:
			assert_false(shown.begins_with("EAS"), "%s: %s" % [type, shown])
	assert_gt(civilians, 10, "the freighters, the shuttles, the liner and the mining transport")
	assert_true(ShipNames.free_name(&"capital_test_cruiser", Factions.EARTH_ALLIANCE, 7, {}).begins_with("EAS "), "a warship still does")


## Ships that come in during play draw from their class's whole list, none twice at once.
func test_a_ship_that_comes_in_takes_any_free_name_of_its_class() -> void:
	var names: PackedStringArray = ShipNames.names_for(&"ea_omega")
	var seen: Dictionary = {}
	for i: int in 60:
		seen[ShipNames.free_name(&"ea_omega", Factions.EARTH_ALLIANCE, hash(["seed", i]), {})] = true
	assert_gt(seen.size(), 15, "sixty Omegas carry most of the twenty names: %d" % seen.size())
	var taken: Dictionary = {}
	for i: int in names.size():
		var named: String = ShipNames.free_name(&"ea_omega", Factions.EARTH_ALLIANCE, 7, taken)
		assert_true(named.begins_with("EAS "), named)
		assert_true(names.has(ShipNames.bare_name(named)), "%s is on the list" % named)
		assert_false(taken.has(ShipNames.bare_name(named)), "%s is free" % named)
		taken[ShipNames.bare_name(named)] = true
	assert_true(ShipNames.free_name(&"ea_omega", Factions.EARTH_ALLIANCE, 7, taken).ends_with(" 2"), "round again, numbered")


## The Vorlons and the Shadows tell nobody a name: their ships have a number.
func test_a_people_without_names_has_numbers() -> void:
	for type: StringName in [&"vorlon_destroyer", &"vorlon_heavy_cruiser", &"shadow_battlecrab"]:
		assert_eq(ShipNames.free_name(type, ShipCatalog.data().faction(type), 3, {}), "", "%s has no name" % type)
	assert_eq(ShipNames.free_number("VORLON TRANSPORT", 3, {}), "VORLON TRANSPORT 4")
	assert_eq(ShipNames.free_number("VORLON TRANSPORT", 3, {"VORLON TRANSPORT 4": true}), "VORLON TRANSPORT 5", "the next free one")
	assert_eq(ShipNames.free_number("VORLON TRANSPORT", 98, {"VORLON TRANSPORT 99": true}), "VORLON TRANSPORT 1", "round again")
	var showcase: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/scenarios/ship_showcase.json"))
	for entry: Dictionary in showcase["capitals"]:
		if String(entry["type"]).begins_with("vorlon"):
			assert_true(String(entry["name"]).begins_with("VORLON "), "%s in the line-up" % entry["name"])


func test_a_list_goes_round_with_a_number_and_a_prefix_by_faction() -> void:
	var lists: Dictionary = ShipNames.parse(LISTS_JSON)
	assert_eq(ShipNames.pick(&"hull_a", Factions.EARTH_ALLIANCE, 1, lists), "EAS Two")
	assert_eq(ShipNames.pick(&"hull_a", Factions.EARTH_ALLIANCE, 2, lists), "EAS One 2", "round again, numbered")
	assert_eq(ShipNames.pick(&"hull_a", Factions.RAIDERS, 0, lists), "One", "a faction with no prefix")


func test_a_type_without_a_list_has_no_names() -> void:
	var lists: Dictionary = ShipNames.parse(LISTS_JSON)
	assert_eq(ShipNames.pick(&"hull_b", Factions.EARTH_ALLIANCE, 0, lists), "", "an empty list")
	assert_eq(ShipNames.pick(&"hull_c", Factions.EARTH_ALLIANCE, 0, lists), "", "not a list")
	assert_eq(ShipNames.pick(&"nothing", Factions.EARTH_ALLIANCE, 0, lists), "")
	assert_eq(ShipNames.parse("not json")["names"], {}, "a broken file names nothing")


func test_a_ship_wears_its_names_hull_number() -> void:
	var lists: Dictionary = ShipNames.parse('{"hull_numbers": {"One": 21}, "names": {"hull_a": ["One"]}}')
	assert_eq(ShipNames.hull_number_of("EAS One", lists), "21")
	assert_eq(ShipNames.hull_number_of("EAS One 2", lists), "21", "a repeated name keeps its number")
	assert_eq(ShipNames.hull_number_of("EAS Other", lists), "", "no number, no paint")


func test_a_hull_number_is_two_characters_digits_or_letters() -> void:
	var lists: Dictionary = ShipNames.parse('{"hull_numbers": {"One": "4C", "Two": 7, "Three": "zz", "Four": "123", "Five": "A-", "Six": "É1"}}')
	assert_eq(ShipNames.hull_number_of("EAS One", lists), "4C")
	assert_eq(ShipNames.hull_number_of("EAS Two", lists), "07", "a plain number is padded")
	assert_eq(ShipNames.hull_number_of("EAS Three", lists), "ZZ")
	for bad: String in ["Four", "Five", "Six"]:
		assert_eq(ShipNames.hull_number_of(bad, lists), "", "%s is not a hull number" % bad)
	assert_eq(ShipNames.hull_number_of("EAS Hyperion"), "21", "the show's")


func test_every_hyperion_name_has_its_own_hull_number() -> void:
	var seen: Dictionary = {}
	for n: String in ShipNames.names_for(&"ea_hyperion"):
		var number: String = ShipNames.hull_number_of(n)
		assert_ne(number, "", "%s has a number" % n)
		assert_false(seen.has(number), "%s is not shared" % number)
		seen[number] = true

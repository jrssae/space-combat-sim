extends GutTest
## Ship name pools (M10-T109, `ShipNames`): Earth's civilian list, Earth's military list and one list per other faction, read
## from `data/ships/names.json`; which types draw from which; a free name picked by a seeded hash, never one in play in any
## list; the faction prefix for the military list only.

const POOLS_JSON: String = '''{"prefixes": {"earth_alliance": "EAS"},
	"names": {"hull_class": ["Classy"]},
	"pools": {
		"civ": {"types": ["hull_civ"], "names": ["Lyra", "Andromeda's Reach", "Bérrio", "Lyra", "Classy"]},
		"mil": {"factions": ["earth_alliance"], "roles": ["capital"], "prefix": true, "names": ["Sovereign", "Vanguard"]},
		"aliens": {"factions": ["narn"], "except_roles": ["fighter"], "names": ["G'Varn", "Lyra"]},
		"empty": {"factions": ["drazi"], "names": []},
		"broken": "x"}}'''

## Each pool's size in the maintainer's lists (`references/t109_*_names.txt`), less the names a class list already gives
## (Kepler, Galileo and Copernicus are Novas, Lexington a Hyperion, Merlin and Moonshadow Warlocks).
const POOL_SIZES: Dictionary[StringName, int] = {&"earth_civilian": 190, &"earth_military": 93, &"narn": 100, &"centauri": 88,
		&"minbari": 100, &"drazi": 100, &"brakiri": 97}


func test_the_file_holds_every_list_in_the_maintainers_order_and_spelling() -> void:
	for pool: StringName in POOL_SIZES:
		assert_eq(ShipNames.pool_names(pool).size(), POOL_SIZES[pool], "%s's size" % pool)
	var civilian: PackedStringArray = ShipNames.pool_names(&"earth_civilian")
	assert_eq(civilian[0], "Starlight", "the list's order kept")
	assert_true(civilian.has("Andromeda's Reach") and civilian.has("Bérrio"), "apostrophes and accents kept")
	assert_eq(ShipNames.pool_names(&"narn")[0], "G'Varn")
	assert_eq(ShipNames.pool_names(&"brakiri")[0], "Lethki")
	assert_false(ShipNames.pool_names(&"earth_military").has("Lexington"), "a Hyperion's name is not the military list's")
	assert_false(civilian.has("Kepler"), "nor a Nova's the civilians'")


func test_a_pool_drops_duplicates_class_names_and_malformed_entries() -> void:
	var lists: Dictionary = ShipNames.parse(POOLS_JSON)
	assert_eq(ShipNames.pool_names(&"civ", lists), PackedStringArray(["Lyra", "Andromeda's Reach", "Bérrio"]))
	assert_false((lists["pools"] as Dictionary).has(&"empty"), "a pool with no names")
	assert_false((lists["pools"] as Dictionary).has(&"broken"), "a pool that is not an object")
	assert_eq(ShipNames.parse("not json")["pools"], {}, "a broken file names nothing")


func test_each_type_draws_from_its_list_and_the_excluded_keep_theirs() -> void:
	var expected: Dictionary[StringName, StringName] = {
		&"saturn_3_freighter": &"earth_civilian", &"saturn_4_transport": &"earth_civilian", &"saturn_4_tanker": &"earth_civilian",
		&"saturn_8_transport": &"earth_civilian", &"saturn_8_tanker": &"earth_civilian", &"skylark_transport": &"earth_civilian",
		&"ea_panama": &"earth_civilian", &"ea_atmo_shuttle": &"earth_civilian", &"ea_survey_shuttle": &"earth_civilian", &"ea_mining_transport": &"earth_civilian",
		&"capital_test_cruiser": &"earth_military",
		&"narn_transport": &"narn", &"centauri_brezebel": &"centauri", &"centauri_shuttle": &"centauri",
		&"minbari_flyer": &"minbari", &"brakiri_bokmai": &"brakiri",
		# Not named from a pool: crew shuttles, the tender, the classes with their own lists, every fighter, the raiders.
		&"ea_shuttle": &"", &"ea_construction_tender": &"", &"ea_asimov": &"", &"ea_earthforce_one": &"", &"ea_omega": &"", &"ea_nova": &"",
		&"ea_hyperion": &"", &"starfury_ally": &"", &"ea_thunderbolt": &"", &"narn_frazi": &"", &"centauri_sentri": &"",
		&"minbari_nial": &"", &"drazi_sky_serpent": &"", &"brakiri_falkosi": &"", &"vorlon_fighter": &"", &"shadow_fighter": &"", &"raider_fighter": &"", &"raider_strike_carrier": &"",
	}
	for type: StringName in expected:
		assert_eq(ShipNames.pool_of(type), expected[type], "%s draws from %s" % [type, expected[type]])


func test_a_new_hull_joins_its_factions_list_by_data_alone() -> void:
	var lists: Dictionary = ShipNames.parse(POOLS_JSON)
	assert_eq(ShipNames.pool_for(&"narn_cruiser", &"narn", "capital", lists), &"aliens", "a Narn capital")
	assert_eq(ShipNames.pool_for(&"narn_fighter", &"narn", "fighter", lists), &"", "but not a fighter")
	assert_eq(ShipNames.pool_for(&"ea_frigate", &"earth_alliance", "capital", lists), &"mil")
	assert_eq(ShipNames.pool_for(&"ea_tug", &"earth_alliance", "civilian", lists), &"", "an Earth civilian only by its type")
	assert_eq(ShipNames.pool_for(&"hull_civ", &"earth_alliance", "civilian", lists), &"civ")
	assert_eq(ShipNames.pool_for(&"hull_class", &"earth_alliance", "capital", lists), &"", "a class list comes first")


func test_the_pick_follows_the_seed_and_skips_names_in_play() -> void:
	var lists: Dictionary = ShipNames.parse(POOLS_JSON)
	assert_eq(ShipNames.pick_free(&"civ", &"earth_alliance", 1, {}, lists), "Andromeda's Reach", "the seed's name")
	assert_eq(ShipNames.pick_free(&"civ", &"earth_alliance", 1, {}, lists), ShipNames.pick_free(&"civ", &"earth_alliance", 1, {}, lists),
			"the same seed, the same name")
	assert_eq(ShipNames.pick_free(&"civ", &"earth_alliance", -2, {}, lists), "Andromeda's Reach", "a negative seed wraps")
	assert_eq(ShipNames.pick_free(&"civ", &"earth_alliance", 1, {"Andromeda's Reach": true}, lists), "Bérrio", "the next free")
	var all: Dictionary = {"Lyra": true, "Andromeda's Reach": true, "Bérrio": true}
	assert_eq(ShipNames.pick_free(&"civ", &"earth_alliance", 0, all, lists), "Lyra 2", "numbered once every name flies")
	assert_eq(ShipNames.pick_free(&"nothing", &"earth_alliance", 0, {}, lists), "", "no pool, no name")


func test_a_name_in_two_lists_flies_once() -> void:
	var lists: Dictionary = ShipNames.parse(POOLS_JSON)
	assert_eq(ShipNames.pick_free(&"aliens", &"narn", 1, {}, lists), "Lyra")
	assert_eq(ShipNames.pick_free(&"aliens", &"narn", 1, {"Lyra": true}, lists), "G'Varn", "the civilian Lyra is in play")
	var shared: Array[String] = ["Lyra", "Morath", "Koshak", "Tavari"]
	for n: String in shared:
		var lists_with: int = 0
		for pool: StringName in POOL_SIZES:
			lists_with += 1 if ShipNames.pool_names(pool).has(n) else 0
		assert_eq(lists_with, 2, "%s is in two of the maintainer's lists" % n)


func test_only_the_military_list_takes_the_prefix() -> void:
	var lists: Dictionary = ShipNames.parse(POOLS_JSON)
	assert_eq(ShipNames.pick_free(&"mil", &"earth_alliance", 0, {}, lists), "EAS Sovereign")
	assert_eq(ShipNames.pick_free(&"mil", &"earth_alliance", 0, {"Sovereign": true}, lists), "EAS Vanguard", "in play bare")
	assert_eq(ShipNames.pick_free(&"civ", &"earth_alliance", 0, {}, lists), "Lyra", "no prefix for a civilian")
	assert_eq(ShipNames.free_name(&"capital_test_cruiser", &"earth_alliance", 0, {}), "EAS Sovereign", "the real file")
	assert_eq(ShipNames.bare_name("EAS Sovereign"), "Sovereign")
	assert_eq(ShipNames.bare_name("Pathfinders' Hope"), "Pathfinders' Hope")


func test_names_in_play_are_every_targetables_bare_name() -> void:
	var root := Node3D.new()
	add_child_autofree(root)
	for shown: String in ["EAS Sovereign", "Andromeda's Reach", ""]:
		var holder := Node3D.new()
		root.add_child(holder)
		var marker := Targetable.new()
		marker.display_name = shown
		holder.add_child(marker)
	var taken: Dictionary = ShipNames.names_in_play(get_tree())
	assert_true(taken.has("Sovereign"), "a military name, bare")
	assert_true(taken.has("Andromeda's Reach"))
	assert_false(taken.has(""), "a parked ship carries no name")

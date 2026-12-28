extends GutTest
## The ship line-up's layout rules (M10-T92, Q110): a row per faction in alphabetical order, civilians nearest the head, then
## military; an `also_civilian` hull sits at the seam. Reads the JSON and the catalogue only, so no scene or asset is needed.
## A civilian capital (the Asimov liner, Q122) parks with the civilians.

const SHOWCASE: String = "res://data/scenarios/ship_showcase.json"
## Most a hull may sit off its row's x, m.
const ROW_SLACK_M: float = 100.0
const ROW_GAP_M: float = 300.0  # the least there is between the widest ships of two rows
## Catalogue hulls the line-up leaves out on purpose: the Aurora and the renegade fly `starfury_ally`'s hull, which is parked,
## the test cruiser is no real ship, and the exiles' lower two ships are part of the one that is parked. Every other hull must be parked, and
## finalized unless it is a station or a platform.
const NOT_PARKED: Array[StringName] = [&"starfury_aurora", &"starfury_renegade", &"capital_test_cruiser", &"varn_exile_corner", &"varn_exile_bridge"]
## The catalogue's roles that stand on the level above Babylon 5, in no faction's row (`test_ship_showcase_stations.gd`).
const LEVEL_ROLES: Array[String] = ["station", "platform"]
const SYNTHETIC: String = """{"ships": [
	{"id": "a_civ", "spec": "res://a.tres", "asset": "a", "faction": "alpha", "role": "civilian"},
	{"id": "a_fighter", "spec": "res://b.tres", "asset": "b", "faction": "alpha", "role": "fighter"},
	{"id": "a_cap", "spec": "res://c.tres", "asset": "c", "faction": "alpha", "role": "capital", "capital_class": "cruiser", "also_civilian": true},
	{"id": "b_cap", "spec": "res://d.tres", "asset": "d", "faction": "beta", "role": "capital", "capital_class": "cruiser"},
	{"id": "a_liner", "spec": "res://e.tres", "asset": "e", "faction": "alpha", "role": "capital", "capital_class": "cruiser", "civilian": true}
]}"""


# Every parked hull as {type, x, back}, ships and capitals alike: `back` is how far behind the rows' head it parks, along z from
# the player's start (z 0 without one).
func _parked(scenario: Dictionary) -> Array[Dictionary]:
	var head_z: float = float((((scenario.get("player", {}) as Dictionary).get("position", [0, 0, 0])) as Array)[2])
	var out: Array[Dictionary] = []
	for key: String in ["spawns", "capitals"]:
		for entry: Variant in scenario.get(key, []):
			var at: Array = (entry as Dictionary)["offset"]
			out.append({"type": StringName((entry as Dictionary)["type"]), "x": float(at[0]), "back": absf(float(at[2]) - head_z)})
	return out


## What is wrong with `scenario`'s layout, judged by `catalogue`'s factions and roles (empty when it is right).
func _problems(scenario: Dictionary, catalogue: ShipCatalogData) -> Array[String]:
	var bad: Array[String] = []
	var rows: Dictionary = {}  # faction -> Array of parked hulls
	for hull: Dictionary in _parked(scenario):
		if LEVEL_ROLES.has(catalogue.text(hull["type"], "role")):
			continue
		var faction: String = catalogue.text(hull["type"], "faction")
		if not rows.has(faction):
			rows[faction] = []
		(rows[faction] as Array).append(hull)
	var factions: Array = rows.keys()
	factions.sort()
	var last_x: float = -INF
	for faction: String in factions:
		var hulls: Array = rows[faction]
		var across: Array = hulls.map(func(h: Dictionary) -> float: return h["x"])
		var x: float = 0.5 * (across.min() + across.max())  # the small craft of a type stand abreast
		if x < last_x + ROW_GAP_M:
			bad.append("%s's row (x %.0f) is not a row after the previous faction's, alphabetically" % [faction, x])
		last_x = x
		var civil: Array[float] = []
		var seam: Array[float] = []
		var military: Array[float] = []
		for hull: Dictionary in hulls:
			if absf(float(hull["x"]) - x) > ROW_SLACK_M:
				bad.append("%s (%s) is off the %s row" % [hull["type"], hull["x"], faction])
			if catalogue.is_also_civilian(hull["type"]):
				seam.append(float(hull["back"]))
			elif catalogue.text(hull["type"], "role") == "civilian" or catalogue.is_civilian_capital(hull["type"]):
				civil.append(float(hull["back"]))
			else:
				military.append(float(hull["back"]))
		# Ahead means nearer the head: every civilian before every seam hull before every military one.
		if not civil.is_empty() and not military.is_empty() and civil.max() >= military.min():
			bad.append("%s: a civilian is not ahead of every military hull" % faction)
		for back: float in seam:
			if not civil.is_empty() and back <= civil.max():
				bad.append("%s: an also_civilian hull is not behind every civilian" % faction)
			if not military.is_empty() and back >= military.min():
				bad.append("%s: an also_civilian hull is not ahead of every military hull" % faction)
	return bad


func test_the_showcase_is_a_row_per_faction_civilians_first() -> void:
	var scenario: Variant = JSON.parse_string(FileAccess.get_file_as_string(SHOWCASE))
	assert_true(scenario is Dictionary, "the line-up parses")
	var hulls: Array[Dictionary] = _parked(scenario as Dictionary)
	assert_gt(hulls.size(), 40, "the line-up holds the fleet")
	assert_eq(_problems(scenario as Dictionary, ShipCatalog.data()), [] as Array[String])
	var factions: Dictionary = {}
	for hull: Dictionary in hulls:
		factions[ShipCatalog.data().text(hull["type"], "faction")] = true
	assert_eq(factions.size(), 13, "Brakiri, Centauri, Drakh, Drazi, Earth Alliance, the exiles, the ISA, Minbari, Narn, the raiders, the Shadows, the Vorlons, and the Vree")


func test_the_rule_catches_misplaced_hulls() -> void:
	var data: ShipCatalogData = ShipCatalogData.parse(SYNTHETIC, "test")
	var good: Dictionary = {"spawns": [
		{"type": "a_civ", "offset": [1000, 0, -100]}, {"type": "a_cap", "offset": [1000, 0, -300]},
		{"type": "a_fighter", "offset": [1000, 0, -500]}, {"type": "b_cap", "offset": [2000, 0, -100]}]}
	assert_eq(_problems(good, data), [] as Array[String])
	var seam_late: Dictionary = {"spawns": [
		{"type": "a_civ", "offset": [1000, 0, -100]}, {"type": "a_cap", "offset": [1000, 0, -700]},
		{"type": "a_fighter", "offset": [1000, 0, -500]}]}
	assert_eq(_problems(seam_late, data).size(), 1, "the flagged hull behind the fighters")
	var wrong_order: Dictionary = {"spawns": [
		{"type": "a_civ", "offset": [1000, 0, -600]}, {"type": "a_fighter", "offset": [1000, 0, -500]}]}
	assert_eq(_problems(wrong_order, data).size(), 1, "a civilian behind a fighter")
	var wrong_row: Dictionary = {"spawns": [
		{"type": "a_civ", "offset": [1000, 0, -100]}, {"type": "b_cap", "offset": [1050, 0, -100]}]}
	assert_gt(_problems(wrong_row, data).size(), 0, "two factions in one row")
	var liner_first: Dictionary = {"spawns": [{"type": "a_civ", "offset": [1000, 0, -100]}, {"type": "a_fighter", "offset": [1000, 0, -500]}],
		"capitals": [{"type": "a_liner", "offset": [1000, 0, -300]}]}
	assert_eq(_problems(liner_first, data), [] as Array[String], "a civilian capital parks with the civilians")
	var liner_late: Dictionary = {"spawns": [{"type": "a_civ", "offset": [1000, 0, -100]}, {"type": "a_fighter", "offset": [1000, 0, -500]}],
		"capitals": [{"type": "a_liner", "offset": [1000, 0, -900]}]}
	assert_eq(_problems(liner_late, data).size(), 1, "a civilian capital behind the fighters")


func test_every_catalogue_hull_is_parked_but_the_shared_and_test_ones() -> void:
	# Catches the next hull added to the catalogue and forgotten here (the Asimov was, until 2026-12-03).
	var scenario: Variant = JSON.parse_string(FileAccess.get_file_as_string(SHOWCASE))
	assert_true(scenario is Dictionary, "the line-up parses")
	var parked: Dictionary = {}
	for hull: Dictionary in _parked(scenario as Dictionary):
		parked[hull["type"]] = true
	for type: StringName in ShipCatalog.data().ids():
		if NOT_PARKED.has(type):
			assert_false(parked.has(type), "%s is left out on purpose" % type)
			continue
		assert_true(parked.has(type), "%s is parked in data/scenarios/ship_showcase.json" % type)
		assert_true(ShipCatalog.data().finalized_ids().has(type) or LEVEL_ROLES.has(ShipCatalog.data().text(type, "role")), "%s is finalized, so the showcase test checks it in play" % type)
	for type: StringName in NOT_PARKED:
		assert_true(ShipCatalog.data().has(type), "%s is still a catalogue hull (drop it from NOT_PARKED)" % type)

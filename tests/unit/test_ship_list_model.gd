extends GutTest
## ShipListModel (M10-T98, Q122): the free-flight ship list grouped by faction in the ship line-up's order, each faction's
## civilians before its military, and the highlight's steps, page jumps, ends and scroll rows; steps wrap at the ends and a
## page stops at an end before it wraps (Q177).

const SHOWCASE: String = "res://data/scenarios/ship_showcase.json"
## The free-flight Starfury is the line-up's allied Starfury's hull.
const SAME_HULL: Dictionary = {&"starfury_ally": &"starfury_aurora"}

const ENTRIES: Array[Dictionary] = [
	{"type": &"b_fighter", "name": "B fighter"},
	{"type": &"a_fighter", "name": "A fighter"},
	{"type": &"b_civ", "name": "B civilian"},
	{"type": &"a_civ_1", "name": "A civilian 1"},
	{"type": &"a_civ_2", "name": "A civilian 2"},
]
const FACTION: Dictionary = {&"b_fighter": &"beta", &"a_fighter": &"alpha", &"b_civ": &"beta", &"a_civ_1": &"alpha",
		&"a_civ_2": &"alpha"}


func _model() -> ShipListModel:
	return ShipListModel.new(ENTRIES, func(type: StringName) -> StringName: return FACTION[type],
			func(type: StringName) -> String: return "civilian" if String(type).contains("civ") else "fighter",
			func(faction: StringName) -> String: return String(faction).capitalize() + " League")


func test_rows_are_a_header_per_faction_then_its_civilians_then_its_military() -> void:
	var texts: Array[String] = []
	for row: Dictionary in _model().rows:
		texts.append(String(row["text"]) if row["kind"] == ShipListModel.HEADER else "- " + String(row["name"]))
	assert_eq(texts, ["Alpha League", "- A civilian 1", "- A civilian 2", "- A fighter", "Beta League", "- B civilian",
			"- B fighter"] as Array[String])
	assert_eq(_model().ships(), [&"a_civ_1", &"a_civ_2", &"a_fighter", &"b_civ", &"b_fighter"] as Array[StringName])


func test_the_highlight_opens_on_a_ship_and_wraps_at_the_ends() -> void:
	var model: ShipListModel = _model()
	assert_eq(model.highlight_type(&"b_civ"), 3)
	assert_eq(model.highlighted(), &"b_civ")
	assert_eq(model.highlight_type(&"gone"), 0, "an unknown ship opens on the first")
	assert_eq(model.move(-1), 4, "up from the first is the last")
	assert_eq(model.move(1), 0, "down from the last is the first")
	assert_eq(model.move(1), 1)
	assert_eq(model.end(), 4)
	assert_eq(model.home(), 0)


func test_page_jumps_move_a_page_of_ships_stop_at_the_ends_then_wrap() -> void:
	var model: ShipListModel = ShipListModel.from_free_flight()
	var count: int = model.ships().size()
	assert_eq(model.page_down(), ShipListModel.PAGE)
	assert_eq(model.page_down(), 2 * ShipListModel.PAGE)
	assert_eq(model.page_up(), ShipListModel.PAGE)
	assert_eq(model.page_up(), 0)
	assert_eq(model.page_up(), count - 1, "from the first, a page wraps to the last")
	model.highlight = count - 3
	assert_eq(model.page_down(), count - 1, "a page stops at the last first")
	assert_eq(model.page_down(), 0, "and wraps on the next")


func test_the_scroll_row_takes_in_the_faction_name_for_a_factions_first_ship() -> void:
	var model: ShipListModel = _model()
	assert_eq(model.row_of(0), 1)
	assert_eq(model.scroll_row(0), 0, "the first ship shows with its header")
	assert_eq(model.scroll_row(1), model.row_of(1), "a later ship scrolls to itself")
	assert_eq(model.row_of(3), 5)
	assert_eq(model.scroll_row(3), 4, "beta's header")


func test_the_free_flight_list_follows_the_ship_line_up() -> void:
	var model: ShipListModel = ShipListModel.from_free_flight()
	assert_eq(model.ships().size(), FreeFlightShips.SHIPS.size(), "every free-flight ship, once")
	# The line-up's order: rows by faction id, each row from its head (nearest the player's start along z) back, first appearance
	# of each hull.
	var scenario: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SHOWCASE))
	var head_z: float = float(((scenario["player"] as Dictionary)["position"] as Array)[2])
	var parked: Array[Dictionary] = []
	for key: String in ["spawns", "capitals"]:
		for entry: Dictionary in scenario.get(key, []):
			var type: StringName = StringName(entry["type"])
			parked.append({"type": SAME_HULL.get(type, type), "back": absf(float((entry["offset"] as Array)[2]) - head_z),
					"faction": String(ShipCatalog.data().faction(type))})
	parked.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a["faction"] < b["faction"] if a["faction"] != b["faction"] else a["back"] < b["back"])
	var line_up: Array[StringName] = []
	for hull: Dictionary in parked:
		if FreeFlightShips.has(hull["type"]) and not line_up.has(hull["type"]):
			line_up.append(hull["type"])
	for waiting: StringName in [&"shadow_fighter", &"shadow_scout"]:
		line_up.insert(line_up.find(&"shadow_battlecrab"), waiting)  # flown before they are parked: their look waits for approval
	assert_eq(model.ships(), line_up, "the line-up's order, a faction at a time")
	var headers: Array[String] = []
	for row: Dictionary in model.rows:
		if row["kind"] == ShipListModel.HEADER:
			headers.append(String(row["text"]))
	assert_eq(headers, ["Brakiri Syndicracy", "Centauri Republic", "Drakh", "Drazi Freehold", "Earth Alliance", "Interstellar Alliance",
			"Minbari Federation", "Narn Regime", "Raiders", "Shadows", "Vorlons"] as Array[String])


func test_every_pad_jump_and_livery_step_has_a_key() -> void:
	for entry: Dictionary in ShipListScreen.JUMPS + ShipListScreen.LIVERY_STEPS:
		assert_true(InputMap.has_action(entry["action"]), "%s exists" % entry["action"])
		var key: bool = false
		for event: InputEvent in InputMap.action_get_events(entry["action"]):
			key = key or event is InputEventKey
		assert_true(key, "%s has a key" % entry["action"])

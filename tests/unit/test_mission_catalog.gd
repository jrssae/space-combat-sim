extends GutTest
## MissionCatalog (architecture §18, D57): the missions the front end lists are the scenarios that carry a `mission` block,
## read through `ScenarioLoader`, never a hard-coded list. A scenario that does not load, or has no block, is not a mission.

const FIXTURES := "res://tests/fixtures/scenarios/"


## Stands in for the `mission` block that M5-T05 makes the loader pass through: the loader's own result plus the block
## read from the file, so the fixtures are listed exactly as the real data will be.
func _read(path: String) -> Dictionary:
	var result: Dictionary = ScenarioLoader.load(path)
	var raw: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if bool(result.get("ok", false)) and raw is Dictionary and (raw as Dictionary).has("mission"):
		result["mission"] = (raw as Dictionary)["mission"]
	return result


func test_only_scenarios_with_a_mission_block_are_missions() -> void:
	var entries: Array[Dictionary] = MissionCatalog.entries(FIXTURES, _read)
	var ids: Array[StringName] = []
	for entry: Dictionary in entries:
		ids.append(entry["id"])
	assert_eq(ids, [&"mission_demo", &"mission_second"] as Array[StringName], "the plain and the broken scenario are left out, by id")


func test_an_entry_carries_the_title_and_the_briefing() -> void:
	var demo: Dictionary = MissionCatalog.entries(FIXTURES, _read)[0]
	assert_eq(demo["title"], "Demo Run")
	assert_eq(demo["briefing"], "Escort the freighter to the buoy.\nDo not let a raider through.")


func test_a_mission_with_no_title_is_named_from_its_id() -> void:
	var second: Dictionary = MissionCatalog.entries(FIXTURES, _read)[1]
	assert_eq(second["title"], "Mission second")
	assert_eq(second["briefing"], "No title here.")


func test_an_empty_block_is_no_mission() -> void:
	var reads_empty: Callable = func(_path: String) -> Dictionary: return {"ok": true, "mission": {}}
	assert_eq(MissionCatalog.entries(FIXTURES, reads_empty).size(), 0, "the loader's way of saying a scenario has none")


func test_the_real_loader_feeds_the_default_reader() -> void:
	if not ScenarioLoader.load(FIXTURES + "mission_demo.json").has("mission"):
		pending("ScenarioLoader passes no `mission` block yet (M5-T05)")
		return
	var ids: Array[StringName] = []
	for entry: Dictionary in MissionCatalog.entries(FIXTURES):
		ids.append(entry["id"])
	assert_has(ids, &"mission_demo")
	assert_does_not_have(ids, &"mission_plain")


func test_no_missions_is_an_empty_list_not_an_error() -> void:
	assert_eq(MissionCatalog.entries("res://tests/fixtures/no_such_folder/", _read).size(), 0)
	var reads_nothing: Callable = func(_path: String) -> Dictionary: return {"ok": false, "error": "x"}
	assert_eq(MissionCatalog.entries(FIXTURES, reads_nothing).size(), 0)


func test_every_json_in_the_folder_is_offered_to_the_reader() -> void:
	var calls: Array[String] = []
	var spy: Callable = func(path: String) -> Dictionary:
		calls.append(path)
		return {"ok": true, "mission": {"title": "Spy"}}
	var entries: Array[Dictionary] = MissionCatalog.entries(FIXTURES, spy)
	# The folder also holds other tests' scenarios (M10-T14's capital fights), so the count is the folder's own.
	var json_files: int = 0
	for file: String in DirAccess.get_files_at(FIXTURES):
		if file.get_extension() == "json":
			json_files += 1
	assert_gte(json_files, 4, "the four mission fixtures at least")
	assert_eq(calls.size(), json_files, "every .json in the folder is offered to the reader")
	assert_eq(entries.size(), json_files)
	# The shipped scenarios load through the real loader whatever they hold.
	for entry: Dictionary in MissionCatalog.entries():
		assert_true(entry.has("id") and entry.has("title") and entry.has("briefing"))


## M8 D79: a block's `order` puts a mission ahead of the others (the tutorial leads the Campaign list); the rest go by id.
func test_missions_list_by_their_order_then_by_id() -> void:
	var read: Callable = func(path: String) -> Dictionary:
		var block: Dictionary = {"title": path.get_file().get_basename()}
		if path.get_file() == "mission_second.json":
			block["order"] = 0
		return {"ok": true, "mission": block}
	var ids: Array = MissionCatalog.entries(FIXTURES, read).map(func(e: Dictionary) -> StringName: return e["id"])
	assert_eq(ids[0], &"mission_second")
	var real: Array[Dictionary] = MissionCatalog.entries()
	assert_eq(real[0]["id"], &"tutorial", "the tutorial is offered first")


# --- The test scenarios: every loadable scenario that is not a mission -------------------------------------------------


func test_a_scenario_without_a_mission_block_is_a_test_scenario() -> void:
	var ids: Array[StringName] = []
	for entry: Dictionary in MissionCatalog.test_scenarios(FIXTURES, _read):
		ids.append(entry["id"])
	assert_has(ids, &"mission_plain", "a scenario that loads and has no block defaults to the test scenarios")
	assert_does_not_have(ids, &"mission_demo", "a mission is not listed twice")
	assert_does_not_have(ids, &"mission_second")
	assert_does_not_have(ids, &"mission_broken", "a file that does not load is in neither list")


func test_free_flight_is_in_neither_list() -> void:
	var reads_free_flight: Callable = func(_path: String) -> Dictionary: return {"ok": true, "mission": {}}
	var dir: String = "res://data/scenarios/"
	var ids: Array[StringName] = []
	for entry: Dictionary in MissionCatalog.test_scenarios(dir, reads_free_flight):
		ids.append(entry["id"])
	assert_does_not_have(ids, &"free_flight")
	assert_has(ids, &"dogfight")
	for entry: Dictionary in MissionCatalog.entries(dir):
		assert_ne(entry["id"], &"free_flight")


func test_a_test_scenario_carries_its_title_and_description_else_its_id_made_readable() -> void:
	var read: Callable = func(path: String) -> Dictionary:
		if path.get_file() == "mission_plain.json":
			return {"ok": true, "mission": {}, "title": "Plain Arena", "description": "Nothing here."}
		return {"ok": true, "mission": {}}
	var entries: Array[Dictionary] = MissionCatalog.test_scenarios(FIXTURES, read)
	var by_id: Dictionary = {}
	for entry: Dictionary in entries:
		by_id[entry["id"]] = entry
	assert_eq(by_id[&"mission_plain"]["title"], "Plain Arena")
	assert_eq(by_id[&"mission_plain"]["description"], "Nothing here.")
	assert_eq(by_id[&"mission_second"]["title"], "Mission second")
	assert_eq(by_id[&"mission_second"]["description"], "")


func test_the_missions_and_the_test_scenarios_never_share_a_scenario() -> void:
	var missions: Array[StringName] = []
	for entry: Dictionary in MissionCatalog.entries():
		missions.append(entry["id"])
	assert_eq(missions, [&"tutorial", &"civilian_escort"] as Array[StringName], "the real missions opt in with a block")
	for entry: Dictionary in MissionCatalog.test_scenarios():
		assert_does_not_have(missions, entry["id"])
	var files: int = 0
	for file: String in DirAccess.get_files_at(GameFlow.SCENARIO_DIR):
		if file.get_extension() == "json" and file != "free_flight.json":
			files += 1
	assert_eq(MissionCatalog.entries().size() + MissionCatalog.test_scenarios().size(), files, "every other scenario is listed once")


func test_the_loader_passes_the_title_and_description_through() -> void:
	var result: Dictionary = ScenarioLoader.load(GameFlow.scenario_path(&"dogfight"))
	assert_eq(result["title"], "Dogfight")
	assert_false(String(result["description"]).is_empty())
	var bad: Dictionary = ScenarioLoader.parse('{"scenario_id": "x", "title": 3, "player": {}}')
	assert_false(bad["ok"])
	assert_string_contains(String(bad["error"]), "title must be a string")


func test_the_test_scenarios_go_by_title() -> void:
	var titles: Array = MissionCatalog.test_scenarios().map(func(entry: Dictionary) -> String: return String(entry["title"]).to_lower())
	var sorted: Array = titles.duplicate()
	sorted.sort()
	assert_eq(titles, sorted)


func test_no_text_of_the_menu_talks_to_a_developer() -> void:
	var banned := RegEx.create_from_string("M\\d+-T\\d+|`|\\bconsole\\b|\\w+_\\w+")
	for entry: Dictionary in MissionCatalog.test_scenarios():
		assert_null(banned.search(String(entry["title"]) + " " + String(entry["description"])), String(entry["id"]))
	for entry: Dictionary in MissionCatalog.entries():
		assert_null(banned.search(String(entry["title"]) + " " + String(entry["briefing"])), String(entry["id"]))


func test_a_scenarios_title_is_found_by_its_id() -> void:
	assert_eq(MissionCatalog.title_of(&"dogfight"), "Dogfight")
	assert_eq(MissionCatalog.title_of(&"civilian_escort"), String(MissionCatalog.entries()[1]["title"]))
	assert_eq(MissionCatalog.title_of(&"no_such_run"), "No such run", "one that is not there is named from its id")

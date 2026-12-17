class_name MissionCatalog
extends RefCounted
## What the front end lists from `data/scenarios/` (architecture §18, D57), read through `ScenarioLoader`: a new file is a new
## entry and never an edit here. A scenario with a `mission` block is a mission (the "New game" list); every other scenario
## that loads is a test scenario (the "Test scenarios" list), so a new scenario lands under test scenarios until its author
## gives it a block. A file that does not load is in neither list. `free_flight` is neither: only "Free flight" starts it.

## The one scenario that belongs to no list: the Free flight page starts it with its own request.
const FREE_FLIGHT_ID: StringName = &"free_flight"


## Missions in `dir`, by their block's `order` (lowest first: the tutorial leads the list, M8 D79) and then by id: `{id: StringName, title: String, briefing: String}`. `read` turns a path into a loaded scenario
## (`ScenarioLoader.load` by default); the block is the loader's `mission` entry.
static func entries(dir: String = GameFlow.SCENARIO_DIR, read: Callable = ScenarioLoader.load) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for found: Dictionary in _loaded(dir, read):
		var block: Variant = (found["scenario"] as Dictionary).get("mission")
		if not (block is Dictionary) or (block as Dictionary).is_empty():
			continue  # the loader reports "no mission" as an empty block
		var id: String = found["id"]
		out.append({
			"id": StringName(id),
			"title": _title_of(String((block as Dictionary).get("title", "")), id),
			"briefing": String((block as Dictionary).get("briefing", "")),
			"order": int((block as Dictionary).get("order", ScenarioLoader.MISSION_ORDER)),
		})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a["order"] < b["order"] if a["order"] != b["order"] else String(a["id"]) < String(b["id"]))
	return out


## The scenarios in `dir` that are not missions, by id: `{id: StringName, title: String, description: String}`. The title is the
## file's root `title`, else the id made readable; the description is its root `description`.
static func test_scenarios(dir: String = GameFlow.SCENARIO_DIR, read: Callable = ScenarioLoader.load) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for found: Dictionary in _loaded(dir, read):
		var scenario: Dictionary = found["scenario"]
		var block: Variant = scenario.get("mission")
		var id: String = found["id"]
		if id == String(FREE_FLIGHT_ID) or (block is Dictionary and not (block as Dictionary).is_empty()):
			continue
		out.append({
			"id": StringName(id),
			"title": _title_of(String(scenario.get("title", "")), id),
			"description": String(scenario.get("description", "")),
		})
	return out


static func _title_of(title: String, id: String) -> String:
	return title if not title.is_empty() else id.replace("_", " ").capitalize()


# The scenario files in `dir` that load, by file name: `{id: String, scenario: Dictionary}`. One that does not load is warned about.
static func _loaded(dir: String, read: Callable) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not DirAccess.dir_exists_absolute(dir):
		return out
	var files: PackedStringArray = DirAccess.get_files_at(dir)
	files.sort()
	for file: String in files:
		if file.get_extension() != "json":
			continue
		var scenario: Variant = read.call(dir.path_join(file))
		if not (scenario is Dictionary) or not bool((scenario as Dictionary).get("ok", false)):
			var why: Variant = (scenario as Dictionary).get("error", "") if scenario is Dictionary else "not a scenario"
			push_warning("MissionCatalog: %s is not listed: %s" % [file, why])
			continue
		out.append({"id": file.get_basename(), "scenario": scenario})
	return out

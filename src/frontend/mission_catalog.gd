class_name MissionCatalog
extends RefCounted
## What the front end lists from `data/scenarios/` (architecture §18, D57), read through `ScenarioLoader`: a new file is a new
## entry and never an edit here. A scenario with a `mission` block is a mission (the "Campaign" list); every other scenario
## that loads is a test scenario (the "Test scenarios" list), so a new scenario lands under test scenarios until its author
## gives it a block. A file that does not load is in neither list. `free_flight` is neither: only "Free flight" starts it.

## The one scenario that belongs to no list: the Free flight page starts it with its own request.
const FREE_FLIGHT_ID: StringName = &"free_flight"

static var _titles: Dictionary[StringName, String] = {}


## Missions in `dir`, by their block's `order` (lowest first: the tutorial leads the list, M8 D79) and then by id: `{id: StringName, title: String, briefing: String, order: int, objectives: Array}`. `read` turns a path into a loaded scenario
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
			"title": _title_in(found["scenario"], id),
			"briefing": String((block as Dictionary).get("briefing", "")),
			"order": int((block as Dictionary).get("order", ScenarioLoader.MISSION_ORDER)),
			"objectives": (block as Dictionary).get("objectives", []),
		})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a["order"] < b["order"] if a["order"] != b["order"] else String(a["id"]) < String(b["id"]))
	return out


## The scenarios in `dir` that are not missions, by title: `{id: StringName, title: String, description: String}`. The title is the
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
			"title": _title_in(scenario, id),
			"description": String(scenario.get("description", "")),
		})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return String(a["title"]).naturalnocasecmp_to(String(b["title"])) < 0)
	return out


## The title of scenario `id` as the lists show it: its mission's, else its own, else the id made readable.
static func title_of(id: StringName) -> String:
	if not _titles.has(id):
		var path: String = GameFlow.scenario_path(id)
		_titles[id] = _title_in(JsonFile.object_if_any(path) if FileAccess.file_exists(path) else {}, String(id))
	return _titles[id]


## An id as words: `ship_showcase` reads "Ship showcase".
static func readable(id: String) -> String:
	var words: String = id.replace("_", " ").strip_edges()
	return words.left(1).to_upper() + words.substr(1)


static func _title_in(scenario: Dictionary, id: String) -> String:
	var block: Variant = scenario.get("mission")
	var title: String = String((block as Dictionary).get("title", "")) if block is Dictionary else ""
	if title.is_empty():
		title = String(scenario.get("title", ""))
	return title if not title.is_empty() else readable(id)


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

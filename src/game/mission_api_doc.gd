class_name MissionApiDoc
extends RefCounted
## `docs/missions/api.md`: the verbs a mission script calls on `m`, the trigger kinds and builders and the `MissionKit` helpers,
## written from the doc comments of `MissionApi`, `TriggerSpec` and `MissionKit`. `scripts/gen_mission_api.sh` writes it; `test_mission_api_doc.gd` fails while it is stale or a
## public method is in neither `GROUPS` nor `RUNNER_ONLY`.

const OUT_PATH: String = "res://docs/missions/api.md"
## The facade whose public methods are the script's surface, and the base class behind it that holds the runner side.
const SOURCE_PATH: String = "res://src/mission/mission_api.gd"
const CORE_PATH: String = "res://src/mission/mission_api_core.gd"
## The trigger builders' and the shared helpers' sources: every public function is listed, with its whole signature.
const BUILDER_PATH: String = "res://src/mission/trigger_spec.gd"
const KIT_PATH: String = "res://src/mission/mission_kit.gd"
## TriggerSpec's public functions that read JSON rather than build a trigger.
const NOT_BUILDERS: Array[String] = ["from_dict", "validate"]

## The verb groups, in page order: title and the verbs under it. The one place that says what a script may call.
const GROUPS: Array[Dictionary] = [
	{"title": "Waits", "verbs": ["say", "brief", "catch_up", "wait", "until", "until_objective", "player_did", "cinematic", "check", "run_checks", "watch_checks"]},
	{"title": "World", "verbs": ["spawn", "depart", "send", "transient", "fly_route", "hold_route_end", "put", "dismiss", "fly",
			"demo", "pilot", "join_flight", "leave_flight", "gather", "gate_point", "dock_at", "undock", "lay_minefield",
			"spawn_fleet", "send_fleet_away"]},
	{"title": "Objectives and HUD", "verbs": ["objective_add", "objective_subject", "objective_complete", "objective_fail", "waypoint", "show_hull",
			"clock_start", "clock_strike", "clock_stop", "lock_controls", "end"]},
	{"title": "Station", "verbs": ["launch_from", "launch_squadron", "tour", "traffic", "scramble", "raid_station", "station_grid",
			"own_dock_offer"]},
	{"title": "Capitals", "verbs": ["set_capital_orders", "set_cutscene_death", "set_player_standing"]},
	{"title": "Queries", "verbs": ["time_s", "alive", "objective_state", "filled", "fact", "hold_of", "player_target", "noted"]},
	{"title": "Bookkeeping", "verbs": ["when", "note", "checkpoint", "debrief_line", "award_rank"]},
]

## Public methods the runner, the pause menu and the tests call; a script never does, so the page leaves them out.
const RUNNER_ONLY: Array[String] = ["closing_line_for", "load_cinematics", "begin", "tick", "settle", "skip", "is_skipping", "goto",
		"opening_skippable", "skip_opening", "player_destroyed", "station_destroyed", "release", "has_ended", "is_running", "step_name",
		"step_index", "steps", "live_trigger_count", "watched", "skip_offered", "take_skip", "resume", "remarks_said",
		"name_menus_with"]

const BEGIN: String = "<!-- generated:api -->"
const END: String = "<!-- /generated:api -->"


## `{name: {"sig": text, "doc": first sentence, "await": bool}}` for every public method of the source at `path`, from its
## text, in source order.
static func methods(path: String = SOURCE_PATH) -> Dictionary:
	var out: Dictionary = {}
	var lines: PackedStringArray = _joined_signatures(FileAccess.get_file_as_string(path).split("\n"))
	var head: RegEx = RegEx.create_from_string("^(static )?func ([a-z][a-z0-9_]*)\\((.*)\\)( -> (.+))?:$")
	var current: String = ""
	var doc: PackedStringArray = PackedStringArray()
	for line: String in lines:
		var found: RegExMatch = head.search(line)
		if found != null:
			current = found.get_string(2)
			var sig: String = "%s(%s)" % [current, found.get_string(3)]
			var ret: String = found.get_string(5)
			if not ret.is_empty() and ret != "void":
				sig += " -> " + ret
			out[current] = {"sig": sig, "doc": _first_sentence(" ".join(doc)), "await": false}
			doc.clear()
		elif line.begins_with("##"):
			doc.append(line.trim_prefix("##").strip_edges())
		else:
			if line.begins_with("\t") and not current.is_empty() and line.contains("await "):
				(out[current] as Dictionary)["await"] = true
			elif not line.begins_with("\t") and not line.strip_edges().is_empty():
				current = ""
			doc.clear()
	return out


## The names of the public methods of the facade and its base class.
static func public_names() -> PackedStringArray:
	return PackedStringArray(methods().keys() + methods(CORE_PATH).keys())


## The verb names of every group, in page order.
static func verbs() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for group: Dictionary in GROUPS:
		out.append_array(PackedStringArray(group["verbs"]))
	return out


## The page text between the markers.
static func render() -> String:
	var all: Dictionary = methods()
	var out: String = ""
	for group: Dictionary in GROUPS:
		out += "\n### %s\n\n" % group["title"]
		for verb: String in group["verbs"]:
			var entry: Dictionary = all.get(verb, {})
			var line: String = "- `m.%s`" % entry.get("sig", verb + "(?)")
			if bool(entry.get("await", false)):
				line = "- `await m.%s`" % entry["sig"]
			if not str(entry.get("doc", "")).is_empty():
				line += ": " + str(entry["doc"])
			out += line + "\n"
	out += "\n### Trigger kinds\n\n"
	out += "Built from JSON (`kind` plus the keys) or by a builder below; key details in `scenario-schema.md`.\n\n"
	for kind: StringName in TriggerSpec.KINDS:
		out += "- `%s`: %s\n" % [kind, ", ".join(PackedStringArray(TriggerSpec.KIND_KEYS[kind]))]
	out += "\n### Trigger builders\n\n"
	out += "`proximity` and `near_point` return a `TriggerProximity`: set its `place_at` (a `UniversePos`) to choose where a skip\n"
	out += "puts the actor (a mark on the way, not the goal itself).\n\n"
	out += _listed("TriggerSpec", methods(BUILDER_PATH), NOT_BUILDERS)
	out += "\n### MissionKit\n\n"
	out += _listed("MissionKit", methods(KIT_PATH), [])
	return out


# One line per public function of `all` not in `skip`: `prefix.signature` and its doc sentence.
static func _listed(prefix: String, all: Dictionary, skip: Array[String]) -> String:
	var out: String = ""
	for name: String in all:
		if not skip.has(name):
			var entry: Dictionary = all[name]
			out += "- `%s.%s`%s\n" % [prefix, entry["sig"], "" if str(entry["doc"]).is_empty() else ": " + str(entry["doc"])]
	return out


# `lines` with each function signature that wraps over several lines joined into one.
static func _joined_signatures(lines: PackedStringArray) -> PackedStringArray:
	var out := PackedStringArray()
	var i: int = 0
	while i < lines.size():
		var line: String = lines[i]
		while (line.begins_with("func ") or line.begins_with("static func ")) and not line.ends_with(":") and i + 1 < lines.size():
			i += 1
			line += " " + lines[i].strip_edges()
		out.append(line)
		i += 1
	return out


## `page` with the text between the markers replaced by `render()`; unchanged when it holds no markers.
static func splice(page: String) -> String:
	var a: int = page.find(BEGIN)
	var b: int = page.find(END)
	if a < 0 or b < a:
		return page
	return page.substr(0, a + BEGIN.length()) + "\n" + render() + "\n" + page.substr(b)


## The doc comment's first sentence, task and decision ids dropped, kept short.
static func _first_sentence(text: String) -> String:
	var clean: RegEx = RegEx.create_from_string("\\s*\\([^()]*\\b[MDQT]\\d+\\b[^()]*\\)")
	var s: String = clean.sub(text, "", true).strip_edges()
	var cut: int = s.find(". ")
	if cut >= 0:
		s = s.substr(0, cut + 1)
	return s

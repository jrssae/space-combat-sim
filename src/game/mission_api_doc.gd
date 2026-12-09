class_name MissionApiDoc
extends RefCounted
## `docs/missions/api.md`: the verbs a mission script calls on `m` and the trigger kinds, written from `MissionApi`'s doc
## comments and `TriggerSpec`. `scripts/gen_mission_api.sh` writes it; `test_mission_api_doc.gd` fails while it is stale or a
## public method is in neither `GROUPS` nor `RUNNER_ONLY`.

const OUT_PATH: String = "res://docs/missions/api.md"
## The file whose public methods are the script's surface (a facade later keeps the same comments).
const SOURCE_PATH: String = "res://src/mission/mission_api.gd"

## The verb groups, in page order: title and the verbs under it. The one place that says what a script may call.
const GROUPS: Array[Dictionary] = [
	{"title": "Waits", "verbs": ["say", "wait", "until", "until_objective", "player_did", "cinematic", "check", "run_checks"]},
	{"title": "World", "verbs": ["spawn", "depart", "send", "transient", "fly_route", "hold_route_end", "put", "dismiss", "fly",
			"demo", "pilot", "join_flight", "leave_flight", "gather", "gate_point", "dock_at", "undock", "lay_minefield"]},
	{"title": "Objectives and HUD", "verbs": ["objective_add", "objective_complete", "objective_fail", "waypoint", "show_hull",
			"lock_controls", "end"]},
	{"title": "Station", "verbs": ["launch_from", "launch_squadron", "tour", "traffic", "scramble", "raid_station",
			"own_dock_offer"]},
	{"title": "Capitals", "verbs": ["set_capital_orders"]},
	{"title": "Queries", "verbs": ["time_s", "alive", "objective_state", "filled", "fact", "player_target", "noted"]},
	{"title": "Bookkeeping", "verbs": ["when", "note", "checkpoint", "debrief_line", "award_rank"]},
]

## Public methods the runner, the pause menu and the tests call; a script never does, so the page leaves them out.
const RUNNER_ONLY: Array[String] = ["closing_line_for", "load_cinematics", "begin", "tick", "settle", "skip", "is_skipping", "goto",
		"opening_skippable", "skip_opening", "player_destroyed", "station_destroyed", "release", "has_ended", "is_running", "step_name",
		"step_index", "steps", "live_trigger_count", "watched", "skip_offered", "take_skip"]

const BEGIN: String = "<!-- generated:api -->"
const END: String = "<!-- /generated:api -->"


## `{name: {"sig": text, "doc": first sentence, "await": bool}}` for every public method of the source, from its text.
static func methods() -> Dictionary:
	var out: Dictionary = {}
	var lines: PackedStringArray = FileAccess.get_file_as_string(SOURCE_PATH).split("\n")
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


## The names of the source's public methods.
static func public_names() -> PackedStringArray:
	return PackedStringArray(methods().keys())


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
	out += "Built from JSON (`kind` plus the keys) or by `TriggerSpec.<kind>(...)`; key details in `scenario-schema.md`.\n\n"
	for kind: StringName in TriggerSpec.KINDS:
		out += "- `%s`: %s\n" % [kind, ", ".join(PackedStringArray(TriggerSpec.KIND_KEYS[kind]))]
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

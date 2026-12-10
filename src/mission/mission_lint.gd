class_name MissionLint
extends RefCounted
## Checks a mission's scenario, script and dialog before it is flown, for what a dry run cannot see: a run follows one path
## through the script, so a typo on a path it skips waits for a player to find it. Every problem reads
## `<file>:<line>: <check>: <what is wrong>`, so an author can go straight to the place. `scripts/mission_check.sh` runs it
## first, then the dry run, the skip run and the mission's own test.
##
## The script is read as text: only literals are checked (`m.say(&"id")`, `"profile": "raider"`), as an id built at run time
## cannot be known without running it.

## The checks, in the order they run. Each has a broken fixture under `tests/fixtures/missions/broken/<check>.json`.
const CHECKS: Array[StringName] = [&"loads", &"steps", &"dialog", &"words", &"cinematics", &"actors", &"anchor"]

const _LITERAL: String = "&?\"((?:[^\"\\\\]|\\\\.)*)\""
const _SAY: String = "\\b(?:say|dialog_finished)\\(\\s*" + _LITERAL
const _ELSE: String = "^\\s*if\\b.*\\belse\\s+&?\"([^\"]+)\""
const _CINEMATIC: String = "\\bcinematic\\(\\s*" + _LITERAL
const _TYPE: String = "(\"behaviour\"\\s*:\\s*\\{\\s*)?\"type\"\\s*:\\s*\"([^\"]+)\""

var problems: PackedStringArray = PackedStringArray()
var _path: String = ""
var _text: String = ""
var _scenario: Dictionary = {}
var _block: Dictionary = {}
var _script_path: String = ""
var _script_lines: PackedStringArray = PackedStringArray()


## Every problem of mission `id` (`data/scenarios/<id>.json`); empty when it passes.
static func check_mission(id: StringName) -> PackedStringArray:
	return check_file(GameFlow.scenario_path(id))


## Every problem of the mission scenario at `path`; empty when it passes.
static func check_file(path: String) -> PackedStringArray:
	var lint := MissionLint.new()
	lint.run(path)
	return lint.problems


## Runs every check on the scenario at `path`. A scenario that does not load stops here, as the rest reads what it loaded.
func run(path: String) -> void:
	_path = path
	_text = FileAccess.get_file_as_string(path)
	if not _check_loads():
		return
	_check_steps()
	_check_dialog()
	_check_words()
	_check_cinematics()
	_check_actors()
	_check_anchor()


# --- the checks --------------------------------------------------------------------------------------------------------------


# The scenario loads, holds a mission block and carries its file's name as its id.
func _check_loads() -> bool:
	if not FileAccess.file_exists(_path):
		_add(_path, 1, &"loads", "no such file")
		return false
	var made: Dictionary = ScenarioLoader.load(_path)
	if not bool(made.get("ok", false)):
		var error: String = String(made.get("error", "")).trim_prefix(_path + ": ")
		_add(_path, _line_in(_text, _quoted_in(error)), &"loads", error)
		return false
	_scenario = made
	_block = made.get("mission", {})
	if _block.is_empty():
		_add(_path, 1, &"loads", "no mission block, so New game does not list it")
		return false
	var id: String = String(made.get("scenario_id", ""))
	if id != _path.get_file().get_basename():
		_add(_path, _line_in(_text, "\"%s\"" % id), &"loads", "scenario_id '%s' is not the file's name '%s'" % [
				id, _path.get_file().get_basename()])
	return true


# The script exists, compiles, extends MissionScript and has a method for every step it lists.
func _check_steps() -> void:
	_script_path = String(_block.get("script", ""))
	if _script_path.is_empty():
		_add(_path, _line_in(_text, "\"mission\""), &"steps", "the mission block names no script")
		return
	if not FileAccess.file_exists(_script_path):
		_add(_path, _line_in(_text, _script_path), &"steps", "the script %s does not exist" % _script_path)
		_script_path = ""
		return
	_script_lines = FileAccess.get_file_as_string(_script_path).split("\n")
	var gd: GDScript = load(_script_path) as GDScript
	if gd == null or not gd.can_instantiate():
		_add(_script_path, 1, &"steps", "does not compile (the errors above say where)")
		return
	var made: Variant = gd.new()
	if not (made is MissionScript):
		_add(_script_path, 1, &"steps", "does not extend MissionScript")
		return
	var script: MissionScript = made
	if script.steps().is_empty():
		_add(_script_path, _script_line_of("func steps("), &"steps", "steps() lists no step")
		return
	var why: String = script.check_steps()
	if not why.is_empty():
		var step: String = why.get_slice(" ", why.get_slice_count(" ") - 1)
		var line: int = _script_line_of("&\"%s\"" % step)
		_add(_script_path, line if line > 1 else _script_line_of("func steps("), &"steps", why)


# Every line the script says or waits for, every objective's dialog line and every closing line is in the dialog file, and
# the file's speakers are known.
func _check_dialog() -> void:
	var dialog_path: String = String(_block.get("dialog", ""))
	var said: Array[Dictionary] = _said_lines()
	for raw: Variant in _objective_triggers():
		var trigger: Dictionary = raw
		if trigger.get("kind") == "dialog_finished" and trigger.get("line") is String:
			said.append({"id": trigger["line"], "file": _path, "line": _line_in(_text, "\"%s\"" % trigger["line"])})
	var closing: Dictionary = _block.get("closing_lines", {})
	for reason: Variant in closing:
		var id: String = str(closing[reason])
		said.append({"id": id, "file": _path, "line": _line_in(_text, "\"%s\"" % id), "closing": str(reason)})
	if dialog_path.is_empty():
		if not said.is_empty():
			_add(_path, _line_in(_text, "\"mission\""), &"dialog", "lines are said but the mission block names no dialog file")
		return
	var made: Dictionary = DialogBook.load_file(dialog_path)
	if not bool(made["ok"]):
		var error: String = String(made["error"])
		var source: String = DialogBook.SPEAKERS_PATH if error.begins_with(DialogBook.SPEAKERS_PATH) else dialog_path
		var text: String = FileAccess.get_file_as_string(source)
		_add(source, _line_in(text, _quoted_in(error, true)), &"dialog", error.trim_prefix(source + ": "))
		return
	var book: DialogBook = made["book"]
	for entry: Dictionary in said:
		if book.has_line(StringName(String(entry["id"]))):
			continue
		var what: String = "closing line '%s' (for \"%s\")" % [entry["id"], entry["closing"]] if entry.has("closing") \
				else "line '%s'" % entry["id"]
		_add(entry["file"], entry["line"], &"dialog", "%s is not in %s" % [what, dialog_path])


# Every ship type, behaviour type, AI profile, order, formation, fact and player action the script names is a known word.
func _check_words() -> void:
	var type_pattern: RegEx = RegEx.create_from_string(_TYPE)
	var rules: Array[Dictionary] = _word_rules()
	for i: int in _script_lines.size():
		var code: String = _code(_script_lines[i])
		for found: RegExMatch in type_pattern.search_all(code):
			var word: String = found.get_string(2)
			if not found.get_string(1).is_empty():
				_word(i + 1, word, BrainFactory.BEHAVIOURS, "behaviour type")
			elif StringName(word) != ScenarioLoader.RANDOM_CIVILIAN and not ShipCatalog.has_type(StringName(word)):
				_add(_script_path, i + 1, &"words", "unknown ship type '%s' (the ids: docs/catalogue/ships.md)" % word)
		for rule: Dictionary in rules:
			for found: RegExMatch in (rule["regex"] as RegEx).search_all(code):
				_word(i + 1, found.get_string(1), rule["words"], rule["what"])


# Every shot keeps the take length rule and frames only actors in play at the start; every shot the script plays exists.
func _check_cinematics() -> void:
	var shots: Dictionary = _scenario.get("cinematics", {})
	var present: PackedStringArray = _start_actors()
	for raw_id: Variant in shots:
		var shot_id: String = str(raw_id)
		var at: int = _line_in(_text, "\"%s\"" % shot_id)
		var made: Dictionary = CinematicShot.from_dict(StringName(shot_id), shots[raw_id])
		if not bool(made["ok"]):
			_add(_path, at, &"cinematics", String(made["error"]))
			continue
		var shot: CinematicShot = made["shot"]
		for k: int in shot.take_count():
			var length: float = shot.take_length_s(k)
			if length < CinematicShot.MIN_TAKE_S - 1e-6 or length > shot.max_take_s() \
					or (not shot.feature and length >= CinematicShot.MAX_TAKE_S):
				_add(_path, at, &"cinematics", "shot '%s' take %d lasts %.2f s; a take lasts %s s or more and under %s s (up to %s s with feature: true)" % [
						shot_id, k, length, CinematicShot.MIN_TAKE_S, CinematicShot.MAX_TAKE_S, CinematicShot.MAX_FEATURE_S])
		for actor: String in shot.actors():
			if not present.has(actor):
				_add(_path, _line_in(_text, "\"%s\"" % actor, at), &"cinematics",
						"shot '%s' frames '%s', which is not in play at the start (%s)" % [shot_id, actor, ", ".join(present)])
	var pattern: RegEx = RegEx.create_from_string(_CINEMATIC)
	for i: int in _script_lines.size():
		for found: RegExMatch in pattern.search_all(_code(_script_lines[i])):
			if not shots.has(found.get_string(1)):
				_add(_script_path, i + 1, &"cinematics", "plays shot '%s', which the scenario's cinematics lack" % found.get_string(1))


# Every actor an objective's trigger or subject names is one a spawn, a prop, a jumpgate, a wing or the script can produce.
func _check_actors() -> void:
	var names: PackedStringArray = _start_actors()
	for wave: Dictionary in _scenario.get("waves", []):
		for spawn: Dictionary in wave.get("spawns", []):
			names.append(String(spawn.get("name", "")))
	var patterns: Array[RegEx] = _script_name_patterns(names)
	for wing: Dictionary in _scenario.get("wings", []):
		patterns.append(RegEx.create_from_string("^%s \\d+$" % _escaped(String(wing["name"]))))
	var system := StringName(str(_scenario.get("system_id", "local")))
	for objective: Dictionary in _block.get("objectives", []):
		var actors := PackedStringArray()
		if objective.get("subject") is String:
			actors.append(objective["subject"])
		for key: String in ["success", "fail"]:
			var made: Dictionary = TriggerSpec.from_dict(objective[key], system) if objective.has(key) else {}
			if bool(made.get("ok", false)):
				actors.append_array((made["trigger"] as Trigger).actors())
		for actor: String in actors:
			if actor != "player" and not names.has(actor) and not _matches_any(actor, patterns):
				_add(_path, _line_in(_text, "\"%s\"" % actor), &"actors",
						"objective '%s' names '%s', which no spawn, prop, jumpgate, wing or script string produces" % [
						objective.get("id", ""), actor])


# A declared anchor rides a place, or circles a body, that `data/star_systems.json` has in the scenario's system.
func _check_anchor() -> void:
	var spec: Dictionary = _scenario.get("frame", {})
	if not bool(spec.get("declared", false)):
		return
	var at: int = _line_in(_text, "\"anchor\"")
	var system_id := StringName(str(_scenario.get("system_id", "local")))
	var system: StarSystem = StarSystem.load_system(system_id)
	if not system.errors.is_empty():
		_add(_path, _line_in(_text, "\"system_id\""), &"anchor", "; ".join(system.errors))
		return
	var id := StringName(str(spec["id"]))
	if spec["kind"] == ScenarioFrame.KIND_PLACE and not system.place_ids.has(id):
		_add(_path, _line_in(_text, "\"%s\"" % id, at), &"anchor", "place '%s' is not a place of %s in %s (places: %s)" % [
				id, system_id, StarSystem.PATH, ", ".join(PackedStringArray(system.place_ids))])
	elif spec["kind"] != ScenarioFrame.KIND_PLACE and not system.body_ids.has(id):
		_add(_path, _line_in(_text, "\"%s\"" % id, at), &"anchor", "body '%s' is not a body of %s in %s (bodies: %s)" % [
				id, system_id, StarSystem.PATH, ", ".join(PackedStringArray(system.body_ids))])


# --- reading the files -------------------------------------------------------------------------------------------------------


# The line ids the script says or waits for, with where: `{id, file, line}`.
func _said_lines() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var call: RegEx = RegEx.create_from_string(_SAY)
	var other: RegEx = RegEx.create_from_string(_ELSE)
	for i: int in _script_lines.size():
		var code: String = _code(_script_lines[i])
		var ids := PackedStringArray()
		for found: RegExMatch in call.search_all(code):
			ids.append(found.get_string(1))
			var otherwise: RegExMatch = other.search(code.substr(found.get_end()))  # `say(&"a" if x else &"b")`
			if otherwise != null:
				ids.append(otherwise.get_string(1))
		for id: String in ids:
			if not id.contains("%") and not id.contains("{"):
				out.append({"id": id, "file": _script_path, "line": i + 1})
	return out


# Every trigger the mission block's objectives hold.
func _objective_triggers() -> Array:
	var out: Array = []
	for objective: Dictionary in _block.get("objectives", []):
		for key: String in ["success", "fail"]:
			if objective.get(key) is Dictionary:
				out.append(objective[key])
	return out


# The actors in play when the mission starts: the player, the props, the jumpgates and the ships placed at load.
func _start_actors() -> PackedStringArray:
	var out := PackedStringArray(["player"])
	for key: String in ["props", "jumpgates", "spawns"]:
		for entry: Dictionary in _scenario.get(key, []):
			var name: String = String(entry.get("name", ""))
			if not name.is_empty() and not out.has(name):
				out.append(name)
	return out


# Every string literal of the script as a name, added to `names`; a format string (`"RAIDER %d"`) comes back as a pattern.
func _script_name_patterns(names: PackedStringArray) -> Array[RegEx]:
	var patterns: Array[RegEx] = []
	var literal: RegEx = RegEx.create_from_string(_LITERAL)
	for line: String in _script_lines:
		for found: RegExMatch in literal.search_all(_code(line)):
			var text: String = found.get_string(1)
			if text.contains("%d") or text.contains("%s"):
				var source: String = _escaped(text).replace("%d", "\\d+").replace("%s", ".+")
				patterns.append(RegEx.create_from_string("^%s$" % source))
			elif not names.has(text):
				names.append(text)
	return patterns


static func _word_rules() -> Array[Dictionary]:
	var profiles: Array = AiProfile.PATHS.keys()
	return [
		_rule("\"profile\"\\s*:\\s*\"([^\"]+)\"", profiles, "AI profile"),
		_rule("\\.pilot\\([^,()]+,\\s*\"([^\"]+)\"", profiles, "AI profile"),
		_rule("\"orders?\"\\s*:\\s*\"([^\"]+)\"", AiContext.ORDER_WORDS, "order"),
		_rule("\"formation\"\\s*:\\s*\"([^\"]+)\"", Formation.NAMES, "formation"),
		_rule("\\bfact\\(\\s*&?\"([^\"]+)\"", MissionFacts.NAMES, "mission fact"),
		_rule("\"fact\"\\s*:\\s*\"([^\"]+)\"", MissionFacts.NAMES, "mission fact"),
		_rule("\\b(?:player_did|input_performed)\\(\\s*&?\"([^\"]+)\"", PlayerActions.NAMES, "player action"),
		_rule("\"action\"\\s*:\\s*\"([^\"]+)\"", PlayerActions.NAMES, "player action"),
	]


static func _rule(pattern: String, words: Array, what: String) -> Dictionary:
	return {"regex": RegEx.create_from_string(pattern), "words": PackedStringArray(words), "what": what}


func _word(line: int, word: String, words: Variant, what: String) -> void:
	var known := PackedStringArray(words)
	if not known.has(word):
		_add(_script_path, line, &"words", "unknown %s '%s' (known: %s)" % [what, word, ", ".join(known)])


# --- helpers -----------------------------------------------------------------------------------------------------------------


func _add(file: String, line: int, check: StringName, what: String) -> void:
	problems.append("%s:%d: %s: %s" % [file.trim_prefix("res://"), maxi(line, 1), check, what])


# The 1-based line of `text` holding `needle`, searched from line `from`; 1 when it is not there.
static func _line_in(text: String, needle: String, from: int = 1) -> int:
	if needle.is_empty():
		return 1
	var lines: PackedStringArray = text.split("\n")
	for i: int in range(maxi(from - 1, 0), lines.size()):
		if lines[i].contains(needle):
			return i + 1
	return 1 if from <= 1 else _line_in(text, needle)


func _script_line_of(needle: String) -> int:
	return _line_in("\n".join(_script_lines), needle)


# The first (or `last`) word an error message quotes ('x' or "x"), with JSON's quotes, so its line can be found; "" when none.
static func _quoted_in(message: String, last: bool = false) -> String:
	var all: Array[RegExMatch] = RegEx.create_from_string("'([^']+)'|\"([^\"]+)\"").search_all(message)
	if all.is_empty():
		return ""
	var found: RegExMatch = all.back() if last else all.front()
	return "\"%s\"" % (found.get_string(1) if not found.get_string(1).is_empty() else found.get_string(2))


# A script line without a whole-line comment, so documentation examples are not read as code.
static func _code(line: String) -> String:
	return "" if line.strip_edges().begins_with("#") else line


static func _matches_any(text: String, patterns: Array[RegEx]) -> bool:
	for pattern: RegEx in patterns:
		if pattern.search(text) != null:
			return true
	return false


static func _escaped(text: String) -> String:
	var out: String = ""
	for c: String in text:
		out += "\\" + c if "\\^$.|?*+()[]{}".contains(c) else c
	return out

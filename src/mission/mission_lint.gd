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
const _SAY: String = "\\b(?:say|brief|dialog_finished)\\(\\s*" + _LITERAL
const _ELSE: String = "^\\s*if\\b.*\\belse\\s+&?\"([^\"]+)\""
const _CINEMATIC: String = "\\bcinematic\\(\\s*" + _LITERAL
const _TYPE: String = "\"type\"\\s*:\\s*\"([^\"]+)\""
## Where mission templates live, each `<id>/<id>.json` beside its script, dialog and test.
const TEMPLATE_DIR: String = "res://tests/fixtures/missions/templates/"
## The reasons a mission ends with (`MissionApi.end`'s callers), and the outcomes a closing line falls back on; a script's own
## `m.end(success, reason)` and "objective failed: <a primary objective>" add to them.
const REASONS: Array[String] = ["success", "failure", "player destroyed", "station destroyed", "every primary objective done"]

var problems: PackedStringArray = PackedStringArray()
## What the lint leaves to the dry run, said so the author knows it was not checked here; a note does not fail the lint.
var notes: PackedStringArray = PackedStringArray()
var _path: String = ""
var _text: String = ""
var _scenario: Dictionary = {}
var _block: Dictionary = {}
var _script_path: String = ""
var _script_lines: PackedStringArray = PackedStringArray()
var _ahead: Array[StringName] = []
var _reader: MissionScriptReader = MissionScriptReader.new(PackedStringArray())


## Every problem of mission `id` (`data/scenarios/<id>.json`); empty when it passes.
static func check_mission(id: StringName) -> PackedStringArray:
	return check_file(GameFlow.scenario_path(id))


## Every problem of the mission scenario at `path`; empty when it passes.
static func check_file(path: String) -> PackedStringArray:
	var lint := MissionLint.new()
	lint.run(path)
	return lint.problems


## A finished lint of `target`: a scenario's `res://` path, or a mission id of `data/scenarios/`. Its notes say what it left
## to the dry run.
static func of(target: String) -> MissionLint:
	var lint := MissionLint.new()
	lint.run(target if target.begins_with("res://") else GameFlow.scenario_path(StringName(target)))
	return lint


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
	_check_leads()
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
	var shipped: PackedStringArray = _ids_in(GameFlow.scenario_path(&"x").get_base_dir(), false)
	var other: String = id_clash(_path, shipped, _ids_in(TEMPLATE_DIR, true))
	if not other.is_empty():
		_add(_path, _line_in(_text, "\"scenario_id\""), &"loads", "the id is also %s; an id names the shipped mission first, so rename one" % [
				other.trim_prefix("res://")])
	return true


## The other scenario sharing the id of the one at `path` ("" when none), given the shipped ids and the template ids: an id names
## the shipped mission first, so a template or copy under a shipped id would have its test fly the shipped one.
static func id_clash(path: String, shipped: PackedStringArray, templates: PackedStringArray) -> String:
	var id: String = path.get_file().get_basename()
	var shipped_path: String = GameFlow.scenario_path(StringName(id))
	if path != shipped_path:
		return shipped_path if shipped.has(id) else ""
	return TEMPLATE_DIR.path_join(id).path_join("%s.json" % id) if templates.has(id) else ""


# The mission ids under `dir`: its `.json` files, or (`folders`) its `<id>/<id>.json` folders.
static func _ids_in(dir: String, folders: bool) -> PackedStringArray:
	var out := PackedStringArray()
	if folders:
		for name: String in DirAccess.get_directories_at(dir):
			if FileAccess.file_exists(dir.path_join(name).path_join("%s.json" % name)):
				out.append(name)
	else:
		for name: String in DirAccess.get_files_at(dir):
			if name.get_extension() == "json":
				out.append(name.get_basename())
	return out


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
	_reader = MissionScriptReader.new(_script_lines)
	var gd: GDScript = load(_script_path) as GDScript
	if gd == null or not gd.can_instantiate():
		_add(_script_path, 1, &"steps", "does not compile (the errors above say where)")
		return
	var made: Variant = gd.new()
	if not (made is MissionScript):
		_add(_script_path, 1, &"steps", "does not extend MissionScript")
		return
	var script: MissionScript = made
	_ahead = script.ahead_lines()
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
	for id: StringName in _ahead:
		said.append({"id": String(id), "file": _script_path, "line": _script_line_of("&\"%s\"" % id)})
	var closing: Dictionary = _block.get("closing_lines", {})
	var reasons: PackedStringArray = _end_reasons()
	for reason: Variant in closing:
		if not reasons.has(str(reason)):
			_add(_path, _line_in(_text, "\"%s\"" % reason), &"dialog", "closing_lines key \"%s\" is not a reason this mission ends with (%s)" % [
					reason, ", ".join(reasons)])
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


# Every ship type, behaviour type, AI profile, order, formation, fact and player action the script names is a known word. A
# `"type"` is read by the dictionary holding it: a spawn entry's names a ship, a behaviour block's a behaviour.
func _check_words() -> void:
	var code_lines: PackedStringArray = _reader.code.split("\n")
	for found: RegExMatch in RegEx.create_from_string(_TYPE).search_all(_reader.code):
		var word: String = found.get_string(1)
		var line: int = _reader.line_of(found.get_start())
		var ship: bool = StringName(word) == ScenarioLoader.RANDOM_CIVILIAN or ShipCatalog.has_type(StringName(word))
		var behaviour: bool = BrainFactory.BEHAVIOURS.has(StringName(word))
		match _reader.dict_role(found.get_start()):
			&"behaviour":
				_word(line, word, BrainFactory.BEHAVIOURS, "behaviour type")
			&"spawn":
				if behaviour and not ship:
					_add(_script_path, line, &"words", "'%s' is a behaviour type, not a ship type: a spawn's \"type\" is a ship id (%s), its behaviour goes in \"behaviour\"" % [
							word, "docs/catalogue/ships.md"])
				elif not ship:
					_add(_script_path, line, &"words", "unknown ship type '%s' (the ids: docs/catalogue/ships.md)" % word)
			_:
				if not ship and not behaviour:
					_add(_script_path, line, &"words", "unknown type '%s': no ship type (docs/catalogue/ships.md) or behaviour type (%s)" % [
							word, ", ".join(PackedStringArray(BrainFactory.BEHAVIOURS))])
	var rules: Array[Dictionary] = _word_rules()
	for i: int in code_lines.size():
		var code: String = code_lines[i]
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
				var why: String = "a parked capital, which the mission stage does not track (frame a point near it)" \
						if _capital_names().has(actor) else "not in play at the start (%s)" % ", ".join(present)
				_add(_path, _line_in(_text, "\"%s\"" % actor, at), &"cinematics", "shot '%s' frames '%s', which is %s" % [
						shot_id, actor, why])
	var pattern: RegEx = RegEx.create_from_string(_CINEMATIC)
	for i: int in _script_lines.size():
		for found: RegExMatch in pattern.search_all(_code(_script_lines[i])):
			if not shots.has(found.get_string(1)):
				_add(_script_path, i + 1, &"cinematics", "plays shot '%s', which the scenario's cinematics lack" % found.get_string(1))


# Every actor an objective's trigger or subject names is one a spawn, a prop, a jumpgate, a wing or the script can produce.
func _check_actors() -> void:
	var names: PackedStringArray = _start_actors()
	names.append(Station.DISPLAY_NAME)  # the stage knows the station by it
	for wave: Dictionary in _scenario.get("waves", []):
		for spawn: Dictionary in wave.get("spawns", []):
			names.append(String(spawn.get("name", "")))
	for name: String in _reader.names:
		if not names.has(name):
			names.append(name)
	var patterns: Array[RegEx] = _reader.patterns.duplicate()
	for wing: Dictionary in _scenario.get("wings", []):
		patterns.append(RegEx.create_from_string("^%s \\d+$" % MissionScriptReader.escaped(String(wing["name"]))))
	var system := StringName(str(_scenario.get("system_id", "local")))
	for objective: Dictionary in _block.get("objectives", []):
		var actors: PackedStringArray = _subjects_of(objective)
		for key: String in ["success", "fail"]:
			var made: Dictionary = TriggerSpec.from_dict(objective[key], system) if objective.has(key) else {}
			if bool(made.get("ok", false)):
				actors.append_array((made["trigger"] as Trigger).actors())
		for actor: String in actors:
			if actor == "player" or names.has(actor) or _matches_any(actor, patterns):
				continue
			var at: int = _line_in(_text, "\"%s\"" % actor)
			var near: String = _near_miss(actor, names)
			if not near.is_empty() or _reader.unread.is_empty():
				_add(_path, at, &"actors", "objective '%s' names '%s', which no spawn, prop, jumpgate, wing or script spawn produces%s" % [
						objective.get("id", ""), actor, "" if near.is_empty() else "; did you mean '%s'?" % near])
			else:
				notes.append("%s:%d: actors: note: objective '%s' names '%s', which no name the lint reads produces; %s:%d spawns a name built in a way it cannot read, so the dry run checks this one" % [
						_path.trim_prefix("res://"), at, objective.get("id", ""), actor, _script_path.trim_prefix("res://"), _reader.unread[0]])


# An objective should lead to something the target menu can mark: a `subject`, an actor or a place in its triggers, or a
# script's `m.objective_subject`. One with none is only a note, as it still shows in the lists.
func _check_leads() -> void:
	var given := PackedStringArray()
	for found: RegExMatch in RegEx.create_from_string("\\bobjective_subject\\(").search_all(_reader.code):
		var args: PackedInt32Array = _reader.args(found.get_end() - 1)
		if not args.is_empty():
			given.append_array(_reader.literals(args[0]))
	var system := StringName(str(_scenario.get("system_id", "local")))
	var declared := PackedStringArray()
	var silent: Dictionary = {}  # id -> the file and line that names it
	for objective: Dictionary in _block.get("objectives", []):
		var id: String = str(objective.get("id", ""))
		declared.append(id)
		var leads: bool = not _subjects_of(objective).is_empty()
		for key: String in ["success", "fail"]:
			var made: Dictionary = TriggerSpec.from_dict(objective[key], system) if objective.has(key) else {}
			if bool(made.get("ok", false)):
				var trigger: Trigger = made["trigger"]
				leads = leads or trigger.place() != null or Array(trigger.actors()).any(func(a: String) -> bool: return a != "player")
		if not leads:
			silent[id] = "%s:%d" % [_path.trim_prefix("res://"), _line_in(_text, "\"%s\"" % id)]
	for found: RegExMatch in RegEx.create_from_string("\\bobjective_add\\(").search_all(_reader.code):
		var args: PackedInt32Array = _reader.args(found.get_end() - 1)
		if args.size() < 2:
			continue  # shows a declared one
		for id: String in _reader.literals(args[0]):
			if not declared.has(id):
				silent[id] = "%s:%d" % [_script_path.trim_prefix("res://"), _reader.line_of(found.get_start())]
	for id: String in silent:
		if not given.has(id):
			notes.append("%s: actors: note: objective '%s' leads to nothing, so the target menu cannot mark it: give it a \"subject\" or call m.objective_subject" % [
					silent[id], id])


# The names an objective's `subject` gives: one, or a list.
static func _subjects_of(objective: Dictionary) -> PackedStringArray:
	var raw: Variant = objective.get("subject", [])
	var out := PackedStringArray()
	for name: Variant in (raw as Array if raw is Array else [raw]):
		if name is String and not (name as String).is_empty():
			out.append(name)
	return out


# A typo of a name the lint reads must stay an error even when another spawn is unreadable: only a name unlike every read
# one can plausibly come from the unreadable spawn. Numbers at the end are ignored, so "RAIDRE 3" finds "RAIDER 1".
static func _near_miss(actor: String, names: PackedStringArray) -> String:
	var wanted: String = _without_number(actor).to_lower()
	for name: String in names:
		var known: String = _without_number(name).to_lower()
		if actor.to_lower() == name.to_lower() or wanted != known and wanted.length() >= 4 and _edit_distance(wanted, known) <= 2:
			return name
	return ""


static func _without_number(text: String) -> String:
	return RegEx.create_from_string("\\s+\\d+$").sub(text, "")


static func _edit_distance(a: String, b: String) -> int:
	var row: Array[int] = []
	for j: int in b.length() + 1:
		row.append(j)
	for i: int in a.length():
		var diagonal: int = row[0]
		row[0] = i + 1
		for j: int in b.length():
			var held: int = row[j + 1]
			row[j + 1] = mini(mini(row[j + 1] + 1, row[j] + 1), diagonal + (0 if a[i] == b[j] else 1))
			diagonal = held
	return row[b.length()]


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


# The names of the scenario's parked capitals.
func _capital_names() -> PackedStringArray:
	var out := PackedStringArray()
	for entry: Dictionary in _scenario.get("capitals", []):
		out.append(String(entry.get("name", "")))
	return out


# Every reason this mission can end with: `REASONS`, a failed primary objective and the script's own `m.end` reasons (a literal
# or a constant). Only a primary objective's failure ends a mission: the block's `primary` decides for a declared objective,
# `objective_add`'s third argument for one the script adds.
func _end_reasons() -> PackedStringArray:
	var out := PackedStringArray(REASONS)
	var declared := PackedStringArray()
	for objective: Dictionary in _block.get("objectives", []):
		declared.append(str(objective.get("id", "")))
		if objective.get("primary", true) == true:
			out.append(DebriefModel.OBJECTIVE_FAILED_PREFIX + str(objective.get("id", "")))
	for found: RegExMatch in RegEx.create_from_string("\\bobjective_add\\(").search_all(_reader.code):
		var given: PackedInt32Array = _reader.args(found.get_end() - 1)
		if given.size() < 2 or (given.size() >= 3 and _reader.expression(given[2]) == "false"):
			continue
		for id: String in _reader.literals(given[0]):
			if not declared.has(id):
				out.append(DebriefModel.OBJECTIVE_FAILED_PREFIX + id)
	for found: RegExMatch in RegEx.create_from_string("\\bend\\(").search_all(_reader.code):
		var given: PackedInt32Array = _reader.args(found.get_end() - 1)
		if given.size() >= 2:
			out.append_array(_reader.literals(given[1]))
	return out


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

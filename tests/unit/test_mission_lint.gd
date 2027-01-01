extends GutTest
## The mission lint (`MissionLint`): every mission Campaign lists and every template passes clean, and each check catches its
## own broken fixture under `tests/fixtures/missions/broken/`, naming the file, the line and what is wrong.

const BROKEN: String = "res://tests/fixtures/missions/broken/"
## The dialog check's second fixture: a dialog file whose speaker is unknown.
const SPEAKER: String = "speaker"
## The loads check's second fixture: a mission whose id is a shipped mission's.
const CLASH: String = "tutorial"


static func _mission_ids() -> Array:
	return MissionCatalog.entries().map(func(entry: Dictionary) -> StringName: return entry["id"]) \
			+ MissionTestCase.template_ids()


func test_every_listed_mission_passes_clean(id: StringName = use_parameters(_mission_ids())) -> void:
	var lint: MissionLint = MissionLint.of(MissionTestCase.scenario_path(id))
	assert_eq(lint.problems, PackedStringArray(), "%s:\n%s" % [id, "\n".join(lint.problems)])
	assert_eq(lint.notes, PackedStringArray(), "%s leaves nothing to the dry run:\n%s" % [id, "\n".join(lint.notes)])


func test_each_check_has_a_fixture_only_it_catches() -> void:
	var fixtures: Array = MissionLint.CHECKS.map(func(check: StringName) -> Array: return [check, String(check)])
	fixtures.append([&"dialog", SPEAKER])
	fixtures.append([&"loads", CLASH])
	for pair: Array in fixtures:
		var problems: PackedStringArray = _lint(pair[1])
		assert_false(problems.is_empty(), "%s is caught" % pair[1])
		for problem: String in problems:
			assert_string_contains(problem, ": %s: " % pair[0], "%s is caught by the %s check only" % [pair[1], pair[0]])


func test_a_scenario_that_does_not_load_names_the_bad_key_and_stops_there() -> void:
	var problems: PackedStringArray = _lint("loads")
	assert_eq(problems.size(), 1, "\n".join(problems))
	_expect(problems, "%s: loads: unknown key 'zzz_typo' (allowed: " % _at("loads.json", "\"zzz_typo\""))


func test_a_mission_sharing_a_shipped_id_is_refused() -> void:
	_expect(_lint(CLASH), "%s: loads: the id is also data/scenarios/tutorial.json; an id names the shipped mission first" % [
			_at("tutorial.json", "\"scenario_id\"")])
	assert_eq(MissionTestCase.scenario_path(&"tutorial"), GameFlow.scenario_path(&"tutorial"), "shipped data comes first")


func test_a_shipped_id_equal_to_a_template_id_is_refused_from_either_side() -> void:
	var shipped := PackedStringArray(["escort", "tutorial"])
	var templates := PackedStringArray(["escort", "defend_point"])
	var template: String = MissionLint.TEMPLATE_DIR + "escort/escort.json"
	assert_eq(MissionLint.id_clash(GameFlow.scenario_path(&"escort"), shipped, templates), template, "the copy names the template")
	assert_eq(MissionLint.id_clash(template, shipped, templates), GameFlow.scenario_path(&"escort"), "the template names the copy")
	assert_eq(MissionLint.id_clash(GameFlow.scenario_path(&"tutorial"), shipped, templates), "", "no template is called tutorial")
	assert_eq(MissionLint.id_clash(MissionLint.TEMPLATE_DIR + "defend_point/defend_point.json", shipped, templates), "")


func test_a_step_without_its_method_is_caught_at_the_step_list() -> void:
	_expect(_lint("steps"), "%s: steps: no method step_missing for step missing" % _at("steps.gd", "&\"missing\""))


func test_a_line_said_or_closing_that_the_dialog_lacks_is_caught() -> void:
	var problems: PackedStringArray = _lint("dialog")
	var lines: String = BROKEN + "lines.json"
	_expect(problems, "%s: dialog: line 'no_such_line' is not in %s" % [_at("dialog.gd", "no_such_line"), lines])
	_expect(problems, "%s: dialog: line 'also_missing' is not in %s" % [_at("dialog.gd", "also_missing"), lines])
	_expect(problems, "%s: dialog: closing line 'no_such_closing' (for \"player destroyed\") is not in %s" % [
			_at("dialog.json", "no_such_closing"), lines])
	_expect(problems, "%s: dialog: closing_lines key \"player destroyd\" is not a reason this mission ends with (success, " % [
			_at("dialog.json", "player destroyd")])
	_expect(problems, "%s: dialog: closing_lines key \"objective failed: hold\" is not a reason" % _at("dialog.json", "failed: hold\""))
	_expect(problems, "%s: dialog: line 'ahead_missing' is not in %s" % [_at("dialog.gd", "ahead_missing"), lines])
	_expect(problems, "%s: dialog: line 'no_such_brief' is not in %s" % [_at("dialog.gd", "no_such_brief"), lines])
	assert_eq(problems.size(), 9, "control_brief and control_done are in the file:\n%s" % "\n".join(problems))


func test_only_a_primary_objectives_failure_or_a_scripts_own_reason_is_a_closing_reason() -> void:
	var problems: PackedStringArray = _lint("dialog")
	_expect(problems, "%s: dialog: closing_lines key \"objective failed: home\" is not a reason" % _at("dialog.json", "failed: home"))
	_expect(problems, "%s: dialog: closing_lines key \"objective failed: scouted\" is not a reason" % _at("dialog.json",
			"failed: scouted"))
	for problem: String in problems:
		assert_false(problem.contains("\"freighter lost\" is"), "m.end with a constant reason: %s" % problem)
		assert_false(problem.contains("\"objective failed: hold_on\" is"), "a primary the script adds: %s" % problem)


func test_every_reason_the_api_ends_with_is_a_known_reason() -> void:
	var ended: RegEx = RegEx.create_from_string("(?:\\bend|_end_mission)\\((?:true|false), \"([^\"%]+)\"")
	var found: Array[RegExMatch] = ended.search_all(FileAccess.get_file_as_string("res://src/mission/mission_api.gd")
			+ FileAccess.get_file_as_string("res://src/mission/mission_api_core.gd"))
	assert_gt(found.size(), 1, "the API's reasons are read")
	assert_has(MissionLint.REASONS, GameFlow.STATION_LOST_REASON, "the one it has by name")
	for hit: RegExMatch in found:
		assert_has(MissionLint.REASONS, hit.get_string(1), "MissionLint.REASONS lacks a reason MissionApi ends with")


func test_an_unknown_speaker_is_caught_in_the_dialog_file() -> void:
	_expect(_lint(SPEAKER), "%s: dialog: line 'control_done': unknown speaker 'nobody' (known: control, " % _at("lines_bad_speaker.json", "nobody"))


func test_every_misspelled_word_of_the_script_is_caught_on_its_line() -> void:
	var problems: PackedStringArray = _lint("words")
	_expect(problems, "%s: words: unknown ship type 'raider_fightr'" % _at("words.gd", "raider_fightr"))
	_expect(problems, "%s: words: unknown behaviour type 'a1' (known: idle, " % _at("words.gd", "\"a1\""))
	_expect(problems, "%s: words: unknown AI profile 'raidr' (known: " % _at("words.gd", "raidr"))
	_expect(problems, "%s: words: unknown order 'atack' (known: engage, " % _at("words.gd", "atack"))
	_expect(problems, "%s: words: unknown formation 'wedgie' (known: finger_four, " % _at("words.gd", "wedgie"))
	_expect(problems, "%s: words: unknown mission fact 'gate_jump' (known: gate_jumps, " % _at("words.gd", "gate_jump\""))
	_expect(problems, "%s: words: unknown player action 'fier' (known: " % _at("words.gd", "fier"))
	assert_eq(problems.size(), 12, "\n".join(problems))


func test_a_behaviour_word_as_a_ship_type_and_a_typo_in_a_kept_behaviour_are_named_for_what_they_are() -> void:
	var problems: PackedStringArray = _lint("words")
	_expect(problems, "%s: words: 'idle' is a behaviour type, not a ship type" % _at("words.gd", "{\"type\": \"idle\", \"anchor\""))
	_expect(problems, "%s: words: unknown behaviour type 'aii' (known: " % _at("words.gd", "\"aii\""))


func test_a_behaviour_type_is_read_as_one_in_each_form() -> void:
	var problems: PackedStringArray = _lint("words")
	_expect(problems, "%s: words: unknown behaviour type 'aj' (known: " % _at("words.gd", "\"aj\""))  # spawn["behaviour"] = {...}
	_expect(problems, "%s: words: unknown behaviour type 'ak' (known: " % _at("words.gd", "\"ak\""))  # type after another key
	_expect(problems, "%s: words: unknown behaviour type 'al' (known: " % _at("words.gd", "\"al\""))  # wrapped onto its own line
	for problem: String in problems:
		assert_false(problem.contains("ship type 'idle'"), "a behaviour block in its own constant: %s" % problem)


func test_a_long_take_an_absent_actor_and_a_missing_shot_are_caught() -> void:
	var problems: PackedStringArray = _lint("cinematics")
	_expect(problems, "%s: cinematics: shot 'intro' take 0 lasts 4.00 s" % _at("cinematics.json", "\"intro\""))
	_expect(problems, "%s: cinematics: shot 'intro' frames 'RAIDER 1', which is not in play at the start (player, NAV ALPHA)" % [
			_at("cinematics.json", "RAIDER 1")])
	_expect(problems, "%s: cinematics: plays shot 'no_such_shot', which the scenario's cinematics lack" % _at("cinematics.gd",
			"no_such_shot"))
	_expect(problems, "%s: cinematics: shot 'carrier' frames 'RAIDER STRIKE CARRIER', which is a parked capital" % [
			_at("cinematics.json", "\"actor\": \"RAIDER STRIKE CARRIER\"")])
	assert_eq(problems.size(), 4, "\n".join(problems))


func test_an_objective_naming_an_actor_nothing_produces_is_caught() -> void:
	var problems: PackedStringArray = _lint("actors")
	_expect(problems, "%s: actors: objective 'raiders' names 'RAIDER 9', which no spawn" % _at("actors.json", "RAIDER 9"))
	_expect(problems, "%s: actors: objective 'reach' names 'NAV GAMMA', which no spawn" % _at("actors.json", "NAV GAMMA"))
	_expect(problems, "%s: actors: objective 'raiders' names 'GHOST', which no spawn" % _at("actors.json", "GHOST"))
	assert_eq(problems.size(), 3, "RAIDER 1 is spawned by MissionKit.names; GHOST is only a note's key:\n%s" % "\n".join(problems))


func test_a_name_in_a_dictionary_no_spawn_takes_is_no_actor() -> void:
	var reader := _reader(["func step_go(m: MissionApi) -> void:", "\tvar memo := {\"name\": \"GHOST\"}",
			"\tm.note(&\"memo\", memo)", "\tm.spawn({\"type\": \"raider_fighter\", \"name\": \"REAL\"})"])
	assert_eq(reader.names, PackedStringArray(["REAL"]))
	assert_eq(reader.unread, PackedInt32Array(), "every spawn's name was read")


func test_a_spawn_name_from_a_local_variable_a_loop_or_a_constant_list_is_read() -> void:
	var reader := _reader(["const WINGS: Array[String] = [\"C\", \"D\"]", "", "func step_go(m: MissionApi) -> void:",
			"\tvar n := \"ESCORT\"", "\tm.spawn({\"type\": \"raider_fighter\", \"name\": n})",
			"\tfor x: String in [\"A\", \"B\"]:", "\t\tm.spawn({\"type\": \"raider_fighter\", \"name\": x})",
			"\tfor w in WINGS:", "\t\tvar s: Dictionary = {\"type\": \"raider_fighter\"}", "\t\ts[\"name\"] = w", "\t\tm.spawn(s)"])
	assert_eq(reader.names, PackedStringArray(["ESCORT", "A", "B", "C", "D"]))
	assert_eq(reader.unread, PackedInt32Array())


func test_a_spawn_name_the_lint_cannot_read_leaves_its_objective_to_the_dry_run_with_a_note() -> void:
	var lint: MissionLint = MissionLint.of(BROKEN + "names.json")
	assert_eq(lint.problems, PackedStringArray(), "ESCORT, LOOP A and LOOP B are read; BUILT is not refused")
	assert_eq(lint.notes.size(), 1, "\n".join(lint.notes))
	_expect(lint.notes, "%s: actors: note: objective 'raiders' names 'BUILT', which no name the lint reads produces; %s" % [
			_at("names.json", "BUILT"), _at("names.gd", "_built()})")])
	var reader := _reader(["func step_go(m: MissionApi, who: String) -> void:", "\tm.spawn({\"name\": who})"])
	assert_eq(reader.unread, PackedInt32Array([2]), "a parameter is not read")


func test_a_typo_of_a_read_name_stays_an_error_beside_an_unreadable_spawn() -> void:
	var lint: MissionLint = MissionLint.of(BROKEN + "names_typo.json")
	_expect(lint.problems, "%s: actors: objective 'raiders' names 'ESCROT', which no spawn, prop, jumpgate, wing or script spawn produces; did you mean 'ESCORT'?" % [
			_at("names_typo.json", "ESCROT")])
	assert_eq(lint.problems.size(), 1, "\n".join(lint.problems))
	assert_eq(lint.notes.size(), 0, "\n".join(lint.notes))


func test_an_objective_that_leads_to_nothing_is_noted() -> void:
	var path: String = "user://lint_leads.json"
	var root: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/scenarios/civilian_escort.json"))
	root["scenario_id"] = "lint_leads"
	root["mission"]["objectives"].append({"id": "report", "text": "Report to Control"})
	root["mission"]["objectives"].append({"id": "watch", "text": "Watch the belt", "subject": "NAV BETA"})
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(root, "\t"))
	file.close()
	var lint := MissionLint.new()
	lint.run(path)
	DirAccess.remove_absolute(path)
	assert_eq(lint.problems, PackedStringArray(), "a note fails nothing")
	assert_eq(lint.notes.size(), 1, "\n".join(lint.notes))
	assert_string_contains("\n".join(lint.notes), "objective 'report' leads to nothing")


func test_an_anchor_on_a_place_the_system_lacks_is_caught() -> void:
	_expect(_lint("anchor"), "%s: anchor: place 'nowhere' is not a place of local in res://data/star_systems.json" % [
			_at("anchor.json", "nowhere")])


func _reader(lines: Array) -> MissionScriptReader:
	return MissionScriptReader.new(PackedStringArray(lines))


func _lint(fixture: String) -> PackedStringArray:
	return MissionLint.check_file(BROKEN + fixture + ".json")


# `<file>:<line>` as the lint prints it, the line found from the text it should point at.
func _at(file: String, needle: String) -> String:
	var lines: PackedStringArray = FileAccess.get_file_as_string(BROKEN + file).split("\n")
	for i: int in lines.size():
		if lines[i].contains(needle):
			return "%s%s:%d" % [BROKEN.trim_prefix("res://"), file, i + 1]
	fail_test("%s does not hold %s" % [file, needle])
	return ""


func _expect(problems: PackedStringArray, start: String) -> void:
	for problem: String in problems:
		if problem.begins_with(start):
			pass_test(start)
			return
	fail_test("expected a problem starting %s, got:\n%s" % [start, "\n".join(problems)])

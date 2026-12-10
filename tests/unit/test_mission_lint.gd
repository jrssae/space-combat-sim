extends GutTest
## The mission lint (`MissionLint`): every mission New game lists and every template passes clean, and each check catches its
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
	var problems: PackedStringArray = MissionLint.check_file(MissionTestCase.scenario_path(id))
	assert_eq(problems, PackedStringArray(), "%s:\n%s" % [id, "\n".join(problems)])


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
	_expect(_lint(CLASH), "%s: loads: the id is also data/scenarios/tutorial.json, which mission_check and the tests fly" % [
			_at("tutorial.json", "\"scenario_id\"")])
	assert_eq(MissionTestCase.scenario_path(&"tutorial"), GameFlow.scenario_path(&"tutorial"), "shipped data comes first")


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
	_expect(problems, "%s: dialog: closing_lines key \"objective failed: hold\" is not a reason" % _at("dialog.json", "failed: hold"))
	assert_eq(problems.size(), 5, "control_brief and control_done are in the file:\n%s" % "\n".join(problems))


func test_every_reason_the_api_ends_with_is_a_known_reason() -> void:
	var ended: RegEx = RegEx.create_from_string("\\bend\\((?:true|false), \"([^\"%]+)\"")
	var found: Array[RegExMatch] = ended.search_all(FileAccess.get_file_as_string("res://src/mission/mission_api.gd"))
	assert_gt(found.size(), 2, "the API's reasons are read")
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
	assert_eq(problems.size(), 10, "\n".join(problems))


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


func test_an_anchor_on_a_place_the_system_lacks_is_caught() -> void:
	_expect(_lint("anchor"), "%s: anchor: place 'nowhere' is not a place of local in res://data/star_systems.json" % [
			_at("anchor.json", "nowhere")])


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

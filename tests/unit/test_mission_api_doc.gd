extends GutTest
## `docs/missions/api.md`: every public verb and trigger kind is on the page and the generated section is what the sources produce.


func _page() -> String:
	return FileAccess.get_file_as_string(MissionApiDoc.OUT_PATH)


func test_every_public_method_is_a_verb_or_runner_only() -> void:
	var listed: PackedStringArray = MissionApiDoc.verbs()
	for name: String in MissionApiDoc.public_names():
		var is_verb: bool = listed.has(name)
		var is_runner: bool = MissionApiDoc.RUNNER_ONLY.has(name)
		assert_true(is_verb != is_runner, "%s must be in exactly one of MissionApiDoc.GROUPS and RUNNER_ONLY" % name)


func test_every_listed_name_is_a_method_of_the_source() -> void:
	var names: PackedStringArray = MissionApiDoc.public_names()
	for name: String in MissionApiDoc.verbs():
		assert_true(names.has(name), "GROUPS names %s, which the source lacks" % name)
	for name: String in MissionApiDoc.RUNNER_ONLY:
		assert_true(names.has(name), "RUNNER_ONLY names %s, which the source lacks" % name)


func test_the_reader_sees_every_public_func_line() -> void:
	var count: int = 0
	for path: String in [MissionApiDoc.SOURCE_PATH, MissionApiDoc.CORE_PATH]:
		for line: String in FileAccess.get_file_as_string(path).split("\n"):
			if line.begins_with("func ") and not line.begins_with("func _") or line.begins_with("static func ") and not line.begins_with("static func _"):
				count += 1
	assert_eq(MissionApiDoc.public_names().size(), count, "a public func signature spans lines or is missed")


func test_every_verb_and_trigger_kind_is_on_the_page() -> void:
	var page: String = _page()
	for name: String in MissionApiDoc.verbs():
		assert_string_contains(page, "m.%s(" % name, "verb %s is not on the page" % name)
	for kind: StringName in TriggerSpec.KINDS:
		assert_string_contains(page, "- `%s`: " % kind, "trigger kind %s is not on the page" % kind)


func test_every_trigger_builder_and_kit_helper_is_on_the_page_with_its_whole_signature() -> void:
	var page: String = _page()
	assert_string_contains(page, "`TriggerSpec.near_point(actor: String, point: UniversePos, radius_m: float) -> TriggerProximity`")
	assert_string_contains(page, "`MissionKit.spawn_wave(m: MissionApi, template: Dictionary, wave_names: PackedStringArray, ")
	assert_string_contains(page, "`place_at`")
	for pair: Array in [["TriggerSpec", MissionApiDoc.BUILDER_PATH], ["MissionKit", MissionApiDoc.KIT_PATH]]:
		var all: Dictionary = MissionApiDoc.methods(pair[1])
		assert_gt(all.size(), 3, "%s's functions are read" % pair[0])
		for name: String in all:
			if not MissionApiDoc.NOT_BUILDERS.has(name):
				assert_string_contains(page, "- `%s.%s`: " % [pair[0], (all[name] as Dictionary)["sig"]], "%s.%s has its line" % [
						pair[0], name])


func test_every_verb_has_a_doc_sentence() -> void:
	var all: Dictionary = MissionApiDoc.methods()
	for name: String in MissionApiDoc.verbs():
		assert_false(str((all[name] as Dictionary)["doc"]).is_empty(), "%s has no doc comment" % name)


func test_the_generated_section_is_in_sync() -> void:
	var page: String = _page()
	assert_true(page.contains(MissionApiDoc.BEGIN) and page.contains(MissionApiDoc.END), "the page has its markers")
	assert_eq(MissionApiDoc.splice(page), page, "the page is stale: run scripts/gen_mission_api.sh")


func test_the_page_stays_under_the_reading_budget() -> void:
	assert_lt(_page().to_utf8_buffer().size() / 4, 4000, "the api page is under 4k tokens")

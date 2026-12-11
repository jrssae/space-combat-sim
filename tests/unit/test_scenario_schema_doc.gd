extends GutTest
## `docs/missions/scenario-schema.md`: every key the loaders accept has a row, every word a scenario may name is listed, and the
## generated section is what the constants produce.


func _page() -> String:
	return FileAccess.get_file_as_string(ScenarioSchemaDoc.OUT_PATH)


func test_every_block_documents_every_key_its_loader_accepts() -> void:
	var page: String = _page()
	for block: Dictionary in ScenarioSchemaDoc.blocks():
		var text: String = ScenarioSchemaDoc.section(page, block["id"])
		assert_false(text.is_empty(), "the page has no section `### `%s``" % block["id"])
		var keys: PackedStringArray = block["keys"]
		assert_false(keys.is_empty(), "%s lists no keys" % block["id"])
		for key: String in keys:
			assert_string_contains(text, "| `%s` |" % key, "%s: no row for key %s" % [block["id"], key])


func test_the_generated_words_are_in_sync_with_the_constants() -> void:
	var page: String = _page()
	assert_true(page.contains(ScenarioSchemaDoc.BEGIN) and page.contains(ScenarioSchemaDoc.END), "the page has its markers")
	assert_eq(ScenarioSchemaDoc.splice(page), page, "the word lists are stale: run scripts/gen_scenario_schema.sh")


func test_every_word_is_named_in_the_page() -> void:
	var page: String = _page()
	for list: Dictionary in ScenarioSchemaDoc.word_lists():
		var words: PackedStringArray = list["words"]
		assert_false(words.is_empty(), "%s is empty" % list["label"])
		for word: String in words:
			assert_string_contains(page, word, "%s: %s is not in the page" % [list["label"], word])


func test_ship_ids_are_linked_not_listed() -> void:
	var page: String = _page()
	assert_string_contains(page, "catalogue/ships.md")
	assert_false(page.contains("`starfury_ally`"), "ship ids stay in docs/catalogue/ships.md")


func test_the_page_stays_under_the_reading_budget() -> void:
	# Room for about ten more blocks or kinds while the write-a-mission reading list stays under 25k tokens.
	assert_lt(_page().to_utf8_buffer().size() / 4, 5500, "the schema page is under 5.5k tokens")


func test_splice_replaces_only_between_the_markers() -> void:
	var out: String = ScenarioSchemaDoc.splice("a\n%s\nstale text\n%s\nb" % [ScenarioSchemaDoc.BEGIN, ScenarioSchemaDoc.END])
	assert_true(out.begins_with("a\n"))
	assert_true(out.ends_with("%s\nb" % ScenarioSchemaDoc.END))
	assert_false(out.contains("stale text"))
	assert_eq(ScenarioSchemaDoc.splice("no markers"), "no markers")

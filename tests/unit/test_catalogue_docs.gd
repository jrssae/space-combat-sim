extends GutTest
## `docs/catalogue/ai-profiles.md` and `docs/catalogue/factions.md`: rendered from the data, and the committed pages are in sync.


func test_the_ai_profiles_page_is_in_sync() -> void:
	var fresh: String = AiProfileDoc.render(AiProfileDoc.rows(ShipCatalog.data()))
	var committed: String = FileAccess.get_file_as_string(AiProfileDoc.OUT_PATH)
	assert_eq(committed, fresh, "docs/catalogue/ai-profiles.md is stale: run scripts/gen_catalogue_docs.sh")


func test_the_factions_page_is_in_sync() -> void:
	var table: FactionTable = FactionDoc.table()
	var fresh: String = FactionDoc.render(FactionDoc.rows(table, ShipCatalog.data()),
			String(FactionTable.relation_name(table.default_relation())))
	var committed: String = FileAccess.get_file_as_string(FactionDoc.OUT_PATH)
	assert_eq(committed, fresh, "docs/catalogue/factions.md is stale: run scripts/gen_catalogue_docs.sh")


func test_every_profile_and_faction_has_a_row() -> void:
	var profiles: String = FileAccess.get_file_as_string(AiProfileDoc.OUT_PATH)
	for id: StringName in AiProfile.PATHS:
		assert_string_contains(profiles, "| `%s` |" % id)
	var factions: String = FileAccess.get_file_as_string(FactionDoc.OUT_PATH)
	for id: StringName in FactionDoc.table().ids():
		assert_string_contains(factions, "| `%s` |" % id)


func test_a_changed_value_changes_the_page() -> void:
	var rows: Array[Dictionary] = [{"id": "p", "flown_by": "scenarios only", "weights": "idle 1", "cruise": "90"}]
	var page: String = AiProfileDoc.render(rows)
	assert_string_contains(page, "| `p` | scenarios only | idle 1 | - | 90 |")
	rows[0]["cruise"] = "95"
	assert_ne(AiProfileDoc.render(rows), page)

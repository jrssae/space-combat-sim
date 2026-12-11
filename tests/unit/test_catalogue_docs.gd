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


func test_a_fighter_outside_the_factions_list_is_not_filed_as_a_capital() -> void:
	var table: FactionTable = FactionDoc.table()
	var data: ShipCatalogData = ShipCatalog.data()
	var checked: int = 0
	for row: Dictionary in FactionDoc.rows(table, data):
		var fighters: String = str(row["fighters"])
		var capitals: String = str(row["capitals"])
		for type_id: StringName in data.ids():
			if data.faction(type_id) != StringName(row["id"]):
				continue
			var tag: String = "`%s`" % type_id
			if data.role(type_id) == &"fighter":
				assert_true(fighters.contains(tag), "%s is a fighter, so it belongs in the fighters column" % type_id)
				assert_false(capitals.contains(tag), "%s is a fighter, not a capital" % type_id)
				if not table.fighters(StringName(row["id"])).has(type_id):
					checked += 1
	assert_gt(checked, 0, "the catalogue has a fighter that is not in its faction's fighters list")

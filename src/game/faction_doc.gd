class_name FactionDoc
extends RefCounted
## `docs/catalogue/factions.md`: the factions of `data/factions.json` with the ships each flies and who they are at war with.
## `scripts/gen_catalogue_docs.sh` writes it; `test_catalogue_docs.gd` fails while the committed page is stale.
## `render` is pure; `rows` reads the faction table and the ship catalogue.

const OUT_PATH: String = "res://docs/catalogue/factions.md"
const COLUMNS: Array[String] = ["id", "name", "style", "fighters", "capitals", "weapons", "mines", "hostile", "friendly"]
const HEADERS: Array[String] = ["id", "name", "style", "fighters", "capitals and other ships", "weapons", "mines", "hostile to",
		"friendly to"]


## The table read from the data file, not the active one, so a test that swaps the active table cannot change the page.
static func table() -> FactionTable:
	return FactionTable.load_file(Factions.TABLE_PATH)["table"] as FactionTable


## One row per faction in file order, every value already text.
static func rows(table: FactionTable, data: ShipCatalogData) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id: StringName in table.ids():
		var fighters: PackedStringArray = []
		for f: StringName in table.fighters(id):
			fighters.append("`%s`" % f)
		var others: PackedStringArray = []
		for type_id: StringName in data.ids():
			if data.faction(type_id) != id or table.fighters(id).has(type_id):
				continue
			# Fighter-class types outside the faction's own list still belong in the fighters column.
			if data.role(type_id) == &"fighter":
				fighters.append("`%s`" % type_id)
			else:
				others.append("`%s`" % type_id)
		var mines: PackedStringArray = []
		for mine: String in [table.mine(id), table.battle_mine(id)]:
			if not mine.is_empty():
				mines.append("`%s`" % mine)
		var hostile: PackedStringArray = []
		var friendly: PackedStringArray = []
		for other: StringName in table.ids():
			if other == id:
				continue
			var rel: int = table.relation(id, other)
			if rel == Factions.Relation.HOSTILE:
				hostile.append(String(other))
			elif rel == Factions.Relation.FRIENDLY:
				friendly.append(String(other))
		var note: String = ""
		if table.transponder(id) != id:
			note = "reads as %s" % table.transponder(id)
		if table.hunts(id):
			note = "attacks every craft near it"
		out.append({"id": String(id), "name": table.display_name(id), "style": table.style(id), "fighters": ", ".join(fighters),
				"capitals": ", ".join(others), "weapons": "%d" % table.weapons(id).size(), "mines": ", ".join(mines),
				"hostile": ", ".join(hostile), "friendly": ", ".join(friendly), "note": note})
	return out


## The page for `rows`; `default_relation` is the table's answer for an unlisted pair.
static func render(p_rows: Array[Dictionary], default_relation: String) -> String:
	var lines: PackedStringArray = [
		"# Factions",
		"",
		"Generated from `data/factions.json` (`FactionTable`) and the ship catalogue by `FactionDoc`. Do not edit by hand: run",
		"`scripts/gen_catalogue_docs.sh`. `tests/unit/test_catalogue_docs.gd` fails while this page is stale.",
		"",
		"A pair not listed is `%s`; a faction is friendly to itself. A scenario may override a pair in `relations[]`. Weapons is" % default_relation,
		"the count of weapon ids the faction's hardpoints may name (the ids are in the file). Ships are the catalogue types",
		"whose `faction` is the row's (`docs/catalogue/ships.md` has their roles and sizes).",
		"",
		"| %s |" % " | ".join(HEADERS),
		"|%s" % "---|".repeat(HEADERS.size()),
	]
	for row: Dictionary in p_rows:
		var cells: PackedStringArray = []
		for key: String in COLUMNS:
			var cell: String = str(row.get(key, ""))
			cells.append("`%s`" % cell if key == "id" else (cell if not cell.is_empty() else "-"))
		lines.append("| %s |" % " | ".join(cells))
	return "\n".join(lines) + "\n"

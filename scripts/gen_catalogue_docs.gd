extends SceneTree
## Writes `docs/catalogue/ai-profiles.md` and `docs/catalogue/factions.md`. Run through `scripts/gen_catalogue_docs.sh`.


func _init() -> void:
	var data: ShipCatalogData = ShipCatalog.data()
	var table: FactionTable = FactionDoc.table()
	var pages: Dictionary = {
		AiProfileDoc.OUT_PATH: AiProfileDoc.render(AiProfileDoc.rows(data)),
		FactionDoc.OUT_PATH: FactionDoc.render(FactionDoc.rows(table, data), String(FactionTable.relation_name(table.default_relation()))),
	}
	for path: String in pages:
		var file := FileAccess.open(path, FileAccess.WRITE)
		if file == null:
			printerr("gen_catalogue_docs: cannot write %s" % path)
			quit(1)
			return
		file.store_string(pages[path])
		file.close()
		print("gen_catalogue_docs: wrote %s" % path)
	quit(0)
